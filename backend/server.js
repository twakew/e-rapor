const express = require('express');
const cors = require('cors');
require('dotenv').config();
const path = require('path');

const authRoutes = require('./routes/auth');
const storageRoutes = require('./routes/storage');
const apiRoutes = require('./routes/api');
const eventsRoutes = require('./routes/events');

const app = express();
const PORT = process.env.PORT || 3000;

// Rate limit in-memory untuk /auth (login/register) — cegah brute force.
//
// PENTING: dulu kuncinya IP. Di sekolah semua HP keluar lewat satu NAT/WiFi,
// jadi SATU orang salah password 15x membuat SEMUA user lain ikut terkunci
// (429). Sekarang kuncinya IDENTIFIER yang dicoba (email/NIS), sehingga yang
// dibatasi hanya akun yang benar-benar di-brute-force.
// ponytail: cukup untuk 1 instance lokal; kalau multi-instance, pindah ke Redis.
const AUTH_WINDOW_MS = 15 * 60 * 1000;
const AUTH_MAX_ATTEMPTS = 15;
const authAttempts = new Map();
// Didaftarkan SETELAH express.json() (lihat bawah) supaya req.body sudah terisi
// dan kunci per-identifier benar-benar dipakai. Kalau didaftarkan sebelum
// express.json(), req.body kosong -> jatuh ke IP lagi (bug lama).
function authRateLimit(req, res, next) {
  if (req.method === 'GET') return next();
  const now = Date.now();
  if (authAttempts.size > 2000) {
    for (const [k, v] of authAttempts) {
      if (now - v.start > AUTH_WINDOW_MS) authAttempts.delete(k);
    }
  }
  // Kunci per identifier (email untuk staf, NIS untuk siswa). Kalau tidak ada
  // identifier sama sekali, baru jatuh kembali ke IP sebagai pengaman.
  const body = req.body || {};
  const idRaw = body.email || body.nis || '';
  const key = idRaw
    ? `id:${String(idRaw).trim().toLowerCase()}`
    : `ip:${req.ip || (req.socket && req.socket.remoteAddress) || 'unknown'}`;
  let entry = authAttempts.get(key);
  if (!entry || now - entry.start > AUTH_WINDOW_MS) {
    entry = { start: now, n: 0 };
    authAttempts.set(key, entry);
  }
  entry.n += 1;
  if (entry.n > AUTH_MAX_ATTEMPTS) {
    return res.status(429).json({ error: 'Terlalu banyak percobaan. Coba lagi dalam 15 menit.' });
  }
  next();
}

// CORS: hanya origin yang terdaftar. Desktop/mobile tidak kirim Origin
// (selalu lolos); browser wajib cocok dengan CORS_ORIGIN di .env.
const CORS_ORIGINS = (process.env.CORS_ORIGIN || 'http://localhost:8080,http://127.0.0.1:8080')
  .split(',')
  .map((s) => s.trim())
  .filter(Boolean);
app.use(
  cors({
    origin: (origin, cb) => cb(null, !origin || CORS_ORIGINS.includes(origin)),
  })
);
app.use(express.json());
app.use(express.urlencoded({ extended: true }));
// Rate limit /auth didaftarkan DI SINI (setelah body parser) supaya req.body
// sudah berisi email/nis -> kunci per-identifier bekerja (bukan per-IP).
app.use('/auth', authRateLimit);
// Security headers ringan tanpa dependensi (API JSON, bukan HTML).
app.use((req, res, next) => {
  res.set({
    'X-Content-Type-Options': 'nosniff',
    'X-Frame-Options': 'DENY',
    'Referrer-Policy': 'no-referrer',
  });
  next();
});
// Request tanpa body: req.body bisa undefined -> normalisasi supaya
// destructure `req.body.where` dsb. tidak melempar di luar try.
app.use((req, res, next) => {
  if (req.body === undefined) req.body = {};
  next();
});

// Serve uploaded files statically
app.use('/uploads', express.static(path.join(__dirname, 'uploads')));

// Routes
app.use('/auth', authRoutes);
app.use('/storage', storageRoutes);
// SSE realtime harus didaftarkan SEBELUM /api (yang punya middleware auth
// global) supaya stream tidak terblokir verifyToken biasa.
app.use('/api/events', eventsRoutes);
app.use('/api', apiRoutes);

// Health check
app.get('/', (req, res) => {
  res.json({ message: 'Backend API is running' });
});

// Error handler JSON — jangan bocorkan stack trace HTML ke client.
// eslint-disable-next-line no-unused-vars
app.use((err, req, res, next) => {
  console.error(err);
  res.status(500).json({ error: 'Internal server error' });
});

app.listen(PORT, () => {
  console.log(`Server is running on port ${PORT}`);
});
