import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../config/app_colors.dart';
import '../config/app_strings.dart';
import '../services/api_service.dart';
import '../utils/notification_helper.dart';

/// Ukuran maksimum sisi terpanjang foto profil setelah dikompres.
///
/// 512px cukup tajam untuk avatar (ditampilkan maks ~120px di layar
/// ber-DPR 3) tapi berkasnya kecil — penting karena foto disimpan di
/// server sekolah, bukan CDN.
const int kPhotoMaxSide = 512;

/// Kualitas JPEG hasil kompresi (0-100). 75 sudah tidak terlihat pecah
/// untuk foto wajah, dan memangkas ukuran drastis dibanding asli.
const int kPhotoQuality = 75;

/// Input foto profil untuk form Tambah/Edit Siswa & Guru.
///
/// - Ketuk kotak foto -> pilih Galeri/Kamera
/// - Ketuk lagi setelah ada foto -> tampil layar penuh (zoom), bisa diganti
/// - Foto otomatis dikompres ke [kPhotoMaxSide] px / kualitas [kPhotoQuality]
///   SEBELUM diunggah, jadi tidak ada file 5 MB masuk ke server
/// - [photoUrl] diisi bila sedang mengedit data yang sudah punya foto
class PhotoFormField extends StatefulWidget {
  /// URL foto yang sudah tersimpan (mode edit).
  final String? photoUrl;

  /// Dipanggil setiap kali foto berubah. `null` = belum ada foto.
  final ValueChanged<String?>? onChanged;

  final String label;

  const PhotoFormField({
    super.key,
    this.photoUrl,
    this.onChanged,
    this.label = 'Foto Profil',
  });

  @override
  State<PhotoFormField> createState() => _PhotoFormFieldState();
}

class _PhotoFormFieldState extends State<PhotoFormField> {
  String? _url;
  File? _localFile; // hasil pilih baru, belum tentu terunggah
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    _url = widget.photoUrl;
  }

  @override
  void didUpdateWidget(covariant PhotoFormField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.photoUrl != widget.photoUrl) {
      _url = widget.photoUrl;
    }
  }

  bool get _hasImage => _localFile != null || (_url != null && _url!.trim().isNotEmpty);

  Future<void> _pick() async {
    if (_uploading) return;
    final picker = ImagePicker();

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
                title: Text(
                  AppStrings.tr('Ambil dari Galeri'),
                  style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textDark),
                ),
                onTap: () => Navigator.pop(ctx, ImageSource.gallery),
              ),
              ListTile(
                leading: Icon(Icons.camera_alt_rounded,
                    color: AppColors.brandText),
                title: Text(
                  AppStrings.tr('Gunakan Kamera'),
                  style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textDark),
                ),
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
      // maxWidth/maxHeight + imageQuality di sini sudah mengecilkan gambar
      // di sisi perangkat, sebelum file menyentuh jaringan.
      final picked = await picker.pickImage(
        source: source,
        maxWidth: kPhotoMaxSide.toDouble(),
        maxHeight: kPhotoMaxSide.toDouble(),
        imageQuality: kPhotoQuality,
      );
      if (picked == null) {
        if (mounted) setState(() => _uploading = false);
        return;
      }

      final file = File(picked.path);
      final bytes = await file.length();
      // Jaring pengaman: kalau masih > 400 KB (kamera tertentu mengabaikan
      // imageQuality), tolak supaya server tidak kebanjiran file besar.
      if (bytes > 400 * 1024) {
        if (mounted) {
          setState(() => _uploading = false);
          NotificationHelper.show(
            context,
            'Foto terlalu besar (${(bytes / 1024).round()} KB). Coba foto lain.',
            isError: true,
          );
        }
        return;
      }

      final url = await ApiService().uploadFile('avatars', file);
      if (!mounted) return;
      setState(() {
        _localFile = file;
        _url = url;
        _uploading = false;
      });
      widget.onChanged?.call(url);
      if (mounted) {
        NotificationHelper.show(
            context, 'Foto siap (${(bytes / 1024).round()} KB)');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _uploading = false);
        NotificationHelper.show(context, 'Gagal mengunggah foto',
            isError: true);
      }
    }
  }

  /// Tampilkan foto ukuran penuh (bisa zoom), dengan tombol ganti/hapus.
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
                    child: _localFile != null
                        ? Image.file(_localFile!, fit: BoxFit.contain)
                        : Image.network(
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
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _pick();
                  },
                  icon: const Icon(Icons.swap_horiz_rounded,
                      color: Colors.white, size: 18),
                  label: const Text('Ganti Foto',
                      style: TextStyle(color: Colors.white)),
                ),
                const SizedBox(width: 12),
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    setState(() {
                      _localFile = null;
                      _url = null;
                    });
                    widget.onChanged?.call(null);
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

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          AppStrings.tr(widget.label),
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: AppColors.textDark,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              // Sudah ada foto -> buka preview. Belum ada -> pilih foto.
              onTap: _hasImage ? _openPreview : _pick,
              child: Stack(
                children: [
                  Container(
                    width: 96,
                    height: 96,
                    decoration: BoxDecoration(
                      color: AppColors.surfaceGray,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _hasImage
                            ? AppColors.borderColor
                            : AppColors.borderColor,
                        width: _hasImage ? 1 : 1.5,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: _buildThumb(),
                  ),
                  if (_uploading)
                    Positioned.fill(
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.black45,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Center(
                          child: SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white),
                          ),
                        ),
                      ),
                    ),
                  if (!_hasImage && !_uploading)
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: Container(
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          color: AppColors.brandSolid,
                          shape: BoxShape.circle,
                          border:
                              Border.all(color: AppColors.cardWhite, width: 2),
                        ),
                        child: const Icon(Icons.add_a_photo_rounded,
                            size: 12, color: Colors.white),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _hasImage
                        ? 'Ketuk foto untuk melihat ukuran penuh'
                        : 'Ketuk kotak untuk memilih foto',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Otomatis dikompres maks $kPhotoMaxSide px '
                    '(kualitas $kPhotoQuality%) supaya ringan.',
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.textMuted,
                      height: 1.4,
                    ),
                  ),
                  if (_hasImage) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton.icon(
                          onPressed: _uploading ? null : _pick,
                          icon: const Icon(Icons.swap_horiz_rounded, size: 15),
                          label: const Text('Ganti',
                              style: TextStyle(fontSize: 12)),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _uploading
                              ? null
                              : () {
                                  setState(() {
                                    _localFile = null;
                                    _url = null;
                                  });
                                  widget.onChanged?.call(null);
                                },
                          icon: Icon(Icons.delete_outline_rounded,
                              size: 15, color: AppColors.errorRed),
                          label: Text('Hapus',
                              style: TextStyle(
                                  fontSize: 12, color: AppColors.errorRed)),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildThumb() {
    if (_localFile != null) {
      return Image.file(_localFile!, fit: BoxFit.cover,
          width: 96, height: 96);
    }
    if (_url != null && _url!.trim().isNotEmpty) {
      return Image.network(
        ApiService.mediaUrlAuth(_url),
        fit: BoxFit.cover,
        width: 96,
        height: 96,
        loadingBuilder: (_, child, p) => p == null
            ? child
            : const Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
        errorBuilder: (_, __, ___) => Icon(Icons.broken_image_outlined,
            color: AppColors.textMuted, size: 26),
      );
    }
    return Center(
      child: Icon(Icons.person_outline_rounded,
          size: 34, color: AppColors.textMuted),
    );
  }
}
