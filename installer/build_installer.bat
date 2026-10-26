@echo off
REM ===========================================================================
REM  Build installer Windows (.exe) untuk e-Rapor TK IT Alhanif Ledeng
REM ===========================================================================
REM  Jalankan file ini setiap kali mau bikin installer baru.
REM  Hasil: installer\output\ERapor_Alhanif_Setup_<versi>.exe
REM
REM  Prasyarat: Flutter SDK + Inno Setup 6 sudah terpasang.
REM ===========================================================================

setlocal
set FLUTTER=C:\flutter_windows_3.32.2-stable\flutter\bin\flutter.bat
set ISCC=D:\Inno Setup 6\ISCC.exe
set PROJ=%~dp0..
set API=https://dbappscholl.dreandre.web.id

echo.
echo [1/3] Build aplikasi Windows (release)...
echo.
cd /d "%PROJ%"
set TMP=C:\TempBuild
set TEMP=C:\TempBuild
set JAVA_TOOL_OPTIONS=
set _JAVA_OPTIONS=
call "%FLUTTER%" build windows --release --dart-define=API_BASE_URL=%API%
if errorlevel 1 (
  echo.
  echo GAGAL: build aplikasi Windows gagal.
  pause
  exit /b 1
)

echo.
echo [2/3] Buat installer dengan Inno Setup...
echo.
"%ISCC%" "%PROJ%\installer\erapor_windows.iss"
if errorlevel 1 (
  echo.
  echo GAGAL: pembuatan installer gagal.
  pause
  exit /b 1
)

echo.
echo [3/3] Selesai.
echo.
echo Installer ada di: %PROJ%\installer\output\
dir /b "%PROJ%\installer\output\*.exe"
echo.
pause
