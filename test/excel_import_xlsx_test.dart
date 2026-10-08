import 'dart:typed_data';
import 'package:excel_community/excel_community.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laporsekolaherapor/utils/excel_helper.dart';

/// Bikin file .xlsx NYATA di memori dari tabel string.
Uint8List _makeXlsx(List<List<String>> table) {
  final excel = Excel.createExcel();
  final sheet = excel['Sheet1'];
  for (var r = 0; r < table.length; r++) {
    for (var c = 0; c < table[r].length; c++) {
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r))
          .value = TextCellValue(table[r][c]);
    }
  }
  final bytes = excel.save();
  return Uint8List.fromList(bytes!);
}

void main() {
  group('Import Excel NYATA (.xlsx) — deteksi kolom otomatis', () {
    test('siswa: urutan kolom diacak, file xlsx nyata', () {
      final table = <List<String>>[
        // Urutan sengaja acak & beda dari template.
        ['Nama Ibu', 'Kelas', 'Nama Lengkap', 'NIS', 'Nama Ayah', 'NIK', 'Jenis Kelamin'],
        ['Siti', 'TK A', 'Ahmad Zaki', '2024001', 'Budi', '3201234567890002', 'Laki-laki'],
        ['Rina', 'TK B', 'Siti Aminah', '2024002', 'Hasan', '3201234567890003', 'Perempuan'],
      ];

      // Tulis -> baca kembali (jalur nyata seperti saat import).
      final bytes = _makeXlsx(table);
      final excel = Excel.decodeBytes(bytes);
      final sheet = excel.tables[excel.tables.keys.first]!;
      final parsed = ExcelHelper.parseStudentsTable(ExcelHelper.toTable(sheet.rows));

      expect(parsed.length, 2);
      expect(parsed[0]['name'], 'Ahmad Zaki');
      expect(parsed[0]['nis'], '2024001');
      expect(parsed[0]['nik'], '3201234567890002');
      expect(parsed[0]['gender'], 'L');
      expect(parsed[0]['class'], 'TK A');
      expect(parsed[0]['father_name'], 'Budi');
      expect(parsed[0]['mother_name'], 'Siti');

      expect(parsed[1]['name'], 'Siti Aminah');
      expect(parsed[1]['gender'], 'P');
      expect(parsed[1]['class'], 'TK B');
    });

    test('guru: urutan kolom diacak, file xlsx nyata', () {
      final table = <List<String>>[
        ['Mata Pelajaran', 'Nama Lengkap', 'NIP/NUPTK', 'Jabatan', 'NIK'],
        ['Matematika', 'Budi Santoso', '199001012023011001', 'Guru Kelas', '3201234567890001'],
      ];

      final bytes = _makeXlsx(table);
      final excel = Excel.decodeBytes(bytes);
      final sheet = excel.tables[excel.tables.keys.first]!;
      final parsed = ExcelHelper.parseTeachersTable(ExcelHelper.toTable(sheet.rows));

      expect(parsed.length, 1);
      expect(parsed[0]['name'], 'Budi Santoso');
      expect(parsed[0]['nip'], '199001012023011001');
      expect(parsed[0]['nik'], '3201234567890001');
      expect(parsed[0]['subject'], 'Matematika');
      expect(parsed[0]['role'], 'Guru Kelas');
    });

    test('angka NIS/NIK tidak jadi notasi ilmiah / desimal', () {
      // NIK panjang rawan berubah jadi 3.20123E+15 kalau dibaca sebagai angka.
      final table = <List<String>>[
        ['NIS', 'NIK', 'Nama Lengkap'],
        ['2024003', '3201234567890004', 'Bilal'],
      ];
      final bytes = _makeXlsx(table);
      final excel = Excel.decodeBytes(bytes);
      final sheet = excel.tables[excel.tables.keys.first]!;
      final parsed = ExcelHelper.parseStudentsTable(ExcelHelper.toTable(sheet.rows));

      expect(parsed[0]['nis'], '2024003');
      expect(parsed[0]['nik'], '3201234567890004');
      expect(parsed[0]['nik']!.contains('E'), isFalse);
      expect(parsed[0]['nik']!.contains('.'), isFalse);
    });
  });
}
