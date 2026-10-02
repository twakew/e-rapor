' ==========================================================
'  Jalankan backend Lapor Sekolah TANPA jendela hitam
' ==========================================================
'  File ini menjalankan pm2-resurrect.bat secara tersembunyi.
'  Salin (shortcut) file ini ke folder Startup Windows supaya
'  backend otomatis hidup tiap kali komputer dinyalakan:
'
'    1. Tekan Win+R, ketik:  shell:startup   lalu Enter
'    2. Klik kanan -> New -> Shortcut
'    3. Masukkan path file ini, klik Next, beri nama
'       "Backend Lapor Sekolah", lalu Finish.
'
'  Boleh juga diklik dua kali manual kapan saja.
' ==========================================================

Set fso = CreateObject("Scripting.FileSystemObject")
Set shell = CreateObject("WScript.Shell")
' Folder tempat file .vbs ini berada
scriptDir = fso.GetParentFolderName(WScript.ScriptFullName)
shell.Run """" & scriptDir & "\pm2-resurrect.bat""", 0, False
