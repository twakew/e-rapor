@echo off
REM ==========================================================
REM  Jalankan backend Lapor Sekolah dengan AUTO-RESTART
REM ==========================================================
REM  Kalau server mati/crash, script ini otomatis menyalakannya
REM  kembali setelah 3 detik. Biarkan jendela ini TERBUKA selama
REM  aplikasi dipakai di HP.
REM
REM  Cara pakai: klik dua kali file ini.
REM  Berhenti: tekan Ctrl+C lalu jawab Y.
REM ==========================================================

title Backend Lapor Sekolah (auto-restart)
cd /d "%~dp0"

:loop
echo.
echo ==========================================
echo  Menjalankan backend...  %date% %time%
echo ==========================================
node server.js

echo.
echo [%date% %time%] Server berhenti. Menyalakan ulang dalam 3 detik...
echo (Tekan Ctrl+C lalu Y untuk berhenti permanen)
timeout /t 3 /nobreak >nul
goto loop
