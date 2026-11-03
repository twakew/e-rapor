import 'dart:async';
import 'dart:io';

/// Status koneksi ke server, dipakai dashboard untuk memilih tampilan:
///
///   - [ServerStatus.online]   : server menjawab, tampilkan data normal.
///   - [ServerStatus.offline]  : perangkat TIDAK punya internet. Dashboard
///     tetap tampil tapi kontennya "memuat" (spinner) — bukan halaman login.
///   - [ServerStatus.down]     : internet ADA tetapi server tidak menjawab.
///     Dashboard menampilkan tulisan "Server Down" + tombol coba lagi.
///
/// Kenapa dibedakan: dua kondisi ini butuh pesan berbeda. Kalau internet yang
/// mati, menyalahkan server itu menyesatkan (dan sebaliknya). Dulu aplikasi
/// tidak membedakan keduanya sehingga pengguna hanya melihat halaman login.
enum ServerStatus { online, offline, down }

/// Pemeriksa koneksi ringan tanpa dependensi tambahan.
///
/// Cara kerja: coba buka socket TCP ke host publik (1.1.1.1:53 dan 8.8.8.8:53)
/// dengan timeout pendek. Kalau salah satu tersambung -> perangkat punya
/// internet. Ini tidak butuh paket `connectivity_plus` sehingga ukuran APK
/// tidak bertambah dan tidak ada izin Android baru.
class ConnectivityProbe {
  ConnectivityProbe._();

  /// Host + port yang dipakai untuk uji konektivitas.
  /// DNS publik dipilih karena hampir selalu terbuka dan sangat cepat.
  static const List<List<Object>> _targets = [
    ['1.1.1.1', 53],
    ['8.8.8.8', 53],
  ];

  /// Apakah perangkat punya jalur internet keluar.
  ///
  /// Sengaja TIDAK memakai domain sekolah: kalau server sekolah yang mati,
  /// fungsi ini tetap harus menjawab "internet ada" supaya aplikasi bisa
  /// membedakan server down dari internet mati.
  static Future<bool> hasInternet({Duration timeout = const Duration(seconds: 4)}) async {
    for (final t in _targets) {
      final host = t[0] as String;
      final port = t[1] as int;
      Socket? sock;
      try {
        sock = await Socket.connect(host, port, timeout: timeout);
        return true;
      } catch (_) {
        // coba target berikutnya
      } finally {
        try {
          sock?.destroy();
        } catch (_) {}
      }
    }
    return false;
  }

  /// Tentukan status lengkap berdasarkan hasil request terakhir.
  ///
  /// [requestFailed] true bila panggilan API terakhir gagal.
  /// [error] pesan error-nya, dipakai membedakan timeout jaringan vs 5xx.
  static Future<ServerStatus> evaluate({
    required bool requestFailed,
    Object? error,
  }) async {
    if (!requestFailed) return ServerStatus.online;

    // Server menjawab tapi dengan error 5xx -> server bermasalah, bukan jaringan.
    final s = (error ?? '').toString().toLowerCase();
    final looksLikeServerError = s.contains('500') ||
        s.contains('502') ||
        s.contains('503') ||
        s.contains('504') ||
        s.contains('internal server');

    final online = await hasInternet();
    if (!online) return ServerStatus.offline;
    if (looksLikeServerError) return ServerStatus.down;

    // Internet ada tapi request gagal (timeout / host tidak terjangkau):
    // anggap server yang tidak dapat dihubungi.
    return ServerStatus.down;
  }
}
