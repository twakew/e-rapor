const express = require('express');
const cors = require('cors');
const compression = require('compression');
require('dotenv').config();
const path = require('path');

const authRoutes = require('./routes/auth');
const storageRoutes = require('./routes/storage');
const apiRoutes = require('./routes/api');
const eventsRoutes = require('./routes/events');
const setupEmailRouter = require('./routes/setup_email');

const app = express();
const PORT = process.env.PORT || 3000;

// Produksi: jangan pernah bocorkan framework/stack ke penyerang.
app.disable('x-powered-by');

// Percaya proxy Cloudflare Tunnel supaya req.ip = IP asli klien (bukan
// 127.0.0.1). Tanpa ini SEMUA pengunjung terlihat satu IP -> rate limit
// per-IP memblokir seluruh sekolah sekaligus.
app.set('trust proxy', 1);

// Rate limit in-memory untuk /auth (login/register) — cegah brute force.
//
// PENTING: dulu kuncinya IP. Di sekolah semua HP keluar lewat satu NAT/WiFi,
// jadi SATU orang salah password 15x membuat SEMUA user lain ikut terkunci
// (429). Sekarang kuncinya IDENTIFIER yang dicoba (email/NIS), sehingga yang
// dibatasi hanya akun yang benar-benar di-brute-force.
// ponytail: cukup untuk 1 instance lokal; kalau multi-instance, pindah ke Redis.
const AUTH_WINDOW_MS = 15 * 1000; // 15 detik (cooldown login)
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
    return res.status(429).json({ error: 'Terlalu banyak percobaan. Coba lagi dalam 15 detik.' });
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
// Batasi ukuran body: tanpa limit, penyerang bisa mengirim JSON 500MB
// dan menghabiskan RAM server (DoS). 25MB cukup untuk import Excel.
app.use(express.json({ limit: '25mb' }));
app.use(express.urlencoded({ extended: true, limit: '25mb' }));

// Kompresi response. JSON daftar siswa/guru/kelas gampang 100-400 KB dan
// dikirim ke HP lewat wifi sekolah — gzip memotongnya ~80%. `threshold: 1024`
// supaya response kecil (mis. health check) tidak dibungkus gzip sia-sia.
app.use(compression({ threshold: 1024 }));

// ETag: response yang isinya sama persis dibalas `304 Not Modified` tanpa
// body, jadi HP tidak mengunduh ulang daftar yang tidak berubah.
app.set('etag', 'strong');

// T-1: rate limit GLOBAL untuk /api (sebelumnya hanya /auth yang dibatasi,
// sehingga /api/* bisa di-spam -> DoS & scraping data massal).
// ponytail: in-memory cukup untuk 1 instance; multi-instance -> Redis.
const API_WINDOW_MS = 60 * 1000;
const API_MAX_PER_WINDOW = 300; // 300 request / menit / IP
const apiHits = new Map();
function apiRateLimit(req, res, next) {
  const now = Date.now();
  if (apiHits.size > 5000) {
    for (const [k, v] of apiHits) if (now - v.start > API_WINDOW_MS) apiHits.delete(k);
  }
  const key = req.ip || (req.socket && req.socket.remoteAddress) || 'unknown';
  let e = apiHits.get(key);
  if (!e || now - e.start > API_WINDOW_MS) {
    e = { start: now, n: 0 };
    apiHits.set(key, e);
  }
  e.n += 1;
  if (e.n > API_MAX_PER_WINDOW) {
    res.set('Retry-After', String(Math.ceil((API_WINDOW_MS - (now - e.start)) / 1000)));
    return res.status(429).json({ error: 'Terlalu banyak permintaan. Coba lagi sebentar.' });
  }
  next();
}
// Rate limit /auth didaftarkan DI SINI (setelah body parser) supaya req.body
// sudah berisi email/nis -> kunci per-identifier bekerja (bukan per-IP).
// Halaman setup email: dipasang SEBELUM rate-limit API karena berupa
// form HTML admin (dilindungi kunci SETUP_KEY), bukan endpoint publik.
app.use('/', setupEmailRouter);
app.use('/auth', authRateLimit);
// Security headers ringan tanpa dependensi (API JSON, bukan HTML).
app.use((req, res, next) => {
  res.set({
    'X-Content-Type-Options': 'nosniff',
    'X-Frame-Options': 'DENY',
    'Referrer-Policy': 'no-referrer',
    'X-XSS-Protection': '1; mode=block',
    'Permissions-Policy': 'geolocation=(), microphone=(), camera=()',
    // Paksa HTTPS selama 1 tahun (Cloudflare sudah TLS; ini mencegah
    // downgrade ke HTTP polos).
    'Strict-Transport-Security': 'max-age=31536000; includeSubDomains',
  });
  next();
});
// Request tanpa body: req.body bisa undefined -> normalisasi supaya
// destructure `req.body.where` dsb. tidak melempar di luar try.
app.use((req, res, next) => {
  if (req.body === undefined) req.body = {};
  next();
});

// T-3: file upload TIDAK lagi disajikan statis ke publik.
// Dulu GET /uploads/<file> bisa diakses siapa pun tanpa login (foto siswa &
// dokumentasi bocor). Sekarang wajib token JWT yang sah.
// Catatan: Flutter memuat gambar lewat Image.network yang tidak mengirim
// header, jadi dukung juga ?token=<jwt> (sama seperti /api/events).
const { verifyToken } = require('./middleware/auth');
const jwtLib = require('jsonwebtoken');
app.use('/uploads', (req, res, next) => {
  const auth = req.headers['authorization'];
  let token = auth ? (auth.split(' ')[1] || auth) : null;
  if (!token && req.query.token) token = String(req.query.token);
  if (!token) return res.status(403).json({ error: 'No token provided' });
  try {
    jwtLib.verify(token, process.env.JWT_SECRET);
  } catch (e) {
    return res.status(401).json({ error: 'Unauthorized' });
  }
  next();
}, express.static(path.join(__dirname, 'uploads')));

// Pembaruan aplikasi — TANPA token, supaya app versi lama (atau pengguna yang
// belum login) tetap bisa tahu ada versi baru. Hanya berkas di backend/updates
// yang disajikan; folder upload tetap wajib token (lihat di atas).
const fs = require('fs');
const UPDATE_DIR = path.join(__dirname, 'updates');
app.get('/app/version', (req, res) => {
  try {
    const raw = fs.readFileSync(path.join(UPDATE_DIR, 'version.json'), 'utf8');
    res.set('Cache-Control', 'no-cache');
    return res.json(JSON.parse(raw));
  } catch (e) {
    return res.status(404).json({ error: 'manifest_tidak_ada' });
  }
});
app.use('/updates', express.static(UPDATE_DIR));

// Routes
app.use('/auth', authRoutes);
app.use('/storage', storageRoutes);
// SSE realtime harus didaftarkan SEBELUM /api (yang punya middleware auth
// global) supaya stream tidak terblokir verifyToken biasa.
app.use('/api/events', eventsRoutes);
app.use('/api', apiRateLimit, apiRoutes);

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
