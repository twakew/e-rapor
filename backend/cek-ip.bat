@echo off
REM ==========================================================
REM  Cek IP LAN komputer + samakan dengan yang dipakai aplikasi
REM ==========================================================
REM  Aplikasi Flutter di HP harus memakai IP LAN komputer yang
REM  SAMA. Kalau IP berubah (router restart / ganti WiFi), login
REM  di HP akan gagal "No route to host". Script ini menunjukkan
REM  IP komputer saat ini dan IP yang tertulis di aplikasi.
REM
REM  Cara pakai: klik dua kali file ini.
REM ==========================================================

title Cek IP Backend
cd /d "%~dp0.."

echo.
echo ==========================================================
echo   IP LAN KOMPUTER SAAT INI
echo ==========================================================
for /f "tokens=2 delims=:" %%a in ('ipconfig ^| findstr /c:"IPv4 Address"') do (
    echo    %%a
)

echo.
echo ==========================================================
echo   IP YANG TERTULIS DI APLIKASI (lib/services/api_service.dart)
echo ==========================================================
findstr /c:"return 'http://" "lib\services\api_service.dart"

echo.
echo ==========================================================
echo   CATATAN
echo ==========================================================
echo   Kedua IP di atas HARUS SAMA supaya HP bisa login.
echo   Kalau berbeda, beri tahu asisten untuk memperbaruinya.
echo.
pause
