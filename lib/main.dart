import 'package:flutter/material.dart';
import 'config/app_strings.dart';
import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:google_fonts/google_fonts.dart';
import 'config/app_colors.dart';
import 'config/theme_controller.dart';
import 'config/locale_controller.dart';
import 'services/api_service.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:media_kit/media_kit.dart';
import 'splash_screen.dart';
import 'utils/push_notification_service.dart';
import 'services/realtime_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // media_kit: pemutar video lintas platform (termasuk Windows/Linux).
  MediaKit.ensureInitialized();

  // Di build rilis, bisukan debugPrint secara global supaya tidak ada data
  // (nama siswa, params API, respons) yang bocor ke log perangkat.
  // Di mode debug tetap aktif untuk memudahkan pengembangan.
  if (kReleaseMode) {
    debugPrint = (String? message, {int? wrapWidth}) {};
  }

  // Muat preferensi bahasa (Indonesia/Inggris) sebelum UI tampil.
  await LocaleController.instance.load();

  // Muat preferensi tema SEBELUM frame pertama digambar. Tanpa ini, splash
  // sempat memakai token warna mode terang walau perangkat sedang gelap
  // (AppColors.isDark masih false) sehingga terjadi kedipan warna.
  await ThemeController.instance.load();
  // Sinkronkan token warna dengan brightness NYATA perangkat sebelum frame
  // pertama, agar splash langsung memakai mode yang benar (tanpa kedipan).
  ThemeController.instance.syncFromPlatform();

  // Inisialisasi localization (Indonesia + Inggris untuk format tanggal).
  await initializeDateFormatting('id_ID', null);
  await initializeDateFormatting('en_US', null);

  // Inisialisasi ApiService
  await ApiService().init();

  // Mulai koneksi realtime (SSE) — data ter-update otomatis tanpa refresh.
  RealtimeService.instance.start();

  // Jalankan service notifikasi (FCM / Firebase Cloud Messaging).
  // Kalau google-services.json belum dipasang, ini gagal dengan aman.
  await PushNotificationService.initialize();
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with LocaleAwareState {
  final _navigatorKey = GlobalKey<NavigatorState>();

  // Menandai perubahan brightness OS → memicu rebuild MaterialApp agar warna
  // adaptif AppColors ikut ter-refresh (lihat didChangeDependencies).
  final ValueNotifier<bool> _themeNotifier = ValueNotifier<bool>(false);

  @override
  void initState() {
    super.initState();

    // Muat preferensi tema (mode gelap/terang/ikut sistem) yang tersimpan.
    ThemeController.instance.load();

    // Inisialisasi pendengar notifikasi dengan navigator key
    PushNotificationService.listenNotifications(_navigatorKey);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Sinkronkan token adaptif AppColors dengan brightness OS — TAPI hanya
    // saat mode = system. Kalau user memilih mode gelap/terang manual,
    // ThemeController yang menentukan (jangan ditimpa brightness OS).
    // PENTING: ubah lewat notifier (bukan langsung ke AppColors.isDark) supaya
    // MaterialApp di-rebuild saat tema berubah. Kalau tidak, warna statis
    // (mis. textDark/textSecondary) tetap memakai nilai lama → teks jadi pudar
    // di mode terang. Ini bug nyata yang terlihat di HP.
    final dark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    if (ThemeController.instance.mode == ThemeMode.system) {
      if (_themeNotifier.value != dark) {
        AppColors.isDark = dark;
        _themeNotifier.value = dark;
      }
    }
  }

  // Komponen tema bersama. Semua warna dari token adaptif AppColors,
  // sehingga theme (terang) dan darkTheme (gelap) otomatis mengikuti isDark.
  ThemeData _buildTheme(ColorScheme scheme) {
    return ThemeData(
      useMaterial3: true,
      // Selaras dengan AppColors (warm monochrome) — jangan dari seed indigo,
      // dulu semua widget Material bawaan berwarna ungu di tengah UI abu-abu.
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.backgroundColor,
      // WAJIB: beri textTheme dasar sesuai brightness, lalu apply warna teks
      // adaptif. Tanpa ini, plusJakartaSansTextTheme() default-nya memakai
      // ThemeData.light().textTheme (teks HITAM) -> di dark mode semua
      // TextField/teks bawaan jadi hitam di atas latar gelap (tak terbaca).
      textTheme: GoogleFonts.plusJakartaSansTextTheme(
        ThemeData(brightness: scheme.brightness, useMaterial3: true).textTheme,
      ).apply(
        bodyColor: scheme.onSurface,
        displayColor: scheme.onSurface,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.cardWhite,
        foregroundColor: AppColors.textDark,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        titleTextStyle: TextStyle(
          color: AppColors.textDark,
          fontSize: 17,
          fontWeight: FontWeight.w700,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.brand,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.textDark,
          side: BorderSide(color: AppColors.borderColor),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.backgroundColor,
        hintStyle: TextStyle(color: AppColors.textMuted),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.brand, width: 1.8),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.cardWhite,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      cardTheme: CardThemeData(
        color: AppColors.cardWhite,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: AppColors.borderColor),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: AppColors.brand),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: AppColors.textSecondary,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.isDark ? const Color(0xFF2C3038) : AppColors.textDark,
        contentTextStyle: const TextStyle(color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? Colors.white : AppColors.textMuted,
        ),
        trackOutlineColor: WidgetStateProperty.all(AppColors.borderColor),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: AppColors.brandSoft,
        labelStyle: TextStyle(color: AppColors.isDark ? const Color(0xFFC7CBF5) : AppColors.brandDark, fontWeight: FontWeight.w600),
        side: BorderSide(color: AppColors.brandSofter),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: AppColors.brand,
        linearTrackColor: AppColors.trackColor,
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: AppColors.brand,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppColors.cardWhite,
        indicatorColor: AppColors.brandSoft,
        surfaceTintColor: Colors.transparent,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 11.5,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w600,
            color: states.contains(WidgetState.selected)
                ? AppColors.brandText
                : AppColors.textSecondary,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 22,
            color: states.contains(WidgetState.selected)
                ? AppColors.brandText
                : AppColors.textSecondary,
          ),
        ),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStateProperty.all(
          AppColors.isDark
              ? Colors.white.withValues(alpha: 0.25)
              : Colors.black.withValues(alpha: 0.25),
        ),
        thickness: WidgetStateProperty.all(6),
        radius: const Radius.circular(4),
      ),
      dividerTheme: DividerThemeData(
        color: AppColors.borderColor,
        thickness: 1,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // ValueListenableBuilder: rebuild MaterialApp + seluruh pohon widget saat
    // brightness OS berubah, sehingga token AppColors yang adaptif diterapkan
    // ulang. Tanpa ini, teks bisa tertinggal memakai warna mode sebelumnya.
    // AnimatedBuilder di luar menangkap perubahan ThemeController (toggle
    // mode gelap manual dari Pengaturan/Profil).
    return AnimatedBuilder(
      animation: Listenable.merge([ThemeController.instance, LocaleController.instance]),
      builder: (context, _) {
        return ValueListenableBuilder<bool>(
          valueListenable: _themeNotifier,
          builder: (context, isDarkNow, _) {
            return MaterialApp(
              navigatorKey: _navigatorKey,
              title: AppStrings.tr('Lapor Sekola e-Rapor'),
              theme: _buildTheme(
                const ColorScheme.light(
                  primary: AppColors.brand,
                  onPrimary: Colors.white,
                  primaryContainer: Color(0xFFE0E7FF),
                  onPrimaryContainer: AppColors.brandDark,
                  secondary: AppColors.sky,
                  onSecondary: Colors.white,
                  secondaryContainer: Color(0xFFE0F2FE),
                  onSecondaryContainer: Color(0xFF0369A1),
                  surface: Color(0xFFFFFFFF),
                  onSurface: Color(0xFF111111),
                  error: Color(0xFF9F2F2D),
                  onError: Colors.white,
                  outline: Color(0xFFEAEAEA),
                  outlineVariant: Color(0xFFEAEAEA),
                ),
              ),
              darkTheme: _buildTheme(
                const ColorScheme.dark(
                  primary: AppColors.brand,
                  onPrimary: Colors.white,
                  primaryContainer: Color(0xFF2A3160),
                  onPrimaryContainer: Color(0xFFE0E7FF),
                  secondary: AppColors.sky,
                  onSecondary: Color(0xFF0B1020),
                  secondaryContainer: Color(0xFF14293B),
                  onSecondaryContainer: Color(0xFF7DD3FC),
                  surface: Color(0xFF151B2E),
                  onSurface: Color(0xFFF1F5F9),
                  error: Color(0xFFE1716E),
                  onError: Color(0xFF151B2E),
                  outline: Color(0xFF232B42),
                  outlineVariant: Color(0xFF232B42),
                ),
              ),
              themeMode: ThemeController.instance.mode,
              locale: LocaleController.instance.locale,
              supportedLocales: LocaleController.supported,
              // WAJIB pakai delegate Global* (bukan Default*) supaya bahasa
              // Indonesia ('id') didukung. DefaultMaterialLocalizations hanya
              // mengenal 'en' -> ganti ke 'id' memicu error
              // "no MaterialLocalizations found" (layar merah sekejap).
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: const SplashScreen(),
              debugShowCheckedModeBanner: false,
            );
          },
        );
      },
    );
  }
}
