// Test render halaman Raport AI + parsing model raport_service.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laporsekolaherapor/erapor/raport_ai_page.dart';
import 'package:laporsekolaherapor/services/raport_service.dart';

void main() {
  testWidgets('RaportAiPage bisa dirender tanpa error', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: RaportAiPage()));
    await tester.pump();
    expect(find.text('Raport AI'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
  });

  test('RaportResult.fromJson memetakan field', () {
    const raw = r'{"success":true,"jumlah_siswa":1,"semester":1,"nis_filter":"1026","siswa":[{"nis":"1026","nama":"Adzkia Putri","kelas":"TKB","rombel":"A","batch":"2025","semester":1,"nilai":{"Jati Diri":"Berkembang Baik"},"absensi":{"hadir":3,"sakit":0,"izin":0,"alfa":0,"total_hari":3}}],"deskripsi_raport":"## Adzkia Putri"}';
    final r = RaportResult.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    expect(r.success, isTrue);
    expect(r.jumlahSiswa, 1);
    expect(r.nisFilter, '1026');
    expect(r.siswa.first.nama, 'Adzkia Putri');
    expect(r.siswa.first.absensi!.hadir, 3);
    expect(r.deskripsiRaport.contains('Adzkia'), isTrue);
  });

  test('ResmiResult.fromJson memetakan files + base64', () {
    final b64 = base64Encode([1, 2, 3, 4]);
    final raw =
        '{"success":true,"jumlah_file":1,"files":[{"filename":"raport-1026.pdf","format":"pdf","mime":"application/pdf","base64":"$b64","size":4}]}';
    final r = ResmiResult.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    expect(r.jumlahFile, 1);
    expect(r.files.first.filename, 'raport-1026.pdf');
    expect(r.files.first.bytes, [1, 2, 3, 4]);
  });

  test('KategoriResult.fromJson tahan angka STRING (jebakan server)', () {
    final map = {
      'success': true,
      'jumlah_kategori': '1',
      'semester': 1,
      'kategori': [
        {
          'category': "Al-Qur'an",
          'jumlah_siswa': '1',
          'jumlah_entri': '1',
          'variasi_skor': 'BSB',
          'detail': [
            {'nis': '1026', 'nama': 'Adzkia Putri', 'kelas': 'TKB', 'rombel': 'A', 'skor': 'BSB'}
          ]
        }
      ],
      'deskripsi_kategori': "## Al-Qur'an"
    };
    final r = KategoriResult.fromJson(map);
    expect(r.jumlahKategori, 1);
    expect(r.kategori.first.jumlahSiswa, 1);
    expect(r.kategori.first.jumlahEntri, 1);
    expect(r.kategori.first.detail.first.nama, 'Adzkia Putri');
  });

  test('deskripsiUntuk memisahkan paragraf per siswa', () {
    final map = {
      'success': true,
      'jumlah_siswa': 2,
      'semester': 1,
      'nis_filter': null,
      'siswa': [],
      'deskripsi_raport':
          '## Ahmad Fauzi\n\nAhmad Fauzi menunjukkan capaian baik.\n\n'
              '## Adzkia Putri\n\nAdzkia Putri sangat membanggakan.'
    };
    final r = RaportResult.fromJson(map);
    expect(r.deskripsiUntuk('Ahmad Fauzi').contains('capaian baik'), isTrue);
    expect(r.deskripsiUntuk('Adzkia Putri').contains('membanggakan'), isTrue);
    expect(r.deskripsiUntuk('Tidak Ada'), '');
  });

  test('ExportResult & KelasResult fromJson', () {
    final e = ExportResult.fromJson(jsonDecode(
            r'{"success":true,"filename":"raport-semester-1.pdf","format":"pdf","mime":"application/pdf","base64":"AQID","size":3,"jumlah_siswa":30}')
        as Map<String, dynamic>);
    expect(e.filename, 'raport-semester-1.pdf');
    expect(e.bytes.length, 3);

    final k = KelasResult.fromJson(jsonDecode(
            r'{"success":true,"kelas":"TKA","rombel":null,"semester":1,"jumlah_siswa":15,"siswa":[],"ringkasan_kelas":"Kelas TKA"}')
        as Map<String, dynamic>);
    expect(k.kelas, 'TKA');
    expect(k.jumlahSiswa, 15);
  });
}
