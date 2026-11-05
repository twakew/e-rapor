import 'dart:io';
import 'package:excel_community/excel_community.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import '../services/api_service.dart';
import 'package:printing/printing.dart';

class ExcelHelper {
  static final List<String> studentHeaders = [
    'NIS',
    'NIK',
    'Nama Lengkap',
    'Jenis Kelamin (L/P)',
    'Angkatan (Contoh: 2024/2025)',
    'Kelas (TK A / TK B)',
    'Nama Kelas (A/B)',
    'Status (Aktif/Lulus/Pindah/Keluar)',
    'Tempat Lahir',
    'Tanggal Lahir (YYYY-MM-DD)',
    'Agama',
    'Anak Ke-',
    'Alamat Siswa',
    'RT',
    'RW',
    'Desa/Kelurahan',
    'Kecamatan',
    'Nama Ayah',
    'Pekerjaan Ayah',
    'Nama Ibu',
    'Pekerjaan Ibu',
    'No. HP Orang Tua',
    'Alamat Orang Tua',
    'Kecamatan Orang Tua',
    'Kabupaten/Kota Orang Tua',
    'Provinsi Orang Tua',
    'Asal Sekolah'
  ];

  static final List<String> teacherHeaders = [
    'NIP/NUPTK',
    'NIK',
    'Nama Lengkap',
    'Jenis Kelamin (L/P)',
    'Tempat Lahir',
    'Tanggal Lahir (YYYY-MM-DD)',
    'Agama',
    'Pendidikan Terakhir',
    'Jurusan',
    'Universitas',
    'Jabatan',
    'Mata Pelajaran',
    'No. Telepon',
    'Email',
    'Alamat',
    'Wali Kelas (Nama Kelas)',
    'Nama Kelas Wali (A/B/dst)',
    'Angkatan Wali (Contoh: 2024/2025)',
    'Status'
  ];

  // ==========================================================================
  //  DETEKSI KOLOM OTOMATIS
  //  Import TIDAK lagi bergantung pada urutan kolom. File dibaca dengan
  //  mencocokkan JUDUL KOLOM (mis. "Nama Lengkap", "NIS", "Nama Ayah"), jadi
  //  walau urutan/penamaan kolom diubah, data tetap masuk ke field yang benar.
  // ==========================================================================

  /// Alias judul kolom -> kunci field. Dicocokkan setelah dinormalisasi.
  static const Map<String, List<String>> _studentAliases = {
    'nis': ['nis', 'nomorinduksiswa', 'noinduksiswa', 'nomorinduk', 'noinduk', 'induk'],
    'nik': ['nik', 'nomorindukkependudukan', 'ktp', 'noktp'],
    'name': ['namalengkap', 'namasiswa', 'nama'],
    'gender': ['jeniskelamin', 'gender', 'jk', 'lp'],
    'batch': ['angkatan', 'tahunangkatan', 'batch'],
    'class': ['kelas', 'class', 'tingkat'],
    'rombel': ['namakelas', 'rombel'],
    'status': ['status'],
    'birth_place': ['tempatlahir'],
    'birth_date': ['tanggallahir', 'tgllahir'],
    'religion': ['agama'],
    'child_number': ['anakke'],
    'address': ['alamatsiswa', 'alamat'],
    'rt': ['rt'],
    'rw': ['rw'],
    'village': ['desakelurahan', 'desa', 'kelurahan'],
    // Kecamatan ALAMAT SISWA. 'kecamatan' polos sengaja dipetakan ke sini
    // (bukan ke parent_district) karena di template Excel sekolah, kolom
    // "Kecamatan" yang berdiri sendiri merujuk alamat siswa. Kecamatan orang
    // tua tetap dikenali lewat 'kecamatanorangtua'.
    'district': ['kecamatansiswa', 'kecamatan'],
    'father_name': ['namaayah', 'ayah'],
    'father_job': ['pekerjaanayah'],
    'mother_name': ['namaibu', 'ibu'],
    'mother_job': ['pekerjaanibu'],
    'parent_phone': ['nohporangtua', 'nohp', 'notelepon', 'notelp', 'telepon', 'hp'],
    'parent_address': ['alamatorangtua'],
    'parent_district': ['kecamatanorangtua', 'kecamatanot'],
    'parent_city': ['kabupatenkotaorangtua', 'kabupatenkota', 'kabupaten', 'kota'],
    'parent_province': ['provinsiorangtua', 'provinsi'],
    'school_of_origin': ['asalsekolah'],
  };

  static const Map<String, List<String>> _teacherAliases = {
    'nip': ['nipnuptk', 'nip', 'nuptk'],
    'nik': ['nik', 'nomorindukkependudukan', 'ktp'],
    'name': ['namalengkap', 'namaguru', 'nama'],
    'gender': ['jeniskelamin', 'gender', 'jk', 'lp'],
    'birth_place': ['tempatlahir'],
    'birth_date': ['tanggallahir', 'tgllahir'],
    'religion': ['agama'],
    'last_education': ['pendidikanterakhir', 'pendidikan'],
    'major': ['jurusan'],
    'university': ['universitasinstansi', 'universitas', 'instansi', 'kampus'],
    'role': ['jabatan', 'posisi', 'role'],
    'subject': ['matapelajaran', 'mapel'],
    'phone': ['notelepon', 'nohpwhatsapp', 'nohp', 'nowa', 'telepon', 'hp'],
    'email': ['emailaktif', 'email'],
    'address': ['alamatlengkap', 'alamat'],
    'wali_kelas': ['walikelas'],
    'rombel_wali': ['namakelaswali', 'rombelwali', 'kelaswali'],
    'angkatan_wali': ['angkatanwali'],
    'status': ['status'],
  };

  /// Alias yang terlalu umum: hanya boleh cocok PERSIS, tidak boleh dipakai
  /// untuk pencocokan "mengandung" supaya tidak salah kolom (mis. "nama"
  /// jangan sampai menangkap "Nama Ayah").
  static const Set<String> _genericAlias = {
    'nama', 'nis', 'nik', 'rt', 'rw', 'jk', 'lp', 'hp', 'status', 'agama',
    'alamat', 'kelas', 'ayah', 'ibu', 'desa', 'kota', 'provinsi', 'induk',
    'ktp', 'gender', 'tingkat', 'kecamatan', 'kabupaten', 'telepon', 'email',
    'jurusan', 'nohp', 'pendidikan', 'posisi', 'role', 'instansi',
  };

  /// Normalisasi judul kolom: buang keterangan dalam tanda kurung, huruf kecil,
  /// sisakan huruf/angka saja. Contoh:
  /// "Jenis Kelamin (L/P)" -> "jeniskelamin"
  /// "Angkatan (Contoh: 2024/2025)" -> "angkatan"
  static String _norm(String s) => s
      .replaceAll(RegExp(r'\([^)]*\)'), ' ')
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]'), '');

  /// Konversi baris mentah sheet menjadi tabel string
  /// sederhana supaya logika parsing mudah diuji tanpa UI.
  static List<List<String>> toTable(List<List<dynamic>> rows) {
    return rows
        .map((r) => r.map((c) => c?.value?.toString().trim() ?? '').toList())
        .toList();
  }

  /// Versi string dari pemetaan kolom (untuk tabel yang sudah dinormalisasi).
  static Map<String, int> _mapColumnsStr(
      List<String> headerRow, Map<String, List<String>> aliases) {
    final norm = <int, String>{};
    for (var c = 0; c < headerRow.length; c++) {
      final n = _norm(headerRow[c]);
      if (n.isNotEmpty) norm[c] = n;
    }

    final map = <String, int>{};
    final used = <int>{};

    for (final e in aliases.entries) {
      for (final a in e.value) {
        final na = _norm(a);
        for (final h in norm.entries) {
          if (used.contains(h.key)) continue;
          if (h.value == na) {
            map[e.key] = h.key;
            used.add(h.key);
            break;
          }
        }
        if (map.containsKey(e.key)) break;
      }
    }

    for (final e in aliases.entries) {
      if (map.containsKey(e.key)) continue;
      final sorted = [...e.value]
        ..sort((a, b) => _norm(b).length - _norm(a).length);
      for (final a in sorted) {
        final na = _norm(a);
        if (na.length < 4 || _genericAlias.contains(na)) continue;
        for (final h in norm.entries) {
          if (used.contains(h.key)) continue;
          if (h.value.contains(na)) {
            map[e.key] = h.key;
            used.add(h.key);
            break;
          }
        }
        if (map.containsKey(e.key)) break;
      }
    }

    return map;
  }

  /// Cari baris judul (versi string) -> index baris, atau -1.
  /// Baris dianggap judul kalau mengenali >=3 kolom, ATAU >=2 kolom dengan
  /// salah satunya "Nama Lengkap" (file minimal tetap terbaca).
  static int _findHeaderRowStr(
      List<List<String>> rows, Map<String, List<String>> aliases) {
    var best = -1;
    var bestScore = 0;
    final limit = rows.length < 8 ? rows.length : 8;
    for (var r = 0; r < limit; r++) {
      if (rows[r].isEmpty) continue;
      final map = _mapColumnsStr(rows[r], aliases);
      final score = map.length;
      final ok = score >= 3 || (score >= 2 && map.containsKey('name'));
      if (ok && score > bestScore) {
        bestScore = score;
        best = r;
      }
    }
    return best;
  }

  /// Normalisasi jenis kelamin: "Laki-laki"/"L" -> "L", "Perempuan"/"P" -> "P".
  static String _normGender(String v) {
    final s = v.trim().toLowerCase();
    if (s.isEmpty) return '';
    if (s.startsWith('l')) return 'L';
    if (s.startsWith('p')) return 'P';
    return v.trim();
  }

  // ==========================================================================
  //  TEMPLATE
  // ==========================================================================

  static Future<void> downloadStudentTemplate() async {
    var excel = Excel.createExcel();
    Sheet sheetObject = excel['Sheet1'];

    // Add Headers
    for (var i = 0; i < studentHeaders.length; i++) {
      var cell = sheetObject.cell(CellIndex.indexByColumnRow(columnIndex: i, rowIndex: 0));
      cell.value = TextCellValue(studentHeaders[i]);
    }

    // Add Sample Data
    List<String> sampleData = [
      '2024001',
      '3201234567890002',
      'Ahmad Zaki',
      'L',
      '2024/2025',
      'TK A',
      '1',
      'Aktif',
      'Bandung',
      '2018-05-20',
      'Islam',
      '1',
      'Jl. Merdeka No. 123',
      '001',
      '002',
      'Ledeng',
      'Budi',
      'Wiraswasta',
      'Siti',
      'Ibu Rumah Tangga',
      '081234567890',
      'Jl. Merdeka No. 123',
      'Ledeng',
      'Kota Cirebon',
      'Jawa Barat',
      'TK Bintang Kecil'
    ];

    for (var i = 0; i < sampleData.length; i++) {
      var cell = sheetObject.cell(CellIndex.indexByColumnRow(columnIndex: i, rowIndex: 1));
      cell.value = TextCellValue(sampleData[i]);
    }

    var fileBytes = excel.save();
    if (fileBytes != null) {
      Uint8List bytes = Uint8List.fromList(fileBytes);
      if (kIsWeb) {
        await Printing.sharePdf(bytes: bytes, filename: 'template_siswa.xlsx');
      } else {
        String? outputPath = await FilePicker.saveFile(
          dialogTitle: 'Simpan Template Siswa',
          fileName: 'template_siswa.xlsx',
          type: FileType.custom,
          allowedExtensions: ['xlsx'],
        );

        if (outputPath != null) {
          if (!outputPath.toLowerCase().endsWith('.xlsx')) {
            outputPath += '.xlsx';
          }
          final file = File(outputPath);
          await file.writeAsBytes(bytes);
        }
      }
    }
  }

  static Future<void> downloadTeacherTemplate() async {
    var excel = Excel.createExcel();
    Sheet sheetObject = excel['Sheet1'];

    for (var i = 0; i < teacherHeaders.length; i++) {
      var cell = sheetObject.cell(CellIndex.indexByColumnRow(columnIndex: i, rowIndex: 0));
      cell.value = TextCellValue(teacherHeaders[i]);
    }

    List<String> sampleData = [
      '199001012023011001',
      '3201234567890001',
      'Budi Santoso',
      'L',
      'Jakarta',
      '1990-01-01',
      'Islam',
      'S2',
      'Pendidikan Matematika',
      'Universitas Pendidikan Indonesia',
      'Guru Kelas',
      'Matematika',
      '081234567891',
      'budi@example.com',
      'Jl. Pahlawan No. 10',
      'TK A',
      '1',
      '2024/2025',
      'Aktif'
    ];

    for (var i = 0; i < sampleData.length; i++) {
      var cell = sheetObject.cell(CellIndex.indexByColumnRow(columnIndex: i, rowIndex: 1));
      cell.value = TextCellValue(sampleData[i]);
    }

    var fileBytes = excel.save();
    if (fileBytes != null) {
      Uint8List bytes = Uint8List.fromList(fileBytes);
      if (kIsWeb) {
        await Printing.sharePdf(bytes: bytes, filename: 'template_guru.xlsx');
      } else {
        String? outputPath = await FilePicker.saveFile(
          dialogTitle: 'Simpan Template Guru',
          fileName: 'template_guru.xlsx',
          type: FileType.custom,
          allowedExtensions: ['xlsx'],
        );

        if (outputPath != null) {
          if (!outputPath.toLowerCase().endsWith('.xlsx')) {
            outputPath += '.xlsx';
          }
          final file = File(outputPath);
          await file.writeAsBytes(bytes);
        }
      }
    }
  }

  // ==========================================================================
  //  IMPORT (deteksi kolom otomatis)
  // ==========================================================================

  static Future<int> importStudentsFromExcel() async {
    FilePickerResult? result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx', 'xls'],
    );

    if (result == null) return 0;

    Uint8List? bytes;
    if (kIsWeb) {
      bytes = result.files.first.bytes;
    } else {
      bytes = await File(result.files.first.path!).readAsBytes();
    }

    if (bytes == null) return 0;

    var excel = Excel.decodeBytes(bytes);
    var sheet = excel.tables[excel.tables.keys.first];
    if (sheet == null) return 0;

    final students = parseStudentsTable(toTable(sheet.rows));
    if (students.isEmpty) return 0;

    final apiService = ApiService();
    await apiService.insert('students', students);

    return students.length;
  }

  /// Parsing tabel siswa MURNI (tanpa UI) -> daftar map siap insert.
  /// Judul kolom dideteksi otomatis; kalau tidak ada judul yang dikenali,
  /// dipakai urutan kolom template lama.
  static List<Map<String, dynamic>> parseStudentsTable(List<List<String>> table) {
    if (table.isEmpty) return const [];

    final headerRow = _findHeaderRowStr(table, _studentAliases);
    final useHeader = headerRow >= 0;
    final colMap = useHeader
        ? _mapColumnsStr(table[headerRow], _studentAliases)
        : <String, int>{};

    if (useHeader && !colMap.containsKey('name')) {
      throw Exception(
          'Kolom "Nama Lengkap" tidak ditemukan. Pastikan baris pertama berisi judul kolom.');
    }

    // Posisi default (untuk file lama yang judul kolomnya tidak dikenali).
    const def = <String, int>{
      'nis': 0, 'nik': 1, 'name': 2, 'gender': 3, 'batch': 4, 'class': 5,
      'rombel': 6, 'status': 7, 'birth_place': 8, 'birth_date': 9,
      'religion': 10, 'child_number': 11, 'address': 12, 'rt': 13, 'rw': 14,
      'village': 15, 'district': 16, 'father_name': 17, 'father_job': 18,
      'mother_name': 19, 'mother_job': 20, 'parent_phone': 21,
      'parent_address': 22, 'parent_district': 23, 'parent_city': 24,
      'parent_province': 25, 'school_of_origin': 26,
    };

    List<Map<String, dynamic>> students = [];

    for (var i = (useHeader ? headerRow + 1 : 0); i < table.length; i++) {
      final row = table[i];
      if (row.isEmpty) continue;

      String v(String field) {
        final idx = useHeader ? colMap[field] : def[field];
        if (idx == null || idx >= row.length) return '';
        return row[idx].trim();
      }

      final name = v('name');
      final nis = v('nis');
      if (name.isEmpty && nis.isEmpty) continue; // lewati baris kosong

      students.add({
        'nis': nis,
        'nik': v('nik'),
        'name': name,
        'gender': _normGender(v('gender')),
        'batch': v('batch'),
        'class': v('class'),
        'rombel': v('rombel'),
        'status': v('status').isEmpty ? 'Aktif' : v('status'),
        'birth_place': v('birth_place'),
        'birth_date': v('birth_date'),
        'religion': v('religion'),
        'child_number': int.tryParse(v('child_number')) ?? 1,
        'address': v('address'),
        'rt': v('rt'),
        'rw': v('rw'),
        'village': v('village'),
        'district': v('district'),
        'father_name': v('father_name'),
        'father_job': v('father_job'),
        'mother_name': v('mother_name'),
        'mother_job': v('mother_job'),
        'parent_phone': v('parent_phone'),
        'parent_address': v('parent_address'),
        'parent_district': v('parent_district'),
        'parent_city': v('parent_city'),
        'parent_province': v('parent_province'),
        'school_of_origin': v('school_of_origin'),
      });
    }

    return students;
  }

  static Future<int> importTeachersFromExcel() async {
    FilePickerResult? result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx', 'xls'],
    );

    if (result == null) return 0;

    Uint8List? bytes;
    if (kIsWeb) {
      bytes = result.files.first.bytes;
    } else {
      bytes = await File(result.files.first.path!).readAsBytes();
    }

    if (bytes == null) return 0;

    var excel = Excel.decodeBytes(bytes);
    var sheet = excel.tables[excel.tables.keys.first];
    if (sheet == null) return 0;

    final teachers = parseTeachersTable(toTable(sheet.rows));
    if (teachers.isEmpty) return 0;

    final apiService = ApiService();
    await apiService.insert('teachers', teachers);

    return teachers.length;
  }

  /// Parsing tabel guru MURNI (tanpa UI) -> daftar map siap insert.
  static List<Map<String, dynamic>> parseTeachersTable(List<List<String>> table) {
    if (table.isEmpty) return const [];

    final headerRow = _findHeaderRowStr(table, _teacherAliases);
    final useHeader = headerRow >= 0;
    final colMap = useHeader
        ? _mapColumnsStr(table[headerRow], _teacherAliases)
        : <String, int>{};

    if (useHeader && !colMap.containsKey('name')) {
      throw Exception(
          'Kolom "Nama Lengkap" tidak ditemukan. Pastikan baris pertama berisi judul kolom.');
    }

    const def = <String, int>{
      'nip': 0, 'nik': 1, 'name': 2, 'gender': 3, 'birth_place': 4,
      'birth_date': 5, 'religion': 6, 'last_education': 7, 'major': 8,
      'university': 9, 'role': 10, 'subject': 11, 'phone': 12, 'email': 13,
      'address': 14, 'wali_kelas': 15, 'rombel_wali': 16, 'angkatan_wali': 17,
      'status': 18,
    };

    List<Map<String, dynamic>> teachers = [];

    for (var i = (useHeader ? headerRow + 1 : 0); i < table.length; i++) {
      final row = table[i];
      if (row.isEmpty) continue;

      String v(String field) {
        final idx = useHeader ? colMap[field] : def[field];
        if (idx == null || idx >= row.length) return '';
        return row[idx].trim();
      }

      final name = v('name');
      final nip = v('nip');
      if (name.isEmpty && nip.isEmpty) continue; // lewati baris kosong

      teachers.add({
        'nip': nip,
        'nik': v('nik'),
        'name': name,
        'gender': _normGender(v('gender')),
        'birth_place': v('birth_place'),
        'birth_date': v('birth_date'),
        'religion': v('religion'),
        'last_education': v('last_education'),
        'major': v('major'),
        'university': v('university'),
        'role': v('role'),
        'subject': v('subject'),
        'phone': v('phone'),
        'email': v('email'),
        'address': v('address'),
        'wali_kelas': v('wali_kelas'),
        'rombel_wali': v('rombel_wali'),
        'angkatan_wali': v('angkatan_wali'),
        'status': v('status').isEmpty ? 'Aktif' : v('status'),
      });
    }

    return teachers;
  }
}
