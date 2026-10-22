import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_colors.dart';

/// Pengendali tema global (mode terang / gelap / ikut sistem).
///
/// Dipakai oleh [MyApp] (MaterialApp.themeMode) dan halaman Pengaturan/Profil
/// (toggle "Mode Gelap"). Nilai disimpan di SharedPreferences agar bertahan
/// setelah aplikasi ditutup.
class ThemeController extends ChangeNotifier {
  static final ThemeController instance = ThemeController._();
  ThemeController._();

  static const String _prefKey = 'theme_mode';

  ThemeMode _mode = ThemeMode.system;
  ThemeMode get mode => _mode;

  /// true bila UI saat ini gelap (dipakai toggle di Pengaturan/Profil).
  bool get isDark => _mode == ThemeMode.dark;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_prefKey);
    switch (saved) {
      case 'dark':
        _mode = ThemeMode.dark;
        break;
      case 'light':
        _mode = ThemeMode.light;
        break;
      default:
        _mode = ThemeMode.system;
    }
    _syncAppColors();
    notifyListeners();
  }

  Future<void> setMode(ThemeMode mode) async {
    _mode = mode;
    _syncAppColors();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefKey,
      mode == ThemeMode.dark
          ? 'dark'
          : (mode == ThemeMode.light ? 'light' : 'system'),
    );
  }

  /// Toggle sederhana untuk switch "Mode Gelap" di UI.
  Future<void> setDark(bool dark) =>
      setMode(dark ? ThemeMode.dark : ThemeMode.light);

  /// Sinkronkan token adaptif AppColors dengan mode efektif.
  ///
  /// Saat mode = system, [MyApp.didChangeDependencies] yang menentukan dari
  /// brightness OS; di sini kita hanya menangani override manual.
  void _syncAppColors() {
    if (_mode == ThemeMode.dark) {
      AppColors.isDark = true;
    } else if (_mode == ThemeMode.light) {
      AppColors.isDark = false;
    }
  }

  /// Sinkronkan [AppColors.isDark] dari kondisi NYATA perangkat.
  ///
  /// Dipanggil dari main() SEBELUM runApp supaya frame pertama (splash)
  /// sudah memakai warna yang benar. Tanpa ini, saat mode = system nilai
  /// AppColors.isDark masih false pada frame pertama -> splash terang
  /// padahal perangkat sedang gelap (kedipan warna).
  void syncFromPlatform() {
    if (_mode == ThemeMode.dark) {
      AppColors.isDark = true;
      return;
    }
    if (_mode == ThemeMode.light) {
      AppColors.isDark = false;
      return;
    }
    // Mode system: ikuti brightness perangkat saat ini.
    AppColors.isDark =
        PlatformDispatcher.instance.platformBrightness == Brightness.dark;
  }

  /// Mode efektif yang dipakai MaterialApp.
  ThemeMode effectiveMode(Brightness osBrightness) {
    if (_mode == ThemeMode.system) {
      return osBrightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light;
    }
    return _mode;
  }
}
