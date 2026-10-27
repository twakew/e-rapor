import 'package:flutter/material.dart';
import '../config/app_colors.dart';

/// Tipe builder yang dipakai parameter `builder:` pada showDatePicker.
typedef DatePickerBuilder = Widget Function(BuildContext, Widget?);

/// Pembungkus tema untuk `showDatePicker` agar SELALU terbaca, baik di mode
/// terang maupun gelap.
///
/// Kenapa perlu: `showDatePicker` mengikuti `Theme.of(context)`. Aplikasi ini
/// memakai palet kustom, dan beberapa tempat memaksa `ColorScheme.light()`.
/// Di mode gelap, hasilnya angka tanggal terpilih berwarna gelap di atas latar
/// gelap — pengguna melihat kalender "tanpa warna" / tanggal tidak terbaca.
///
/// Pakai:
/// ```dart
/// final picked = await showDatePicker(
///   context: context,
///   ...
///   builder: datePickerThemeBuilder(accent: AppColors.brand),
/// );
/// ```
DatePickerBuilder datePickerThemeBuilder({Color? accent}) {
  final Color seed = accent ?? AppColors.brand;
  return (BuildContext context, Widget? child) {
    final bool isDark = AppColors.isDark;
    final ColorScheme scheme = isDark
        ? ColorScheme.dark(
            primary: seed,
            onPrimary: Colors.white,
            surface: AppColors.cardWhite,
            onSurface: AppColors.textDark,
          )
        : ColorScheme.light(
            primary: seed,
            onPrimary: Colors.white,
            surface: AppColors.cardWhite,
            onSurface: AppColors.textDark,
          );

    return Theme(
      data: Theme.of(context).copyWith(
        colorScheme: scheme,
        datePickerTheme: DatePickerThemeData(
          backgroundColor: AppColors.cardWhite,
          headerBackgroundColor: seed,
          headerForegroundColor: Colors.white,
          weekdayStyle: TextStyle(
            color: AppColors.textSecondary,
            fontWeight: FontWeight.w600,
          ),
          dayStyle: TextStyle(color: AppColors.textDark),
          yearStyle: TextStyle(color: AppColors.textDark),
          // Tombol Batal/OK harus kontras di kedua mode.
          cancelButtonStyle: ButtonStyle(
            foregroundColor: WidgetStatePropertyAll(AppColors.textSecondary),
          ),
          confirmButtonStyle: ButtonStyle(
            foregroundColor: WidgetStatePropertyAll(seed),
            textStyle: const WidgetStatePropertyAll(
              TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ),
      ),
      child: child ?? const SizedBox.shrink(),
    );
  };
}
