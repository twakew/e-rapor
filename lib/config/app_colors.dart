import 'package:flutter/material.dart';

/// Design tokens — dark mode "tenang" (bukan neon/AI-slop).
///
/// Prinsip:
///  - Dark mode = near-black NETRAL + permukaan solid-gelap + SATU aksen
///    (indigo→sky) yang dipakai hemat. Bukan gradasi ungu-biru pekat,
///    bukan glow neon di mana-mana.
///  - Light mode = cool off-white, tetap bersih dan terang.
///  - Warna hanya punya arti untuk STATUS (hadir/lulus = hijau, proses =
///    kuning, alpa = merah). Ikon/kartu dekoratif tetap netral.
class AppColors {
  // Dipanggil dari _MyAppState.didChangeDependencies — nilai true saat OS gelap.
  static bool isDark = false;

  // --- Core Palette (tetap konstan, kontras aman di dua mode) ---
  static const Color primary = Color(0xFF111111); // Charcoal (light) — lihat _darkValue
  static const Color secondary = Color(0xFF2F3437);
  static const Color accent = Color(0xFFF7F6F3);

  // --- Brand Accent (CTA, fokus, highlight) ---
  // Indigo sebagai warna inti, dengan Sky sebagai pasangan gradient.
  static const Color brand = Color(0xFF6366F1); // Indigo 500
  static const Color brandDark = Color(0xFF4F46E5); // Indigo 600
  static const Color sky = Color(0xFF38BDF8); // Sky 400 — ujung gradient
  static const Color skyDark = Color(0xFF0EA5E9); // Sky 500

  // Gradient utama: sky → indigo. Dipakai HEMAT (tombol CTA utama, FAB).
  static const LinearGradient brandGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [sky, brand],
  );

  // Gradient lembut untuk latar hero/header (glow). Sangat halus di dark mode
  // agar tidak jadi blok biru.
  static LinearGradient get heroGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? const [Color(0x142E7CE6), Color(0x0F4F46E5)]
            : const [Color(0x1F38BDF8), Color(0x146366F1)],
      );

  // --- Brand Tints (state aktif, container M3) ---
  // Dark: netral kebiruan yang kalem, bukan indigo pekat.
  static Color get brandSoft => isDark ? const Color(0xFF1A1F2E) : const Color(0xFFEEF2FF);
  static Color get brandSofter => isDark ? const Color(0xFF232A3D) : const Color(0xFFE0E7FF);
  // Warna brand untuk teks/ikon di atas brandSoft — dicerahkan saat gelap agar terbaca
  static Color get brandText => isDark ? const Color(0xFFA5B4FC) : brandDark;
  // Warna brand untuk teks/ikon di atas cardWhite/backgroundColor — dicerahkan saat gelap
  static Color get brandInk => isDark ? const Color(0xFFA5B4FC) : const Color(0xFF111111);
  // Isian tombol solid — gelap pakai indigo agar terlihat, terang tetap charcoal
  static Color get brandSolid => isDark ? brand : const Color(0xFF111111);

  // Tint sky untuk aksen ikon/avatar.
  static Color get skySoft => isDark ? const Color(0xFF15222E) : const Color(0xFFE0F2FE);
  static Color get skyText => isDark ? const Color(0xFF7DD3FC) : const Color(0xFF0369A1);

  // --- Backgrounds ---
  // Dark: near-black netral (cool) — bukan navy ungu. Light: cool off-white.
  static Color get backgroundColor => isDark ? const Color(0xFF0A0C11) : const Color(0xFFF6F8FC);
  // Permukaan halaman yang dirender DI DALAM AuroraBackground (halaman
  // embedded di dashboard). Di dark mode harus TRANSPARAN agar latar
  // belakangnya tembus; kalau opaque, kedalaman latar hilang.
  static Color get pageSurface => isDark ? Colors.transparent : backgroundColor;
  // Kartu: di dark mode pakai permukaan gelap solid (alpha tinggi) — bukan
  // kaca transparan pekat yang bikin tampilan "berlumpur".
  static Color get cardWhite => isDark
      ? const Color(0xFF14161D).withValues(alpha: 0.92)
      : const Color(0xFFFFFFFF);
  static Color get surfaceGray => isDark ? const Color(0xFF0F1117) : const Color(0xFFF9FAFC);

  // --- Text (gelap = versi redup, tetap AA di atas cardWhite mode gelap) ---
  static Color get textDark => isDark ? const Color(0xFFF1F5F9) : const Color(0xFF111111);
  static Color get textSecondary => isDark ? const Color(0xFFCBD5E1) : const Color(0xFF5F5F5C);
  // Dicerahkan sedikit di mode gelap: label kecil (10-11px) butuh kontras lebih
  // tinggi agar terbaca; light mode tidak berubah.
  static Color get textMuted => isDark ? const Color(0xFF94A3B8) : const Color(0xFF6B7280);

  // --- Borders & Dividers ---
  static Color get borderColor => isDark ? const Color(0xFF23262F) : const Color(0xFFEAEAEA);
  // Track progress bar — harus terlihat di atas cardWhite mode gelap
  static Color get trackColor => isDark ? const Color(0xFF262A33) : const Color(0xFFF1F5F9);

  // --- Glassmorphism (vibe coding) ---
  // Kartu gelap solid-tembus dengan border tipis: cukup "kaca" untuk terasa
  // premium, tapi tidak berlumpur. Efek glow dipakai SANGAT hemat.
  static Color get glassBg => isDark
      ? const Color(0xFF14161D).withValues(alpha: 0.92)
      : Colors.white;
  static Color get glassBorder =>
      isDark ? Colors.white.withValues(alpha: 0.07) : const Color(0xFFEAEAEA);
  static Color get glassBgStrong => isDark
      ? const Color(0xFF181B23).withValues(alpha: 0.97)
      : Colors.white;
  // Blur untuk BackdropFilter kartu kaca (dikurangi agar tidak berat/berlumpur).
  static const double glassBlur = 12;

  // Aurora blobs — cahaya di latar belakang (sky + indigo).
  // DIBUAT SANGAT HALUS: hanya memberi sedikit kedalaman di tepi layar,
  // tidak lagi membuat seluruh layar jadi biru-ungu.
  static Color get auroraSky => sky.withValues(alpha: isDark ? 0.16 : 0.18);
  static Color get auroraIndigo => brand.withValues(alpha: isDark ? 0.13 : 0.15);
  // Warna latar gradasi vertikal — hampir rata (near-black), bukan gradasi pekat.
  static LinearGradient get pageGradient => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isDark
            ? const [Color(0xFF0D0F15), Color(0xFF0A0C11), Color(0xFF08090D)]
            : const [Color(0xFFF8FAFF), Color(0xFFF6F8FC), Color(0xFFF2F6FC)],
      );

  // Gradient header/hero — pendaran biru HALUS di atas layar.
  // Satu hue saja (biru), alpha rendah, meluruh ke transparan. Ini yang
  // membedakan "premium tenang" dari "neon AI slop".
  static LinearGradient get headerGlowGradient => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isDark
            ? const [Color(0x263B82F6), Color(0x123B82F6), Color(0x000A0C11)]
            : const [Color(0xFFE0E7FF), Color(0xFFEEF2FF), Color(0x00FFFFFF)],
      );

  // --- Muted Pastel Accents (Semantic) ---
  static Color get paleRed => isDark ? const Color(0xFF2A1A1E) : const Color(0xFFFDEBEC);
  static Color get paleRedText => isDark ? const Color(0xFFE9A9A7) : const Color(0xFF9F2F2D);
  static Color get paleBlue => isDark ? const Color(0xFF16202B) : const Color(0xFFE1F3FE);
  static Color get paleBlueText => isDark ? const Color(0xFFA3CDEB) : const Color(0xFF1F6C9F);
  static Color get paleGreen => isDark ? const Color(0xFF16211A) : const Color(0xFFEDF3EC);
  static Color get paleGreenText => isDark ? const Color(0xFFADD1A9) : const Color(0xFF346538);
  static Color get paleYellow => isDark ? const Color(0xFF241F12) : const Color(0xFFFBF3DB);
  static Color get paleYellowText => isDark ? const Color(0xFFE5CA84) : const Color(0xFF956400);

  // --- Neutral Icon Tile (BENTO) ---
  // Untuk ikon/kartu dekoratif: pakai netral, BUKAN warna. Warna hanya untuk
  // status (hadir/lulus = hijau, proses = kuning, alpa = merah). Ini bikin
  // warna punya arti, bukan sekadar hiasan.
  static Color get iconTileBg => isDark ? const Color(0xFF1A1D25) : const Color(0xFFF1F1EF);
  static Color get iconTileFg => isDark ? const Color(0xFFCBD5E1) : const Color(0xFF5F5F5C);
  // Radius bento standar — 16px: tetap modern, tapi tidak "bubble" kekanak-kanakan.
  static const double bentoRadius = 16;
  static const double bentoGap = 12;

  // --- Semantic Colors (Desaturated) ---
  static Color get errorRed => isDark ? const Color(0xFFE1716E) : const Color(0xFF9F2F2D);
  static Color get successGreen => isDark ? const Color(0xFF7FC184) : const Color(0xFF346538);
  static Color get warningAmber => isDark ? const Color(0xFFDCB057) : const Color(0xFF956400);
  static Color get infoBlue => isDark ? const Color(0xFF7FB9E0) : const Color(0xFF1F6C9F);

  // --- Attendance Status ---
  static Color get hadir => paleGreen;
  static Color get hadirText => paleGreenText;
  static Color get izin => paleYellow;
  static Color get izinText => paleYellowText;
  static Color get sakit => paleBlue;
  static Color get sakitText => paleBlueText;
  static Color get alfa => paleRed;
  static Color get alfaText => paleRedText;

  // --- Core adaptif (dipakai sebagai tint ikon/avatar — gelap = terang) ---
  static Color get primaryAdaptive => isDark ? const Color(0xFFE2E5EA) : primary;
  static Color get secondaryAdaptive => isDark ? const Color(0xFFC5C9D0) : secondary;
  static Color get accentAdaptive => isDark ? const Color(0xFF1A1D25) : accent;

  // --- Ultra-Subtle Shadows ---
  static List<BoxShadow> get cardShadow => [
    BoxShadow(
      color: Colors.black.withValues(alpha: isDark ? 0.0 : 0.035),
      blurRadius: 12,
      offset: const Offset(0, 4),
    ),
  ];

  static List<BoxShadow> get subtleShadow => [
    BoxShadow(
      color: Colors.black.withValues(alpha: isDark ? 0.0 : 0.01),
      blurRadius: 8,
      offset: const Offset(0, 2),
    ),
  ];

  static List<BoxShadow> get elevatedShadow => [
    BoxShadow(
      color: Colors.black.withValues(alpha: isDark ? 0.0 : 0.03),
      blurRadius: 12,
      offset: const Offset(0, 4),
    ),
  ];

  /// Glow lembut berwarna brand — dipakai tombol CTA & elemen fokus.
  /// Dikurangi drastis di dark mode: glow neon tebal = ciri "AI slop".
  static List<BoxShadow> get brandGlow => [
    BoxShadow(
      color: brand.withValues(alpha: isDark ? 0.18 : 0.25),
      blurRadius: 16,
      offset: const Offset(0, 6),
    ),
  ];

  /// Shadow gelap untuk kartu — memberi kesan kartu "mengambang".
  /// Di dark mode pakai bayangan netral (bukan berwarna) agar tidak kotor.
  static List<BoxShadow> get glassShadow => [
    BoxShadow(
      color: Colors.black.withValues(alpha: isDark ? 0.40 : 0.04),
      blurRadius: 16,
      offset: const Offset(0, 6),
    ),
  ];

  // --- Hero Section ---
  static Color get heroBackground => isDark ? const Color(0xFF14161D) : const Color(0xFFF7F6F3);
  static Color get heroText => textDark;
  static Color get heroBadge => isDark ? const Color(0xFF1A1D25) : const Color(0xFFEAEAEA);
  static Color get heroBadgeText => isDark ? const Color(0xFFD5D7DC) : const Color(0xFF2F3437);

  // --- Chart Colors ---
  static Color get chartGreen => isDark ? const Color(0xFF7FBF83) : const Color(0xFF346538);
  static Color get chartBlue => isDark ? const Color(0xFF82B8DE) : const Color(0xFF1F6C9F);
  static Color get chartAmber => isDark ? const Color(0xFFDCB057) : const Color(0xFF956400);
  static Color get chartGray => isDark ? const Color(0xFF9A9A97) : const Color(0xFF787774);

  // --- QR Scanner ---
  // Garis pemindai tampil di atas feed kamera (latar gelap). Mode terang tetap
  // hitam seperti semula (tidak diubah); mode gelap dibuat TERANG agar terlihat.
  static Color get scanLine => isDark ? const Color(0xFF38BDF8) : primary;
}
