import 'package:flutter_test/flutter_test.dart';
import 'package:laporsekolaherapor/utils/excel_helper.dart';

void main() {
  group('Import Excel — deteksi kolom otomatis', () {
    test('urutan kolom ACAK tetap masuk ke field yang benar', () {
      // Judul sengaja diacak total: Nama Ayah di depan, NIS di belakang, dll.
      final table = <List<String>>[
        ['Nama Ayah', 'Nama Lengkap', 'NIK', 'Jenis Kelamin', 'Kelas', 'NIS', 'Nama Ibu'],
        ['Budi', 'Ahmad Zaki', '3201234567890002', 'L', 'TK A', '2024001', 'Siti'],
      ];
      final r = ExcelHelper.parseStudentsTable(table);
      expect(r.length, 1);
      expect(r[0]['name'], 'Ahmad Zaki');
      expect(r[0]['nis'], '2024001');
      expect(r[0]['nik'], '3201234567890002');
      expect(r[0]['gender'], 'L');
      expect(r[0]['class'], 'TK A');
      expect(r[0]['father_name'], 'Budi');
      expect(r[0]['mother_name'], 'Siti');
    });

    test('judul kolom dengan keterangan dalam kurung tetap dikenali', () {
      final table = <List<String>>[
        ['NIS (wajib)', 'Nama Lengkap', 'Jenis Kelamin (L/P)', 'Kelas (TK A / TK B)'],
        ['1001', 'Siti Aminah', 'Perempuan', 'TK B'],
      ];
      final r = ExcelHelper.parseStudentsTable(table);
      expect(r.length, 1);
      expect(r[0]['name'], 'Siti Aminah');
      expect(r[0]['gender'], 'P'); // "Perempuan" -> P
      expect(r[0]['class'], 'TK B');
    });

    test('nama kolom beda gaya (spasi/huruf besar/kecil) tetap terbaca', () {
      final table = <List<String>>[
        ['nomor induk siswa', 'NAMA SISWA', 'NIK', 'TEMPAT LAHIR'],
        ['2002', 'Bilal', '3201111111111111', 'Bandung'],
      ];
      final r = ExcelHelper.parseStudentsTable(table);
      expect(r[0]['nis'], '2002');
      expect(r[0]['name'], 'Bilal');
      expect(r[0]['nik'], '3201111111111111');
      expect(r[0]['birth_place'], 'Bandung');
    });

    test('baris judul tidak harus di baris pertama', () {
      final table = <List<String>>[
        ['LAPORAN DATA SISWA', '', ''],   // judul laporan
        ['NIS', 'Nama Lengkap', 'Kelas'],
        ['3003', 'Calista', 'TK A'],
      ];
      final r = ExcelHelper.parseStudentsTable(table);
      expect(r.length, 1);
      expect(r[0]['name'], 'Calista');
      expect(r[0]['nis'], '3003');
    });

    test('guru: urutan acak & judul lengkap tetap benar', () {
      final table = <List<String>>[
        ['Nama Lengkap', 'NIK', 'NIP/NUPTK', 'Mata Pelajaran', 'Jabatan'],
        ['Budi Santoso', '3201234567890001', '199001012023011001', 'Matematika', 'Guru Kelas'],
      ];
      final r = ExcelHelper.parseTeachersTable(table);
      expect(r.length, 1);
      expect(r[0]['name'], 'Budi Santoso');
      expect(r[0]['nip'], '199001012023011001');
      expect(r[0]['nik'], '3201234567890001');
      expect(r[0]['subject'], 'Matematika');
      expect(r[0]['role'], 'Guru Kelas');
    });

    test('baris kosong dilewati, status default Aktif', () {
      final table = <List<String>>[
        ['NIS', 'Nama Lengkap'],
        ['', ''],
        ['4004', 'Dewi'],
      ];
      final r = ExcelHelper.parseStudentsTable(table);
      expect(r.length, 1);
      expect(r[0]['name'], 'Dewi');
      expect(r[0]['status'], 'Aktif');
    });

    test('file lama tanpa judul dikenali: pakai urutan template default', () {
      // Tanpa baris judul yang dikenali -> fallback ke urutan template.
      final table = <List<String>>[
        ['5005', '3205555555555555', 'Elsa', 'P', '2024/2025', 'TK A', '1', 'Aktif'],
      ];
      final r = ExcelHelper.parseStudentsTable(table);
      expect(r.length, 1);
      expect(r[0]['nis'], '5005');
      expect(r[0]['nik'], '3205555555555555');
      expect(r[0]['name'], 'Elsa');
      expect(r[0]['gender'], 'P');
    });

    test('judul tanpa kolom "Nama Lengkap" -> error yang jelas', () {
      final table = <List<String>>[
        ['NIS', 'Kelas', 'Angkatan', 'Status'],
        ['6006', 'TK A', '2024', 'Aktif'],
      ];
      expect(() => ExcelHelper.parseStudentsTable(table), throwsException);
    });
  });
}
