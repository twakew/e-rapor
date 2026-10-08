import 'dart:typed_data';
import 'package:excel_community/excel_community.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laporsekolaherapor/utils/excel_helper.dart';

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
  return Uint8List.fromList(excel.save()!);
}

void main() {
  group('Import Excel GURU — deteksi kolom otomatis', () {
    test('judul kolom dengan keterangan dalam kurung tetap dikenali', () {
      final table = <List<String>>[
        ['NIP/NUPTK', 'Nama Lengkap', 'Jenis Kelamin (L/P)',
          'Wali Kelas (Nama Kelas)', 'Nama Kelas Wali (A/B/dst)',
          'Angkatan Wali (Contoh: 2024/2025)'],
        ['199001012023011001', 'Siti Rahayu', 'Perempuan', 'TK A', '1', '2024/2025'],
      ];
      final r = ExcelHelper.parseTeachersTable(table);
      expect(r.length, 1);
      expect(r[0]['name'], 'Siti Rahayu');
      expect(r[0]['gender'], 'P'); // "Perempuan" -> P
      expect(r[0]['wali_kelas'], 'TK A');
      expect(r[0]['rombel_wali'], '1');
      expect(r[0]['angkatan_wali'], '2024/2025');
    });

    test('nama kolom beda gaya (spasi/huruf besar/kecil) tetap terbaca', () {
      final table = <List<String>>[
        ['nip', 'NAMA GURU', 'NIK', 'MATA PELAJARAN', 'No. HP / WhatsApp'],
        ['199002022024022002', 'Budi Hartono', '3201234567890009', 'Olahraga', '081234567890'],
      ];
      final r = ExcelHelper.parseTeachersTable(table);
      expect(r[0]['nip'], '199002022024022002');
      expect(r[0]['name'], 'Budi Hartono');
      expect(r[0]['nik'], '3201234567890009');
      expect(r[0]['subject'], 'Olahraga');
      expect(r[0]['phone'], '081234567890');
    });

    test('baris judul tidak harus di baris pertama', () {
      final table = <List<String>>[
        ['LAPORAN DATA GURU', '', ''],
        ['NIP/NUPTK', 'Nama Lengkap', 'Jabatan'],
        ['199003032025033003', 'Dewi Lestari', 'Guru Kelas'],
      ];
      final r = ExcelHelper.parseTeachersTable(table);
      expect(r.length, 1);
      expect(r[0]['name'], 'Dewi Lestari');
      expect(r[0]['nip'], '199003032025033003');
      expect(r[0]['role'], 'Guru Kelas');
    });

    test('file lama tanpa judul -> pakai urutan template default', () {
      // Urutan template: NIP, NIK, Nama, JK, Tempat, Tgl, Agama, ...
      final table = <List<String>>[
        ['199004042026044004', '3201234567890010', 'Hendra Wijaya', 'L',
          'Jakarta', '1990-01-01', 'Islam'],
      ];
      final r = ExcelHelper.parseTeachersTable(table);
      expect(r.length, 1);
      expect(r[0]['nip'], '199004042026044004');
      expect(r[0]['nik'], '3201234567890010');
      expect(r[0]['name'], 'Hendra Wijaya');
      expect(r[0]['gender'], 'L');
      expect(r[0]['birth_place'], 'Jakarta');
    });

    test('baris kosong dilewati & status default Aktif', () {
      final table = <List<String>>[
        ['NIP/NUPTK', 'Nama Lengkap'],
        ['', ''],
        ['199005052027055005', 'Rina Marlina'],
      ];
      final r = ExcelHelper.parseTeachersTable(table);
      expect(r.length, 1);
      expect(r[0]['name'], 'Rina Marlina');
      expect(r[0]['status'], 'Aktif');
    });

    test('file .xlsx NYATA: urutan kolom diacak penuh, semua field benar', () {
      final table = <List<String>>[
        ['Alamat', 'Nama Lengkap', 'Mata Pelajaran', 'NIP/NUPTK', 'Email',
          'Jabatan', 'NIK', 'No. Telepon', 'Jenis Kelamin'],
        ['Jl. Pahlawan No. 10', 'Ahmad Subarjo', 'Olahraga',
          '199006062028066006', 'ahmad@example.com', 'Guru Mapel',
          '3201234567890011', '081234567891', 'Laki-laki'],
      ];
      final bytes = _makeXlsx(table);
      final excel = Excel.decodeBytes(bytes);
      final sheet = excel.tables[excel.tables.keys.first]!;
      final r = ExcelHelper.parseTeachersTable(ExcelHelper.toTable(sheet.rows));

      expect(r.length, 1);
      expect(r[0]['name'], 'Ahmad Subarjo');
      expect(r[0]['nip'], '199006062028066006');
      expect(r[0]['nik'], '3201234567890011');
      expect(r[0]['subject'], 'Olahraga');
      expect(r[0]['role'], 'Guru Mapel');
      expect(r[0]['email'], 'ahmad@example.com');
      expect(r[0]['phone'], '081234567891');
      expect(r[0]['address'], 'Jl. Pahlawan No. 10');
      expect(r[0]['gender'], 'L');
      // NIK panjang tidak jadi notasi ilmiah.
      expect(r[0]['nik']!.contains('E'), isFalse);
    });

    test('judul tanpa kolom "Nama Lengkap" -> error yang jelas', () {
      final table = <List<String>>[
        ['NIP/NUPTK', 'Jabatan', 'Mata Pelajaran', 'Status'],
        ['199007072029077007', 'Guru Mapel', 'Seni', 'Aktif'],
      ];
      expect(() => ExcelHelper.parseTeachersTable(table), throwsException);
    });
  });
}
