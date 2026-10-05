-- Publikasi rapor terpisah dari tanggal rapor (report_date).
--
-- LATAR BELAKANG (permintaan user):
--   Nilai rapor yang DIISI GURU tidak boleh langsung terlihat oleh siswa.
--   Guru punya tombol "KIRIM RAPOR KE USER" di halaman E-Rapor PDF; nilainya
--   baru muncul di akun siswa SETELAH tombol itu ditekan. Tanggal publikasi
--   (published_at) sengaja DIPISAH dari report_date supaya tanggal di kertas
--   rapor tetap sesuai jadwal pembagian, walau rapor dipublikasikan di hari lain.
--
--   is_published = false -> DRAFT (hanya guru/admin yang lihat)
--   is_published = true  -> sudah dibagikan (siswa bisa lihat), published_at diisi

ALTER TABLE assessments
  ADD COLUMN IF NOT EXISTS published_at timestamp with time zone;

-- Backfill: rapor yang sudah pernah dipublikasikan (data lama) diberi
-- published_at agar tidak NULL.
UPDATE assessments
   SET published_at = COALESCE(report_date, created_at)
 WHERE is_published = true
   AND published_at IS NULL;

-- Index kecil untuk mempercepat RPC get_my_rapor (filter is_published).
CREATE INDEX IF NOT EXISTS idx_assessments_student_published
  ON assessments (student_id, is_published);
