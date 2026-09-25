-- Tabel pengumuman sekolah (fitur baru: halaman Pengumuman ala vibe coding)
CREATE TABLE IF NOT EXISTS public.announcements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  title text NOT NULL,
  body text,
  category text NOT NULL DEFAULT 'Info',
  is_pinned boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  created_by uuid
);

CREATE INDEX IF NOT EXISTS idx_announcements_created ON public.announcements (created_at DESC);
CREATE INDEX IF NOT EXISTS idx_announcements_pinned ON public.announcements (is_pinned DESC, created_at DESC);

-- RLS: semua pengguna terautentikasi boleh baca; staf boleh tulis.
ALTER TABLE public.announcements ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "announcements_read_all" ON public.announcements;
CREATE POLICY "announcements_read_all" ON public.announcements FOR SELECT USING (true);

DROP POLICY IF EXISTS "announcements_staff_ins" ON public.announcements;
CREATE POLICY "announcements_staff_ins" ON public.announcements FOR INSERT WITH CHECK (public.is_staff());

DROP POLICY IF EXISTS "announcements_staff_upd" ON public.announcements;
CREATE POLICY "announcements_staff_upd" ON public.announcements FOR UPDATE USING (public.is_staff()) WITH CHECK (public.is_staff());

DROP POLICY IF EXISTS "announcements_staff_del" ON public.announcements;
CREATE POLICY "announcements_staff_del" ON public.announcements FOR DELETE USING (public.is_staff());

-- Seed 3 pengumuman contoh (hanya jika tabel kosong).
INSERT INTO public.announcements (title, body, category, is_pinned)
SELECT 'Rapat Wali Murid', 'Akan diadakan rapat wali murid pada hari Sabtu pukul 09:00 WIB. Mohon kehadiran seluruh orang tua/wali.', 'Umum', true
WHERE NOT EXISTS (SELECT 1 FROM public.announcements);

INSERT INTO public.announcements (title, body, category)
SELECT 'Jadwal Piket Guru', 'Jadwal piket guru terbaru dapat dilihat pada menu Dokumentasi Sekolah. Mohon dicek dan dijalankan sesuai jadwal.', 'Info'
WHERE (SELECT count(*) FROM public.announcements) < 2;

INSERT INTO public.announcements (title, body, category)
SELECT 'Batas Input Nilai', 'Batas akhir input nilai semester adalah tanggal 20 Desember 2024. Mohon guru segera melengkapi penilaian.', 'Penting'
WHERE (SELECT count(*) FROM public.announcements) < 3;
