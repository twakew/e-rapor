const express = require('express');
const router = express.Router();
const jwt = require('jsonwebtoken');
require('dotenv').config();
const { addClient } = require('../events');

// GET /api/events  ->  Server-Sent Events stream.
// Klien (aplikasi Flutter) menerima sinyal kecil tiap ada perubahan data,
// lalu memuat ulang datanya sendiri. Jauh lebih hemat daripada polling.
router.get('/', (req, res) => {
  // Auth: EventSource browser tidak bisa set header, jadi dukung juga
  // ?token=... . Klien Flutter memakai header Authorization (lebih aman).
  const authHeader = req.headers['authorization'];
  let token = authHeader ? (authHeader.split(' ')[1] || authHeader) : null;
  if (!token && req.query.token) token = String(req.query.token);

  if (!token) return res.status(403).json({ error: 'No token provided' });
  let decoded;
  try {
    decoded = jwt.verify(token, process.env.JWT_SECRET);
  } catch (e) {
    return res.status(401).json({ error: 'Unauthorized' });
  }

  // T-2: JWT sah saja TIDAK cukup. Akun yang baru mendaftar (belum
  // diverifikasi admin) punya token sah, dan dulu bisa membuka stream ini
  // sehingga memantau semua perubahan data. Hanya siswa (role 'User') atau
  // staf TERVERIFIKASI yang boleh berlangganan.
  const db = require('../db');
  (async () => {
    try {
      if (decoded.role !== 'User') {
        const r = await db.query('SELECT role, is_verified FROM profiles WHERE id = $1', [decoded.id]);
        const row = r.rows[0];
        const STAFF = ['Guru', 'Admin', 'Super Admin'];
        if (!row || row.is_verified === false || !STAFF.includes(row.role)) {
          return res.status(403).json({ error: 'Akun belum diverifikasi' });
        }
      }
      startStream(req, res);
    } catch (err) {
      console.error('[events] guard error', err && err.message);
      res.status(500).json({ error: 'Internal server error' });
    }
  })();
});

function startStream(req, res) {

  res.set({
    'Content-Type': 'text/event-stream',
    'Cache-Control': 'no-cache, no-transform',
    Connection: 'keep-alive',
    'X-Accel-Buffering': 'no',
  });
  if (typeof res.flushHeaders === 'function') res.flushHeaders();

  // Sinyal awal supaya klien tahu koneksi hidup.
  res.write(`data: ${JSON.stringify({ type: 'connected', at: Date.now() })}\n\n`);
  addClient(res);

  // Heartbeat tiap 25s agar koneksi tidak diputus proxy/idle timeout.
  const heartbeat = setInterval(() => {
    try {
      res.write(': ping\n\n');
    } catch (e) {
      clearInterval(heartbeat);
    }
  }, 25000);

  res.on('close', () => {
    clearInterval(heartbeat);
    try {
      res.end();
    } catch (e) {
      /* sudah tertutup */
    }
  });
}

module.exports = router;
