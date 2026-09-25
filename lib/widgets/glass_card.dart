import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:laporsekolaherapor/config/app_colors.dart';

/// Kartu glassmorphism ala "vibe coding".
///
/// Permukaan semi-transparan dengan blur latar + border tipis bercahaya.
/// Di mode terang otomatis jatuh ke kartu putih solid agar kontras teks aman.
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final Color? backgroundColor;
  final bool glow;

  const GlassCard({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.borderRadius = 20,
    this.backgroundColor,
    this.glow = false,
  });

  @override
  Widget build(BuildContext context) {
    final surface = backgroundColor ?? AppColors.glassBg;
    final radius = BorderRadius.circular(borderRadius);

    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(color: AppColors.glassBorder),
        boxShadow: glow
            ? AppColors.brandGlow
            : (AppColors.isDark ? AppColors.glassShadow : AppColors.cardShadow),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          // Blur latar (aurora) DULU, baru tint digambar di atasnya —
          // ini urutan yang benar untuk frosted glass sejati.
          filter: ImageFilter.blur(
            sigmaX: AppColors.isDark ? AppColors.glassBlur : 0,
            sigmaY: AppColors.isDark ? AppColors.glassBlur : 0,
          ),
          child: Container(
            color: surface,
            padding: padding ?? const EdgeInsets.all(16),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Kartu statistik dengan ikon bertint brand, angka besar, dan glow halus.
class GlassStatCard extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;
  final VoidCallback? onTap;
  final Color? iconColor;

  const GlassStatCard({
    super.key,
    required this.icon,
    required this.value,
    required this.label,
    this.onTap,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    final tint = iconColor ?? AppColors.brand;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: GlassCard(
          padding: const EdgeInsets.all(14),
          borderRadius: 18,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: AppColors.isDark ? 0.18 : 0.12),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, color: AppColors.isDark ? tint : tint, size: 18),
              ),
              const SizedBox(height: 12),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textDark,
                  letterSpacing: -0.6,
                  height: 1.0,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: AppColors.textMuted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Background aurora — gradasi vertikal + "blob" cahaya + glow header.
/// Ini kunci efek "vibe coding": cahaya kuat di belakang, kartu glass di
/// atasnya mem-blur cahaya itu sehingga terlihat seperti kaca asli.
class AuroraBackground extends StatelessWidget {
  final Widget child;
  final bool compact;

  const AuroraBackground({super.key, required this.child, this.compact = false});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(gradient: AppColors.pageGradient),
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: Stack(
                children: [
                  // Glow pekat di atas layar (meniru mockup: cahaya biru dari header).
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: compact ? 320 : 420,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: AppColors.headerGlowGradient,
                      ),
                    ),
                  ),
                  Positioned(
                    top: compact ? -80 : -120,
                    right: -70,
                    child: _blob(compact ? 300 : 420, AppColors.auroraSky),
                  ),
                  Positioned(
                    top: compact ? 180 : 260,
                    left: -100,
                    child: _blob(compact ? 280 : 400, AppColors.auroraIndigo),
                  ),
                  Positioned(
                    top: compact ? 460 : 620,
                    right: -90,
                    child: _blob(compact ? 260 : 380, AppColors.auroraSky),
                  ),
                  Positioned(
                    bottom: compact ? -100 : -160,
                    left: -80,
                    child: _blob(compact ? 280 : 400, AppColors.auroraIndigo),
                  ),
                ],
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }

  Widget _blob(double size, Color color) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [color, color.withValues(alpha: 0.0)],
        ),
      ),
    );
  }
}
