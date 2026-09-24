# Lapor Sekola e-Rapor (TK IT AL-HANIF LEDENG)

Sistem Informasi Manajemen Sekolah dan E-Rapor berbasis Flutter untuk **TK IT AL-HANIF LEDENG**. Aplikasi ini memudahkan administrasi data siswa, guru, absensi, hingga penilaian rapor secara digital dan terintegrasi.

## 🚀 Fitur Utama

- **📊 Dashboard Interaktif**: Visualisasi statistik sekolah (total siswa, guru, dokumentasi) secara real-time.
- **👥 Manajemen Data Siswa**: Informasi lengkap siswa — NIS, kelas, angkatan, data orang tua, status aktif.
- **👨‍🏫 Manajemen Data Guru**: Administrasi data tenaga pendidik.
- **📝 Sistem Penilaian (E-Rapor)**: Pencatatan nilai per kelas & semester, plus cetak rapor PDF.
- **📅 Absensi Digital**: Presensi harian siswa, termasuk scan QR Code.
- **🎓 Data Angkatan**: Pengelompokan siswa berdasarkan tahun masuk/angkatan.
- **🏫 Profil Sekolah**: Data resmi sekolah (NPSN, akreditasi, kurikulum, kontak).
- **📸 Dokumentasi**: Galeri kegiatan sekolah (foto/video).
- **🔐 Autentikasi & Role**: Login guru/admin (email) dan siswa (NIS) dengan pembagian peran (Super Admin, Admin, Guru, User/Siswa), dilengkapi lockout anti brute-force.
- **🔔 Push Notifications**: Pengumuman real-time via OneSignal.

## 🛠️ Teknologi yang Digunakan

- **Frontend**: [Flutter](https://flutter.dev/) (Android, iOS, Windows Desktop, Web)
- **Backend**: [Express](https://expressjs.com/) + [PostgreSQL](https://www.postgresql.org/) — REST API di folder `backend/`, dipanggil klien lewat `lib/services/api_service.dart`
- **Skema DB**: SQL di `supabase/migrations/` (Postgres murni; klien **tidak** memakai Supabase SDK)
- **Notifications**: [OneSignal](https://onesignal.com/)
- **Localization**: [intl](https://pub.dev/packages/intl)

## 📱 Tampilan Platform

- **Mobile**: Antarmuka responsif dengan navigasi bawah (Bottom Navigation).
- **Desktop/Web**: Sidebar navigasi untuk layar lebar.
- Mendukung **mode gelap** (mengikuti tema OS).

## ⚙️ Persiapan Pengembangan

1. Pastikan Flutter SDK sudah terinstal.
2. Jalankan `flutter pub get`.
3. Jalankan backend:
   ```bash
   cd backend
   cp .env.example .env   # lalu isi kredensial DB, JWT_SECRET, OneSignal
   npm install
   node migrate.js        # buat DB + jalankan skema
   node server.js         # API di http://localhost:3000
   ```
4. Arahkan klien ke backend. Base URL otomatis menyesuaikan platform
   (desktop → `localhost`, Android emulator → `10.0.2.2`, HP fisik → IP lokal),
   atau override tanpa edit kode:
   ```bash
   flutter run --dart-define=API_BASE_URL=https://api.contoh.com
   ```

## 🔑 Login Default (demo)

| Peran | Identifier | Kata sandi |
|-------|------------|------------|
| Admin | `admin@sekolah.id` | lihat seed `backend`/migrasi |
| Guru  | `guru@sekolah.id`  | lihat seed `backend`/migrasi |
| Siswa | NIS (mis. `1001`)  | NIS-nya sendiri (mis. `1001`) |

> Siswa login dengan NIS sebagai identifier **dan** kata sandi default (bisa
> diganti lewat kolom `students.password_hash`).

## 📦 Rilis

**Android**: buat keystore, salin `android/key.properties.example` →
`android/key.properties`, isi kredensial, lalu:
```bash
flutter build apk --release
# atau App Bundle untuk Play Store:
flutter build appbundle --release
```

**Windows**: `flutter build windows` lalu kompilasi `windows_installer.iss`
dengan Inno Setup.

---

© 2025 TK IT AL-HANIF LEDENG. All rights reserved.
