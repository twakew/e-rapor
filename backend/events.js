// Event bus sederhana untuk realtime (SSE) + push notification (FCM).
// Setiap klien SSE yang terhubung disimpan sebagai response object.
// Saat ada mutasi data (insert/update/delete/upsert), server:
//   1) mem-broadcast sinyal kecil ke semua klien SSE -> aplikasi yang sedang
//      TERBUKA langsung refresh & menampilkan notifikasi lokal (tanpa delay);
//   2) mengirim FCM push ke perangkat terdaftar -> notifikasi tetap masuk
//      walau aplikasi DITUTUP / di background.
//
// ponytail: cukup untuk 1 instance lokal. Kalau nanti multi-instance,
// pindah ke Redis pub/sub.

const clients = new Set();

// Tabel yang notifikasinya HANYA untuk staf (Guru/Admin).
// Siswa TIDAK boleh menerima push untuk tabel-tabel ini:
//   - students/teachers/classes/batches/school_data : data internal sekolah
//   - assessments : nilai masih DRAFT, siswa baru diberi tahu saat
//                   guru menekan "Bagikan ke Siswa" (RPC publish_rapor)
// Sebaliknya announcements/documentation tetap dikirim ke SEMUA (siswa perlu
// tahu pengumuman & dokumentasi).
const STAFF_ONLY_TABLES = new Set([
  'students', 'teachers', 'classes', 'assessments', 'batches', 'school_data',
]);
const STAFF_ROLES = new Set(['Guru', 'Admin', 'Super Admin']);

// Judul notifikasi per tabel (dipakai untuk push FCM).
const TABLE_TITLES = {
  students: '👥 Data Siswa',
  teachers: '👨‍🏫 Data Guru',
  classes: '🏫 Data Kelas',
  assessments: '📝 Penilaian',
  attendance: '✅ Absensi',
  announcements: '📢 Pengumuman Baru',
  documentation: '📷 Dokumentasi',
  school_data: '🏫 Profil Sekolah',
  batches: '📅 Data Angkatan',
};

function addClient(res) {
  clients.add(res);
  res.on('close', () => clients.delete(res));
}

// Kirim push FCM ke perangkat terdaftar. Fire-and-forget (tidak memblok
// respons HTTP). Kredensial Firebase belum ada -> dilewati dengan aman.
async function sendPush(table, message, actor) {
  try {
    const fcm = require('./firebase');
    if (!fcm.enabled) return;

    const db = require('./db');
    // Resolusi ROLE tiap perangkat:
    //   - staf  : device_tokens.user_id = profiles.id (uuid)
    //   - siswa : device_tokens.user_id = students.nis (angka)
    // Tanpa ini, push untuk data internal (siswa/guru/kelas/nilai) ikut
    // terkirim ke HP siswa — padahal siswa tidak boleh tahu.
    const r = await db.query(`
      SELECT dt.token, dt.user_id,
             COALESCE(p.role, CASE WHEN s.nis IS NOT NULL THEN 'User' END) AS role
        FROM device_tokens dt
        LEFT JOIN profiles p ON p.id::text = dt.user_id
        LEFT JOIN students s ON s.nis = dt.user_id
    `);

    let rows = r.rows;
    // Tabel internal -> hanya perangkat staf.
    if (STAFF_ONLY_TABLES.has(table)) {
      rows = rows.filter((x) => x.role && STAFF_ROLES.has(x.role));
    }
    // ABSENSI: push per-siswa sudah ditangani pushToStudent() di routes/api.js
    // (satu notifikasi untuk akun yang di-scan). Kalau di sini juga dikirim,
    // satu scan menghasilkan DUA notifikasi di HP siswa (dobel).
    // Jadi untuk absensi: kirim HANYA ke perangkat staf.
    if (table === 'attendance') {
      rows = rows.filter((x) => x.role && STAFF_ROLES.has(x.role));
    }
    // Jangan kirim ke perangkat milik user yang MELAKUKAN aksi (dia sudah
    // tahu; biar tidak mengganggu). Kirim ke perangkat lain.
    if (actor) {
      rows = rows.filter((x) => String(x.user_id || '') !== String(actor));
    }

    const tokens = rows.map((x) => x.token).filter(Boolean);
    if (tokens.length === 0) return;

    const title = TABLE_TITLES[table] || '🔔 Notifikasi Sekolah';
    const body = message || `Data ${table} telah diperbarui.`;

    const resp = await fcm.messaging.sendEachForMulticast({
      tokens,
      notification: { title, body },
      data: { table: String(table), screen: '' },
      android: {
        priority: 'high',
        notification: { channelId: 'lapor_sekolah_v2', sound: 'default' },
      },
    });

    // Buang token yang sudah tidak valid (app di-uninstall, dsb).
    const invalid = [];
    resp.responses.forEach((rr, i) => {
      const code = rr.error && rr.error.code;
      if (code === 'messaging/registration-token-not-registered'
        || code === 'messaging/invalid-registration-token') {
        invalid.push(tokens[i]);
      }
    });
    if (invalid.length > 0) {
      await db.query('DELETE FROM device_tokens WHERE token = ANY($1)', [invalid]);
    }
  } catch (e) {
    // Push gagal TIDAK boleh mengganggu alur utama (data sudah tersimpan).
    console.warn('[FCM] gagal kirim push:', e && e.message);
  }
}

// type: 'insert' | 'update' | 'delete' | 'upsert'
// table: nama tabel yang berubah (students, teachers, announcements, dst.)
// actor: id user yang melakukan perubahan (dipakai klien untuk MEMBUANG
//        notifikasi atas aksinya sendiri — jangan beri tahu orang yang
//        baru saja menekan Simpan).
// message: (opsional) keterangan manusiawi untuk isi notifikasi, mis.
//          "Ahmad Fauzi — Hadir" atau "Pengumuman: Kegiatan Pramuka".
//          Klien memakainya sebagai isi notifikasi; kalau kosong klien
//          memakai kalimat generik.
function broadcast(type, table, actor, message) {
  const payload = `data: ${JSON.stringify({
    type,
    table,
    actor: actor || null,
    message: message || null,
    at: Date.now(),
  })}\n\n`;

  // 1) Klien SSE yang sedang terhubung (app terbuka) -> data langsung refresh.
  //    (Event 'delete' tetap dikirim supaya daftar ikut ter-update.)
  for (const res of clients) {
    try {
      res.write(payload);
    } catch (e) {
      clients.delete(res);
    }
  }

  // 2) Push FCM (app tertutup/background). Fire-and-forget.
  //    KHUSUS HAPUS: tidak perlu push. User minta notifikasi saat MENGHAPUS
  //    data tidak dikirim (mengganggu). Data tetap ter-refresh via SSE di atas.
  if (type !== 'delete') {
    sendPush(table, message, actor);
  }
}

// Seperti broadcast(), TAPI tidak mengirim push FCM ke perangkat.
// Dipakai untuk perubahan yang TIDAK boleh diberitahukan ke semua orang,
// mis. guru menyimpan nilai rapor (masih draft): app yang sedang terbuka
// tetap refresh (SSE), tapi TIDAK ada notifikasi push ke siswa. Notifikasi
// baru dikirim lewat RPC publish_rapor saat guru menekan "Kirim ke Siswa".
function broadcastSilent(type, table, actor, message) {
  const payload = `data: ${JSON.stringify({
    type,
    table,
    actor: actor || null,
    message: message || null,
    at: Date.now(),
  })}\n\n`;

  for (const res of clients) {
    try {
      res.write(payload);
    } catch (e) {
      clients.delete(res);
    }
  }
}

// ---------------------------------------------------------------------------
// PUSH KHUSUS AKUN (registrasi & verifikasi)
// ---------------------------------------------------------------------------
// Berbeda dari sendPush(table,...): di sini penerima ditentukan oleh ROLE atau
// oleh USER ID tertentu, bukan nama tabel. Dipakai dua alur:
//   1) Guru baru mendaftar  -> Admin dapat "Ada pendaftaran akun baru"
//   2) Admin verifikasi akun -> Guru itu dapat "Akun Anda sudah terverifikasi"
//
// Pengiriman dilakukan fire-and-forget (tidak memblok respons HTTP), dan
// kegagalan push TIDAK boleh menggagalkan proses utama.
async function pushToRoles(roles, title, body, data) {
  try {
    const fcm = require('./firebase');
    if (!fcm.enabled) return { sent: 0 };
    const db = require('./db');

    const r = await db.query(`
      SELECT dt.token
        FROM device_tokens dt
        JOIN profiles p ON p.id::text = dt.user_id
       WHERE p.role = ANY($1)
         AND COALESCE(p.is_verified, true) = true
    `, [roles]);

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
    resp.responses.forEach((rr, i) => {
      const code = rr.error && rr.error.code;
      if (code === 'messaging/registration-token-not-registered'
        || code === 'messaging/invalid-registration-token') {
        invalid.push(tokens[i]);
      }
    });
    if (invalid.length > 0) {
      await db.query('DELETE FROM device_tokens WHERE token = ANY($1)', [invalid]);
    }
    return { sent: resp.successCount, failed: resp.failureCount };
  } catch (e) {
    console.warn('[FCM] pushToRoles gagal:', e && e.message);
    return { sent: 0 };
  }
}

// Kirim ke SATU akun staf berdasarkan users.id / profiles.id.
// Dipakai saat admin memverifikasi akun: hanya akun itu yang diberi tahu.
async function pushToUser(userId, title, body, data) {
  try {
    const fcm = require('./firebase');
    if (!fcm.enabled) return { sent: 0 };
    const db = require('./db');

    const r = await db.query(
      'SELECT token FROM device_tokens WHERE user_id = $1', [String(userId)]
    );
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
    return { sent: resp.successCount, failed: resp.failureCount };
  } catch (e) {
    console.warn('[FCM] pushToUser gagal:', e && e.message);
    return { sent: 0 };
  }
}

// ---------------------------------------------------------------------------
// PUSH KHUSUS SATU SISWA (absensi)
// ---------------------------------------------------------------------------
// Absensi dikirim ke AKUN SISWA YANG DI-SCAN saja, bukan ke semua HP siswa.
//
// Kenapa perlu: sendPush(table,...) mengirim ke SEMUA perangkat (kecuali
// staf-only). Untuk absensi itu salah — orang tua Ahmad tidak perlu menerima
// notifikasi "Aisyah — Hadir". Di sini penerima ditentukan oleh NIS siswa.
//
// device_tokens.user_id untuk siswa berisi NIS (lihat loginpath.dart ->
// PushNotificationService.login(nis)), jadi pencocokannya langsung.
async function pushToStudent(nis, title, body, data) {
  try {
    if (!nis) return { sent: 0 };
    const fcm = require('./firebase');
    if (!fcm.enabled) return { sent: 0 };
    const db = require('./db');

    const r = await db.query(
      'SELECT token FROM device_tokens WHERE user_id = $1', [String(nis)]
    );
    const tokens = [...new Set(r.rows.map((x) => x.token).filter(Boolean))];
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
    resp.responses.forEach((rr, i) => {
      const code = rr.error && rr.error.code;
      if (code === 'messaging/registration-token-not-registered'
        || code === 'messaging/invalid-registration-token') {
        invalid.push(tokens[i]);
      }
    });
    if (invalid.length > 0) {
      await db.query('DELETE FROM device_tokens WHERE token = ANY($1)', [invalid]);
    }
    return { sent: resp.successCount, failed: resp.failureCount };
  } catch (e) {
    console.warn('[FCM] pushToStudent gagal:', e && e.message);
    return { sent: 0 };
  }
}

function clientCount() {
  return clients.size;
}

module.exports = {
  addClient, broadcast, broadcastSilent, clientCount,
  pushToRoles, pushToUser, pushToStudent,
};
