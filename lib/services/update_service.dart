import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_colors.dart';
import '../config/app_strings.dart';
import 'api_service.dart';

/// Metadata rilis yang dikirim server lewat `GET /app/version`.
class AppRelease {
  const AppRelease({
    required this.version,
    required this.build,
    this.notes = '',
    this.androidUrl,
    this.windowsUrl,
    this.mandatory = false,
  });

  final String version;
  final int build;
  final String notes;
  final String? androidUrl;
  final String? windowsUrl;
  final bool mandatory;

  factory AppRelease.fromJson(Map<String, dynamic> j) => AppRelease(
        version: (j['version'] ?? '').toString(),
        build: int.tryParse('${j['build'] ?? 0}') ?? 0,
        notes: (j['notes'] ?? '').toString(),
        androidUrl: (j['android_url'] as String?)?.trim().isEmpty ?? true
            ? null
            : j['android_url'].toString(),
        windowsUrl: (j['windows_url'] as String?)?.trim().isEmpty ?? true
            ? null
            : j['windows_url'].toString(),
        mandatory: j['mandatory'] == true,
      );
}

/// Cek pembaruan aplikasi: bandingkan versi di server dengan versi terpasang,
/// lalu tawarkan unduh + pasang.
///
/// - Windows: unduh installer (.exe dari Inno Setup) ke folder sementara,
///   jalankan, lalu app menutup diri supaya file bisa diganti installer.
/// - Android: buka tautan APK di browser; browser yang mengunduh & memasang
///   (app tidak perlu izin REQUEST_INSTALL_PACKAGES).
class UpdateService {
  /// Apakah [remote] lebih baru dari [local]? Bandingkan angka per bagian
  /// dulu (1.2.0 > 1.1.9), baru nomor build (+7 > +3).
  static bool isNewer({
    required String remote,
    required int remoteBuild,
    required String local,
    required int localBuild,
  }) {
    final r = _parts(remote);
    final l = _parts(local);
    for (var i = 0; i < 3; i++) {
      if (r[i] != l[i]) return r[i] > l[i];
    }
    return remoteBuild > localBuild;
  }

  static List<int> _parts(String v) {
    final p = v
        .split('.')
        .map((e) => int.tryParse(e.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList();
    while (p.length < 3) {
      p.add(0);
    }
    return p;
  }

  /// Ambil manifest rilis. Null kalau server belum punya / tidak bisa dibaca —
  /// kegagalan cek pembaruan tidak boleh mengganggu pemakaian aplikasi.
  static Future<AppRelease?> fetch({Dio? dio}) async {
    try {
      final res = await (dio ?? Dio(BaseOptions(connectTimeout: const Duration(seconds: 8), receiveTimeout: const Duration(seconds: 15))))
          .get<Map<String, dynamic>>('${ApiService.baseUrl}/app/version');
      final data = res.data;
      if (data == null) return null;
      return AppRelease.fromJson(data);
    } catch (_) {
      return null;
    }
  }

  /// Versi aplikasi yang sedang terpasang (dari pubspec: `version: 1.0.0+1`).
  static Future<(String, int)> installedVersion() async {
    final info = await PackageInfo.fromPlatform();
    return (info.version, int.tryParse(info.buildNumber) ?? 0);
  }

  /// Cek pembaruan lalu tampilkan dialog bila ada versi baru.
  /// [silent] = kalau sudah terbaru, tidak menampilkan apa pun.
  static Future<void> check(BuildContext context, {bool silent = true, Dio? dio}) async {
    final release = await fetch(dio: dio);
    if (release == null) {
      if (!silent && context.mounted) {
        _toast(context, AppStrings.tr('Tidak bisa menghubungi server pembaruan.'));
      }
      return;
    }
    final (localVersion, localBuild) = await installedVersion();
    if (!isNewer(
      remote: release.version,
      remoteBuild: release.build,
      local: localVersion,
      localBuild: localBuild,
    )) {
      if (!silent && context.mounted) {
        _toast(context, AppStrings.tr('Aplikasi sudah versi terbaru.'));
      }
      return;
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: !release.mandatory,
      builder: (_) => UpdatePrompt(
        release: release,
        currentVersion: localVersion,
        onLater: release.mandatory ? null : () => Navigator.pop(context),
      ),
    );
  }

  static void _toast(BuildContext context, String msg) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));
  }

  /// Buka tautan unduhan sesuai platform. Dipakai dialog.
  static Future<String?> downloadAndInstall(
    AppRelease release, {
    void Function(double)? onProgress,
  }) async {
    final url = Platform.isWindows ? release.windowsUrl : release.androidUrl;
    if (url == null) return AppStrings.tr('Tautan unduhan belum tersedia untuk perangkat ini.');

    if (!Platform.isWindows) {
      // Browser mengunduh + memasang APK; tidak perlu izin tambahan di app.
      final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      return ok ? null : AppStrings.tr('Tidak bisa membuka tautan unduhan.');
    }

    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}\\ERapor_Setup_${release.version}.exe');
    await Dio().download(
      url,
      file.path,
      onReceiveProgress: (got, total) {
        if (total > 0) onProgress?.call(got / total);
      },
    );
    await Process.start(file.path, const [], runInShell: true);
    return null;
  }
}

/// Isi dialog pembaruan. Dipisah jadi widget supaya bisa diuji tanpa jaringan.
class UpdatePrompt extends StatefulWidget {
  const UpdatePrompt({
    super.key,
    required this.release,
    required this.currentVersion,
    this.onLater,
    this.installer,
  });

  final AppRelease release;
  final String currentVersion;

  /// Null = pembaruan wajib (tidak ada tombol "Nanti").
  final VoidCallback? onLater;

  /// Pengganti proses unduh/pasang saat pengujian.
  final Future<String?> Function(AppRelease, {void Function(double)? onProgress})? installer;

  @override
  State<UpdatePrompt> createState() => _UpdatePromptState();
}

class _UpdatePromptState extends State<UpdatePrompt> {
  double? _progress;
  String? _error;

  Future<void> _install() async {
    setState(() {
      _progress = 0;
      _error = null;
    });
    final fn = widget.installer ?? UpdateService.downloadAndInstall;
    final err = await fn(widget.release, onProgress: (p) {
      if (mounted) setState(() => _progress = p);
    });
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _error = err;
        _progress = null;
      });
      return;
    }
    if (Platform.isWindows) {
      // Installer mengganti file aplikasi — app harus berhenti dulu.
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => AlertDialog(
          title: Text(AppStrings.tr('Installer dibuka')),
          content: Text(AppStrings.tr(
              'Ikuti langkah pemasangan. Aplikasi ini akan ditutup supaya berkasnya bisa diperbarui.')),
          actions: [
            TextButton(
              onPressed: () => exit(0),
              child: Text(AppStrings.tr('Tutup aplikasi sekarang')),
            ),
          ],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.release;
    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.system_update_alt_rounded, color: AppColors.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(AppStrings.tr('Versi baru tersedia'),
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${AppStrings.tr('Versi')} ${r.version}  ·  '
              '${AppStrings.tr('terpasang')} ${widget.currentVersion}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            if (r.notes.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(r.notes),
            ],
            if (_progress != null) ...[
              const SizedBox(height: 16),
              LinearProgressIndicator(value: _progress == 0 ? null : _progress),
              const SizedBox(height: 6),
              Text('${AppStrings.tr('Mengunduh')} ${((_progress ?? 0) * 100).toStringAsFixed(0)}%',
                  style: const TextStyle(fontSize: 12)),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12.5)),
            ],
          ],
        ),
      ),
      actions: [
        if (widget.onLater != null && _progress == null)
          TextButton(onPressed: widget.onLater, child: Text(AppStrings.tr('Nanti'))),
        FilledButton.icon(
          onPressed: _progress == null ? _install : null,
          icon: const Icon(Icons.download_rounded, size: 18),
          label: Text(AppStrings.tr('Perbarui sekarang')),
        ),
      ],
    );
  }
}
