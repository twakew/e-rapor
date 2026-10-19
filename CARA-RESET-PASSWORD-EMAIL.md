# 📧 Reset Kata Sandi Lewat LINK Email

Fitur reset password memakai **tautan (link)** yang dikirim ke email — bukan kode 6 digit.
Alurnya seperti aplikasi modern: klik tautan → atur kata sandi baru di halaman web → selesai.

---

## Alur di aplikasi

```
Halaman Login
   └─ "Lupa Kata Sandi?"
        └─ LANGKAH 1: masukkan email → [Kirim Tautan]
             └─ Email masuk berisi tombol "Atur Kata Sandi Baru"
                  └─ Klik tautan → halaman web terbuka
                       └─ Isi kata sandi baru 2× → [Simpan]
                            └─ Berhasil → login dengan sandi baru
```

Contoh link di email:
```
https://dbappscholl.dreandre.web.id/auth/reset-password?token=<64 karakter>
```

---

## ⚙️ Aktivasi (sekali saja)

Email butuh akun pengirim (SMTP). **Buka halaman setup** — sudah ada form
dengan pilihan penyedia:

```
https://dbappscholl.dreandre.web.id/setup-email?key=<SETUP_KEY>
```

Kunci ada di file `/home/andre/lapor-backend/.setup_key` (chmod 600).

### Pilihan penyedia

| Penyedia | Gratis | Butuh verifikasi 2 langkah? | Cara dapat kredensial |
|---|---|---|---|
| **Brevo** ⭐ | 300 email/hari | ❌ tidak | brevo.com → SMTP & API → SMTP Key |
| **Resend** | 100 email/hari | ❌ tidak | resend.com → API Keys (user: `resend`) |
| **SendGrid** | 100 email/hari | ❌ tidak | sendgrid.com → API Keys (user: `apikey`) |
| **MailerSend** | 3000/bulan | ❌ tidak | mailersend.com → Domains → SMTP |
| **Gmail** | 500 email/hari | ✅ **ya** | myaccount.google.com/apppasswords |
| **Email sekolah** | tergantung hosting | ❌ tidak | dari cPanel hosting |

Halaman setup akan **menguji login SMTP lebih dulu** — kalau kredensial salah,
langsung ditolak dan tidak disimpan.

---

## 🔒 Keamanan

| Aturan | Nilai |
|---|---|
| Token | 32 byte acak (`crypto.randomBytes`) |
| Penyimpanan token | **hash bcrypt** (bukan teks biasa) |
| Masa berlaku | 15 menit |
| Sekali pakai | ✅ hangus setelah dipakai |
| Maks percobaan | 5× per token |
| Permintaan ulang | maks 1× per 60 detik |
| Anti-enumerasi email | ❌ jawaban selalu seragam |
| Akun belum terverifikasi | ❌ ditolak |
| Lockout login | auto-reset setelah reset berhasil |
| Konfigurasi SMTP | DB `app_settings` + `.env` (chmod 600), di-gitignore |

---

## Hasil uji otomatis (12/12 lulus)

```
OK  halaman reset terbuka dengan token valid
OK  form punya 2 kolom kata sandi
OK  token tersimpan di form
OK  token ngawur ditolak (400)
OK  tanpa token ditolak (400)
OK  password < 8 karakter ditolak
OK  konfirmasi kata sandi beda ditolak
OK  reset berhasil
OK  token tidak bisa dipakai 2×
OK  login dengan password baru berhasil
OK  token disimpan sebagai hash bcrypt
OK  anti-enumerasi email
```

---

## Endpoint

| Method | Path | Fungsi |
|---|---|---|
| POST | `/auth/forgot-password` | kirim link reset ke email |
| GET | `/auth/reset-password?token=...` | halaman form kata sandi baru |
| POST | `/auth/reset-password-form` | proses dari form (browser) |
| POST | `/auth/reset-password` | proses versi JSON (API) |
| GET | `/setup-email?key=...` | halaman aktivasi SMTP |
| POST | `/setup-email/save` | simpan + uji kredensial |
| POST | `/setup-email/test` | kirim email percobaan |

---

## Catatan teknis

- `APP_BASE_URL` di `.env` menentukan domain di dalam link email
  (default: `https://dbappscholl.dreandre.web.id`).
- Konfigurasi SMTP dari DB dipakai lebih dulu daripada `.env`, dengan cache
  15 detik — jadi mengubah pengaturan **tidak perlu restart** server.
- Tabel `password_resets` dibuat otomatis saat server start.
- **Penting:** pada query `UPDATE users SET password_hash = $1 WHERE lower(email) = lower($2)`,
  urutan parameter harus `[hash, email]`. Kalau tertukar, kolom `password_hash`
  akan berisi teks email dan login selalu gagal (401).
