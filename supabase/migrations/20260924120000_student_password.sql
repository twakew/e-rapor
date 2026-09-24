-- Login siswa (NIS) mandiri.
-- Menambah kolom kata sandi siswa. NULL = fallback ke NIS (perilaku lama),
-- sehingga tidak ada siswa yang terkunci saat upgrade.
-- Dipakai oleh backend Express: POST /auth/student-login.

ALTER TABLE public.students
  ADD COLUMN IF NOT EXISTS password_hash text;

COMMENT ON COLUMN public.students.password_hash IS
  'Bcrypt hash kata sandi siswa. NULL = login pakai NIS (default lama).';
