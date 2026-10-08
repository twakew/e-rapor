import 'dart:async';
import '../config/locale_controller.dart';
import '../config/app_strings.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:laporsekolaherapor/config/app_colors.dart';
import '../services/api_service.dart';
import '../utils/notification_helper.dart';

/// Halaman Absensi QR Code — tampilan full-page sesuai mockup "vibe coding":
/// viewfinder dengan sudut neon menyala, judul "Arahkan ke QR Siswa",
/// pill sesi hari ini, dan counter kehadiran real-time.
class QrAbsensiPage extends StatefulWidget {
  const QrAbsensiPage({super.key, this.isEmbedded = false});

  /// Transparan saat embedded di dashboard agar aurora tembus.
  final bool isEmbedded;

  @override
  State<QrAbsensiPage> createState() => _QrAbsensiPageState();
}

class _QrAbsensiPageState extends State<QrAbsensiPage> with LocaleAwareState, SingleTickerProviderStateMixin {
  final apiService = ApiService();
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
  );

  late AnimationController _pulseController;
  late Animation<double> _pulse;

  // Counter kehadiran hari ini (data nyata dari backend).
  int _hadirCount = 0;
  int _totalSiswa = 0;
  bool _loadingStats = true;

  // Debounce agar 1 QR tidak terbaca berkali-kali.
  DateTime _lastScanAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _processing = false;

  Color get accent => AppColors.sky;
  Color get textDark => AppColors.textDark;
  Color get textSecondary => AppColors.textSecondary;
  Color get textMuted => AppColors.textMuted;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);
    _pulse = Tween<double>(begin: 0.35, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
    _loadStats();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _controller.dispose();
    super.dispose();
  }

  String get _todayStr {
    final now = DateTime.now();
    return "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";
  }

  Future<void> _loadStats() async {
    try {
      final students = await apiService.getTable('students');
      final att = await apiService.getTable('attendance', queryParameters: {'date': _todayStr});
      final aktif = students.where((s) => s['status']?.toString().toLowerCase() != 'lulus').toList();
      final hadir = att.where((a) => a['status']?.toString() == 'Hadir').length;
      if (mounted) {
        setState(() {
          _totalSiswa = aktif.length;
          _hadirCount = hadir;
          _loadingStats = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _loadingStats = false);
    }
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_processing) return;
    // Debounce 2.5 detik agar QR yang sama tidak tersimpan berulang.
    final now = DateTime.now();
    if (now.difference(_lastScanAt) < const Duration(milliseconds: 2500)) return;

    final raw = capture.barcodes.isNotEmpty ? capture.barcodes.first.rawValue : null;
    if (raw == null || raw.trim().isEmpty) return;

    _lastScanAt = now;
    _processing = true;
    final nis = raw.trim();

    try {
      final students = await apiService.getTable('students', queryParameters: {'nis': nis});
      final student = students.isNotEmpty ? students.first : null;

      if (student == null) {
        if (mounted) NotificationHelper.show(context, 'NIS $nis tidak terdaftar.', isError: true);
        return;
      }
      if (student['status']?.toString().toLowerCase() == 'lulus') {
        if (mounted) NotificationHelper.show(context, '${student['name']} sudah lulus.', isError: true);
        return;
      }

      await apiService.upsert('attendance', [
        {'student_id': student['id'], 'date': _todayStr, 'status': 'Hadir'}
      ], conflictColumn: 'student_id,date');

      if (mounted) {
        NotificationHelper.show(context, 'HADIR: ${student['name']} ($nis)');
        _loadStats();
      }
    } catch (e) {
      if (mounted) NotificationHelper.show(context, 'Gagal proses QR: $e', isError: true);
    } finally {
      _processing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 600;
    return Scaffold(
      backgroundColor: widget.isEmbedded ? AppColors.pageSurface : const Color(0xFF060A16),
      body: Stack(
        children: [
          // Kamera mengisi seluruh layar.
          Positioned.fill(
            child: MobileScanner(
              controller: _controller,
              onDetect: _onDetect,
              errorBuilder: (context, error) => Container(
                color: const Color(0xFF060A16),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.no_photography_rounded, color: Colors.white.withValues(alpha: 0.5), size: 48),
                        const SizedBox(height: 12),
                        Text(
                          'Kamera tidak tersedia.\nIzinkan akses kamera untuk scan QR.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),

          // Overlay: mask gelap + sudut neon menyala.
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _QrViewfinderPainter(accent: accent, pulse: _pulse),
              ),
            ),
          ),

          // Header
          Positioned(
            top: 0, left: 0, right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Row(
                  children: [
                    if (widget.isEmbedded)
                      _circleBtn(Icons.arrow_back_ios_new_rounded, () {
                        if (Navigator.canPop(context)) Navigator.pop(context);
                      }),
                    Expanded(
                      child: Text(
                        AppStrings.tr('Absensi QR Code'),
                        textAlign: widget.isEmbedded ? TextAlign.center : TextAlign.left,
                        style: TextStyle(
                          color: textDark,
                          fontWeight: FontWeight.w900,
                          fontSize: isMobile ? 19 : 22,
                          letterSpacing: -0.4,
                        ),
                      ),
                    ),
                    _circleBtn(Icons.flashlight_on_rounded, () => _controller.toggleTorch()),
                    const SizedBox(width: 8),
                    _circleBtn(Icons.flip_camera_ios_rounded, () => _controller.switchCamera()),
                  ],
                ),
              ),
            ),
          ),

          // Panduan di bawah viewfinder
          Positioned(
            left: 24, right: 24, bottom: 0,
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 12),
                  Text(
                    AppStrings.tr('Arahkan ke QR Siswa'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: textDark,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    AppStrings.tr('Pastikan QR code dalam kotak untuk mencatat kehadiran'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: textSecondary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Pill sesi hari ini
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: accent.withValues(alpha: 0.4)),
                      boxShadow: [
                        BoxShadow(color: accent.withValues(alpha: 0.25), blurRadius: 18, spreadRadius: 1),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.schedule_rounded, size: 15, color: accent),
                        const SizedBox(width: 8),
                        Text(
                          AppStrings.tr('Sesi hari ini : 08:00 - 09:00 WIB'),
                          style: TextStyle(
                            color: textDark,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.1,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Counter kehadiran
                  Text(
                    _loadingStats
                        ? 'Memuat kehadiran...'
                        : 'Hadir hari ini: $_hadirCount dari $_totalSiswa siswa',
                    style: TextStyle(
                      color: textMuted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _circleBtn(IconData icon, VoidCallback onTap) {
    return Material(
      color: AppColors.glassBgStrong,
      shape: const CircleBorder(),
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.glassBorder),
          ),
          child: Icon(icon, color: textDark, size: 20),
        ),
      ),
    );
  }
}

/// Painter viewfinder: area tengah transparan, sekeliling gelap,
/// dengan 4 sudut neon yang berdenyut (pulse).
class _QrViewfinderPainter extends CustomPainter {
  _QrViewfinderPainter({required this.accent, required this.pulse});

  final Color accent;
  final Animation<double> pulse;

  @override
  void paint(Canvas canvas, Size size) {
    final double side = size.width * 0.68;
    final Rect rect = Rect.fromCenter(
      center: Offset(size.width / 2, size.height * 0.44),
      width: side,
      height: side,
    );

    // Mask gelap di luar kotak.
    final Paint mask = Paint()..color = Colors.black.withValues(alpha: 0.62);
    final Path maskPath = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(28)))
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(maskPath, mask);

    // Border tipis lembut mengelilingi kotak.
    final Paint softBorder = Paint()
      ..color = Colors.white.withValues(alpha: 0.12)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(28)), softBorder);

    // Sudut neon berdenyut.
    final double glow = pulse.value;
    final Paint corner = Paint()
      ..color = accent.withValues(alpha: 0.55 + 0.45 * glow)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    final Paint cornerGlow = Paint()
      ..color = accent.withValues(alpha: 0.28 * glow)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 16
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);

    const double len = 42;
    const double r = 28;

    Path corners() {
      final p = Path();
      // kiri-atas
      p.moveTo(rect.left, rect.top + len);
      p.lineTo(rect.left, rect.top + r);
      p.arcToPoint(Offset(rect.left + r, rect.top), radius: const Radius.circular(r));
      p.lineTo(rect.left + len, rect.top);
      // kanan-atas
      p.moveTo(rect.right - len, rect.top);
      p.lineTo(rect.right - r, rect.top);
      p.arcToPoint(Offset(rect.right, rect.top + r), radius: const Radius.circular(r));
      p.lineTo(rect.right, rect.top + len);
      // kanan-bawah
      p.moveTo(rect.right, rect.bottom - len);
      p.lineTo(rect.right, rect.bottom - r);
      p.arcToPoint(Offset(rect.right - r, rect.bottom), radius: const Radius.circular(r));
      p.lineTo(rect.right - len, rect.bottom);
      // kiri-bawah
      p.moveTo(rect.left + len, rect.bottom);
      p.lineTo(rect.left + r, rect.bottom);
      p.arcToPoint(Offset(rect.left, rect.bottom - r), radius: const Radius.circular(r));
      p.lineTo(rect.left, rect.bottom - len);
      return p;
    }

    final path = corners();
    canvas.drawPath(path, cornerGlow);
    canvas.drawPath(path, corner);
  }

  @override
  bool shouldRepaint(covariant _QrViewfinderPainter old) =>
      old.pulse.value != pulse.value || old.accent != accent;
}
