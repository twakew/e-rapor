import 'package:flutter_test/flutter_test.dart';
import 'package:laporsekolaherapor/utils/academic_normalize.dart';

/// Tes untuk normalisasi nilai akademik.
///
/// Latar belakang: data nyata di database tidak seragam —
/// `class` berisi "TKA" dan "TK A", `batch` berisi "2025" dan "2025/2026".
/// Dulu perbandingan `==` mentah membuat siswa tidak muncul di daftar
/// (bug "nama siswa hilang" di Naik Kelas, Penilaian, Rapor PDF, Absensi).
void main() {
  group('normClass', () {
    test('spasi & tanda hubung diabaikan', () {
      expect(normClass('TKA'), 'TKA');
      expect(normClass('TK A'), 'TKA');
      expect(normClass('tk a'), 'TKA');
      expect(normClass('tk-a'), 'TKA');
      expect(normClass('TK  A'), 'TKA');
      expect(normClass(' TK_A '), 'TKA');
    });

    test('nilai kosong menjadi string kosong', () {
      expect(normClass(null), '');
      expect(normClass(''), '');
      expect(normClass('   '), '');
    });

    test('rombel juga dinormalisasi', () {
      expect(normClass('A'), 'A');
      expect(normClass('a'), 'A');
      expect(normClass('sarjana'), 'SARJANA');
    });
  });

  group('normBatch', () {
    test('tahun ajaran panjang diambil 4 digit pertama', () {
      expect(normBatch('2025'), '2025');
      expect(normBatch('2025/2026'), '2025');
      expect(normBatch('2026/2027'), '2026');
      expect(normBatch('TA 2024/2025'), '2024');
    });

    test('nilai kosong menjadi string kosong', () {
      expect(normBatch(null), '');
      expect(normBatch(''), '');
    });

    test('label non-angka dipertahankan', () {
      expect(normBatch(kNoBatchLabel), kNoBatchLabel);
    });
  });

  group('sameClass', () {
    test('penulisan berbeda dianggap sama', () {
      expect(sameClass('TK A', 'TKA'), isTrue);
      expect(sameClass('TKA', 'tk a'), isTrue);
      expect(sameClass('TKB', 'TK B'), isTrue);
    });

    test('kelas berbeda tetap berbeda', () {
      expect(sameClass('TKA', 'TKB'), isFalse);
    });

    test('kosong tidak pernah cocok (mencegah semua siswa ikut)', () {
      expect(sameClass('', ''), isFalse);
      expect(sameClass(null, 'TKA'), isFalse);
      expect(sameClass('TKA', null), isFalse);
    });
  });

  group('sameBatch', () {
    test('tahun ajaran sama dianggap sama', () {
      expect(sameBatch('2025', '2025/2026'), isTrue);
      expect(sameBatch('2025/2026', '2025'), isTrue);
      expect(sameBatch('2026/2027', '2026'), isTrue);
    });

    test('tahun berbeda tetap berbeda', () {
      expect(sameBatch('2024', '2025'), isFalse);
    });

    test('kosong tidak pernah cocok', () {
      expect(sameBatch('', ''), isFalse);
      expect(sameBatch(null, '2025'), isFalse);
    });
  });

  group('batchOf', () {
    test('membaca kolom batch', () {
      expect(batchOf({'batch': '2025'}), '2025');
    });

    test('fallback ke kolom angkatan', () {
      expect(batchOf({'angkatan': '2024'}), '2024');
    });

    test('batch diutamakan di atas angkatan', () {
      expect(batchOf({'batch': '2025', 'angkatan': '2024'}), '2025');
    });

    test('null/kosong aman', () {
      expect(batchOf({}), '');
      expect(batchOf({'batch': null}), '');
      expect(batchOf(null), '');
    });
  });

  group('regresi: kasus data nyata sekolah', () {
    test('siswa "TK A" batch "2025/2026" muncul saat filter TKA/2025', () {
      final siswa = {'class': 'TK A', 'batch': '2025/2026', 'rombel': ''};
      expect(sameClass(siswa['class'], 'TKA'), isTrue);
      expect(sameBatch(siswa['batch'], '2025'), isTrue);
    });

    test('siswa "TKA" batch "2024" TIDAK muncul saat filter TKA/2025', () {
      final siswa = {'class': 'TKA', 'batch': '2024'};
      expect(sameClass(siswa['class'], 'TKA'), isTrue);
      expect(sameBatch(siswa['batch'], '2025'), isFalse);
    });

    test('siswa tanpa angkatan tidak ikut filter tahun mana pun', () {
      final siswa = {'class': 'TKA', 'batch': ''};
      expect(sameBatch(siswa['batch'], '2025'), isFalse);
      expect(sameBatch(siswa['batch'], '2024'), isFalse);
    });
  });
}
