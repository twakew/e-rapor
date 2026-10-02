# Menjalankan Backend (Anti-Mati)

Backend **harus selalu jalan** supaya HP bisa login dan notifikasi realtime
masuk. Ada 3 cara, pilih salah satu.

---

## Cara 1 — PM2 (paling andal, auto-restart) ⭐

PM2 sudah terpasang & backend sudah berjalan di dalamnya.

```bash
pm2 list                 # lihat status (harus "online")
pm2 logs lapor-backend   # lihat log
pm2 restart lapor-backend
pm2 stop lapor-backend
```

Kalau backend crash, PM2 **menyalakannya ulang otomatis**.

### Supaya otomatis hidup saat Windows dinyalakan

1. Tekan **Win+R** → ketik `shell:startup` → Enter.
2. Klik kanan → **New → Shortcut**.
3. Isi path ini:
   ```
   C:\Users\Andre\AndroidStudioProjects\laporsekolaherapor\backend\jalankan-backend.vbs
   ```
4. Next → beri nama **Backend Lapor Sekolah** → Finish.

Mulai sekarang backend otomatis jalan tiap kali komputer menyala — **tanpa
jendela hitam** dan tanpa perlu buka terminal.

---

## Cara 2 — Klik dua kali `start-backend.bat`

Script ini menjalankan `node server.js` dan **otomatis menyalakannya ulang**
kalau berhenti (loop tiap 3 detik).

- **Jangan tutup** jendelanya selama aplikasi dipakai.
- Berhenti: `Ctrl+C` lalu jawab `Y`.

---

## Cara 3 — Manual (paling sederhana)

```bash
cd backend
node server.js
```

Jendela terminal **harus tetap terbuka**. Kalau ditutup, backend mati.

---

## Cek IP kalau HP tidak bisa login

Klik dua kali **`cek-ip.bat`**. Script akan menampilkan:

- IP LAN komputer saat ini
- IP yang tertulis di aplikasi

**Keduanya harus sama.** Kalau berbeda (IP berubah setelah router restart),
beri tahu asisten untuk memperbarui `lib/services/api_service.dart` lalu
build ulang APK.

---

## Ringkasan file

| File | Fungsi |
|---|---|
| `jalankan-backend.vbs` | Jalankan backend tanpa jendela (untuk Startup) |
| `pm2-resurrect.bat` | Dipanggil VBS: pastikan backend hidup di PM2 |
| `start-backend.bat` | Jalankan + auto-restart manual (loop) |
| `cek-ip.bat` | Tampilkan IP komputer vs IP di aplikasi |
