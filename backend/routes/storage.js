const express = require('express');
const router = express.Router();
const multer = require('multer');
const path = require('path');
const { verifyToken } = require('../middleware/auth');
const fs = require('fs');
const { spawn } = require('child_process');

// Cari binary ffmpeg. PATH proses PM2 bisa berubah setelah reboot/`pm2 resurrect`,
// jadi jangan hanya bergantung pada PATH: cek juga lokasi umum.
function findFfmpeg() {
  const os = require('os');
  const candidates = [
    process.env.FFMPEG_PATH,
    path.join(os.homedir(), 'bin', 'ffmpeg'),
    '/usr/local/bin/ffmpeg',
    '/usr/bin/ffmpeg',
  ].filter(Boolean);
  for (const p of candidates) {
    try {
      if (fs.existsSync(p)) return p;
    } catch (_) {}
  }
  return 'ffmpeg'; // biar spawn yang memutuskan (bisa ketemu via PATH)
}

// Ambil 1 frame dari video sebagai thumbnail.
// Hasil: file "<video>.<ext>.jpg" di folder uploads — URL-nya cukup dengan
// menempel ".jpg" ke URL video, jadi tak perlu ubah skema tabel.
function generateVideoThumbnail(videoAbsPath) {
  return new Promise((resolve) => {
    const outPath = `${videoAbsPath}.jpg`;
    if (fs.existsSync(outPath)) return resolve(outPath);
    let settled = false;
    const done = (ok) => { if (!settled) { settled = true; resolve(ok ? outPath : null); } };
    let ff;
    try {
      ff = spawn(findFfmpeg(), [
        '-y', '-ss', '1', '-i', videoAbsPath,
        '-frames:v', '1', '-vf', 'scale=640:-2', '-q:v', '4', outPath,
      ]);
    } catch (_) {
      return done(false);
    }
    ff.on('error', () => done(false)); // ffmpeg tak ada -> lewati (kartu tetap jalan)
    ff.on('close', (code) => done(code === 0 && fs.existsSync(outPath)));
  });
}

const VIDEO_EXT = ['.mp4', '.mov', '.webm', '.m4v'];

// Configure Multer for local storage
const storage = multer.diskStorage({
  destination: function (req, file, cb) {
    const uploadDir = path.join(__dirname, '../uploads');
    if (!fs.existsSync(uploadDir)) {
      fs.mkdirSync(uploadDir, { recursive: true });
    }
    cb(null, uploadDir);
  },
  filename: function (req, file, cb) {
    const uniqueSuffix = Date.now() + '-' + Math.round(Math.random() * 1E9);
    cb(null, uniqueSuffix + path.extname(file.originalname));
  }
});

const ALLOWED_EXT = ['.png', '.jpg', '.jpeg', '.webp', '.gif', '.pdf', '.xlsx', '.xls', '.docx', '.mp4', '.mov', '.webm', '.m4v'];
const upload = multer({
  storage: storage,
  // ponytail: limit seragam 100 MB; kalau perlu beda limit foto vs video,
  // pindah ke dua endpoint / hitung via fileFilter + streaming check.
  limits: { fileSize: 100 * 1024 * 1024 }, // 100 MB
  fileFilter: function (req, file, cb) {
    const ext = path.extname(file.originalname || '').toLowerCase();
    cb(null, ALLOWED_EXT.includes(ext));
  },
});

// Guard: hanya STAF TERVERIFIKASI yang boleh mengunggah berkas.
// Upload hanya dipakai untuk dokumentasi & foto penilaian (aksi staf). Tanpa
// guard ini token SISWA pun bisa menaruh file apa pun ke server (uploads/).
const STAFF_ROLES = ['Guru', 'Admin', 'Super Admin'];
async function requireUploadStaff(req, res, next) {
  if (req.tokenRole === 'User') {
    return res.status(403).json({ error: 'Akses ditolak untuk akun siswa' });
  }
  try {
    const db = require('../db');
    const r = await db.query('SELECT role, is_verified FROM profiles WHERE id = $1', [req.userId]);
    const row = r.rows[0];
    if (!row || row.is_verified === false || !STAFF_ROLES.includes(row.role)) {
      return res.status(403).json({ error: 'Akses ditolak' });
    }
    next();
  } catch (err) {
    console.error(err);
    res.status(500).json({ error: 'Internal server error' });
  }
}

// Upload File Route
router.post('/upload', verifyToken, requireUploadStaff, upload.single('file'), async (req, res) => {
  if (!req.file) {
    return res.status(400).json({ error: 'No file uploaded' });
  }

  const base = `${req.protocol}://${req.get('host')}/uploads`;
  const publicUrl = `${base}/${req.file.filename}`;

  // Video: buat thumbnail (frame pertama) supaya kartu dokumentasi menampilkan
  // gambar, bukan kotak hitam. Kalau ffmpeg tak tersedia, thumbnailUrl null.
  let thumbnailUrl = null;
  const ext = path.extname(req.file.filename).toLowerCase();
  if (VIDEO_EXT.includes(ext)) {
    const thumbAbs = await generateVideoThumbnail(req.file.path);
    if (thumbAbs) thumbnailUrl = `${publicUrl}.jpg`;
  }

  res.json({
    message: 'File uploaded successfully',
    url: publicUrl,
    thumbnailUrl: thumbnailUrl,
    filename: req.file.filename
  });
});

module.exports = router;
