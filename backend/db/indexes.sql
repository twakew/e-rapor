-- Index untuk query yang paling sering dipanggil backend.
--
-- Kenapa perlu: GET /api/:table selalu `ORDER BY created_at DESC`, dan banyak
-- filter memakai `"class"`, `batch`, `student_id`. Tanpa index, Postgres
-- melakukan sequential scan + sort untuk setiap request — jadi cache hanya
-- menunda masalah, bukan menghilangkannya.
--
-- Semua memakai IF NOT EXISTS supaya aman dijalankan berulang kali.
-- Jalankan: psql -U postgres -d <DB_NAME> -f db/indexes.sql

BEGIN;

-- Daftar siswa/guru/kelas selalu diurutkan created_at DESC.
CREATE INDEX IF NOT EXISTS idx_students_created_at ON students (created_at DESC);
CREATE INDEX IF NOT EXISTS idx_teachers_created_at ON teachers (created_at DESC);
CREATE INDEX IF NOT EXISTS idx_classes_created_at  ON classes  (created_at DESC);
CREATE INDEX IF NOT EXISTS idx_announcements_created_at ON announcements (created_at DESC);
CREATE INDEX IF NOT EXISTS idx_documentation_created_at ON documentation (created_at DESC);
CREATE INDEX IF NOT EXISTS idx_profiles_created_at ON profiles (created_at DESC);

-- Filter & pengurutan yang dipakai di rpc/naik_kelas, get_angkatan_all,
-- get_my_classmates, get_my_batch.
CREATE INDEX IF NOT EXISTS idx_students_class       ON students ("class", rombel);
CREATE INDEX IF NOT EXISTS idx_students_batch_class ON students (batch, "class", rombel);
CREATE INDEX IF NOT EXISTS idx_students_status      ON students (status);

-- Pencarian/penamaan.
CREATE INDEX IF NOT EXISTS idx_teachers_name ON teachers (name);

-- Absensi & nilai: per siswa, urut tanggal terbaru.
CREATE INDEX IF NOT EXISTS idx_attendance_student_date ON attendance (student_id, date DESC);
CREATE INDEX IF NOT EXISTS idx_assessments_student     ON assessments (student_id);

-- Profil akun: dipakai LEFT JOIN users di get_my_account_profile & list_staff_accounts.
CREATE INDEX IF NOT EXISTS idx_users_email ON users (email);

COMMIT;
