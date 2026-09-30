# Push Notification dengan Firebase Cloud Messaging (FCM)

Proyek ini **sudah tidak memakai OneSignal**. Push notification kini memakai
**Firebase Cloud Messaging (FCM)** — gratis, native Android, dan tanpa batas
perangkat.

---

## Ringkasan perubahan

| Sebelum (OneSignal) | Sesudah (FCM) |
|---|---|
| `onesignal_flutter` (Flutter) | `firebase_core` + `firebase_messaging` |
| `ONESIGNAL_APP_ID` / `ONESIGNAL_REST_API_KEY` | `google-services.json` + service account |
| Identitas user lewat OneSignal External ID | `device_tokens` (tabel DB) + `user_id` |
| Kirim notif via `api.onesignal.com` | Kirim notif via Firebase Admin SDK |
| `lib/config/env_config.dart` | (dihapus — tidak perlu lagi) |

**Tidak ada API key OneSignal di mana pun lagi.** ✅

---

## ⚠️ Yang perlu Anda lakukan (sekali saja)

Kode di sisi aplikasi & backend **sudah selesai**. Yang belum bisa saya
kerjakan otomatis adalah mengambil 2 file kredensial dari Firebase Console,
karena itu butuh akun Google Anda. Ikuti langkah ini:

### 1. Buat project Firebase

1. Buka <https://console.firebase.google.com>
2. **Add project** → beri nama (mis. `lapor-sekolah-erapor`) → buat.

### 2. Daftarkan aplikasi Android → dapat `google-services.json`

1. Di project Firebase, klik ikon **Android** (Add app).
2. **Android package name**: `com.alhanif.laporsekolaherapor` (harus persis).
3. Klik **Register app** → **Download `google-services.json`**.
4. Simpan file itu ke: **`android/app/google-services.json`**

### 3. Ambil service account → dapat `firebase-service-account.json`

1. Firebase Console → ⚙️ **Project settings** → tab **Service accounts**.
2. Klik **Generate new private key** → **Generate key** (unduh file `.json`).
3. Simpan file itu ke: **`backend/firebase-service-account.json`**
   (nama harus persis ini, atau atur `FIREBASE_SERVICE_ACCOUNT_PATH` di `.env`).

### 4. Build ulang & jalankan

```bash
# Flutter (HP fisik)
flutter build apk --debug
adb install -r build/app/outputs/flutter-apk/app-debug.apk

# Backend
cd backend && node server.js
```

Kalau kedua file sudah ada, saat aplikasi dibuka log akan menampilkan:

```
[FCM] Firebase Admin siap — push notification aktif      (backend)
FCM token tersimpan (perangkat terdaftar)                (Flutter)
```

---

## Cara kerja (singkat)

```
[App HP]  login  →  ambil FCM token  →  POST /api/device-tokens  →  [DB device_tokens]
[Backend] ada aktivitas (nilai baru, siswa baru, dll)
          →  POST /api/rpc/send-push-notification
          →  Firebase Admin SDK  →  [FCM]  →  [HP: notifikasi tampil]
```

- **Foreground** (app dibuka): notifikasi ditampilkan lewat channel lokal
  `lapor_sekolah_channel`.
- **Background / app tertutup**: Android menampilkan otomatis dari payload
  `notification`.
- **Diklik**: diarahkan ke halaman sesuai `data.screen`
  (`verifikasi` / `penilaian` / `absensi` / `dokumentasi`).
- **Token tidak valid** (app di-uninstall) otomatis dibersihkan dari DB.

---

## Kalau file kredensial belum ada

Aplikasi **tetap jalan normal** — fitur push saja yang nonaktif:

- Flutter: `initialize()` gagal aman, log `FCM nonaktif (Firebase belum dikonfigurasi)`.
- Backend: log `[FCM] Kredensial tidak ditemukan — push notification NONAKTIF`,
  dan endpoint push mengembalikan `{ skipped: true }` (bukan error 500).
- Build Gradle: plugin `google-services` hanya di-apply kalau file ada,
  jadi build tidak pernah gagal karena file ini belum dipasang.

---

## Mengetes tanpa menunggu event asli

Kirim notifikasi manual dari PC (butuh token login staf):

```bash
# 1. Login untuk dapat token
curl -s -X POST http://localhost:3000/auth/login \
  -H "Content-Type: application/json" \
  -d '{"email":"admin@sekolah.id","password":"<password>"}'

# 2. Kirim notifikasi ke semua perangkat terdaftar
curl -s -X POST http://localhost:3000/api/rpc/send-push-notification \
  -H "Authorization: Bearer <TOKEN>" \
  -H "Content-Type: application/json" \
  -d '{"title":"Tes","message":"Halo dari FCM","data":{"screen":"penilaian"}}'
```

---

## File yang terkait

| File | Peran |
|---|---|
| `lib/utils/push_notification_service.dart` | Layanan FCM di sisi Flutter |
| `lib/services/api_service.dart` | `saveDeviceToken()` / `removeDeviceToken()` |
| `backend/firebase.js` | Inisialisasi Firebase Admin SDK |
| `backend/routes/api.js` | Endpoint `/device-tokens` & `/rpc/send-push-notification` |
| `supabase/migrations/20260930100000_device_tokens_fcm.sql` | Tabel `device_tokens` |
| `android/app/build.gradle.kts` | Apply plugin google-services (kondisional) |
| `android/app/src/main/AndroidManifest.xml` | Izin POST_NOTIFICATIONS + channel default |
