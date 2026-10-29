/// Normalisasi nilai akademik (kelas, angkatan, rombel).
///
/// Kenapa modul ini ada: data di database TIDAK SERAGAM. Hasil audit
/// menemukan satu kelas yang sama tersimpan dalam beberapa penulisan:
///
///   kelas  : "TKA" (8 siswa) vs "TK A" (12 siswa)
///   angkatan: "2024", "2025", "2025/2026", "2026/2027", dan kosong (8 siswa)
///   rombel : "A", "B", "sarjana", dan kosong (16 siswa)
///
/// Dulu setiap halaman membandingkan nilai mentah dengan `==`, sehingga
/// siswa berformat "TK A" tidak pernah muncul saat pengguna memilih "TKA".
/// Akibatnya nama siswa "hilang" dari daftar Naik Kelas, Penilaian,
/// Kirim Rapor PDF, dan Absensi.
///
/// Semua halaman WAJIB memakai fungsi di sini, bukan `==` mentah, supaya
/// perilakunya konsisten di seluruh aplikasi.
library;

/// Normalisasi nama kelas / rombel: "TK A", "tk-a", "TK  A" -> "TKA".
///
/// Spasi, tanda hubung, dan garis bawah dibuang; huruf disamakan ke kapital.
/// Nilai kosong/null menjadi string kosong.
String normClass(dynamic raw) {
  final s = (raw ?? '').toString().trim();
  if (s.isEmpty) return '';
  return s.replaceAll(RegExp(r'[\s\-_]'), '').toUpperCase();
}

/// Normalisasi angkatan: "2025/2026" -> "2025", "TA 2024/2025" -> "2024".
///
/// Mengambil 4 digit pertama yang ditemukan. Kalau tidak ada angka sama
/// sekali, nilai aslinya dikembalikan (di-trim) supaya label seperti
/// "(Belum diisi)" tetap bisa dibandingkan apa adanya.
String normBatch(dynamic raw) {
  final s = (raw ?? '').toString().trim();
  if (s.isEmpty) return '';
  final m = RegExp(r'\d{4}').firstMatch(s);
  return m != null ? m.group(0)! : s;
}

/// Apakah dua nilai kelas/rombel merujuk hal yang sama.
bool sameClass(dynamic a, dynamic b) {
  final x = normClass(a);
  final y = normClass(b);
  return x.isNotEmpty && x == y;
}

/// Apakah dua nilai angkatan merujuk tahun yang sama.
bool sameBatch(dynamic a, dynamic b) {
  final x = normBatch(a);
  final y = normBatch(b);
  return x.isNotEmpty && x == y;
}

/// Ambil nilai angkatan dari satu baris siswa.
///
/// Sebagian respons API memakai kolom `batch`, sebagian lagi `angkatan`.
String batchOf(dynamic student) {
  if (student is Map) {
    final v = student['batch'] ?? student['angkatan'];
    return (v ?? '').toString();
  }
  return '';
}

/// Label untuk angkatan yang belum diisi. Dipakai sebagai pilihan dropdown
/// agar siswa tanpa angkatan tetap bisa difilter dan diproses.
const String kNoBatchLabel = '(Belum diisi)';
