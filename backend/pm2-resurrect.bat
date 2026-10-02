@echo off
REM ==========================================================
REM  Hidupkan kembali backend Lapor Sekolah (via PM2)
REM ==========================================================
REM  Dipakai otomatis oleh Windows saat logon (lihat
REM  "PM2 Lapor Sekolah.vbs" di folder Startup), dan boleh juga
REM  diklik manual kapan saja.
REM
REM  Aman dijalankan berkali-kali: kalau backend sudah jalan,
REM  PM2 tidak membuat duplikat.
REM ==========================================================

REM Sembunyikan jendela (dijalankan lewat VBS, jadi tak ada popup)
cd /d "%~dp0"

REM Kalau PM2 belum punya proses bernama lapor-backend, buat baru.
pm2 describe lapor-backend >nul 2>&1
if errorlevel 1 (
    pm2 start server.js --name lapor-backend
) else (
    pm2 restart lapor-backend
)
pm2 save >nul 2>&1
