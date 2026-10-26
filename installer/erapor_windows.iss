; =============================================================================
;  Inno Setup Script — e-Rapor TK IT Alhanif Ledeng (Windows)
; =============================================================================
;  Cara pakai:
;     "D:\Inno Setup 6\ISCC.exe" "D:\projek\laporsekolaherapor\installer\erapor_windows.iss"
;
;  Hasil: installer .exe tunggal (satu file), siap dibagikan ke guru/admin.
;  Installer ini membuat: folder aplikasi, shortcut Desktop, shortcut Start Menu,
;  entri "Programs and Features" (bisa di-uninstall), dan membawa uninstaller.
; =============================================================================

#define AppName        "e-Rapor TK IT Alhanif"
#define AppShortName   "e-Rapor Alhanif"
#define AppVersion     "1.0.0"
#define AppPublisher   "TK IT Alhanif Ledeng"
#define AppURL         "https://dbappscholl.dreandre.web.id"
#define AppExeName     "laporsekolaherapor.exe"

; Folder hasil `flutter build windows --release`
#define SourceDir      "D:\projek\laporsekolaherapor\build\windows\x64\runner\Release"
; Folder icon
#define IconFile       "D:\projek\laporsekolaherapor\windows\runner\resources\app_icon.ico"
; Folder keluaran installer
#define OutputDir      "D:\projek\laporsekolaherapor\installer\output"

[Setup]
; --- Identitas aplikasi ------------------------------------------------------
AppId={{8F3A2C71-4B9D-4E62-9A15-7C3D8E5B1F04}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#AppPublisher}
AppPublisherURL={#AppURL}
AppSupportURL={#AppURL}
AppUpdatesURL={#AppURL}
VersionInfoVersion={#AppVersion}
VersionInfoCompany={#AppPublisher}
VersionInfoDescription={#AppName} Setup
VersionInfoProductName={#AppName}
VersionInfoProductVersion={#AppVersion}

; --- Lokasi & nama file ------------------------------------------------------
DefaultDirName={autopf}\{#AppShortName}
DefaultGroupName={#AppShortName}
DisableProgramGroupPage=yes
OutputDir={#OutputDir}
OutputBaseFilename=ERapor_Alhanif_Setup_{#AppVersion}
SetupIconFile={#IconFile}
UninstallDisplayIcon={app}\{#AppExeName}
UninstallDisplayName={#AppName}

; --- Kompresi: LZMA2/ultra64 = file installer jauh lebih kecil ---------------
Compression=lzma2/ultra64
SolidCompression=yes
LZMAUseSeparateProcess=yes

; --- Tampilan ----------------------------------------------------------------
WizardStyle=modern
WizardSizePercent=110
ShowLanguageDialog=no

; --- Hak akses: install untuk semua user (butuh admin) -----------------------
PrivilegesRequired=admin
PrivilegesRequiredOverridesAllowed=dialog
; Catatan: semua ikon dipasang di area publik (autopf/autodesktop/group),
; tidak ada penulisan ke folder per-user, jadi aman dijalankan sebagai admin.

; --- Kompatibilitas ----------------------------------------------------------
MinVersion=10.0
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

; --- Lain-lain ---------------------------------------------------------------
AllowNoIcons=yes
CloseApplications=yes
RestartApplications=no
SetupLogging=yes
DisableWelcomePage=no
DisableDirPage=no

[Languages]
Name: "id"; MessagesFile: "compiler:Languages\Indonesian.isl"
Name: "en"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Buat ikon di &Desktop"; GroupDescription: "Ikon tambahan:"; Flags: checkedonce
; (quicklaunchicon dihapus: Quick Launch sudah tidak ada di Windows 10/11)

[Files]
; Seluruh isi folder Release Flutter (exe + DLL + data\)
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
; Start Menu
Name: "{group}\{#AppShortName}"; Filename: "{app}\{#AppExeName}"; IconFilename: "{app}\{#AppExeName}"
Name: "{group}\Uninstall {#AppShortName}"; Filename: "{uninstallexe}"
; Desktop
Name: "{autodesktop}\{#AppShortName}"; Filename: "{app}\{#AppExeName}"; IconFilename: "{app}\{#AppExeName}"; Tasks: desktopicon
; (ikon Quick Launch tidak dibuat: fitur ini sudah usang di Windows 10/11)

[Run]
; Jalankan aplikasi setelah selesai install
Filename: "{app}\{#AppExeName}"; Description: "Jalankan {#AppShortName} sekarang"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
; Bersihkan file sisa yang dibuat aplikasi saat runtime
Type: filesandordirs; Name: "{app}\data\flutter_assets"
Type: files; Name: "{app}\*.log"

[Code]
// -----------------------------------------------------------------------------
// Pastikan aplikasi lama ditutup sebelum menimpa file (kalau update).
// Tanpa ini, Windows bisa menolak menimpa .exe yang sedang berjalan.
// -----------------------------------------------------------------------------
function InitializeSetup(): Boolean;
var
  ResultCode: Integer;
begin
  Result := True;
  if Exec('taskkill.exe', '/F /IM {#AppExeName} /T', '', SW_HIDE,
          ewWaitUntilTerminated, ResultCode) then
  begin
    // 0 = berhasil membunuh, 128 = tidak ada proses (normal)
    Sleep(800);
  end;
end;

// -----------------------------------------------------------------------------
// Hentikan proses lama juga saat uninstall, supaya file tidak terkunci.
// -----------------------------------------------------------------------------
function InitializeUninstall(): Boolean;
var
  ResultCode: Integer;
begin
  Result := True;
  Exec('taskkill.exe', '/F /IM {#AppExeName} /T', '', SW_HIDE,
       ewWaitUntilTerminated, ResultCode);
  Sleep(500);
end;
