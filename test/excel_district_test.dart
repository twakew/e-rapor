import 'package:flutter_test/flutter_test.dart';
import 'package:laporsekolaherapor/utils/excel_helper.dart';

void main() {
  group('Import Excel: kolom Kecamatan alamat siswa', () {
    test('header "Kecamatan" dipetakan ke district (bukan parent_district)', () {
      final table = [
        ['NIS', 'Nama Lengkap', 'Desa/Kelurahan', 'Kecamatan', 'Kecamatan Orang Tua'],
        ['2526001', 'Budi Santoso', 'Cilengkrang', 'Cibiru', 'Ujungberung'],
      ];
      final rows = ExcelHelper.parseStudentsTable(table);
      expect(rows.length, 1);
      expect(rows.first['district'], 'Cibiru');
      expect(rows.first['parent_district'], 'Ujungberung');
      expect(rows.first['village'], 'Cilengkrang');
    });

    test('tanpa kolom kecamatan -> district kosong, tidak error', () {
      final table = [
        ['NIS', 'Nama Lengkap', 'Desa/Kelurahan'],
        ['2526002', 'Siti Aminah', 'Cileunyi'],
      ];
      final rows = ExcelHelper.parseStudentsTable(table);
      expect(rows.length, 1);
      expect(rows.first['district'], '');
      expect(rows.first['village'], 'Cileunyi');
    });

    test('template header memuat Kecamatan setelah Desa/Kelurahan', () {
      final h = ExcelHelper.studentHeaders;
      final iDesa = h.indexOf('Desa/Kelurahan');
      final iKec = h.indexOf('Kecamatan');
      expect(iDesa, greaterThanOrEqualTo(0));
      expect(iKec, iDesa + 1);
    });
  });
}
