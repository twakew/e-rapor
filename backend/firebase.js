const admin = require('firebase-admin');
const path = require('path');
const fs = require('fs');

// Inisialisasi Firebase Admin SDK untuk mengirim push notification (FCM).
//
// Kredensial dibaca dari salah satu sumber berikut (urut prioritas):
//   1. Env FIREBASE_SERVICE_ACCOUNT_JSON = isi JSON service account (string)
//   2. Env FIREBASE_SERVICE_ACCOUNT_PATH = path ke file service account .json
//   3. File default: backend/firebase-service-account.json
//
// Kalau tidak ada kredensial, modul ini mengembalikan { enabled: false }
// supaya backend TETAP jalan (fitur push nonaktif, log peringatan saja).
// Lihat README_FCM.md untuk cara mendapatkan file service account.

let app = null;
let enabled = false;

function loadServiceAccount() {
  // 1) JSON langsung dari env
  if (process.env.FIREBASE_SERVICE_ACCOUNT_JSON) {
    try {
      return JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT_JSON);
    } catch (e) {
      console.error('[FCM] FIREBASE_SERVICE_ACCOUNT_JSON bukan JSON valid');
    }
  }

  // 2) Path dari env
  const p = process.env.FIREBASE_SERVICE_ACCOUNT_PATH
    || path.join(__dirname, '..', 'firebase-service-account.json');
  if (fs.existsSync(p)) {
    try {
      return JSON.parse(fs.readFileSync(p, 'utf8'));
    } catch (e) {
      console.error('[FCM] Gagal membaca service account:', e.message);
    }
  }
  return null;
}

try {
  const creds = loadServiceAccount();
  if (creds) {
    if (!admin.apps.length) {
      admin.initializeApp({ credential: admin.credential.cert(creds) });
    }
    app = admin.app();
    enabled = true;
    console.log('[FCM] Firebase Admin siap — push notification aktif');
  } else {
    console.warn('[FCM] Kredensial tidak ditemukan — push notification NONAKTIF (lihat README_FCM.md)');
  }
} catch (e) {
  console.error('[FCM] Gagal inisialisasi Firebase Admin:', e.message);
}

module.exports = { admin, app, enabled };
