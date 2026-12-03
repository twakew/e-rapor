# Cara merilis pembaruan (auto-update)

Aplikasi memeriksa `GET /app/version` **setiap kali dashboard dibuka**, lalu
menampilkan dialog "Versi baru tersedia" bila versinya lebih tinggi. Pengguna
juga bisa memeriksa manual: **Pengaturan → Aplikasi → Cek pembaruan**.

## Langkah rilis versi baru

1. Naikkan versi di `pubspec.yaml`, mis. `version: 1.0.1+2`
   (angka setelah `+` = build; harus naik juga supaya terdeteksi).
2. Bangun artefak (dari root repo, TMP/TEMP harus valid di Windows):
   ```
   flutter build apk --release --dart-define=API_BASE_URL=https://dbappscholl.dreandre.web.id
   set CMAKE_POLICY_VERSION_MINIMUM=3.5    # wajib utk firebase_core di Windows
   flutter build windows --release --dart-define=API_BASE_URL=https://dbappscholl.dreandre.web.id
   "D:/Inno Setup 6/ISCC.exe" windows_installer.iss
   ```
   Hasil installer: `build/windows/installer/laporsekolaherapor_installer.exe`
   — GANTI NAMA ke `ERapor_Alhanif_Setup_<versi>.exe` sebelum diunggah.
   Naikkan juga `#define MyAppVersion` di `windows_installer.iss`.
3. Beri nama file memakai versi, lalu unggah ke server:
   ```
   scp ERapor_Alhanif_v1.0.1.apk ERapor_Alhanif_Setup_1.0.1.exe \
       andre@100.67.171.115:~/lapor-backend/updates/
   ```
4. Ubah `~/lapor-backend/updates/version.json` (tanpa restart backend —
   file dibaca tiap permintaan):
   ```json
   {
     "version": "1.0.1",
     "build": 2,
     "notes": "Perbaikan absensi dan tombol cetak rapor.",
     "android_url": "https://dbappscholl.dreandre.web.id/updates/ERapor_Alhanif_v1.0.1.apk",
     "windows_url": "https://dbappscholl.dreandre.web.id/updates/ERapor_Alhanif_Setup_1.0.1.exe",
     "mandatory": false
   }
   ```
5. Cek: `curl -s https://dbappscholl.dreandre.web.id/app/version`

`mandatory: true` = dialog tidak bisa ditutup (tanpa tombol "Nanti"), untuk
pembaruan wajib.

## Catatan

- Endpoint `/app/version` dan `/updates/*` **tanpa token** — berkas di sini
  hanya installer/APK. Jangan pernah menaruh berkas berisi data siswa di
  `backend/updates/` (folder `uploads/` tetap wajib token).
- Windows: app mengunduh installer ke folder sementara, menjalankannya, lalu
  meminta pengguna menutup aplikasi supaya berkas bisa diganti.
- Android: APK dibuka lewat browser; browser yang mengunduh & memasang
  (app tidak butuh izin REQUEST_INSTALL_PACKAGES).
- Fitur ini baru ada di build yang memuat `lib/services/update_service.dart`.
  Perangkat yang masih memakai build lama harus dipasang manual **sekali**;
  setelah itu pembaruan berikutnya otomatis.
