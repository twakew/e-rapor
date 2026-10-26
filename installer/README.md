# Installer Windows — e-Rapor TK IT Alhanif Ledeng

Folder ini berisi skrip untuk membuat **installer `.exe`** (satu file, bisa
diklik dua kali) dari aplikasi Flutter Windows.

## File di sini

| File | Fungsi |
|---|---|
| `erapor_windows.iss` | Skrip Inno Setup — pengaturan installer |
| `build_installer.bat` | Build otomatis: Flutter → Inno Setup → installer `.exe` |
| `output/` | Hasil installer (`ERapor_Alhanif_Setup_1.0.0.exe`) |

## Cara membuat installer baru

Klik dua kali **`build_installer.bat`**, tunggu ±2 menit. Installer baru muncul
di folder `output/`.

Atau lewat terminal:

```bat
"D:\Inno Setup 6\ISCC.exe" "installer\erapor_windows.iss"
```

## Cara mengubah versi

Edit baris ini di `erapor_windows.iss`:

```
#define AppVersion     "1.0.0"
```

Ganti jadi versi baru (mis. `"1.1.0"`), lalu build ulang. Nama file installer
otomatis ikut berubah.

## Yang dibuat installer

- Folder aplikasi di `C:\Program Files\e-Rapor Alhanif\`
- Shortcut **Desktop** dan **Start Menu**
- Entri di **Programs and Features** (bisa di-uninstall normal)
- Uninstaller otomatis (`unins000.exe`)
- Menutup aplikasi lama sebelum menimpa file (supaya update lancar)

## Catatan

- Installer butuh **hak admin** (menulis ke Program Files).
- Kompresi `lzma2/ultra64` mengecilkan 97.9 MB → **30.3 MB**.
- Bahasa installer: **Indonesia** (bisa pilih Inggris juga).
- Kalau compile error `Indonesian.isl not found`, unduh dari:
  `https://raw.githubusercontent.com/jrsoftware/issrc/main/Files/Languages/Unofficial/Indonesian.isl`
  lalu taruh di `D:\Inno Setup 6\Languages\`.
