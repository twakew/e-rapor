import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Pengendali bahasa aplikasi (Indonesia / Inggris).
///
/// Bahasa disimpan di SharedPreferences ('app_language') sehingga tetap
/// terpakai saat aplikasi dibuka ulang. Semua teks UI diambil lewat
/// [AppStrings.t] yang membaca [LocaleController.instance.code].
///
/// Dibuat sebagai [ChangeNotifier] supaya MaterialApp di-rebuild begitu
/// bahasa diganti dari halaman Pengaturan → Bahasa.
class LocaleController extends ChangeNotifier {
  LocaleController._internal();
  static final LocaleController instance = LocaleController._internal();

  static const String _prefKey = 'app_language';

  /// Bahasa yang didukung.
  static const List<Locale> supported = [
    Locale('id'),
    Locale('en'),
  ];

  String _code = 'id';

  /// Kode bahasa aktif: 'id' (Indonesia) atau 'en' (Inggris).
  String get code => _code;

  /// Apakah sedang memakai Bahasa Indonesia?
  bool get isIndonesian => _code == 'id';

  /// Locale aktif untuk MaterialApp.
  Locale get locale => Locale(_code);

  /// Muat preferensi bahasa yang tersimpan (dipanggil saat start).
  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_prefKey);
    if (saved != null && supported.any((l) => l.languageCode == saved)) {
      _code = saved;
    } else {
      _code = 'id'; // default: Bahasa Indonesia
    }
    notifyListeners();
  }

  /// Ganti bahasa lalu simpan.
  Future<void> setLanguage(String code) async {
    if (!supported.any((l) => l.languageCode == code)) return;
    if (_code == code) return;
    _code = code;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey, code);
    notifyListeners();
  }

  /// Nama bahasa untuk ditampilkan di UI.
  static String displayName(String code) =>
      code == 'en' ? 'English' : 'Bahasa Indonesia';
}

/// Mixin untuk State yang menampilkan teks terjemahan: otomatis me-rebuild
/// halaman saat bahasa diganti (tanpa perlu restart / buka ulang halaman).
///
/// Pakai: `class _FooState extends State<Foo> with LocaleAwareState { ... }`
///
/// Aman dipakai bersama override initState/dispose milik halaman: mixin ini
/// memanggil super, jadi rantai super.initState()/super.dispose() halaman
/// tetap menjalankannya.
mixin LocaleAwareState<T extends StatefulWidget> on State<T> {
  @override
  void initState() {
    super.initState();
    LocaleController.instance.addListener(_onLocaleChanged);
  }

  void _onLocaleChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    LocaleController.instance.removeListener(_onLocaleChanged);
    super.dispose();
  }
}
