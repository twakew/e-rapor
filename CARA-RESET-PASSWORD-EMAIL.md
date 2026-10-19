# 📧 Cara Aktifkan Reset Kata Sandi Lewat Email

Fitur reset password **sudah selesai** (backend + UI). Tapi supaya email benar-benar
terkirim, server butuh **akun email pengirim (SMTP)**. Tanpa ini, tombol "Kirim Kode"
akan menjawab: *"Fitur email belum aktif di server."*

---

## 1. Pilih penyedia email

### Opsi A — Gmail (paling mudah, gratis)
1. Buka https://myaccount.google.com/security
2. Aktifkan **2-Step Verification** (wajib)
3. Buka https://myaccount.google.com/apppasswords
4. Buat **App Password** → pilih "Mail" → "Other" → beri nama `e-Rapor`
5. Google memberi **16 karakter** (mis. `abcd efgh ijkl mnop`) — simpan tanpa spasi

> ⚠️ Jangan pakai password Gmail biasa — harus **App Password**.

### Opsi B — Email sekolah (cPanel/Hostinger/Niagahoster)
Biasanya: `SMTP_HOST=mail.domainsekolah.sch.id`, `SMTP_PORT=465`, `SMTP_SECURE=true`.

---

## 2. Isi di `.env` server

Edit `/home/andre/lapor-backend/.env`, tambahkan:

```env
# --- Email untuk reset kata sandi ---
SMTP_HOST=smtp.gmail.com
SMTP_PORT=587
SMTP_SECURE=false
SMTP_USER=emailpengirim@gmail.com
SMTP_PASS=abcdefghijklmnop
MAIL_FROM="e-Rapor TK IT Al-Hanif <emailpengirim@gmail.com>"
```

Lalu restart:
```bash
export PATH=$HOME/.npm-global/bin:$PATH
pm2 restart lapor-backend --update-env
```

---

## 3. Tes

```bash
curl -s -X POST http://127.0.0.1:3000/auth/forgot-password \
  -H "Content-Type: application/json" \
  -d '{"email":"admin@sekolah.com"}'
```

Kalau berhasil: `{"message":"Jika email terdaftar, kode reset sudah dikirim..."}`
Cek inbox email `admin@sekolah.com` → ada kode 6 digit.

---

## 4. Alur di aplikasi

```
Halaman Login
   └─ "Lupa Kata Sandi?"
        ├─ LANGKAH 1: masukkan email → "Kirim Kode"
        └─ LANGKAH 2: masukkan kode 6 digit + kata sandi baru (2x)
             └─ "Simpan" → kata sandi berubah → login dengan sandi baru
```

---

## Keamanan yang sudah diterapkan

| Aturan | Nilai |
|---|---|
| Kode | 6 digit, dibuat dengan `crypto.randomInt` |
| Penyimpanan kode | **hash bcrypt** (bukan teks biasa) |
| Masa berlaku | 15 menit |
| Maks percobaan verifikasi | 5× per kode |
| Kode sekali pakai | ✅ hangus setelah dipakai |
| Permintaan ulang | maks 1× per 60 detik |
| Enumerasi email | ❌ jawaban selalu seragam |
| Akun belum terverifikasi | ❌ ditolak |
| Lockout login | di-reset otomatis setelah reset berhasil |

---

## Hasil uji otomatis (7/7 lulus)

```
OK  jawaban tidak membocorkan email terdaftar
OK  kode salah ditolak (sisa percobaan berkurang)
OK  password < 8 karakter ditolak
OK  reset berhasil
OK  kode tidak bisa dipakai 2×
OK  login dengan password baru berhasil
OK  kode disimpan sebagai hash bcrypt
```
