import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../config/app_colors.dart';
import '../config/app_strings.dart';
import '../services/api_service.dart';
import '../utils/notification_helper.dart';

/// Avatar kecil untuk halaman DAFTAR (read-only, tanpa aksi upload).
///
/// Menampilkan foto dari [photoUrl] bila ada, kalau tidak inisial nama.
/// Dipakai di daftar guru/siswa supaya foto yang diunggah di halaman Detail
/// ikut tampil di list — bukan hanya huruf awal nama.
class MiniAvatar extends StatelessWidget {
  final String? photoUrl;
  final String? name;
  final double radius;
  final Color? background;
  final Color? foreground;

  const MiniAvatar({
    super.key,
    this.photoUrl,
    this.name,
    this.radius = 16,
    this.background,
    this.foreground,
  });

  String get _initial {
    final n = (name ?? '').trim();
    if (n.isEmpty) return '?';
    return n[0].toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final hasPhoto = photoUrl != null && photoUrl!.trim().isNotEmpty;
    final bg = background ?? AppColors.brandSoft;
    final fg = foreground ?? AppColors.brandText;

    if (hasPhoto) {
      return CircleAvatar(
        radius: radius,
        backgroundColor: bg,
        backgroundImage: NetworkImage(ApiService.mediaUrlAuth(photoUrl)),
        onBackgroundImageError: (_, __) {},
      );
    }
    return CircleAvatar(
      radius: radius,
      backgroundColor: bg,
      child: Text(
        _initial,
        style: TextStyle(
          color: fg,
          fontWeight: FontWeight.bold,
          fontSize: radius * 0.82,
        ),
      ),
    );
  }
}

/// Avatar profil (siswa / guru) yang bisa diisi foto.
///
/// Menampilkan:
///  - foto dari [photoUrl] bila ada (lewat [ApiService.mediaUrlAuth] supaya
///    token ikut terkirim — /uploads dijaga JWT),
///  - inisial nama bila belum ada foto.
///
/// Ketuk avatar (hanya bila [editable]) untuk memilih Galeri / Kamera,
/// upload ke server, lalu simpan URL-nya ke tabel lewat [onSaved].
///
/// Kenapa dipisah jadi widget: dipakai di Detail Siswa & Detail Guru, dan
/// logika pilih-upload-simpan gampang tercecer kalau diduplikasi.
class ProfilePhotoAvatar extends StatefulWidget {
  /// URL foto yang tersimpan (boleh null).
  final String? photoUrl;

  /// Nama untuk inisial saat foto kosong.
  final String? name;

  final double size;

  /// Hanya staf (bukan 'User') yang boleh mengubah.
  final bool editable;

  /// Dipanggil setelah upload sukses dengan URL publik foto.
  final Future<void> Function(String url)? onSaved;

  const ProfilePhotoAvatar({
    super.key,
    this.photoUrl,
    this.name,
    this.size = 90,
    this.editable = false,
    this.onSaved,
  });

  @override
  State<ProfilePhotoAvatar> createState() => _ProfilePhotoAvatarState();
}

class _ProfilePhotoAvatarState extends State<ProfilePhotoAvatar> {
  bool _uploading = false;
  late String? _url = widget.photoUrl;

  @override
  void didUpdateWidget(covariant ProfilePhotoAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.photoUrl != widget.photoUrl) {
      _url = widget.photoUrl;
    }
  }

  String get _initial {
    final n = (widget.name ?? '').trim();
    if (n.isEmpty) return '?';
    return n[0].toUpperCase();
  }

  Future<void> _pickAndUpload() async {
    if (!widget.editable || _uploading) return;

    final picker = ImagePicker();
    final isMobile = MediaQuery.of(context).size.width < 900;

    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        child: Container(
          margin: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.cardWhite,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.borderColor),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(Icons.photo_library_rounded,
                    color: AppColors.brandText),
                title: Text(AppStrings.tr('Ambil dari Galeri'),
                    style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppColors.textDark)),
                onTap: () => Navigator.pop(ctx, ImageSource.gallery),
              ),
              ListTile(
                leading: Icon(Icons.camera_alt_rounded,
                    color: AppColors.brandText),
                title: Text(AppStrings.tr('Gunakan Kamera'),
                    style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppColors.textDark)),
                onTap: () => Navigator.pop(ctx, ImageSource.camera),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );

    if (source == null) return;

    setState(() => _uploading = true);
    try {
      File? file;
      if (source == ImageSource.gallery && !isMobile && !kIsWeb) {
        // Desktop: image_picker tetap bisa, tapi kualitas diatur di bawah.
        final x = await picker.pickImage(
          source: ImageSource.gallery,
          maxWidth: 512,
          maxHeight: 512,
          imageQuality: 75,
        );
        if (x != null) file = File(x.path);
      } else {
        final x = await picker.pickImage(
          source: source,
          maxWidth: 512,
          maxHeight: 512,
          imageQuality: 75,
        );
        if (x != null) file = File(x.path);
      }

      if (file == null) {
        if (mounted) setState(() => _uploading = false);
        return;
      }

      final url = await ApiService().uploadFile('avatars', file);
      if (!mounted) return;
      setState(() {
        _url = url;
        _uploading = false;
      });
      await widget.onSaved?.call(url);
      if (mounted) {
        NotificationHelper.show(context, 'Foto profil diperbarui');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _uploading = false);
        NotificationHelper.show(context, 'Gagal mengunggah foto',
            isError: true);
      }
    }
  }

  /// Tampilkan foto ukuran penuh (bisa di-zoom) di halaman Detail.
  ///
  /// Ini yang dijalankan saat foto diklik — bukan langsung membuka galeri.
  /// Tombol ganti/hapus tetap tersedia di dalam preview.
  void _openPreview() {
    showDialog(
      context: context,
      barrierColor: Colors.black87,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Expanded(
              child: GestureDetector(
                onTap: () => Navigator.pop(ctx),
                child: InteractiveViewer(
                  minScale: 0.8,
                  maxScale: 4,
                  child: Center(
                    child: Image.network(
                      ApiService.mediaUrlAuth(_url),
                      fit: BoxFit.contain,
                      loadingBuilder: (_, child, p) => p == null
                          ? child
                          : const Center(
                              child: CircularProgressIndicator(
                                  color: Colors.white)),
                      errorBuilder: (_, __, ___) => const Center(
                        child: Text('Foto gagal dimuat',
                            style: TextStyle(color: Colors.white70)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (widget.editable)
                  TextButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _pickAndUpload();
                    },
                    icon: const Icon(Icons.swap_horiz_rounded,
                        color: Colors.white, size: 18),
                    label: const Text('Ganti Foto',
                        style: TextStyle(color: Colors.white)),
                  ),
                const SizedBox(width: 12),
                if (widget.editable)
                  TextButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _removePhoto();
                    },
                    icon: const Icon(Icons.delete_outline_rounded,
                        color: Colors.white70, size: 18),
                    label: const Text('Hapus',
                        style: TextStyle(color: Colors.white70)),
                  ),
                const SizedBox(width: 12),
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Tutup',
                      style: TextStyle(color: Colors.white70)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _removePhoto() async {
    if (!widget.editable || _uploading) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(AppStrings.tr('Hapus Foto'),
            style: const TextStyle(fontWeight: FontWeight.bold)),
        content: Text(AppStrings.tr('Foto profil akan dihapus. Lanjutkan?')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(AppStrings.tr('Batal'))),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.errorRed),
            child: Text(AppStrings.tr('Hapus'),
                style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() {
      _url = null;
      _uploading = true;
    });
    try {
      await widget.onSaved?.call('');
      if (mounted) {
        setState(() => _uploading = false);
        NotificationHelper.show(context, 'Foto profil dihapus');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _uploading = false);
        NotificationHelper.show(context, 'Gagal menghapus foto',
            isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasPhoto = _url != null && _url!.trim().isNotEmpty;

    Widget inner;
    if (hasPhoto) {
      inner = Image.network(
        ApiService.mediaUrlAuth(_url),
        width: widget.size,
        height: widget.size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _initialsBox(),
      );
    } else {
      inner = _initialsBox();
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          // Ada foto -> tampilkan ukuran penuh. Belum ada -> pilih foto.
          onTap: hasPhoto
              ? _openPreview
              : (widget.editable ? _pickAndUpload : null),
          child: Stack(
            children: [
              Container(
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.brandSoft,
                  border: Border.all(color: AppColors.borderColor, width: 2),
                ),
                clipBehavior: Clip.antiAlias,
                child: inner,
              ),
              if (_uploading)
                Positioned.fill(
                  child: Container(
                    decoration: const BoxDecoration(
                      color: Colors.black38,
                      shape: BoxShape.circle,
                    ),
                    child: const Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              if (widget.editable && !_uploading)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: AppColors.brandSolid,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.cardWhite, width: 2),
                    ),
                    child: Icon(Icons.photo_camera_rounded,
                        size: 13,
                        color: AppColors.isDark
                            ? Colors.white
                            : Colors.white),
                  ),
                ),
            ],
          ),
        ),
        if (widget.editable && hasPhoto) ...[
          const SizedBox(height: 6),
          InkWell(
            onTap: _removePhoto,
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: Text(
                AppStrings.tr('Hapus Foto'),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.errorRed,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _initialsBox() {
    return Center(
      child: Text(
        _initial,
        style: TextStyle(
          fontSize: widget.size * 0.38,
          fontWeight: FontWeight.bold,
          color: AppColors.brandText,
        ),
      ),
    );
  }
}
