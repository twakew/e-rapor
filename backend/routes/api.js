const express = require('express');
const router = express.Router();
const db = require('../db');
const cache = require('../lib/cache');
const { verifyToken } = require('../middleware/auth');
const lockout = require('../lockout');
const { broadcast, broadcastSilent, pushToStudent } = require('../events');

// Tabel yang boleh diakses lewat API generik (satu sumber kebenaran).
// CATATAN: 'batches' TIDAK ada di sini karena tabelnya tidak pernah dibuat —
// angkatan (batch) disimpan sebagai kolom di tabel students. Dulu 'batches'
// terdaftar di sini sehingga GET /api/batches selalu 500 (relation not exist).
const ALLOWED_TABLES = ['students', 'teachers', 'classes', 'attendance', 'assessments', 'school_data', 'documentation', 'profiles', 'announcements'];

// Tabel yang aman di-cache. SENGAJA tidak termasuk `attendance` dan
// `assessments`: dua tabel itu berubah terus (absensi harian, input nilai)
// dan memuat data per-siswa, jadi untung cache-nya jauh lebih kecil daripada
// risiko menampilkan nilai/absensi basi.
const CACHEABLE_TABLES = new Set([
  'students', 'teachers', 'classes', 'school_data', 'documentation', 'profiles', 'announcements',
]);

// TTL per tabel. Data yang hampir tidak pernah berubah dapat TTL panjang.
const TABLE_TTL_MS = {
  school_data: 30 * 60 * 1000, // 30 menit — praktis statis (1 baris)
  teachers: 5 * 60 * 1000,     // 5 menit
  classes: 5 * 60 * 1000,      // 5 menit
  students: 2 * 60 * 1000,     // 2 menit — sering diedit saat tahun ajaran baru
  profiles: 2 * 60 * 1000,
  documentation: 2 * 60 * 1000,
  announcements: 60 * 1000,    // 1 menit — harus cepat tampil
};

// Invalidasi: setiap penulisan sukses membuang SELURUH cache.
// Kenapa borongan, bukan per-tabel: satu aksi bisnis sering menyentuh banyak
// tabel sekaligus (mis. naik_kelas mengubah students + classes + profiles).
// Membuang semuanya dijamin benar; biaya isi-ulang cache kecil (query-nya
// sudah ter-index dan hanya terjadi sekali setelah edit).
function invalidateAll(reason) {
  const n = cache.size();
  cache.clear();
  if (n > 0 && process.env.CACHE_DEBUG === '1') {
    console.log(`[cache] clear ${n} entri (${reason})`);
  }
}


// Apply JWT authentication middleware to all API routes
router.use(verifyToken);

// --- Perpanjangan sesi bergulir (sliding session) ---------------------------
//
// Masa berlaku token 30 hari. Tanpa mekanisme ini, pengguna yang memakai
// aplikasi setiap hari pun tetap terlempar ke halaman login setiap 30 hari,
// dan guru yang hanya membuka aplikasi seminggu sekali melihat dialog
// "Sesi Berakhir" padahal tidak ada yang salah.
//
// Cara kerja: setiap request yang memakai token berumur >= 7 hari menerima
// token BARU di header `x-refresh-token`. Aplikasi menyimpannya dan memakai
// token itu pada request berikutnya (lib/services/api_service.dart).
// Hasilnya: selama aplikasi dipakai minimal sekali per 30 hari, sesi tidak
// pernah berakhir; sedangkan token yang benar-benar ditinggalkan tetap mati.
//
// Umur token dibaca dari `iat` (klaim asli dari server, bukan dari client),
// jadi tidak bisa dipalsukan dari sisi aplikasi.
const REFRESH_AFTER_DAYS = 7;
router.use((req, res, next) => {
  const iat = Number(req.tokenIat);
  if (!iat) return next(); // token tanpa iat (mis. token lama) — lewati
  const umurHari = (Date.now() / 1000 - iat) / 86400;
  if (umurHari < REFRESH_AFTER_DAYS) return next();
  try {
    const claims = req.tokenClaims || {};
    // Terbitkan ulang klaim yang sama (id/email/nis/role); jwt.sign menimpa
    // exp & iat dengan yang baru.
    const { exp, iat: _iat, ...bersih } = claims;
    const baru = require('jsonwebtoken').sign(bersih, process.env.JWT_SECRET, { expiresIn: '30d' });
    res.set('x-refresh-token', baru);
  } catch (_) {
    // Gagal menerbitkan token baru tidak boleh menggagalkan request: token
    // lama masih sah sampai masa berlakunya habis.
  }
  next();
});

// Invalidasi cache SETELAH setiap penulisan yang berhasil.
//
// Ditempatkan sebagai middleware, bukan ditambal di tiap handler, supaya
// tidak ada jalur tulis yang terlewat (ada belasan: POST/PUT/DELETE per tabel,
// bulk, upsert, naik_kelas, luluskan, set password, dst). `res.on('finish')`
// dipakai karena status akhir baru diketahui setelah handler selesai; kalau
// request gagal (4xx/5xx) cache TIDAK dibuang — tidak ada data yang berubah.
//
// PENGECUALIAN PENTING: banyak RPC read-only memakai method POST
// (/rpc/get_public_teachers, /rpc/get_student_stats_summary,
// /rpc/get_my_rapor, ...). Kalau semua POST dianggap penulisan, cache yang
// baru saja diisi oleh RPC itu langsung dibuang di request yang sama —
// cache jadi tidak pernah terpakai. Karena itu path /rpc/ dikecualikan;
// RPC yang benar-benar menulis (publish_rapor, naik_kelas, luluskan, dst)
// sudah memanggil invalidateAll sendiri.
function isWriteRequest(req) {
  if (req.method === 'GET' || req.method === 'HEAD' || req.method === 'OPTIONS') return false;
  if (req.path.startsWith('/rpc/')) return false;
  return true;
}

router.use((req, res, next) => {
  if (!isWriteRequest(req)) return next();
  res.on('finish', () => {
    if (res.statusCode < 400) invalidateAll(`${req.method} ${req.originalUrl}`);
  });
  next();
});



// Jangan pernah kirim hash kata sandi siswa ke client, walau query pakai
// SELECT * . Dipakai di GET /:table dan /:table/:id untuk tabel students.
function stripStudentSecrets(rows) {
  const clean = (row) => {
    if (row && typeof row === 'object' && 'password_hash' in row) {
      const { password_hash, ...rest } = row;
      return rest;
    }
    return row;
  };
  return Array.isArray(rows) ? rows.map(clean) : clean(rows);
}

// K-5: kolom pribadi guru yang TIDAK boleh dilihat akun siswa.
// NIK/NPWP/NIP/telepon/alamat/tanggal lahir = data identitas resmi (UU PDP).
const TEACHER_PUBLIC_FIELDS = ['id', 'name', 'subject', 'gender', 'wali_kelas', 'rombel_wali', 'angkatan_wali', 'photo_url', 'created_at', 'updated_at'];
function stripTeacherSecrets(rows) {
  const clean = (row) => {
    if (!row || typeof row !== 'object') return row;
    const out = {};
    for (const k of TEACHER_PUBLIC_FIELDS) {
      if (k in row) out[k] = row[k];
    }
    return out;
  };
  return Array.isArray(rows) ? rows.map(clean) : clean(rows);
}

// Bangun pesan notifikasi yang manusiawi dari baris yang berubah, mis.
// "Pengumuman: Kegiatan Pramuka" atau "Siswa Ahmad Fauzi ditambahkan".
// Dikirim lewat broadcast() -> klien memakainya sebagai ISI notifikasi
// supaya user langsung tahu APA yang berubah, bukan kalimat generik.
// Kembalikan null bila tidak ada info berguna (klien pakai kalimat generik).
function buildNotifMessage(table, type, row) {
  if (!row || typeof row !== 'object') return null;
  const verb = type === 'insert' ? 'ditambahkan'
    : type === 'delete' ? 'dihapus'
    : 'diperbarui';
  switch (table) {
    case 'announcements':
      return row.title ? `Pengumuman: ${row.title}` : null;
    case 'documentation':
      return row.title ? `Dokumentasi: ${row.title}` : null;
    case 'students':
      return row.name ? `Siswa ${row.name} ${verb}` : null;
    case 'teachers':
      return row.name ? `Guru ${row.name} ${verb}` : null;
    case 'classes':
      return row.name ? `Kelas ${row.name} ${verb}` : null;
    case 'assessments':
      return row.category ? `Penilaian ${row.category} ${verb}` : null;
    default:
      return null;
  }
}

// Helper notifikasi: semua tabel kini memakai broadcast() (SSE + FCM).
//
// Dulu `assessments` (nilai rapor) sengaja TIDAK dikirim sebagai push karena
// nilainya masih DRAFT dan siswa belum boleh tahu. Sekarang penyaringan itu
// ditangani di events.js lewat STAFF_ONLY_TABLES: push untuk nilai tetap
// dikirim, TAPI hanya ke perangkat Guru/Admin (bukan siswa). Jadi guru lain
// dan admin langsung tahu ada nilai baru, sementara siswa tetap menunggu
// tombol "Bagikan ke Siswa" (RPC publish_rapor).
function notify(type, table, actor, message) {
  broadcast(type, table, actor, message);
}

// ---------------------------------------------------------------------------
// Push ke SEMUA akun SISWA (bukan staf)
// ---------------------------------------------------------------------------
// Dipakai untuk pengumuman, dokumentasi, dan event yang relevan bagi siswa.
// Penerima = device_tokens yang user_id-nya NIS siswa (bukan profiles.id).
// Siswa yang baru dibuat otomatis punya password, jadi mereka bisa login dan
// perangkatnya akan terdaftar -> langsung ikut menerima push berikutnya.
async function pushToAllStudents(title, body, data) {
  try {
    const fcm = require('../firebase');
    if (!fcm.enabled) return { sent: 0 };
    const r = await db.query(`
      SELECT DISTINCT dt.token
        FROM device_tokens dt
        JOIN students s ON s.nis = dt.user_id
    `);
    const tokens = r.rows.map((x) => x.token).filter(Boolean);
    if (tokens.length === 0) return { sent: 0 };
    const resp = await fcm.messaging.sendEachForMulticast({
      tokens,
      notification: { title, body },
      data: Object.fromEntries(
        Object.entries(data || {}).map(([k, v]) => [k, String(v)])
      ),
      android: {
        priority: 'high',
        notification: { channelId: 'lapor_sekolah_v2', sound: 'default' },
      },
    });
    const invalid = [];
    (resp.responses || []).forEach((rr, i) => {
      const code = rr.error && rr.error.code;
      if (code === 'messaging/registration-token-not-registered'
        || code === 'messaging/invalid-registration-token') {
        invalid.push(tokens[i]);
      }
    });
    if (invalid.length > 0) {
      await db.query('DELETE FROM device_tokens WHERE token = ANY($1)', [invalid]);
    }
    return { sent: resp.successCount || 0, failed: resp.failureCount || 0 };
  } catch (e) {
    console.warn('[FCM] pushToAllStudents gagal:', e && e.message);
    return { sent: 0 };
  }
}

// --- Security guards -------------------------------------------------------
// 1) Identifier guard: every key from query/body must be a plain identifier,
//    so nothing can break out of "..." / bare interpolation in SQL below.
const IDENT = /^[A-Za-z_][A-Za-z0-9_]*$/;
function keysValid(v) {
  if (Array.isArray(v)) return v.every(keysValid);
  if (v && typeof v === 'object') {
    return Object.keys(v).every((k) => IDENT.test(k) && keysValid(v[k]));
  }
  return true;
}
function hasKey(v, names) {
  if (Array.isArray(v)) return v.some((x) => hasKey(x, names));
  if (v && typeof v === 'object') {
    return Object.keys(v).some((k) => names.includes(k) || hasKey(v[k], names));
  }
  return false;
}

// 2) Role lookup: role lives in profiles, keyed by users.id.
const STAFF_ROLES = ['Guru', 'Admin', 'Super Admin'];
const ADMIN_ROLES = ['Admin', 'Super Admin'];
function requireRole(roles) {
  return async (req, res, next) => {
    try {
      const r = await db.query('SELECT role, is_verified FROM profiles WHERE id = $1', [req.userId]);
      const row = r.rows[0];
      const role = row && row.role;
      if (!role || !roles.includes(role) || row.is_verified === false) {
        return res.status(403).json({ error: 'Insufficient role' });
      }
      req.userRole = role;
      next();
    } catch (err) {
      sendError(res, err, 'handler');
    }
  };
}
const requireStaff = requireRole(STAFF_ROLES);
const requireAdmin = requireRole(ADMIN_ROLES);

// Admin: akses penuh. Guru: HANYA baris miliknya sendiri.
// Dipakai untuk tabel `profiles` pada method GET, karena aplikasi perlu
// membaca role + is_verified milik user yang sedang login (termasuk Guru).
// Tanpa ini, setiap Guru gagal login dengan pesan "Cek koneksi" (padahal 403).
async function requireAdminOrSelf(req, res, next) {
  try {
    const r = await db.query('SELECT role, is_verified FROM profiles WHERE id = $1', [req.userId]);
    const row = r.rows[0];
    const role = row && row.role;
    if (!role || !STAFF_ROLES.includes(role) || row.is_verified === false) {
      return res.status(403).json({ error: 'Insufficient role' });
    }
    if (ADMIN_ROLES.includes(role)) {
      req.userRole = role;
      return next();
    }
    // Guru: hanya boleh membaca barisnya sendiri (id di URL == id token).
    //
    // CATATAN: middleware ini dipasang lewat router.use() sehingga berjalan
    // SEBELUM route '/:table/:id' di-resolve — req.params masih kosong di sini.
    // Jadi id diambil dari path mentah: '/profiles/<uuid>' -> '<uuid>'.
    const segs = String(req.path || '').split('/').filter(Boolean);
    const targetId = segs.length >= 2 ? String(segs[1]) : '';
    if (!targetId || targetId !== String(req.userId)) {
      return res.status(403).json({ error: 'Insufficient role' });
    }
    req.userRole = role;
    return next();
  } catch (err) {
    return sendError(res, err, 'handler');
  }
}

// Apakah pemanggil staf TERVERIFIKASI? Token siswa ('User') selalu bukan staf.
// Akun yang baru mendaftar lewat /auth/register punya token JWT yang sah tapi
// BELUM disetujui admin (profiles.is_verified = false) — akun seperti itu
// TIDAK boleh dianggap staf, kalau tidak nilai & data siswa bisa dibaca siapa
// pun yang mendaftar sendiri.
async function isVerifiedStaff(req) {
  if (req.tokenRole === 'User') return false;
  const r = await db.query('SELECT role, is_verified FROM profiles WHERE id = $1', [req.userId]);
  const row = r.rows[0];
  if (!row || row.is_verified === false) return false;
  return STAFF_ROLES.includes(row.role);
}

// Guard RPC data pribadi siswa: izinkan bila pemanggil adalah staf terverifikasi,
// ATAU siswa yang meminta datanya SENDIRI (NIS cocok). Selain itu 403.
// Mengembalikan true bila boleh lanjut; bila tidak, respons sudah dikirim.
async function allowStaffOrSelf(req, res, nis) {
  if (req.tokenRole === 'User') {
    if (String(req.userNis) === String(nis)) return true;
    res.status(403).json({ error: 'Akses ditolak' });
    return false;
  }
  if (await isVerifiedStaff(req)) return true;
  res.status(403).json({ error: 'Akses ditolak' });
  return false;
}

// Guard RPC non-sensitif: boleh dipakai siswa (token 'User') maupun staf
// TERVERIFIKASI, tapi TIDAK oleh akun yang baru mendaftar (belum diverifikasi).
async function allowStudentOrVerifiedStaff(req, res) {
  if (req.tokenRole === 'User') return true;
  if (await isVerifiedStaff(req)) return true;
  res.status(403).json({ error: 'Akses ditolak' });
  return false;
}

// Peta error PostgreSQL -> status HTTP yang tepat. Dulu semua error balas 500
// sehingga salah input dari klien tampak seperti kerusakan server.
//   22P02 invalid_text_representation (mis. id bukan uuid)
//   42703 undefined_column / 42P01 undefined_table
//   23502 not_null_violation, 23503 foreign_key_violation, 23505 unique_violation
function pgStatus(err) {
  const code = err && err.code;
  // 23505 (unique violation) & 23503 (foreign key) = konflik data -> 409,
  // supaya klien bisa membedakan "data sudah ada" dari "permintaan salah".
  if (code === '23505' || code === '23503') return 409;
  if (['22P02', '42703', '42P01', '23502', '22007', '22003'].includes(code)) {
    return 400;
  }
  return 500;
}

// Kirim respons error standar (tanpa membocorkan detail internal ke klien).
function sendError(res, err, context) {
  console.error(`[api] ${context || ''}`, err && err.message ? err.message : err);
  const status = pgStatus(err);
  // Pesan spesifik supaya pengguna tahu apa yang salah (dulu selalu
  // "Permintaan tidak valid" sehingga import Excel gagal tanpa petunjuk).
  let message;
  if (status === 409) {
    const detail = (err && err.detail) ? err.detail : '';
    const m = detail.match(/Key \((.+?)\)=\((.+?)\)/);
    if (m) message = `Data sudah ada: ${m[1]} = ${m[2]}`;
    else message = 'Data sudah ada / terkait data lain';
  } else if (status === 400) {
    message = 'Permintaan tidak valid';
  } else {
    message = 'Internal server error';
  }
  res.status(status).json({ error: message });
}

router.use((req, res, next) => {
  const queryOk = Object.keys(req.query).every((k) => IDENT.test(k));
  if (!queryOk || !keysValid(req.body)) {
    return res.status(400).json({ error: 'Invalid parameter name' });
  }
  const tableSeg = req.path.split('/')[1];
  const isRpc = tableSeg === 'rpc';
  const isWrite = ['POST', 'PUT', 'PATCH', 'DELETE'].includes(req.method);

  // Token SISWA (role 'User'): boleh memakai endpoint RPC (tiap handler punya
  // guard kepemilikan NIS sendiri), dan hanya boleh MEMBACA tabel non-sensitif
  // (school_data, teachers, documentation, announcements). Dilarang menulis
  // apa pun dan dilarang menyentuh students/assessments/attendance/profiles.
  //
  // KEAMANAN PENTING: token NON-siswa pun TIDAK otomatis boleh membaca tabel
  // data. Akun yang baru mendaftar (/auth/register) punya token yang valid
  // secara JWT tapi BELUM diverifikasi admin — dulu token itu bisa membaca
  // SEMUA tabel (nilai, data siswa, bahkan daftar akun staf). Sekarang setiap
  // akses tabel data (baca maupun tulis) wajib staf TERVERIFIKASI.
  if (!isRpc && tableSeg !== 'device-tokens') {
    if (req.tokenRole === 'User') {
      const studentReadable = ['school_data', 'teachers', 'documentation', 'announcements'];
      if (isWrite || !studentReadable.includes(tableSeg)) {
        return res.status(403).json({ error: 'Akses ditolak untuk akun siswa' });
      }
    } else {
      // K-4: tabel `profiles` berisi akun staf (email, role, status verifikasi).
      // Admin boleh semua; Guru hanya boleh baris MILIKNYA SENDIRI.
      //
      // Kenapa perlu: setelah /auth/login, aplikasi memanggil
      // GET /api/profiles/<user.id> untuk membaca role + is_verified miliknya
      // sendiri. Dulu aturan ini "Admin saja", sehingga setiap Guru yang login
      // selalu mendapat 403 dan aplikasi menampilkan "Gagal masuk. Cek koneksi
      // & akun Anda." (pesan menyesatkan — koneksi sebenarnya normal).
      if (tableSeg === 'profiles') {
        if (req.method === 'GET') {
          // Baca: Admin bebas; Guru hanya baris sendiri (id = token).
          return requireAdminOrSelf(req, res, next);
        }
        // Tulis (POST/PUT/DELETE): tetap Admin saja.
        return requireAdmin(req, res, next);
      }
      // K-3: hapus data induk (siswa/guru/kelas) hanya Admin, supaya guru
      // tidak bisa menghapus siswa beserta seluruh nilai & absensinya.
      if (req.method === 'DELETE' && ['students', 'teachers', 'classes'].includes(tableSeg)) {
        return requireAdmin(req, res, next);
      }
      // Semua akses lain ke tabel data wajib staf terverifikasi.
      return requireStaff(req, res, next);
    }
  }

  next();
});
// --- End security guards ---------------------------------------------------

// --- Device tokens (FCM) ---------------------------------------------------
// HARUS didaftarkan SEBELUM route generik '/:table' di bawah, kalau tidak
// 'device-tokens' akan dianggap nama tabel dan ditolak (bukan tabel allowed).
router.post('/device-tokens', async (req, res) => {
  const { token, user_id } = req.body || {};
  if (!token || typeof token !== 'string') {
    return res.status(400).json({ error: 'token wajib diisi' });
  }
  try {
    const uid = user_id != null ? String(user_id) : null;
    // Satu akun = SATU token aktif. Dulu token lama tidak dihapus, sehingga
    // satu akun bisa punya 4 token (login berulang / reinstall) dan
    // notifikasinya muncul DOBEL di HP yang sama. Sekarang token lama milik
    // user ini dibuang lebih dulu.
    if (uid) {
      await db.query(
        'DELETE FROM device_tokens WHERE user_id = $1 AND token <> $2', [uid, token]
      );
    }
    await db.query(
      `INSERT INTO device_tokens (token, user_id, platform, updated_at)
       VALUES ($1, $2, $3, now())
       ON CONFLICT (token) DO UPDATE
         SET user_id = EXCLUDED.user_id, updated_at = now()`,
      [token, uid, 'android']
    );
    res.json({ success: true });
  } catch (err) {
    sendError(res, err, 'POST /device-tokens');
  }
});

router.delete('/device-tokens', async (req, res) => {
  const { token } = req.body || {};
  if (!token) return res.status(400).json({ error: 'token wajib diisi' });
  try {
    await db.query('DELETE FROM device_tokens WHERE token = $1', [token]);
    res.json({ success: true });
  } catch (err) {
    sendError(res, err, 'DELETE /device-tokens');
  }
});
// --- Foto untuk daftar akun ------------------------------------------------
// Tabel `profiles` (akun) menyimpan photo_url, tetapi akun guru lama tidak
// punya nilai itu — fotonya ada di tabel `teachers`. Helper ini mengisi
// photo_url dari guru yang tertaut (teacher_id -> email -> nama) supaya
// avatar di Daftar Akun / Verifikasi Akun menampilkan foto, bukan inisial.
async function attachProfilePhotos(rows) {
  if (!Array.isArray(rows) || rows.length === 0) return rows;
  try {
    // Data guru dipakai HANYA untuk memetakan foto; query penuh tabel ini
    // dijalankan setiap kali daftar profil dibuka. Di-cache 5 menit karena
    // foto/nama guru nyaris tidak berubah.
    const teachers = await cache.wrap(
      'teachers:photo-map',
      5 * 60 * 1000,
      () => db.query('SELECT id, name, email, photo_url FROM teachers')
    );
    const byId = new Map();
    const byEmail = new Map();
    const byName = new Map();
    for (const t of teachers.rows) {
      if (t.photo_url) {
        byId.set(t.id, t.photo_url);
        if (t.email) byEmail.set(String(t.email).toLowerCase(), t.photo_url);
        if (t.name) byName.set(String(t.name).toLowerCase().trim(), t.photo_url);
      }
    }
    return rows.map((r) => {
      if (r.photo_url) return r;
      let photo = null;
      if (r.teacher_id) photo = byId.get(r.teacher_id) || null;
      if (!photo && r.email) photo = byEmail.get(String(r.email).toLowerCase()) || null;
      if (!photo && r.full_name) photo = byName.get(String(r.full_name).toLowerCase().trim()) || null;
      return photo ? { ...r, photo_url: photo } : r;
    });
  } catch (e) {
    return rows;
  }
}

// --- End device tokens -----------------------------------------------------

// Generic GET for a table with query filters
router.get('/:table', async (req, res) => {
  const table = req.params.table;
  
  // Basic security: restrict allowed tables
  const allowedTables = ALLOWED_TABLES;
  if (!allowedTables.includes(table)) {
    return res.status(403).json({ error: 'Access to table denied' });
  }

  try {
    let query = `SELECT * FROM ${table}`;
    const values = [];
    
    // Handle simple exact match filters from query parameters
    const queryKeys = Object.keys(req.query).filter(k => k !== 'limit');
    if (queryKeys.length > 0) {
      const conditions = [];
      let i = 1;
      for (const key of queryKeys) {
        conditions.push(`"${key}" = $${i}`);
        values.push(req.query[key]);
        i++;
      }
      query += ' WHERE ' + conditions.join(' AND ');
    }

    // Default sorting
    if (table === 'school_data') {
        // No order by for school data (usually just 1 row)
    } else {
        query += ' ORDER BY created_at DESC';
    }

    // Support limit parameter — abaikan nilai yang bukan angka positif supaya
    // query tidak pernah gagal (dulu `limit=abc` menghasilkan "LIMIT NaN" -> 500).
    if (req.query.limit !== undefined) {
      const lim = parseInt(req.query.limit, 10);
      if (Number.isFinite(lim) && lim > 0) {
        query += ` LIMIT ${Math.min(lim, 1000)}`;
      }
    }

    // Cache: hanya untuk tabel yang aman, dan hanya untuk response yang
    // TIDAK bergantung pada peran pemanggil. `teachers` punya dua bentuk
    // (versi siswa tanpa NIP/telepon vs versi staf lengkap), jadi kuncinya
    // harus memuat peran — kalau tidak, siswa bisa menerima data guru
    // lengkap yang tersimpan dari request staf.
    let cacheKey = null;
    if (CACHEABLE_TABLES.has(table)) {
      const role = table === 'teachers' ? `:${req.tokenRole || 'anon'}` : '';
      cacheKey = `tbl:${table}${role}:${query}:${JSON.stringify(values)}`;
    }

    const runQuery = () => db.query(query, values);
    const result = cacheKey
      ? await cache.wrap(cacheKey, TABLE_TTL_MS[table] || 60 * 1000, runQuery)
      : await runQuery();
    // K-5: akun siswa hanya boleh menerima kolom publik guru.
    if (table === 'teachers' && req.tokenRole === 'User') {
      return res.json(stripTeacherSecrets(result.rows));
    }
    // Daftar akun: isi photo_url dari data guru bila akun belum punya foto
    // sendiri (akun guru biasanya hanya tertaut lewat teacher_id/email/nama).
    if (table === 'profiles') {
      const rows = await attachProfilePhotos(result.rows);
      return res.json(rows);
    }
    res.json(stripStudentSecrets(result.rows));
  } catch (err) {
    sendError(res, err, 'GET /:table');
  }
});

// Generic GET for a table by ID
router.get('/:table/:id', async (req, res) => {
  const { table, id } = req.params;
  
  const allowedTables = ALLOWED_TABLES;
  if (!allowedTables.includes(table)) return res.status(403).json({ error: 'Access to table denied' });

  try {
    const result = await db.query(`SELECT * FROM ${table} WHERE id = $1`, [id]);
    if (result.rows.length === 0) return res.status(404).json({ error: 'Not found' });
    if (table === 'teachers' && req.tokenRole === 'User') {
      return res.json(stripTeacherSecrets(result.rows[0]));
    }
    res.json(stripStudentSecrets(result.rows[0]));
  } catch (err) {
    sendError(res, err, 'GET /:table/:id');
  }
});

// Generic POST
// Menerima SATU objek (insert biasa) ATAU ARRAY objek (bulk insert — dipakai
// fitur Import Excel: insert('students', [ {...}, {...} ])). Sebelumnya array
// ditolak 400 sehingga Import Excel selalu gagal tanpa pesan jelas.
router.post('/:table', async (req, res) => {
  const table = req.params.table;
  const allowedTables = ALLOWED_TABLES;
  if (!allowedTables.includes(table)) return res.status(403).json({ error: 'Access denied' });

  const isBulk = Array.isArray(req.body);
  const records = isBulk ? req.body : [req.body];

  if (records.length === 0 || !records[0] || typeof records[0] !== 'object') {
    return res.status(400).json({ error: 'Empty body' });
  }

  try {
    const inserted = [];

    // Bulk insert dijalankan dalam SATU transaksi: kalau ada satu baris gagal
    // (mis. NIS duplikat), SEMUA dibatalkan. Dulu baris sebelumnya sudah
    // tersimpan sehingga import Excel meninggalkan data setengah jadi.
    const client = await db.pool.connect();
    try {
      await client.query('BEGIN');
      for (const record of records) {
        const rec = { ...(record || {}) };
        const keys = Object.keys(rec);
        if (keys.length === 0) continue;

        // SISWA BARU (termasuk hasil Import Excel) otomatis diberi kata sandi
        // awal = NIS. Tanpa ini password_hash NULL dan siswa TIDAK PERNAH bisa
        // login lewat /auth/student-login (fallback "password = NIS" sudah
        // dihapus karena lubang keamanan). Admin tetap bisa mengganti nanti
        // lewat Detail Siswa -> Atur Kata Sandi.
        if (table === 'students' && rec.nis && !rec.password_hash) {
          try {
            const bcrypt = require('bcrypt');
            rec.password_hash = await bcrypt.hash(String(rec.nis), 10);
          } catch (e) {
            console.warn('[api] gagal membuat password awal siswa:', e.message);
          }
        }

        const k2 = Object.keys(rec);
        const v2 = Object.values(rec);
        const placeholders = k2.map((_, i) => `$${i + 1}`).join(', ');
        const columns = k2.map(k => `"${k}"`).join(', ');

        const query = `INSERT INTO ${table} (${columns}) VALUES (${placeholders}) RETURNING *`;
        const result = await client.query(query, v2);
        if (result.rows.length > 0) inserted.push(result.rows[0]);
      }
      await client.query('COMMIT');
    } catch (e) {
      await client.query('ROLLBACK');
      throw e;
    } finally {
      client.release();
    }

    if (inserted.length === 0) {
      return res.status(400).json({ error: 'Tidak ada data untuk disimpan' });
    }

    // Notifikasi cukup sekali (pakai baris pertama) supaya import banyak baris
    // tidak membanjiri notifikasi.
    notify('insert', table, req.userId,
      await buildNotifMessage(table, 'insert', inserted[0]));

    // SISWA BARU: kirim sapaan ke akun siswa itu sendiri (kalau perangkatnya
    // sudah terdaftar). Password awal = NIS, jadi orang tua bisa langsung
    // login lalu menerima notifikasi absensi/dokumentasi/rapor berikutnya.
    if (table === 'students' && inserted.length > 0) {
      const nisList = inserted.map((s) => s.nis).filter(Boolean);
      if (nisList.length > 0) {
        const t = await db.query(
          'SELECT token FROM device_tokens WHERE user_id = ANY($1)',
          [nisList.map(String)]
        ).catch(() => ({ rows: [] }));
        if (t.rows.length > 0) {
          pushToStudent(
            String(inserted[0].nis),
            '👋 Akun Siswa Aktif',
            `Akun ${inserted[0].name || 'siswa'} sudah dibuat. Kata sandi awal = NIS.`,
            { table: 'students', screen: 'profil' }
          );
        }
      }
    }

    // Bulk -> balas array; single -> balas objek (kompatibel dengan klien lama).
    res.status(201).json(stripStudentSecrets(isBulk ? inserted : inserted[0]));
  } catch (err) {
    sendError(res, err, 'POST /:table');
  }
});


// Bulk DELETE endpoint
router.delete('/:table/bulk', async (req, res) => {
  const table = req.params.table;
  const allowedTables = ALLOWED_TABLES;
  if (!allowedTables.includes(table)) return res.status(403).json({ error: 'Access denied' });

  // Use query params for DELETE since body might be stripped in some clients/proxies,
  // but for Dio, passing data in delete works. We'll support both body or query.
  const where = req.body.where || req.query;
  if (!where || Object.keys(where).length === 0) return res.status(400).json({ error: 'Missing where condition' });

  // K-2: bulk delete bisa menghapus SELURUH isi tabel dalam satu request.
  // Wajib konfirmasi eksplisit + batas jumlah baris, supaya satu salah klik
  // tidak melenyapkan semua nilai rapor.
  const BULK_DELETE_MAX = 200;
  if (req.body.confirm !== true) {
    return res.status(400).json({
      error: 'Konfirmasi diperlukan untuk hapus massal (kirim confirm: true)',
    });
  }

  try {
    // Hitung dulu berapa baris yang akan terhapus.
    const cnt = await db.query(
      `SELECT count(*)::int AS n FROM ${table} WHERE ${Object.keys(where).map((k, i) => `"${k}" = $${i + 1}`).join(' AND ')}`,
      Object.values(where)
    );
    const n = cnt.rows[0] ? cnt.rows[0].n : 0;
    if (n > BULK_DELETE_MAX) {
      return res.status(400).json({
        error: `Terlalu banyak data (${n} baris). Maksimal ${BULK_DELETE_MAX} per hapus massal.`,
      });
    }

    const whereKeys = Object.keys(where);
    const whereValues = Object.values(where);
    const whereClause = whereKeys.map((key, i) => `"${key}" = $${i + 1}`).join(' AND ');

    const query = `DELETE FROM ${table} WHERE ${whereClause} RETURNING *`;
    const result = await db.query(query, whereValues);

    notify('delete', table, req.userId,
      result.rows.length > 0
        ? await buildNotifMessage(table, 'delete', result.rows[0])
        : null);
    res.json({ message: 'Deleted successfully', ids: result.rows.map(r => r.id) });
  } catch (err) {
    sendError(res, err, 'DELETE /:table/bulk');
  }
});

// Bulk UPDATE endpoint
router.put('/:table/bulk', async (req, res) => {
  const table = req.params.table;
  const allowedTables = ALLOWED_TABLES;
  if (!allowedTables.includes(table)) return res.status(403).json({ error: 'Access denied' });

  const { where, updates } = req.body;
  if (!where || !updates) return res.status(400).json({ error: 'Missing where or updates' });

  try {
    const updateKeys = Object.keys(updates);
    const updateValues = Object.values(updates);
    
    if (updateKeys.length === 0) return res.status(400).json({ error: 'Empty updates' });

    let queryParams = [...updateValues];
    const updateSet = updateKeys.map((key, i) => `"${key}" = $${i + 1}`).join(', ');

    const whereKeys = Object.keys(where);
    if (whereKeys.length === 0) return res.status(400).json({ error: 'Empty where clause' });
    const whereValues = Object.values(where);
    let whereIdx = queryParams.length + 1;
    const whereClause = whereKeys.map((key) => {
      const val = where[key];
      queryParams.push(val);
      return `"${key}" = $${whereIdx++}`;
    }).join(' AND ');

    const query = `UPDATE ${table} SET ${updateSet} WHERE ${whereClause} RETURNING *`;
    const result = await db.query(query, queryParams);

    notify('update', table, req.userId,
      result.rows.length > 0
        ? await buildNotifMessage(table, 'update', result.rows[0])
        : null);
    res.json(stripStudentSecrets(result.rows));
  } catch (err) {
    sendError(res, err, 'PUT /:table/bulk');
  }
});

// Generic PUT (Update)
router.put('/:table/:id', async (req, res) => {
  const { table, id } = req.params;
  const allowedTables = ALLOWED_TABLES;
  if (!allowedTables.includes(table)) return res.status(403).json({ error: 'Access denied' });

  try {
    const keys = Object.keys(req.body);
    const values = Object.values(req.body);
    
    if (keys.length === 0) return res.status(400).json({ error: 'Empty body' });

    const updates = keys.map((key, i) => `"${key}" = $${i + 1}`).join(', ');
    values.push(id); // for the WHERE id = $last

    const query = `UPDATE ${table} SET ${updates} WHERE id = $${values.length} RETURNING *`;
    const result = await db.query(query, values);

    if (result.rows.length === 0) return res.status(404).json({ error: 'Not found' });
    notify('update', table, req.userId,
      await buildNotifMessage(table, 'update', result.rows[0]));
    res.json(stripStudentSecrets(result.rows[0]));
  } catch (err) {
    sendError(res, err, 'PUT /:table/:id');
  }
});

// Generic DELETE
router.delete('/:table/:id', async (req, res) => {
  const { table, id } = req.params;
  const allowedTables = ALLOWED_TABLES;
  if (!allowedTables.includes(table)) return res.status(403).json({ error: 'Access denied' });

  // K-3: siswa TIDAK dihapus fisik (FK CASCADE akan melenyapkan semua nilai
  // & absensinya). Cukup ditandai Nonaktif supaya datanya tetap bisa
  // dipulihkan / diaudit. Hapus permanen hanya lewat RPC admin khusus.
  if (table === 'students' && req.query.hard !== 'true') {
    try {
      const upd = await db.query(
        `UPDATE students SET status = 'Nonaktif' WHERE id = $1 RETURNING *`, [id]);
      if (upd.rows.length === 0) return res.status(404).json({ error: 'Not found' });
      notify('update', table, req.userId,
        `Siswa ${upd.rows[0].name || ''} dinonaktifkan`.trim());
      return res.json({
        message: 'Siswa dinonaktifkan (data nilai & absensi dipertahankan)',
        soft_deleted: true,
        id: upd.rows[0].id,
      });
    } catch (err) {
      return sendError(res, err, 'DELETE /:table/:id (soft)');
    }
  }

  try {
    const result = await db.query(`DELETE FROM ${table} WHERE id = $1 RETURNING *`, [id]);
    if (result.rows.length === 0) return res.status(404).json({ error: 'Not found' });
    notify('delete', table, req.userId,
      await buildNotifMessage(table, 'delete', result.rows[0]));
    res.json({ message: 'Deleted successfully', id: result.rows[0].id });
  } catch (err) {
    sendError(res, err, 'DELETE /:table/:id');
  }
});
// UPSERT endpoint (for attendance batch save)
router.post('/:table/upsert', async (req, res) => {
  const table = req.params.table;
  const allowedTables = ALLOWED_TABLES;
  if (!allowedTables.includes(table)) return res.status(403).json({ error: 'Access denied' });

  const { records, conflict } = req.body;
  if (!records || !Array.isArray(records) || records.length === 0) {
    return res.status(400).json({ error: 'records must be a non-empty array' });
  }
  if (conflict !== undefined &&
      (typeof conflict !== 'string' ||
       !conflict.split(',').every((c) => IDENT.test(c.trim())))) {
    return res.status(400).json({ error: 'Invalid conflict column' });
  }

  try {
    const results = [];
    // T-4: jalankan SEMUA baris dalam satu transaksi. Sebelumnya loop
    // db.query per baris, jadi kalau baris ke-20 gagal, 19 baris sebelumnya
    // tetap tersimpan (absensi jadi setengah jadi tanpa rollback).
    const client = await db.pool.connect();
    try {
      await client.query('BEGIN');
      for (const record of records) {
        const keys = Object.keys(record);
        const vals = Object.values(record);
        if (keys.length === 0) continue;

        const placeholders = keys.map((_, i) => `$${i + 1}`).join(', ');
        const columns = keys.map(k => `"${k}"`).join(', ');
        const updates = keys.map((k, i) => `"${k}" = $${i + 1}`).join(', ');

        let query;
        if (conflict) {
          // ON CONFLICT DO UPDATE
          const conflictCols = conflict.split(',').map(c => `"${c.trim()}"`).join(', ');
          query = `INSERT INTO ${table} (${columns}) VALUES (${placeholders})
                   ON CONFLICT (${conflictCols}) DO UPDATE SET ${updates} RETURNING *`;
        } else {
          query = `INSERT INTO ${table} (${columns}) VALUES (${placeholders}) RETURNING *`;
        }

        const r = await client.query(query, vals);
        if (r.rows.length > 0) results.push(r.rows[0]);
      }
      await client.query('COMMIT');
    } catch (e) {
      await client.query('ROLLBACK');
      throw e;
    } finally {
      client.release();
    }

    // Pesan notifikasi yang informatif: untuk absensi sebut NAMA SISWA + status
    // (mis. "Absensi: Ahmad Fauzi — Hadir"); untuk tabel lain pakai baris pertama.
    let notifMsg = null;

    if (table === 'attendance' && results.length > 0) {
      // ABSENSI: kirim notifikasi ke AKUN SISWA MASING-MASING (per akun),
      // bukan satu pesan gabungan ke semua perangkat.
      //
      // Alur: guru scan QR -> upsert attendance -> setiap siswa yang
      // di-scan menerima push "Absensi: Ahmad Fauzi — Hadir" di HP-nya
      // sendiri (walau aplikasi tertutup). Staf tetap dapat ringkasan
      // lewat SSE/notifikasi biasa.
      const ids = [...new Set(results.map((r) => r.student_id).filter(Boolean))];
      const nameRows = ids.length
        ? await db.query('SELECT id, name, nis FROM students WHERE id = ANY($1)', [ids])
        : { rows: [] };
      const byId = new Map(nameRows.rows.map((r) => [String(r.id), r]));

      // Kirim satu push per siswa (maks 50 supaya tidak membanjiri FCM).
      for (const row of results.slice(0, 50)) {
        const st = byId.get(String(row.student_id));
        if (!st || !st.nis || !row.status) continue;
        pushToStudent(
          st.nis,
          '✅ Absensi Kehadiran',
          `${st.name} — ${row.status}\n${row.date || ''}`.trim(),
          { table: 'attendance', screen: 'absensi', nis: st.nis, status: row.status }
        );
      }

      // Ringkasan untuk staf (SSE + push staf).
      const parts = results
        .filter((r) => r.status)
        .slice(0, 3)
        .map((r) => {
          const st = byId.get(String(r.student_id));
          return `${st ? st.name : 'Siswa'} — ${r.status}`;
        });
      if (parts.length > 0) {
        notifMsg = 'Absensi: ' + parts.join(', ') +
          (results.length > 3 ? ` (+${results.length - 3} lagi)` : '');
      }
    } else if (results.length > 0) {
      notifMsg = await buildNotifMessage(table, 'upsert', results[0]);
    }

    // DOKUMENTASI: siswa perlu tahu ada foto/kegiatan baru -> push ke semua
    // akun siswa (bukan hanya staf). Judul memakai judul dokumentasi.
    if (table === 'documentation' && results.length > 0) {
      const d0 = results[0];
      pushToAllStudents(
        '📷 Dokumentasi Baru',
        d0.title ? String(d0.title) : 'Ada dokumentasi kegiatan baru.',
        { table: 'documentation', screen: 'dokumentasi' }
      );
    }

    notify('upsert', table, req.userId, notifMsg);
    res.status(200).json(stripStudentSecrets(results));
  } catch (err) {
    sendError(res, err, 'POST /:table/upsert');
  }
});
// RPC endpoint for Push Notifications (FCM — pengganti OneSignal)
router.post('/rpc/send-push-notification', requireStaff, async (req, res) => {
  const { user_id, title, message, data } = req.body;
  const fcm = require('../firebase');

  if (!fcm.enabled) {
    // Push nonaktif (kredensial Firebase belum dipasang) — jangan gagalkan
    // pemanggil, cukup beri tahu bahwa notifikasi tidak terkirim.
    console.warn('[FCM] Push dilewati: Firebase Admin belum dikonfigurasi');
    return res.status(200).json({ skipped: true, reason: 'FCM not configured' });
  }

  try {
    // Tentukan perangkat tujuan:
    // - user_id diisi  -> token milik user itu saja
    // - user_id kosong -> semua perangkat terdaftar (broadcast ke staf)
    let tokens = [];
    if (user_id) {
      const r = await db.query(
        'SELECT token FROM device_tokens WHERE user_id = $1', [String(user_id)]
      );
      tokens = r.rows.map((x) => x.token);
    } else {
      const r = await db.query('SELECT token FROM device_tokens');
      tokens = r.rows.map((x) => x.token);
    }

    if (tokens.length === 0) {
      return res.json({ success: true, sent: 0, message: 'Tidak ada perangkat terdaftar' });
    }

    // Kirim sebagai "notification + data" supaya tampil otomatis saat app
    // di background/tertutup, dan tetap bisa diproses di foreground.
    const payload = {
      tokens,
      notification: { title: title || 'Notifikasi', body: message || '' },
      data: Object.fromEntries(
        Object.entries(data || {}).map(([k, v]) => [k, String(v)])
      ),
      android: {
        priority: 'high',
        notification: { channelId: 'lapor_sekolah_v2', sound: 'default' },
      },
    };

    const resp = await fcm.messaging.sendEachForMulticast(payload);

    // Bersihkan token yang sudah tidak valid (app di-uninstall dsb).
    const invalid = [];
    resp.responses.forEach((r, i) => {
      const code = r.error && r.error.code;
      if (code === 'messaging/registration-token-not-registered'
        || code === 'messaging/invalid-registration-token') {
        invalid.push(tokens[i]);
      }
    });
    if (invalid.length > 0) {
      await db.query('DELETE FROM device_tokens WHERE token = ANY($1)', [invalid]);
    }

    res.json({
      success: true,
      sent: resp.successCount,
      failed: resp.failureCount,
      cleaned: invalid.length,
    });
  } catch (err) {
    console.error('[FCM] Kirim notifikasi gagal:', err.message);
    res.status(500).json({ error: 'Internal server error' });
  }
});

// RPC: check_auth_blocked — cek lockout nyata (dulu stub yang selalu false)
// KEAMANAN: hanya staf. Sebelumnya siapa pun yang login (termasuk siswa) bisa
// memanggil dengan identifier ARBITRER — siswa bisa mengunci akun staf
// (DoS) atau me-reset lockout akun lain (bypass brute-force).
router.post('/rpc/check_auth_blocked', requireStaff, async (req, res) => {
  const identifier = req.body.p_identifier || req.body.identifier;
  if (!identifier) return res.json(false);
  try {
    const state = await lockout.getState(identifier);
    res.json(state.locked);
  } catch (err) {
    sendError(res, err, 'POST /rpc/check_auth_blocked');
  }
});

// RPC: reset_login_attempts — hapus counter setelah login sukses
// KEAMANAN: hanya staf (lihat catatan check_auth_blocked).
router.post('/rpc/reset_login_attempts', requireStaff, async (req, res) => {
  const identifier = req.body.p_identifier || req.body.identifier;
  if (!identifier) return res.json({ message: 'reset' });
  try {
    await lockout.resetAttempts(identifier);
    res.json({ message: 'reset' });
  } catch (err) {
    sendError(res, err, 'POST /rpc/reset_login_attempts');
  }
});

// RPC: record_login_failure — catat kegagalan (hanya identifier yang ada)
// KEAMANAN: hanya staf (lihat catatan check_auth_blocked).
router.post('/rpc/record_login_failure', requireStaff, async (req, res) => {
  const identifier = req.body.p_identifier || req.body.identifier;
  if (!identifier) return res.json({ message: 'recorded' });
  try {
    await lockout.recordFailure(identifier);
    res.json({ message: 'recorded' });
  } catch (err) {
    sendError(res, err, 'POST /rpc/record_login_failure');
  }
});

// RPC: get_student_stats_summary — total siswa per kelas dengan status
router.post('/rpc/get_student_stats_summary', async (req, res) => {
  try {
    if (!(await allowStudentOrVerifiedStaff(req, res))) return;
    const result = await cache.wrap('rpc:student-stats', 2 * 60 * 1000, () => db.query(`
      SELECT 
        "class" as class_name,
        COUNT(*) as total_count,
        COUNT(*) FILTER (WHERE status = 'Lulus') as lulus_count
      FROM students
      GROUP BY "class"
    `));
    res.json(stripStudentSecrets(result.rows));
  } catch (err) {
    sendError(res, err, 'POST /rpc/get_student_stats_summary');
  }
});

// RPC: get_public_teachers — daftar guru non-sensitif
router.post('/rpc/get_public_teachers', async (req, res) => {
  try {
    if (!(await allowStudentOrVerifiedStaff(req, res))) return;
    // wali_kelas/rombel_wali/angkatan_wali ikut dikirim supaya halaman siswa
    // (Data Kelas) bisa menampilkan nama Wali Kelas. Ini data penugasan, bukan
    // data pribadi sensitif (NIP/NIK/NPWP/telepon tetap tidak dikirim).
    // Daftar guru publik dipanggil tiap siswa membuka Data Kelas — isinya
    // sama untuk semua siswa, jadi aman di-cache.
    const result = await cache.wrap('rpc:public-teachers', 5 * 60 * 1000, () => db.query(`
      SELECT id, name, subject, gender, wali_kelas, rombel_wali, angkatan_wali, photo_url, created_at
      FROM teachers
      ORDER BY name
    `));
    res.json(stripStudentSecrets(result.rows));
  } catch (err) {
    sendError(res, err, 'POST /rpc/get_public_teachers');
  }
});

// RPC: get_my_account_profile — profil AKUN yang sedang login, LENGKAP dengan
// foto. Untuk guru/admin, foto diambil dari baris `teachers` (lewat
// profiles.teacher_id, atau dicocokkan email). Untuk siswa, dari `students`.
// Tanpa RPC ini halaman Profil hanya menampilkan inisial huruf, padahal foto
// sudah ada di Data Siswa / Data Guru.
router.post('/rpc/get_my_account_profile', async (req, res) => {
  try {
    const userId = req.userId;
    if (!userId) return res.status(401).json({ error: 'Unauthorized' });

    // Data akun (profiles) + users untuk email.
    const acc = await db.query(
      `SELECT p.id, p.full_name, p.role, p.is_verified, p.phone, p.address,
              p.username, p.photo_url, p.teacher_id, p.created_at,
              u.email
         FROM profiles p LEFT JOIN users u ON u.id = p.id
        WHERE p.id = $1 LIMIT 1`,
      [userId]
    );
    if (acc.rows.length === 0) return res.status(404).json({ error: 'Profil tidak ditemukan' });
    const p = acc.rows[0];

    const out = {
      id: p.id,
      name: p.full_name || (p.role === 'Admin' ? 'Admin' : 'Guru'),
      email: p.email || '-',
      role: p.role,
      phone: p.phone || '-',
      address: p.address || '-',
      username: p.username || (p.email ? String(p.email).split('@')[0] : '-'),
      status: p.is_verified === false ? 'Menunggu Verifikasi' : 'Aktif',
      created_at: p.created_at,
      photo_url: p.photo_url || null,
      teacher: null,
    };

    // Foto/data guru: utamakan relasi teacher_id, lalu fallback email.
    let t = null;
    if (p.teacher_id) {
      const tr = await db.query(
        `SELECT id, name, nip, nik, gender, birth_place, birth_date, religion,
                address, last_education, major, university, role, subject,
                phone, email, wali_kelas, rombel_wali, angkatan_wali, status,
                photo_url
           FROM teachers WHERE id = $1 LIMIT 1`,
        [p.teacher_id]
      );
      if (tr.rows.length) t = tr.rows[0];
    }
    if (!t && p.email) {
      const tr = await db.query(
        `SELECT id, name, nip, nik, gender, birth_place, birth_date, religion,
                address, last_education, major, university, role, subject,
                phone, email, wali_kelas, rombel_wali, angkatan_wali, status,
                photo_url
           FROM teachers WHERE lower(email) = lower($1) LIMIT 1`,
        [p.email]
      );
      if (tr.rows.length) t = tr.rows[0];
    }
    // Fallback terakhir: cocokkan NAMA akun dengan nama guru. Banyak akun guru
    // didaftarkan memakai email pribadi (gmail) sehingga email tidak pernah
    // sama dengan email sekolah di tabel teachers. Tanpa ini, foto guru tidak
    // akan pernah muncul di halaman Profil.
    if (!t && p.full_name) {
      const tr = await db.query(
        `SELECT id, name, nip, nik, gender, birth_place, birth_date, religion,
                address, last_education, major, university, role, subject,
                phone, email, wali_kelas, rombel_wali, angkatan_wali, status,
                photo_url
           FROM teachers WHERE lower(trim(name)) = lower(trim($1)) LIMIT 1`,
        [p.full_name]
      );
      if (tr.rows.length) {
        t = tr.rows[0];
        // simpan tautan supaya pencarian berikutnya langsung (dan konsisten).
        await db.query('UPDATE profiles SET teacher_id = $1 WHERE id = $2', [t.id, p.id])
          .catch(() => {});
      }
    }

    if (t) {
      out.teacher = t;
      if (!out.photo_url) out.photo_url = t.photo_url || null;
    }
    res.json(out);
  } catch (err) {
    sendError(res, err, 'POST /rpc/get_my_account_profile');
  }
});

// RPC: get_my_profile — profil siswa berdasarkan NIS.
// Siswa (token role 'User') hanya boleh membaca NIS-nya sendiri; staf bebas.
// Hash kata sandi tidak pernah dikembalikan.
router.post('/rpc/get_my_profile', async (req, res) => {
  const { p_nis } = req.body;
  if (!p_nis) return res.status(400).json({ error: 'Missing p_nis' });
  try {
    if (!(await allowStaffOrSelf(req, res, p_nis))) return;
    const result = await db.query(`SELECT * FROM students WHERE nis = $1 LIMIT 1`, [p_nis]);
    res.json(stripStudentSecrets(result.rows));
  } catch (err) {
    sendError(res, err, 'POST /rpc/get_my_profile');
  }
});

// RPC: get_student_auth — DIHAPUS sebagai endpoint publik (bisa dipakai
// enumerasi NIS). Autentikasi siswa kini lewat POST /auth/student-login.
router.post('/rpc/get_student_auth', async (req, res) => {
  return res.status(410).json({ error: 'Gunakan /auth/student-login' });
});

// RPC: get_my_rapor — rapor siswa berdasarkan NIS (siswa hanya miliknya sendiri)
// PENTING: siswa HANYA boleh melihat rapor yang sudah DIPUBLIKASIKAN
// (is_published = true). Nilai yang masih draft (baru diisi guru) TIDAK boleh
// bocor ke akun siswa sebelum guru menekan "Kirim Rapor ke User".
// Staf (guru/admin) boleh melihat semua (termasuk draft) untuk keperluan edit.
router.post('/rpc/get_my_rapor', async (req, res) => {
  const { p_nis } = req.body;
  if (!p_nis) return res.status(400).json({ error: 'Missing p_nis' });
  try {
    if (!(await allowStaffOrSelf(req, res, p_nis))) return;
    const isStudent = req.tokenRole === 'User';
    const studentRes = await db.query(
      `SELECT id, nis, name, "class", rombel, batch FROM students WHERE nis = $1 LIMIT 1`,
      [p_nis]
    );
    if (studentRes.rows.length === 0) return res.json([]);
    const s = studentRes.rows[0];
    // Sertakan identitas siswa di tiap baris supaya klien (kartu rapor siswa)
    // bisa menampilkan nama/kelas tanpa perlu query tabel students (ditolak RLS).
    // Filter is_published hanya untuk token siswa; staf tetap lihat semua.
    const result = await db.query(
      `SELECT a.*,
              $2::text AS student_name,
              $3::text AS student_nis,
              $4::text AS student_class,
              $5::text AS student_rombel,
              $6::text AS student_batch
         FROM assessments a
        WHERE a.student_id = $1
          AND ($7::boolean = false OR a.is_published = true)
        ORDER BY a.semester`,
      [s.id, s.name, s.nis, s.class, s.rombel, s.batch, isStudent]
    );
    res.json(stripStudentSecrets(result.rows));
  } catch (err) {
    sendError(res, err, 'POST /rpc/get_my_rapor');
  }
});

// RPC: publish_rapor — BAGIKAN rapor ke akun siswa (hanya staf).
//
// Dipanggil dari halaman E-Rapor PDF (tombol "Kirim Rapor ke User").
// Menandai assessments sebagai is_published=true + mengisi published_at
// (tanggal publikasi, TERPISAH dari report_date yang tercetak di kertas rapor),
// lalu MENGIRIM NOTIFIKASI ke perangkat siswa yang bersangkutan.
//
// Body: { p_student_ids: [uuid...], p_semester: int (opsional),
//         p_published_at: ISO string (opsional, default sekarang) }
// Atau publish 1 siswa: { p_nis: "1026", p_semester: 1 }
router.post('/rpc/publish_rapor', requireStaff, async (req, res) => {
  const { p_student_ids, p_nis, p_semester, p_published_at } = req.body || {};

  try {
    // Kumpulkan daftar student_id + nis yang akan dipublikasikan.
    let students = [];
    if (Array.isArray(p_student_ids) && p_student_ids.length > 0) {
      const r = await db.query(
        `SELECT id, nis, name FROM students WHERE id = ANY($1::uuid[])`,
        [p_student_ids]
      );
      students = r.rows;
    } else if (p_nis) {
      const r = await db.query(
        `SELECT id, nis, name FROM students WHERE nis = $1 LIMIT 1`,
        [String(p_nis)]
      );
      students = r.rows;
    }
    if (students.length === 0) {
      return res.status(400).json({ error: 'Tidak ada siswa yang cocok' });
    }

    const when = p_published_at ? new Date(p_published_at) : new Date();
    const ids = students.map((s) => s.id);
    const sem = Number.isFinite(Number(p_semester)) ? Number(p_semester) : null;

    // Tandai published + isi published_at. report_date TIDAK diubah (tanggal
    // kertas rapor tetap sesuai jadwal pembagian).
    const upd = await db.query(
      `UPDATE assessments
          SET is_published = true,
              published_at = $2
        WHERE student_id = ANY($1::uuid[])
          AND ($3::int IS NULL OR semester = $3)
        RETURNING id`,
      [ids, when, sem]
    );

    // Notifikasi ke tiap siswa (kalau perangkatnya terdaftar). user_id pada
    // device_tokens = NIS (lihat loginpath.dart -> PushNotificationService.login(nis)).
    let notified = 0;
    try {
      const fcm = require('../firebase');
      if (fcm.enabled) {
        for (const s of students) {
          const tr = await db.query(
            'SELECT token FROM device_tokens WHERE user_id = $1',
            [String(s.nis)]
          );
          const tokens = tr.rows.map((x) => x.token).filter(Boolean);
          if (tokens.length === 0) continue;
          const payload = {
            tokens,
            notification: {
              title: '📄 Rapor Kamu Sudah Dibagikan',
              body: `Rapor ${s.name} semester ${sem ?? ''} sudah bisa dilihat. Silakan buka menu E-Rapor.`.replace('  ', ' '),
            },
            data: { table: 'assessments', screen: 'rapor', semester: String(sem ?? '') },
            android: {
              priority: 'high',
              notification: { channelId: 'lapor_sekolah_v2', sound: 'default' },
            },
          };
          const resp = await fcm.messaging.sendEachForMulticast(payload);
          notified += resp.successCount || 0;
          // bersihkan token mati
          const invalid = [];
          (resp.responses || []).forEach((rr, i) => {
            const code = rr.error && rr.error.code;
            if (code === 'messaging/registration-token-not-registered'
              || code === 'messaging/invalid-registration-token') {
              invalid.push(tokens[i]);
            }
          });
          if (invalid.length > 0) {
            await db.query('DELETE FROM device_tokens WHERE token = ANY($1)', [invalid]);
          }
        }
      }
    } catch (e) {
      console.warn('[FCM] publish_rapor: notifikasi gagal:', e && e.message);
    }

    // Beri tahu klien lain (app terbuka) bahwa rapor berubah.
    notify('update', 'assessments', req.userId,
      `Rapor dibagikan ke ${students.length} siswa`);
    invalidateAll('rpc/publish_rapor');


    res.json({
      success: true,
      published: upd.rows.length,
      students: students.length,
      notified,
      published_at: when.toISOString(),
    });
  } catch (err) {
    sendError(res, err, 'POST /rpc/publish_rapor');
  }
});
// ============================================================
// NAIK KELAS & KELULUSAN (massal per kelas/angkatan)
// ------------------------------------------------------------
// Body:
//   p_class, p_rombel, p_batch  -> identitas kelas sumber (wajib)
//   p_to_class, p_to_rombel, p_to_batch  -> tujuan naik kelas
//     (p_to_batch opsional; default = tahun ajaran berikutnya)
//   p_status -> 'Aktif' (naik kelas) atau 'Lulus' (kelulusan)
//   p_nis_list -> opsional, batasi ke NIS tertentu saja
// Aturan:
//   - Hanya staf terverifikasi (requireStaff).
//   - Siswa yang sudah 'Lulus'/'Keluar' tidak ikut diproses ulang.
//   - Untuk kelulusan, kelas tidak diubah (hanya status) supaya riwayat
//     kelas terakhir tetap terbaca di rapor.
// ============================================================
// === WALI KELAS (bisa lebih dari satu per kelas) ===
// Tabel class_teachers menyimpan relasi banyak-ke-banyak antara classes dan
// teachers. Kolom lama teachers.wali_kelas/rombel_wali/angkatan_wali tetap
// dipertahankan supaya data & fitur lain tidak rusak, tapi sumber kebenaran
// untuk daftar wali sekarang class_teachers.

// GET daftar wali sebuah kelas
router.get('/classes/:id/teachers', verifyToken, async (req, res) => {
  try {
    const { rows } = await db.query(
      `select t.id, t.name, t.nip, t.photo_url, t.subject, t.role, ct.created_at
         from class_teachers ct
         join teachers t on t.id = ct.teacher_id
        where ct.class_id = $1
        order by t.name`,
      [req.params.id]
    );
    res.json(rows);
  } catch (err) {
    sendError(res, err, 'GET /classes/:id/teachers');
  }
});

// SET daftar wali sebuah kelas (ganti seluruh isi).
// Body: { teacher_ids: ["uuid", ...] }
router.put('/classes/:id/teachers', requireStaff, async (req, res) => {
  const classId = req.params.id;
  const ids = Array.isArray(req.body?.teacher_ids) ? req.body.teacher_ids : null;
  if (!ids) return res.status(400).json({ error: 'teacher_ids harus berupa array' });

  const client = await db.pool.connect();
  try {
    await client.query('begin');
    const cls = await client.query('select id, class_name, name, rombel, batch from classes where id=$1', [classId]);
    if (!cls.rowCount) {
      await client.query('rollback');
      return res.status(404).json({ error: 'Kelas tidak ditemukan' });
    }
    const k = cls.rows[0];
    const before = await client.query(
      'select teacher_id from class_teachers where class_id=$1',
      [classId]
    );
    const beforeIds = before.rows.map((r) => r.teacher_id);
    const afterSet = new Set(ids);
    const removed = beforeIds.filter((id) => !afterSet.has(id));

    await client.query('delete from class_teachers where class_id=$1', [classId]);
    for (const tid of ids) {
      await client.query(
        'insert into class_teachers (class_id, teacher_id) values ($1,$2) on conflict do nothing',
        [classId, tid]
      );
    }

    // Sinkronkan kolom lama di teachers agar halaman lain (rapor, absensi,
    // detail guru) yang masih membaca wali_kelas tetap menemukan wali benar.
    // PENTING: hanya guru yang DITAMBAH ke kelas ini dan guru yang DILEPAS
    // dari kelas ini yang disentuh. Guru yang sudah jadi wali di kelas lain
    // tidak boleh ikut tertimpa.
    for (const tid of ids) {
      if (beforeIds.includes(tid)) continue; // sudah wali di sini, jangan ubah
      await client.query(
        `update teachers set wali_kelas=$1, rombel_wali=$2, angkatan_wali=$3
          where id=$4`,
        [k.name, k.rombel, k.batch, tid]
      );
    }
    for (const tid of removed) {
      await client.query(
        `update teachers set wali_kelas=null, rombel_wali=null, angkatan_wali=null
          where id=$1 and wali_kelas=$2
            and coalesce(rombel_wali,'')=coalesce($3,'')
            and coalesce(angkatan_wali,'')=coalesce($4,'')`,
        [tid, k.name, k.rombel, k.batch]
      );
    }
    await client.query('commit');
    broadcast('update', 'classes', req.user?.email, `Wali kelas ${k.class_name} diperbarui`);
    res.json({ ok: true, count: ids.length });
  } catch (err) {
    try { await client.query('rollback'); } catch (_) {}
    sendError(res, err, 'PUT /classes/:id/teachers');
  } finally {
    client.release();
  }
});

router.post('/rpc/naik_kelas', requireStaff, async (req, res) => {
  const {
    p_class, p_rombel, p_batch,
    p_to_class, p_to_rombel, p_to_batch,
    p_nis_list,
  } = req.body || {};

  // p_batch boleh string kosong: itu berarti "siswa yang angkatannya belum
  // diisi", bukan input tidak valid. Hanya kelas yang wajib.
  if (!p_class) {
    return res.status(400).json({ error: 'Kelas sumber wajib diisi' });
  }

  try {
    // Filter sumber TOLERAN terhadap format data yang tidak seragam:
    //  - kelas: "TK A" & "TKA" dianggap sama (buang spasi/tanda hubung).
    //  - angkatan: "2025/2026" dianggap "2025" (ambil 4 digit pertama).
    // Tanpa ini siswa dengan penulisan berbeda tidak ikut terpindah.
    const normCls = (col) =>
      `UPPER(REGEXP_REPLACE(COALESCE(${col},''), '[\\s\\-_]', '', 'g'))`;
    const normBatch = (col) =>
      `SUBSTRING(COALESCE(${col},'') FROM '[0-9]{4}')`;

    const params = [p_class, p_batch];
    let where =
      `${normCls('"class"')} = ${normCls('$1')}` +
      ` AND COALESCE(${normBatch('batch')}, '') = COALESCE(${normBatch('$2')}, '')` +
      ` AND COALESCE(status, 'Aktif') = 'Aktif'`;
    if (p_rombel) {
      params.push(p_rombel);
      where += ` AND COALESCE(${normCls('rombel')}, '') = COALESCE(${normCls('$' + params.length)}, '')`;
    }
    if (Array.isArray(p_nis_list) && p_nis_list.length > 0) {
      params.push(p_nis_list.map(String));
      where += ` AND nis = ANY($${params.length})`;
    }

    const found = await db.query(
      `SELECT id, nis, name FROM students WHERE ${where}`,
      params
    );
    if (found.rows.length === 0) {
      return res.json({ success: true, moved: 0, students: [] });
    }

    const ids = found.rows.map((r) => r.id);
    const sets = [];
    const upParams = [];
    const add = (col, val) => {
      upParams.push(val);
      sets.push(`"${col}" = $${upParams.length}`);
    };

    if (p_to_class) add('class', p_to_class);
    if (p_to_rombel) add('rombel', p_to_rombel);
    if (p_to_batch) add('batch', String(p_to_batch));

    upParams.push(ids);
    const upd = await db.query(
      `UPDATE students SET ${sets.join(', ')} WHERE id = ANY($${upParams.length}) RETURNING id, nis, name`,
      upParams
    );

    notify('update', 'students', req.userId,
      `${upd.rows.length} siswa naik kelas ke ${p_to_class ?? p_class} ${p_to_rombel ?? ''} ${p_to_batch ?? p_batch}`.trim());
    invalidateAll('rpc/naik_kelas');


    res.json({
      success: true,
      moved: upd.rows.length,
      from: { class: p_class, rombel: p_rombel ?? null, batch: p_batch },
      to: { class: p_to_class ?? p_class, rombel: p_to_rombel ?? p_rombel ?? null, batch: p_to_batch ?? p_batch },
      students: upd.rows,
    });
  } catch (err) {
    sendError(res, err, 'POST /rpc/naik_kelas');
  }
});

// Kelulusan: set status = 'Lulus'. Kelas TIDAK diubah agar riwayat kelas
// terakhir tetap muncul di rapor & data siswa.
router.post('/rpc/luluskan', requireStaff, async (req, res) => {
  const { p_class, p_rombel, p_batch, p_nis_list } = req.body || {};

  // p_batch boleh kosong = siswa yang angkatannya belum diisi.
  if (!p_class) {
    return res.status(400).json({ error: 'Kelas wajib diisi' });
  }

  try {
    // Sama seperti naik_kelas: bandingkan kelas & angkatan secara ternormalisasi
    // supaya siswa berformat "TK A"/"2025/2026" ikut diluluskan.
    const normCls = (col) =>
      `UPPER(REGEXP_REPLACE(COALESCE(${col},''), '[\\s\\-_]', '', 'g'))`;
    const normBatch = (col) =>
      `SUBSTRING(COALESCE(${col},'') FROM '[0-9]{4}')`;

    const params = [p_class, p_batch];
    let where =
      `${normCls('"class"')} = ${normCls('$1')}` +
      ` AND COALESCE(${normBatch('batch')}, '') = COALESCE(${normBatch('$2')}, '')` +
      ` AND COALESCE(status, 'Aktif') = 'Aktif'`;
    if (p_rombel) {
      params.push(p_rombel);
      where += ` AND COALESCE(${normCls('rombel')}, '') = COALESCE(${normCls('$' + params.length)}, '')`;
    }
    if (Array.isArray(p_nis_list) && p_nis_list.length > 0) {
      params.push(p_nis_list.map(String));
      where += ` AND nis = ANY($${params.length})`;
    }

    const upd = await db.query(
      `UPDATE students SET status = 'Lulus' WHERE ${where} RETURNING id, nis, name, "class", rombel, batch`,
      params
    );

    notify('update', 'students', req.userId,
      `${upd.rows.length} siswa dinyatakan LULUS (${p_class} ${p_rombel ?? ''} ${p_batch})`.trim());
    invalidateAll('rpc/luluskan');


    res.json({
      success: true,
      graduated: upd.rows.length,
      class: { class: p_class, rombel: p_rombel ?? null, batch: p_batch },
      students: upd.rows,
    });
  } catch (err) {
    sendError(res, err, 'POST /rpc/luluskan');
  }
});

router.post('/rpc/get_my_attendance', async (req, res) => {
  const { p_nis } = req.body;
  if (!p_nis) return res.status(400).json({ error: 'Missing p_nis' });
  try {
    if (!(await allowStaffOrSelf(req, res, p_nis))) return;
    const studentRes = await db.query(`SELECT id FROM students WHERE nis = $1 LIMIT 1`, [p_nis]);
    if (studentRes.rows.length === 0) return res.json([]);
    const studentId = studentRes.rows[0].id;
    const result = await db.query(`SELECT * FROM attendance WHERE student_id = $1 ORDER BY date DESC`, [studentId]);
    res.json(stripStudentSecrets(result.rows));
  } catch (err) {
    sendError(res, err, 'POST /rpc/get_my_attendance');
  }
});

// RPC: get_angkatan_all — SELURUH siswa dari SEMUA angkatan, dengan kolom
// non-sensitif saja. Dipakai halaman Data Angkatan untuk akun siswa.
//
// Kenapa: sebelumnya akun siswa hanya menerima angkatannya sendiri
// (get_my_batch), sehingga daftar angkatan tampak "cuma 2025". Siswa memang
// perlu melihat struktur angkatan sekolah (2024, 2025, dst) — sama seperti
// tampilan admin, hanya tanpa data pribadi (agama, alamat, NIK, telepon).
router.post('/rpc/get_angkatan_all', async (req, res) => {
  try {
    if (!(await allowStudentOrVerifiedStaff(req, res))) return;
    const result = await db.query(
      `SELECT id, nis, name, gender, "class", rombel, batch, status, photo_url
         FROM students ORDER BY batch DESC, "class", rombel, name`
    );
    res.json(result.rows);
  } catch (err) {
    sendError(res, err, 'POST /rpc/get_angkatan_all');
  }
});

// RPC: get_my_batch — SEMUA siswa dalam satu angkatan (batch) dengan siswa
// pemilik token. Dipakai halaman Data Angkatan untuk akun siswa.
//
// Kenapa perlu: get_my_classmates hanya mengembalikan 1 rombel (mis. TKA A
// 2024 = 4 siswa), padahal satu angkatan 2024 berisi 16 siswa (TKA A/B,
// TKB A/B). Akibatnya Data Angkatan di akun siswa tampak "sedikit".
//
// PRIVASI: kolom sensitif (agama, alamat, NIK, telepon) TIDAK dikirim ke
// siswa — hanya identitas akademik yang memang tampil di UI.
router.post('/rpc/get_my_batch', async (req, res) => {
  const { p_nis } = req.body;
  if (!p_nis) return res.json([]);
  try {
    if (!(await allowStaffOrSelf(req, res, p_nis))) return;
    const myRes = await db.query('SELECT batch FROM students WHERE nis = $1 LIMIT 1', [p_nis]);
    if (myRes.rows.length === 0) return res.json([]);
    const batch = myRes.rows[0].batch;
    if (!batch) return res.json([]);
    const result = await db.query(
      `SELECT id, nis, name, gender, "class", rombel, batch, status, photo_url
         FROM students WHERE batch = $1 ORDER BY "class", rombel, name`,
      [batch]
    );
    res.json(result.rows);
  } catch (err) {
    sendError(res, err, 'POST /rpc/get_my_batch');
  }
});

// RPC: get_my_classmates — teman sekelas berdasarkan NIS (siswa hanya miliknya sendiri)
router.post('/rpc/get_my_classmates', async (req, res) => {
  const { p_nis } = req.body;
  if (!p_nis) return res.json([]);
  try {
    if (!(await allowStaffOrSelf(req, res, p_nis))) return;
    const myRes = await db.query(`SELECT "class", rombel FROM students WHERE nis = $1 LIMIT 1`, [p_nis]);
    if (myRes.rows.length === 0) return res.json([]);
    const { class: cls, rombel } = myRes.rows[0];
    // batch + status ikut dikirim supaya halaman siswa (Angkatan/Data Kelas)
    // tidak perlu memanggil get_my_profile terpisah lagi (hemat 1 request).
    const result = await db.query(
      `SELECT id, nis, name, gender, "class", rombel, batch, status, religion, address, photo_url FROM students WHERE "class" = $1 AND rombel = $2 ORDER BY name`,
      [cls, rombel]
    );
    // PRIVASI: siswa hanya boleh melihat data teman sekelas yang NON-sensitif.
    // Agama & alamat tidak ditampilkan di UI (angkatan/kelas) dan tidak perlu
    // dibagikan antar siswa -> hapus dari respons untuk token siswa.
    if (req.tokenRole === 'User') {
      const safe = result.rows.map((row) => {
        const { religion, address, ...rest } = row;
        return rest;
      });
      return res.json(safe);
    }
    res.json(stripStudentSecrets(result.rows));
  } catch (err) {
    sendError(res, err, 'POST /rpc/get_my_classmates');
  }
});

// RPC: verify_user_by_admin — verifikasi akun oleh admin
router.post('/rpc/verify_user_by_admin', requireAdmin, async (req, res) => {
  // S-8: jangan catat body (berisi id/role akun) ke log server.
  const { p_user_id, p_role, target_user_id, new_role } = req.body;
  const userId = p_user_id || target_user_id;
  const role = p_role || new_role || 'Guru';
  if (!['Guru', 'Admin'].includes(role)) {
    return res.status(400).json({ error: 'Role tidak valid' });
  }

  if (!userId) {
    return res.status(400).json({ error: 'Missing user_id parameter' });
  }

  try {
    const r = await db.query(`UPDATE profiles SET role = $1, is_verified = true WHERE id = $2`, [role, userId]);
    if ((r.rowCount || 0) === 0) {
      return res.status(404).json({ error: 'Akun tidak ditemukan' });
    }

    // Beri tahu AKUN YANG BARU DIVERIFIKASI bahwa ia sudah bisa masuk.
    // Hanya perangkat milik user itu yang menerima (bukan semua staf).
    try {
      const events = require('../events');
      events.pushToUser(
        userId,
        '✅ Akun Anda Sudah Terverifikasi',
        `Akun Anda sudah terdaftar sebagai ${role}. Silakan masuk ke aplikasi.`,
        { screen: 'login' }
      );
    } catch (_) {}

    res.json({ message: 'User verified successfully' });
    invalidateAll('rpc/verify_user_by_admin');

  } catch (err) {
    sendError(res, err, 'POST /rpc/verify_user_by_admin');
  }
});

// RPC: change_user_role — ubah role akun staf (Guru <-> Admin).
//
// Dulu perubahan role hanya bisa lewat verifikasi akun, dan itu pun cuma saat
// akun masih menunggu (is_verified = false) sekaligus mengirim notifikasi
// "akun sudah terverifikasi" yang membingungkan untuk akun yang sudah aktif.
// Endpoint ini hanya menyentuh kolom role.
//
// Dua pengaman:
//  - requireAdmin: hanya admin.
//  - tidak boleh mengubah role akun sendiri, supaya admin terakhir tidak bisa
//    menurunkan dirinya sendiri lalu terkunci dari halaman ini.
router.post('/rpc/change_user_role', requireAdmin, async (req, res) => {
  const { target_user_id, new_role } = req.body;
  if (!target_user_id) return res.status(400).json({ error: 'Missing target_user_id' });
  if (!['Guru', 'Admin'].includes(new_role)) {
    return res.status(400).json({ error: 'Role tidak valid' });
  }
  if (String(target_user_id) === String(req.userId)) {
    return res.status(400).json({ error: 'Tidak bisa mengubah role akun sendiri' });
  }

  try {
    const r = await db.query(
      `UPDATE profiles SET role = $1 WHERE id = $2 RETURNING id, full_name, email, role`,
      [new_role, target_user_id]
    );
    if ((r.rowCount || 0) === 0) {
      return res.status(404).json({ error: 'Akun tidak ditemukan' });
    }

    // Beri tahu akun yang role-nya berubah; hak akses baru berlaku setelah
    // ia masuk ulang (token lama masih membawa role lama).
    try {
      const events = require('../events');
      events.pushToUser(
        r.rows[0].id,
        '🔑 Role Akun Anda Berubah',
        `Akun Anda sekarang terdaftar sebagai ${new_role}. Masuk ulang untuk memakai hak akses baru.`,
        { screen: 'login' }
      );
    } catch (_) {}

    invalidateAll('rpc/change_user_role');
    res.json(r.rows[0]);
  } catch (err) {
    sendError(res, err, 'POST /rpc/change_user_role');
  }
});

// RPC: delete_user_by_admin — hapus akun oleh admin
router.post('/rpc/delete_user_by_admin', requireAdmin, async (req, res) => {
  const { target_user_id, target_nis } = req.body;
  const target = target_user_id || target_nis;
  if (!target) return res.status(400).json({ error: 'Missing target_user_id' });
  try {
    // target bisa berupa: id akun staf (uuid di users/profiles) ATAU NIS siswa.
    // Halaman "Daftar Akun" menggabungkan staf + siswa, jadi admin bisa menekan
    // Hapus pada akun SISWA — sebelumnya panggilan itu gagal senyap (id=NIS
    // dianggap uuid) padahal UI bilang "berhasil".
    let deletedProfile = 0;
    let deletedUser = 0;
    let deletedStudent = 0;

    // S-7: satu transaksi supaya tidak berhenti di tengah
    // (dulu DELETE profiles lalu DELETE users terpisah -> bisa setengah jadi).
    const client = await db.pool.connect();
    try {
      await client.query('BEGIN');

      // 1) Coba sebagai akun staf (uuid).
      const isUuid = /^[0-9a-fA-F-]{36}$/.test(String(target));
      if (isUuid) {
        const p = await client.query('DELETE FROM profiles WHERE id = $1', [target]);
        const u = await client.query('DELETE FROM users WHERE id = $1', [target]);
        deletedProfile = p.rowCount || 0;
        deletedUser = u.rowCount || 0;
      }

      // 2) Kalau tidak ada akun staf yang terhapus, coba sebagai siswa (NIS).
      if (deletedProfile === 0 && deletedUser === 0) {
        const s = await client.query('DELETE FROM students WHERE nis = $1', [String(target)]);
        deletedStudent = s.rowCount || 0;
      }

      if (deletedProfile + deletedUser + deletedStudent === 0) {
        await client.query('ROLLBACK');
        return res.status(404).json({ error: 'Akun tidak ditemukan' });
      }
      await client.query('COMMIT');
    } catch (e) {
      await client.query('ROLLBACK');
      throw e;
    } finally {
      client.release();
    }

    res.json({ message: 'User deleted successfully' });
    invalidateAll('rpc/delete_user_by_admin');

  } catch (err) {
    sendError(res, err, 'POST /rpc/delete_user_by_admin');
  }
});

// RPC: set_student_password — ADMIN/GURU mengatur kata sandi siswa.
// Pengganti fallback "password = NIS" (K-1) yang sudah dihapus: tanpa RPC ini
// siswa tidak akan pernah bisa login karena password_hash NULL.
// Body: { p_nis: "1001", p_password: "min 8 karakter" }  atau
//       { p_nis: "1001", p_auto: true }  -> generate acak & kembalikan sekali.
router.post('/rpc/set_student_password', requireStaff, async (req, res) => {
  const { p_nis, p_password, p_auto } = req.body || {};
  if (!p_nis) return res.status(400).json({ error: 'Missing p_nis' });
  try {
    let password = p_password;
    let generated = false;
    if (!password) {
      if (!p_auto) return res.status(400).json({ error: 'p_password atau p_auto wajib diisi' });
      // Buat kata sandi acak yang mudah dibaca (tanpa karakter mirip).
      const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
      const rnd = require('crypto').randomBytes(8);
      password = Array.from(rnd).map((b) => chars[b % chars.length]).join('');
      generated = true;
    }
    if (typeof password !== 'string' || password.length < 8) {
      return res.status(400).json({ error: 'Kata sandi minimal 8 karakter' });
    }
    const bcrypt = require('bcrypt');
    const hash = await bcrypt.hash(password, 10);
    const r = await db.query(
      'UPDATE students SET password_hash = $1 WHERE nis = $2 RETURNING nis, name',
      [hash, String(p_nis)]
    );
    if (r.rows.length === 0) return res.status(404).json({ error: 'Siswa tidak ditemukan' });
    invalidateAll('rpc/set_student_password');
    // Password hanya dikembalikan SEKALI saat digenerate otomatis.

    res.json({
      success: true,
      nis: r.rows[0].nis,
      name: r.rows[0].name,
      ...(generated ? { password } : {}),
    });
  } catch (err) {
    sendError(res, err, 'POST /rpc/set_student_password');
  }
});

// RPC: list_staff_accounts — daftar akun staf (ADMIN saja).
// Pengganti akses langsung tabel `profiles` yang kini diblokir untuk guru (K-4).
router.post('/rpc/list_staff_accounts', requireAdmin, async (req, res) => {
  try {
    const r = await db.query(`
      SELECT u.id, u.email, u.full_name, p.role, p.is_verified, p.created_at
        FROM users u
        LEFT JOIN profiles p ON p.id = u.id
       ORDER BY u.email
    `);
    res.json(r.rows);
  } catch (err) {
    sendError(res, err, 'POST /rpc/list_staff_accounts');
  }
});

module.exports = router;

