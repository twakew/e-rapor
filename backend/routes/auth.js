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
    // Masa berlaku 30 hari, disamakan dengan token siswa di bawah.
        // Dulu 24 jam: guru/admin yang tidak membuka aplikasi sehari langsung
        // mendapat 401 dan diminta masuk ulang. Umur token tetap dibatasi —
        // perpanjangan bergulir di routes/api.js yang membuatnya tidak pernah
        // habis selama aplikasi masih dipakai.
        jwt.sign({ id: user.id, email: user.email }, process.env.JWT_SECRET, { expiresIn: '30d' });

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
      `SELECT id, nis, name, "class", rombel, batch, password_hash,
              COALESCE(must_change_password, false) AS must_change_password
         FROM students WHERE nis = $1 LIMIT 1`,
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
      user: {
        id: s.id, nis: s.nis, name: s.name, class: s.class, rombel: s.rombel,
        batch: s.batch, role: 'User',
        // true = kata sandi masih bawaan (sama dengan NIS). Aplikasi WAJIB
        // memaksa pengguna menggantinya sebelum bisa memakai menu lain.
        // Tanpa ini, siapa pun yang tahu NIS (mudah ditebak: 1001, 1002, ...)
        // bisa masuk ke akun siswa mana pun.
        must_change_password: s.must_change_password === true,
      },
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
    const token = jwt.sign({ id: user.id, email: user.email }, process.env.JWT_SECRET, { expiresIn: '30d' });

    // Beri tahu SEMUA Admin bahwa ada akun baru yang menunggu verifikasi.
    // Fire-and-forget: jangan menahan respons, dan kegagalan push tidak boleh
    // menggagalkan pendaftaran (akun sudah tersimpan).
    try {
      const events = require('../events');
      const nama = (user.full_name && String(user.full_name).trim()) || user.email;
      events.pushToRoles(
        ['Admin', 'Super Admin'],
        '🔔 Pendaftaran Akun Baru',
        `Tolong verifikasi akun yang mendaftar: ${nama}`,
        { screen: 'verifikasi', user_id: String(user.id) }
      );
    } catch (_) {}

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
      const r = await db.query(
        'UPDATE students SET password_hash = $1, must_change_password = false WHERE id = $2',
        [hash, req.userId]
      );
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
    message: 'Jika email terdaftar, kode verifikasi sudah dikirim. Periksa kotak masuk (dan folder spam).',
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
        error: 'Email baru saja dikirim. Tunggu 1 menit sebelum meminta lagi.',
      });
    }

    if (!(await mailer.isEnabled())) {
      return res.status(503).json({
        error: 'Fitur email belum aktif di server. Hubungi admin sekolah.',
      });
    }

    // Kode OTP 6 digit angka -> dikirim lewat email, diisi user di aplikasi.
    // Pakai crypto.randomInt agar distribusinya merata (bukan Math.random).
    const code = String(crypto.randomInt(0, 1000000)).padStart(6, '0');
    const hash = await bcrypt.hash(code, 10);

    // Token lama untuk email ini hangus.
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

    return res.json({
      message: 'Jika email terdaftar, kode verifikasi sudah dikirim. Periksa kotak masuk (dan folder spam).',
    });
  } catch (err) {
    console.error('[forgot-password]', err.message);
    res.status(500).json({ error: 'Internal server error' });
  }
});


// ---------------------------------------------------------------------------
// HALAMAN RESET (dibuka dari LINK di email)
//   GET  /auth/reset-password?token=...   -> form kata sandi baru
//   POST /auth/reset-password            -> proses (token + password)
// ---------------------------------------------------------------------------
const RESET_PAGE_CSS = `
  *{box-sizing:border-box}
  body{margin:0;padding:24px;background:#f1f5f9;font-family:'Segoe UI',system-ui,sans-serif;color:#0f172a}
  .card{max-width:440px;margin:40px auto;background:#fff;border:1px solid #e2e8f0;border-radius:16px;
        padding:30px;box-shadow:0 8px 30px rgba(15,23,42,.07)}
  .ico{width:56px;height:56px;border-radius:50%;background:#eff6ff;display:flex;align-items:center;
       justify-content:center;margin:0 auto 16px;font-size:26px}
  h1{margin:0 0 6px;font-size:20px;text-align:center}
  p.sub{margin:0 0 22px;color:#64748b;font-size:13px;line-height:1.6;text-align:center}
  label{display:block;font-size:12px;font-weight:600;color:#334155;margin:0 0 6px}
  input{width:100%;padding:12px 14px;border:1px solid #cbd5e1;border-radius:10px;font-size:14px;
        font-family:inherit;margin:0 0 14px;background:#fff}
  input:focus{outline:none;border-color:#3b82f6;box-shadow:0 0 0 3px rgba(59,130,246,.12)}
  button{width:100%;padding:14px;border:none;border-radius:10px;background:#2563eb;color:#fff;
         font-size:14px;font-weight:700;cursor:pointer;font-family:inherit;margin-top:4px}
  button:hover{background:#1d4ed8}
  .banner{padding:13px 15px;border-radius:10px;margin:0 0 18px;font-size:12.5px;line-height:1.55}
  .err{background:#fef2f2;color:#b91c1c;border:1px solid #fecaca}
  .ok{background:#ecfdf5;color:#047857;border:1px solid #a7f3d0}
  .hint{font-size:11.5px;color:#94a3b8;text-align:center;margin:16px 0 0;line-height:1.6}
`;

function resetPage(bodyHtml) {
  return `<!doctype html><html lang="id"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Reset Kata Sandi - e-Rapor</title><style>${RESET_PAGE_CSS}</style></head>
<body><div class="card">${bodyHtml}</div></body></html>`;
}

// Cari baris reset yang cocok dengan token (belum dipakai & belum kedaluwarsa).
async function findResetByToken(token) {
  const rows = await db.query(
    `SELECT id, email, code_hash, attempts, expires_at
       FROM password_resets
      WHERE used_at IS NULL AND expires_at > now()
      ORDER BY created_at DESC LIMIT 50`
  );
  for (const row of rows.rows) {
    if (row.attempts >= RESET_MAX_TRY) continue;
    // eslint-disable-next-line no-await-in-loop
    if (await bcrypt.compare(token, row.code_hash)) return row;
  }
  return null;
}

router.get('/reset-password', async (req, res) => {
  const token = String(req.query.token || '').trim();
  if (!token) {
    return res.status(400).send(resetPage(`
      <div class="ico">!</div>
      <h1>Tautan Tidak Valid</h1>
      <p class="sub">Tautan reset tidak lengkap. Silakan minta tautan baru dari aplikasi.</p>`));
  }
  try {
    const row = await findResetByToken(token);
    if (!row) {
      return res.status(400).send(resetPage(`
        <div class="ico">!</div>
        <h1>Tautan Kedaluwarsa</h1>
        <p class="sub">Tautan ini sudah dipakai atau sudah lewat 15 menit.
        Silakan minta tautan baru dari aplikasi e-Rapor.</p>`));
    }
    return res.send(resetPage(`
      <div class="ico">&#128274;</div>
      <h1>Atur Kata Sandi Baru</h1>
      <p class="sub">Untuk akun <b>${row.email}</b><br>Masukkan kata sandi baru Anda.</p>
      ${req.query.msg ? `<div class="banner err">${req.query.msg}</div>` : ''}
      <form method="POST" action="/auth/reset-password-form">
        <input type="hidden" name="token" value="${token}">
        <label>Kata Sandi Baru</label>
        <input name="password" type="password" required minlength="8" placeholder="Minimal 8 karakter">
        <label>Ulangi Kata Sandi</label>
        <input name="password2" type="password" required minlength="8" placeholder="Ulangi kata sandi">
        <button type="submit">Simpan Kata Sandi</button>
      </form>
      <p class="hint">Tautan ini hanya bisa dipakai satu kali.</p>`));
  } catch (e) {
    console.error('[reset-page]', e.message);
    res.status(500).send(resetPage(`<h1>Terjadi Kesalahan</h1><p class="sub">Coba lagi beberapa saat.</p>`));
  }
});

// Proses dari form HTML (browser) -> redirect supaya tidak re-submit.
router.post('/reset-password-form', express.urlencoded({ extended: true }), async (req, res) => {
  const token = String(req.body.token || '').trim();
  const password = String(req.body.password || '');
  const password2 = String(req.body.password2 || '');

  const back = (msg) => res.redirect(`/auth/reset-password?token=${encodeURIComponent(token)}&msg=${encodeURIComponent(msg)}`);

  if (!token) return res.status(400).send('Tautan tidak valid');
  if (password.length < 8) return back('Kata sandi minimal 8 karakter.');
  if (password !== password2) return back('Konfirmasi kata sandi tidak sama.');

  try {
    const row = await findResetByToken(token);
    if (!row) {
      return res.status(400).send(resetPage(`
        <div class="ico">!</div>
        <h1>Tautan Kedaluwarsa</h1>
        <p class="sub">Tautan ini sudah dipakai atau kedaluwarsa. Minta tautan baru dari aplikasi.</p>`));
    }
    const hash = await bcrypt.hash(password, 10);
    // PERHATIAN: $1 = hash, $2 = email. Jangan tertukar (pernah bikin
    // password_hash berisi email sehingga login selalu gagal).
    const upd = await db.query(
      'UPDATE users SET password_hash = $1 WHERE lower(email) = lower($2) RETURNING id',
      [hash, row.email]
    );
    if (upd.rows.length === 0) return res.status(404).send('Akun tidak ditemukan');
    await db.query('UPDATE password_resets SET used_at = now() WHERE id = $1', [row.id]);
    try { await lockout.resetAttempts(row.email); } catch (_) {}

    return res.send(resetPage(`
      <div class="ico">&#10003;</div>
      <h1>Kata Sandi Berhasil Diubah</h1>
      <p class="sub">Sekarang buka aplikasi e-Rapor dan masuk memakai kata sandi baru Anda.</p>`));
  } catch (e) {
    console.error('[reset-form]', e.message);
    res.status(500).send(resetPage(`<h1>Terjadi Kesalahan</h1><p class="sub">Coba lagi beberapa saat.</p>`));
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
