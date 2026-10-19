const db = require('./db');

// Lockout per-identifier (NIS atau email) — dipakai oleh /auth/login dan
// /auth/student-login. Sebelumnya RPC ini hanya stub di routes/api.js
// sehingga proteksi brute-force di UI tidak pernah aktif.
const MAX_ATTEMPTS = 5;
const WINDOW_MS = 15 * 1000; // 15 detik (cooldown login, permintaan user)

// Identifier dianggap terkunci bila >= MAX_ATTEMPTS gagal DAN percobaan
// terakhir masih dalam jendela 15 menit. Setelah jendela lewat, counter
// dianggap kedaluwarsa (auto-unlock) supaya akun tidak terkunci permanen.
async function getState(identifier) {
  const r = await db.query(
    'SELECT failed_attempts, last_failed_at FROM login_attempts WHERE identifier = $1',
    [identifier]
  );
  if (r.rows.length === 0) return { attempts: 0, locked: false, retryMs: 0 };
  const attempts = r.rows[0].failed_attempts || 0;
  const last = r.rows[0].last_failed_at ? new Date(r.rows[0].last_failed_at).getTime() : 0;
  const expired = Date.now() - last > WINDOW_MS;
  const locked = attempts >= MAX_ATTEMPTS && !expired;
  const retryMs = locked ? Math.max(0, WINDOW_MS - (Date.now() - last)) : 0;
  return { attempts: expired ? 0 : attempts, locked, retryMs };
}

async function isBlocked(identifier) {
  return (await getState(identifier)).locked;
}

// Catat kegagalan login. Hanya untuk identifier yang benar-benar ada
// (NIS di students atau email di users) — mencegah penyerang mengunci
// identifier acak / menumpuk baris sampah.
async function recordFailure(identifier) {
  const exists = await db.query(
    'SELECT 1 FROM students WHERE nis = $1 UNION ALL SELECT 1 FROM users WHERE email = $1 LIMIT 1',
    [identifier]
  );
  if (exists.rows.length === 0) return;

  const state = await getState(identifier);
  // Kalau jendela sudah lewat, mulai hitungan baru dari 1.
  const base = state.attempts >= MAX_ATTEMPTS ? 0 : state.attempts;
  await db.query(
    `INSERT INTO login_attempts (identifier, failed_attempts, last_failed_at)
     VALUES ($1, 1, now())
     ON CONFLICT (identifier) DO UPDATE
       SET failed_attempts = $2, last_failed_at = now()`,
    [identifier, base + 1]
  );
}

async function resetAttempts(identifier) {
  await db.query('DELETE FROM login_attempts WHERE identifier = $1', [identifier]);
}

module.exports = { MAX_ATTEMPTS, WINDOW_MS, getState, isBlocked, recordFailure, resetAttempts };
