// ============================================================
// raport_service.dart
// Klien API Raport (Flutter) -> n8n
// Salin file ini ke: lib/services/raport_service.dart
//
// 5 endpoint: generate, export, kategori, kelas, resmi.
// Dokumentasi lengkap: ~/n8n/FLUTTER-INTEGRASI.md
// ============================================================

import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/secrets.dart';

// ---------- Konfigurasi ----------
class RaportConfig {
  /// URL PUBLIK (Cloudflare Tunnel) — dipakai kalau app jalan dari luar WiFi.
  /// Bisa dioverride: --dart-define=RAPORT_HOST=http://192.168.1.13:5678
  static const String host = String.fromEnvironment(
    'RAPORT_HOST',
    defaultValue: 'https://api.dreandre.web.id',
  );

  /// Kalau lagi di WiFi/LAN sekolah yang sama, komentari baris di atas
  /// dan pakai IP lokal ini (lebih cepat):
  // static const String host = 'http://192.168.1.13:5678';

  static const String urlGenerate = '$host/webhook/raport-generate';
  static const String urlExport = '$host/webhook/raport-export';
  static const String urlKategori = '$host/webhook/raport-kategori';
  static const String urlKelas = '$host/webhook/raport-kelas';
  static const String urlResmi = '$host/webhook/raport-resmi';
  /// Narasi/deskripsi AI per kategori (dipakai Input Penilaian).
  static const String urlNarasi = '$host/webhook/raport-narasi';

  /// Token dari laptop server: ~/n8n/bridge/webhook_token.txt
  ///
  /// Token diambil dari `lib/config/secrets.dart` (file LOKAL, di-.gitignore)
  /// atau dari --dart-define=RAPORT_TOKEN=TOKEN saat build/run.
  /// JANGAN hardcode token di sini — repo ini PUBLIK.
  static const String token = String.fromEnvironment(
    'RAPORT_TOKEN',
    defaultValue: AppSecrets.raportToken,
  );

  /// Token sudah diisi?
  static bool get hasToken => token.trim().isNotEmpty;

  /// Server memproses paralel: 1 siswa ~3-5 dtk, 30 siswa ~20 dtk.
  /// 60 detik sudah sangat aman.
  static const Duration timeout = Duration(seconds: 60);
}

// ---------- Helper: parsing angka aman ----------
// PostgreSQL mengembalikan COUNT sebagai STRING ("1"), jadi jangan pakai `as int`.
int _toInt(dynamic v) {
  if (v == null) return 0;
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString()) ?? 0;
}

// ---------- Model: Hasil Generate ----------
class RaportResult {
  final bool success;
  final int jumlahSiswa;
  final int semester;
  final String? nisFilter;
  final List<SiswaNilai> siswa;
  final String deskripsiRaport;

  RaportResult({
    required this.success,
    required this.jumlahSiswa,
    required this.semester,
    required this.nisFilter,
    required this.siswa,
    required this.deskripsiRaport,
  });

  factory RaportResult.fromJson(Map<String, dynamic> json) {
    return RaportResult(
      success: json['success'] == true,
      jumlahSiswa: _toInt(json['jumlah_siswa']),
      semester: _toInt(json['semester'] ?? 1),
      nisFilter: json['nis_filter']?.toString(),
      siswa: ((json['siswa'] as List?) ?? [])
          .map((e) => SiswaNilai.fromJson((e as Map).cast<String, dynamic>()))
          .toList(),
      deskripsiRaport: (json['deskripsi_raport'] ?? '').toString(),
    );
  }

  /// Ambil deskripsi SATU siswa dari teks gabungan berformat:
  ///   ## Nama Siswa
  ///   [paragraf deskripsi]
  String deskripsiUntuk(String nama) {
    final target = nama.trim().toLowerCase();
    for (final blok
        in deskripsiRaport.split(RegExp(r'^##\s+', multiLine: true))) {
      final t = blok.trim();
      if (t.isEmpty) continue;
      final baris = t.split('\n').first.trim().toLowerCase();
      if (baris == target) {
        return t.split('\n').skip(1).join('\n').trim();
      }
    }
    return '';
  }
}

class SiswaNilai {
  final String nis;
  final String nama;
  final String? kelas;
  final String? rombel;
  final String? batch;
  final int? semester;
  final Map<String, dynamic> nilai;
  final Absensi? absensi;

  SiswaNilai({
    required this.nis,
    required this.nama,
    this.kelas,
    this.rombel,
    this.batch,
    this.semester,
    required this.nilai,
    this.absensi,
  });

  factory SiswaNilai.fromJson(Map<String, dynamic> json) {
    return SiswaNilai(
      nis: (json['nis'] ?? '').toString(),
      nama: (json['nama'] ?? '').toString(),
      kelas: json['kelas']?.toString(),
      rombel: json['rombel']?.toString(),
      batch: json['batch']?.toString(),
      semester: json['semester'] == null ? null : _toInt(json['semester']),
      nilai: (json['nilai'] as Map?)?.cast<String, dynamic>() ?? {},
      absensi: json['absensi'] == null
          ? null
          : Absensi.fromJson((json['absensi'] as Map).cast<String, dynamic>()),
    );
  }
}

// ---------- Model: Absensi ----------
class Absensi {
  final int hadir;
  final int sakit;
  final int izin;
  final int alfa;
  final int totalHari;

  Absensi({
    required this.hadir,
    required this.sakit,
    required this.izin,
    required this.alfa,
    required this.totalHari,
  });

  factory Absensi.fromJson(Map<String, dynamic> json) => Absensi(
        hadir: _toInt(json['hadir']),
        sakit: _toInt(json['sakit']),
        izin: _toInt(json['izin']),
        alfa: _toInt(json['alfa']),
        totalHari: _toInt(json['total_hari']),
      );

  String get ringkas => 'H:$hadir S:$sakit I:$izin A:$alfa';
}

// ---------- Error ----------
class RaportException implements Exception {
  final String message;
  final int? statusCode;
  RaportException(this.message, {this.statusCode});
  @override
  String toString() => message;
}

// ---------- Service ----------
class RaportService {
  /// Catatan raport per siswa. [nis] opsional -> kalau diisi, hanya 1 siswa.
  static Future<RaportResult> generate({
    int semester = 1,
    String? nis,
  }) async {
    final body = <String, dynamic>{'semester': semester};
    if (nis != null && nis.trim().isNotEmpty) body['nis'] = nis.trim();
    final data = await _post(RaportConfig.urlGenerate, body);
    return RaportResult.fromJson(data);
  }

  /// Export rekap ke PDF/Word. Return base64 + nama file.
  /// [format] = 'pdf' atau 'docx'.
  static Future<ExportResult> export({
    int semester = 1,
    String? nis,
    String format = 'pdf',
    String? filename,
  }) async {
    final body = <String, dynamic>{'semester': semester, 'format': format};
    if (nis != null && nis.trim().isNotEmpty) body['nis'] = nis.trim();
    if (filename != null && filename.isNotEmpty) body['filename'] = filename;
    final data = await _post(RaportConfig.urlExport, body);
    return ExportResult.fromJson(data);
  }

  /// Deskripsi per kategori (bukan per siswa).
  static Future<KategoriResult> kategori({
    int semester = 1,
    String? kelas,
  }) async {
    final body = <String, dynamic>{'semester': semester};
    if (kelas != null && kelas.isNotEmpty) body['class'] = kelas;
    final data = await _post(RaportConfig.urlKategori, body);
    return KategoriResult.fromJson(data);
  }

  /// Ringkasan per kelas.
  static Future<KelasResult> kelas({
    int semester = 1,
    required String kelas,
    String? rombel,
  }) async {
    final body = <String, dynamic>{'semester': semester, 'class': kelas};
    if (rombel != null && rombel.isNotEmpty) body['rombel'] = rombel;
    final data = await _post(RaportConfig.urlKelas, body);
    return KelasResult.fromJson(data);
  }

  /// Raport RESMI berkop sekolah, satu file per siswa (PDF/Word).
  static Future<ResmiResult> resmi({
    int semester = 1,
    String? nis,
    String format = 'pdf',
  }) async {
    final body = <String, dynamic>{'semester': semester, 'format': format};
    if (nis != null && nis.trim().isNotEmpty) body['nis'] = nis.trim();
    final data = await _post(RaportConfig.urlResmi, body);
    return ResmiResult.fromJson(data);
  }

  /// Narasi/deskripsi AI untuk SATU kategori penilaian (klik BSB/BSH/MB).
  /// Body dikirim ke n8n: {nama, nis, kelas, kategori, level, semester}.
  /// Return {success, kategori, deskripsi}.
  static Future<Map<String, dynamic>> narasi({
    required String nama,
    required String nis,
    required String kelas,
    required String kategori,
    required String level,
    int semester = 1,
    String materi = '',
    String ringkasan = '',
  }) async {
    final body = <String, dynamic>{
      'nama': nama,
      'nis': nis,
      'kelas': kelas,
      'kategori': kategori,
      'level': level,
      'semester': semester,
      // Materi/Target yang diisi guru (mis. Qiro'ati: "Jilid Pra TK A").
      // AI memakainya sebagai acuan isi narasi.
      'materi': materi,
      // Ringkasan SEMUA nilai yang sudah terisi (dipakai untuk Refleksi
      // Orang Tua: AI merangkum + memberi saran untuk orang tua).
      'ringkasan': ringkasan,
    };
    return _post(RaportConfig.urlNarasi, body);
  }

  // ---- helper POST ----
  static Future<Map<String, dynamic>> _post(
      String url, Map<String, dynamic> body) async {
    late http.Response res;
    try {
      res = await http
          .post(
            Uri.parse(url),
            headers: {
              'Content-Type': 'application/json',
              'X-API-Token': RaportConfig.token,
            },
            body: jsonEncode(body),
          )
          .timeout(RaportConfig.timeout);
    } catch (e) {
      throw RaportException(
        'Tidak bisa menghubungi server. Cek koneksi internet / '
        'pastikan laptop server menyala. ($e)',
      );
    }

    if (res.statusCode == 403) {
      throw RaportException('Token salah atau tidak diizinkan (403).',
          statusCode: 403);
    }
    if (res.statusCode == 404) {
      throw RaportException(
          'Webhook tidak aktif (404). Minta admin restart layanan.',
          statusCode: 404);
    }
    if (res.statusCode != 200) {
      throw RaportException('Gagal: HTTP ${res.statusCode}',
          statusCode: res.statusCode);
    }
    return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  }
}

// ---------- Model: Export ----------
class ExportResult {
  final bool success;
  final String filename;
  final String format;
  final String mime;
  final String base64;
  final int size;
  final int jumlahSiswa;

  ExportResult({
    required this.success,
    required this.filename,
    required this.format,
    required this.mime,
    required this.base64,
    required this.size,
    required this.jumlahSiswa,
  });

  factory ExportResult.fromJson(Map<String, dynamic> json) => ExportResult(
        success: json['success'] == true,
        filename: (json['filename'] ?? 'raport').toString(),
        format: (json['format'] ?? 'pdf').toString(),
        mime: (json['mime'] ?? '').toString(),
        base64: (json['base64'] ?? '').toString(),
        size: _toInt(json['size']),
        jumlahSiswa: _toInt(json['jumlah_siswa']),
      );

  /// Byte file siap disimpan.
  List<int> get bytes => base64Decode(base64);
}

// ---------- Model: Kategori ----------
class KategoriResult {
  final bool success;
  final int jumlahKategori;
  final int semester;
  final List<KategoriItem> kategori;
  final String deskripsiKategori;

  KategoriResult({
    required this.success,
    required this.jumlahKategori,
    required this.semester,
    required this.kategori,
    required this.deskripsiKategori,
  });

  factory KategoriResult.fromJson(Map<String, dynamic> json) => KategoriResult(
        success: json['success'] == true,
        jumlahKategori: _toInt(json['jumlah_kategori']),
        semester: _toInt(json['semester'] ?? 1),
        kategori: ((json['kategori'] as List?) ?? [])
            .map((e) => KategoriItem.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
        deskripsiKategori: (json['deskripsi_kategori'] ?? '').toString(),
      );
}

class KategoriItem {
  final String category;
  final int jumlahSiswa;
  final int jumlahEntri;
  final String variasiSkor;
  final List<KategoriDetail> detail;

  KategoriItem({
    required this.category,
    required this.jumlahSiswa,
    required this.jumlahEntri,
    required this.variasiSkor,
    required this.detail,
  });

  factory KategoriItem.fromJson(Map<String, dynamic> json) => KategoriItem(
        category: (json['category'] ?? '').toString(),
        // PENTING: server mengirim angka sebagai string -> pakai _toInt.
        jumlahSiswa: _toInt(json['jumlah_siswa']),
        jumlahEntri: _toInt(json['jumlah_entri']),
        variasiSkor: (json['variasi_skor'] ?? '').toString(),
        detail: ((json['detail'] as List?) ?? [])
            .map((e) => KategoriDetail.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
      );
}

class KategoriDetail {
  final String nis;
  final String nama;
  final String? kelas;
  final String? rombel;
  final String skor;

  KategoriDetail({
    required this.nis,
    required this.nama,
    this.kelas,
    this.rombel,
    required this.skor,
  });

  factory KategoriDetail.fromJson(Map<String, dynamic> json) => KategoriDetail(
        nis: (json['nis'] ?? '').toString(),
        nama: (json['nama'] ?? '').toString(),
        kelas: json['kelas']?.toString(),
        rombel: json['rombel']?.toString(),
        skor: (json['skor'] ?? '').toString(),
      );
}

// ---------- Model: Ringkasan Kelas ----------
class KelasResult {
  final bool success;
  final String kelas;
  final String? rombel;
  final int semester;
  final int jumlahSiswa;
  final List<SiswaNilai> siswa;
  final String ringkasanKelas;

  KelasResult({
    required this.success,
    required this.kelas,
    required this.rombel,
    required this.semester,
    required this.jumlahSiswa,
    required this.siswa,
    required this.ringkasanKelas,
  });

  factory KelasResult.fromJson(Map<String, dynamic> json) => KelasResult(
        success: json['success'] == true,
        kelas: (json['kelas'] ?? '').toString(),
        rombel: json['rombel']?.toString(),
        semester: _toInt(json['semester'] ?? 1),
        jumlahSiswa: _toInt(json['jumlah_siswa']),
        siswa: ((json['siswa'] as List?) ?? [])
            .map((e) => SiswaNilai.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
        ringkasanKelas: (json['ringkasan_kelas'] ?? '').toString(),
      );
}

// ---------- Model: Raport Resmi ----------
class ResmiResult {
  final bool success;
  final int jumlahFile;
  final List<ResmiFile> files;

  ResmiResult({
    required this.success,
    required this.jumlahFile,
    required this.files,
  });

  factory ResmiResult.fromJson(Map<String, dynamic> json) => ResmiResult(
        success: json['success'] == true,
        jumlahFile: _toInt(json['jumlah_file']),
        files: ((json['files'] as List?) ?? [])
            .map((e) => ResmiFile.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
      );
}

class ResmiFile {
  final String filename;
  final String format;
  final String mime;
  final String base64;
  final int size;

  ResmiFile({
    required this.filename,
    required this.format,
    required this.mime,
    required this.base64,
    required this.size,
  });

  factory ResmiFile.fromJson(Map<String, dynamic> json) => ResmiFile(
        filename: (json['filename'] ?? 'raport').toString(),
        format: (json['format'] ?? 'pdf').toString(),
        mime: (json['mime'] ?? '').toString(),
        base64: (json['base64'] ?? '').toString(),
        size: _toInt(json['size']),
      );

  List<int> get bytes => base64Decode(base64);
}
