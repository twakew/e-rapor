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
        error: 'Terlalu banyak percobaan. Coba lagi dalam 15 menit.',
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
          error: 'Terlalu banyak percobaan. Coba lagi dalam 15 menit.',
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
        error: 'Terlalu banyak percobaan. Coba lagi dalam 15 menit.',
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
          error: 'Terlalu banyak percobaan. Coba lagi dalam 15 menit.',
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

module.exports = router;
