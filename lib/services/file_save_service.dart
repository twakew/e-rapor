import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:file_saver/file_saver.dart';

/// Menyimpan file PDF ke folder **Download publik** di perangkat.
///
/// Di Android kami memakai MethodChannel native (`lapor/files`) yang menulis
/// lewat MediaStore sehingga file muncul di folder Download (mudah ditemukan
/// pengguna). Bila channel itu tidak tersedia (iOS/desktop/web atau kegagalan),
/// kami jatuh ke `file_saver` sebagai cadangan.
class FileSaveService {
  static const MethodChannel _channel = MethodChannel('lapor/files');

  /// Simpan [bytes] sebagai [fileName] (tanpa ekstensi). Mengembalikan path
  /// atau nama file yang dipakai.
  static Future<String> savePdf({
    required String fileName,
    required Uint8List bytes,
  }) async {
    if (Platform.isAndroid) {
      try {
        final path = await _channel.invokeMethod<String>('saveToDownloads', {
          'fileName': '$fileName.pdf',
          'bytes': bytes,
          'mimeType': 'application/pdf',
        });
        if (path != null && path.isNotEmpty) return path;
      } catch (e) {
        debugPrint('saveToDownloads native gagal: $e');
      }
    }
    // Cadangan: file_saver (Android app-private / iOS / desktop).
    return await FileSaver.instance.saveFile(
      name: fileName,
      bytes: bytes,
      fileExtension: 'pdf',
      mimeType: MimeType.pdf,
    );
  }
}
