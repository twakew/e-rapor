import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:laporsekolaherapor/config/locale_controller.dart';

void main() {
  // Regresi bug "layar merah saat ganti ke Bahasa Indonesia":
  // MaterialApp harus bisa dibangun dengan locale 'id' memakai delegate Global*.
  testWidgets('MaterialApp locale id TIDAK error (delegate Global*)', (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('id'),
      supportedLocales: LocaleController.supported,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const Scaffold(body: Text('ok')),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('ok'), findsOneWidget);
  });

  // Delegate Global* HARUS mendukung 'id' (ini yang dulu tidak ada).
  test('GlobalMaterialLocalizations mendukung id & en', () {
    expect(GlobalMaterialLocalizations.delegate.isSupported(const Locale('id')), isTrue);
    expect(GlobalMaterialLocalizations.delegate.isSupported(const Locale('en')), isTrue);
  });

  // Delegate lama (Default*) hanya 'en' — bukti akar bug.
  test('DefaultMaterialLocalizations TIDAK mendukung id', () {
    expect(DefaultMaterialLocalizations.delegate.isSupported(const Locale('id')), isFalse);
  });
}
