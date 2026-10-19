const express = require('express');
const router = express.Router();
const bcrypt = require('bcrypt');
const jwt = require('jsonwebtoken');
const db = require('../db');
const { verifyToken } = require('../middleware/auth');
const lockout = require('../lockout');
require('dotenv').config();

// Login
router.post('/login', async (req, res) => {
  const { email, password } = req.body;
  try {
    // Lockout per-identifier (nyata, bukan stub) — cegah brute force akun.
    const state = await lockout.getState(email);
    if (state.locked) {
      return res.status(429).json({
        error: 'Terlalu banyak percobaan. Coba lagi dalam 15 detik.',
        retry_after_ms: state.retryMs,
      });
    }

    const result = await db.query('SELECT * FROM users WHERE email = $1', [email]);
    if (result.rows.length === 0) {
      return res.status(401).json({ error: 'Invalid email or password' });
    }
    
    const user = result.rows[0];
    const match = await bcrypt.compare(password, user.password_hash);
    if (!match) {
      await lockout.recordFailure(email);
      const after = await lockout.getState(email);
      if (after.locked) {
        return res.status(429).json({
          error: 'Terlalu banyak percobaan. Coba lagi dalam 15 detik.',
          retry_after_ms: after.retryMs,
        });
      }
      return res.status(401).json({ error: 'Invalid email or password' });
    }

    // Gate verifikasi: akun yang belum diverifikasi admin tidak boleh masuk.
    // (Baris profiles dibuat otomatis trigger on_user_created; kalau tidak ada
    // baris sama sekali — skema lama — lolos supaya tidak mengunci akun legacy.)
    const prof = await db.query('SELECT is_verified FROM profiles WHERE id = $1', [user.id]);
    if (prof.rows.length > 0 && prof.rows[0].is_verified === false) {
      return res.status(403).json({ error: 'Akun belum diverifikasi. Hubungi admin sekolah.' });
    }

    await lockout.resetAttempts(email);
    const token = jwt.sign({ id: user.id, email: user.email }, process.env.JWT_SECRET, { expiresIn: '24h' });
    
    res.json({ token, user: { id: user.id, email: user.email, full_name: user.full_name } });
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'Internal server error' });
  }
});

// Login SISWA (NIS) — PUBLIK, tanpa JWT.
// Siswa tidak punya baris di users/profiles, jadi tidak bisa lewat /auth/login.
// Endpoint ini memvalidasi NIS + kata sandi (default = NIS, bisa diganti
// lewat student_password_hash) lalu menerbitkan token khusus siswa.
router.post('/student-login', async (req, res) => {
  const { nis, password } = req.body;
  if (!nis || !password) {
    return res.status(400).json({ error: 'NIS dan kata sandi harus diisi' });
  }
  try {
    const state = await lockout.getState(nis);
    if (state.locked) {
      return res.status(429).json({
        error: 'Terlalu banyak percobaan. Coba lagi dalam 15 detik.',
        retry_after_ms: state.retryMs,
      });
    }

    const r = await db.query(
      'SELECT id, nis, name, "class", rombel, batch, password_hash FROM students WHERE nis = $1 LIMIT 1',
      [nis]
    );
    // T-6: pesan seragam supaya NIS tidak bisa dienumerasi.
    // (Dulu "NIS tidak ditemukan" vs "Kata sandi NIS salah" -> penyerang bisa
    // memastikan NIS mana yang valid, lalu mencoba password default = NIS.)
    if (r.rows.length === 0) {
      await lockout.recordFailure(nis);
      return res.status(401).json({ error: 'NIS atau kata sandi salah' });
    }
    const s = r.rows[0];

    // K-1 (KEAMANAN): siswa WAJIB punya password_hash sendiri.
    // Dulu kalau password_hash NULL, backend memakai `password === nis`
    // sehingga siapa pun bisa login sebagai SEMUA siswa hanya dengan menebak
    // NIS (1001, 1002, ...). Sekarang: kalau hash belum ada, login DITOLAK
    // dan akun harus di-set passwordnya oleh admin/guru.
    let match;
    if (s.password_hash) {
      match = await bcrypt.compare(password, s.password_hash);
    } else {
      // Akun belum punya kata sandi: TOLAK, tapi pesan HARUS seragam supaya
      // tidak membocorkan status akun (T-6). Admin diberi tahu lewat log.
      console.warn('[student-login] siswa tanpa password_hash:', s.nis);
      match = false;
    }

    if (!match) {
      await lockout.recordFailure(nis);
      const after = await lockout.getState(nis);
      if (after.locked) {
        return res.status(429).json({
          error: 'Terlalu banyak percobaan. Coba lagi dalam 15 detik.',
          retry_after_ms: after.retryMs,
        });
      }
      return res.status(401).json({ error: 'NIS atau kata sandi salah' });
    }

    await lockout.resetAttempts(nis);
    const token = jwt.sign(
      { id: s.id, nis: s.nis, role: 'User' },
      process.env.JWT_SECRET,
      { expiresIn: '30d' }
    );
    res.json({
      token,
      user: { id: s.id, nis: s.nis, name: s.name, class: s.class, rombel: s.rombel, batch: s.batch, role: 'User' },
    });
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'Internal server error' });
  }
});

// Register
router.post('/register', async (req, res) => {
  const { email, password, full_name } = req.body;
  if (!password || password.length < 8) {
    return res.status(400).json({ error: 'Password minimal 8 karakter' });
  }
  try {
    const hash = await bcrypt.hash(password, 10);
    const result = await db.query(
      'INSERT INTO users (email, password_hash, full_name) VALUES ($1, $2, $3) RETURNING id, email, full_name',
      [email, hash, full_name || '']
    );
    const user = result.rows[0];
    const token = jwt.sign({ id: user.id, email: user.email }, process.env.JWT_SECRET, { expiresIn: '24h' });
    
    res.json({ token, user });
  } catch (error) {
    console.error(error);
    if (error.code === '23505') { // Unique violation
        return res.status(400).json({ error: 'Email already exists' });
    }
    res.status(500).json({ error: 'Internal server error' });
  }
});

// Update password — hanya untuk sesi login yang valid (JWT).
// Mendukung dua jenis akun: staf (tabel users) dan siswa (tabel students).
router.post('/update-password', verifyToken, async (req, res) => {
  const { password } = req.body;
  if (!password || password.length < 8) {
    return res.status(400).json({ error: 'Password minimal 8 karakter' });
  }
  try {
    const hash = await bcrypt.hash(password, 10);

    if (req.tokenRole === 'User') {
      // Token siswa: id merujuk ke students.id (bukan users.id).
      const r = await db.query('UPDATE students SET password_hash = $1 WHERE id = $2', [hash, req.userId]);
      if (r.rowCount === 0) {
        return res.status(404).json({ error: 'Akun siswa tidak ditemukan' });
      }
    } else {
      await db.query('UPDATE users SET password_hash = $1 WHERE id = $2', [hash, req.userId]);
    }

    res.json({ message: 'Password updated successfully' });
  } catch (err) {
    console.error(err);
    res.status(500).json({ error: 'Internal server error' });
  }
});

// ===========================================================================
// RESET KATA SANDI LEWAT EMAIL (2 langkah)
//   POST /auth/forgot-password  { email }              -> kirim kode 6 digit
//   POST /auth/reset-password   { email, code, password } -> ganti kata sandi
//
// KEAMANAN:
//  - Selalu jawab "jika email terdaftar, kode dikirim" (tidak membocorkan
//    apakah email ada atau tidak).
//  - Kode disimpan sebagai HASH (bcrypt), bukan teks biasa.
//  - Maks 5 percobaan verifikasi per kode; kode kedaluwarsa 15 menit.
//  - Kode hangus setelah dipakai; reset baru menghapus kode lama.
//  - Hanya akun yang SUDAH terdaftar & terverifikasi yang bisa reset.
// ===========================================================================
const crypto = require('crypto');
const mailer = require('../mailer');

const RESET_TTL_MIN = 15;
const RESET_MAX_TRY = 5;

// Pastikan tabel penampung kode ada (idempoten, aman dijalankan tiap start).
async function ensureResetTable() {
  await db.query(`
    CREATE TABLE IF NOT EXISTS password_resets (
      id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
      email        text NOT NULL,
      code_hash    text NOT NULL,
      expires_at   timestamptz NOT NULL,
      attempts     int NOT NULL DEFAULT 0,
      used_at      timestamptz,
      created_at   timestamptz NOT NULL DEFAULT now()
    )`);
  await db.query(`CREATE INDEX IF NOT EXISTS password_resets_email_idx
                  ON password_resets (lower(email))`);
}
ensureResetTable().catch((e) => console.error('[reset] init tabel:', e.message));

router.post('/forgot-password', async (req, res) => {
  const email = String((req.body && req.body.email) || '').trim().toLowerCase();
  if (!email) return res.status(400).json({ error: 'Email wajib diisi' });

  // Jawaban seragam: jangan bocorkan apakah email terdaftar.
  const generic = {
    message: 'Jika email terdaftar, kode reset sudah dikirim. Periksa kotak masuk (dan folder spam).',
  };

  try {
    const u = await db.query(
      `SELECT u.id, u.email, u.full_name, p.is_verified, p.role
         FROM users u LEFT JOIN profiles p ON p.id = u.id
        WHERE lower(u.email) = $1 LIMIT 1`,
      [email]
    );
    if (u.rows.length === 0) return res.json(generic);
    const user = u.rows[0];

    // Hanya akun yang sudah diverifikasi (staf aktif) yang boleh reset.
    if (user.is_verified === false) {
      return res.status(403).json({ error: 'Akun belum diverifikasi admin. Hubungi admin sekolah.' });
    }

    // Batasi: maksimal 1 permintaan per 60 detik per email.
    const recent = await db.query(
      `SELECT 1 FROM password_resets
        WHERE lower(email) = $1 AND created_at > now() - interval '60 seconds'
        LIMIT 1`,
      [email]
    );
    if (recent.rows.length > 0) {
      return res.status(429).json({
        error: 'Kode baru saja dikirim. Tunggu 1 menit sebelum meminta lagi.',
      });
    }

    if (!(await mailer.isEnabled())) {
      return res.status(503).json({
        error: 'Fitur email belum aktif di server. Hubungi admin sekolah.',
      });
    }

    // Kode 6 digit (crypto, bukan Math.random).
    const code = String(crypto.randomInt(100000, 1000000));
    const hash = await bcrypt.hash(code, 10);

    // Kode lama untuk email ini hangus.
    await db.query(
      `UPDATE password_resets SET used_at = now()
        WHERE lower(email) = $1 AND used_at IS NULL`,
      [email]
    );
    await db.query(
      `INSERT INTO password_resets (email, code_hash, expires_at)
       VALUES ($1, $2, now() + ($3 || ' minutes')::interval)`,
      [email, hash, String(RESET_TTL_MIN)]
    );

    const out = await mailer.sendResetCode(user.email, user.full_name, code, RESET_TTL_MIN);
    if (!out.sent) {
      console.error('[reset] kirim gagal:', out.reason);
      return res.status(502).json({ error: 'Gagal mengirim email. Coba lagi nanti atau hubungi admin.' });
    }

    return res.json(generic);
  } catch (err) {
    console.error('[forgot-password]', err.message);
    res.status(500).json({ error: 'Internal server error' });
  }
});

router.post('/reset-password', async (req, res) => {
  const email = String((req.body && req.body.email) || '').trim().toLowerCase();
  const code = String((req.body && req.body.code) || '').trim();
  const password = String((req.body && req.body.password) || '');

  if (!email || !code) return res.status(400).json({ error: 'Email dan kode wajib diisi' });
  if (password.length < 8) return res.status(400).json({ error: 'Kata sandi minimal 8 karakter' });

  try {
    const r = await db.query(
      `SELECT id, code_hash, attempts, expires_at
         FROM password_resets
        WHERE lower(email) = $1 AND used_at IS NULL
        ORDER BY created_at DESC LIMIT 1`,
      [email]
    );
    if (r.rows.length === 0) {
      return res.status(400).json({ error: 'Kode tidak valid atau sudah kedaluwarsa' });
    }
    const row = r.rows[0];

    if (new Date(row.expires_at).getTime() < Date.now()) {
      await db.query('UPDATE password_resets SET used_at = now() WHERE id = $1', [row.id]);
      return res.status(400).json({ error: 'Kode sudah kedaluwarsa. Minta kode baru.' });
    }
    if (row.attempts >= RESET_MAX_TRY) {
      await db.query('UPDATE password_resets SET used_at = now() WHERE id = $1', [row.id]);
      return res.status(429).json({ error: 'Terlalu banyak percobaan. Minta kode baru.' });
    }

    const ok = await bcrypt.compare(code, row.code_hash);
    if (!ok) {
      await db.query('UPDATE password_resets SET attempts = attempts + 1 WHERE id = $1', [row.id]);
      const left = RESET_MAX_TRY - (row.attempts + 1);
      return res.status(400).json({
        error: left > 0 ? `Kode salah. Sisa percobaan: ${left}` : 'Terlalu banyak percobaan. Minta kode baru.',
      });
    }

    const hash = await bcrypt.hash(password, 10);
    const upd = await db.query(
      'UPDATE users SET password_hash = $1 WHERE lower(email) = $2 RETURNING id',
      [hash, email]
    );
    if (upd.rows.length === 0) {
      return res.status(404).json({ error: 'Akun tidak ditemukan' });
    }
    await db.query('UPDATE password_resets SET used_at = now() WHERE id = $1', [row.id]);
    // Bersihkan lockout supaya user bisa langsung login.
    try { await lockout.resetAttempts(email); } catch (_) {}

    return res.json({ message: 'Kata sandi berhasil diubah. Silakan masuk dengan kata sandi baru.' });
  } catch (err) {
    console.error('[reset-password]', err.message);
    res.status(500).json({ error: 'Internal server error' });
  }
});

module.exports = router;
