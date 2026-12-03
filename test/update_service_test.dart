import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laporsekolaherapor/services/update_service.dart';

/// Fitur cek pembaruan: perbandingan versi dan tampilan dialog.
/// Tanpa jaringan — manifest palsu, pengunduh palsu.
void main() {
  // AppStrings.tr membaca LocaleController; nilainya sudah default Indonesia
  // tanpa perlu memuat SharedPreferences (yang tidak tersedia di unit test).
  TestWidgetsFlutterBinding.ensureInitialized();

  group('UpdateService.isNewer', () {
    test('versi angka lebih tinggi dianggap baru', () {
      expect(
        UpdateService.isNewer(remote: '1.0.1', remoteBuild: 2, local: '1.0.0', localBuild: 1),
        isTrue,
      );
      expect(
        UpdateService.isNewer(remote: '2.0.0', remoteBuild: 1, local: '1.9.9', localBuild: 9),
        isTrue,
      );
      expect(
        UpdateService.isNewer(remote: '1.10.0', remoteBuild: 1, local: '1.9.0', localBuild: 5),
        isTrue,
      );
      expect(
        UpdateService.isNewer(remote: '1.2.0', remoteBuild: 1, local: '1.1.9', localBuild: 5),
        isTrue,
      );
    });

    test('versi sama -> nomor build yang menentukan', () {
      expect(
        UpdateService.isNewer(remote: '1.0.0', remoteBuild: 4, local: '1.0.0', localBuild: 1),
        isTrue,
      );
      expect(
        UpdateService.isNewer(remote: '1.0.0', remoteBuild: 1, local: '1.0.0', localBuild: 1),
        isFalse,
      );
    });

    test('versi lama / sama tidak ditawarkan', () {
      expect(
        UpdateService.isNewer(remote: '0.9.0', remoteBuild: 9, local: '1.0.0', localBuild: 1),
        isFalse,
      );
      expect(
        UpdateService.isNewer(remote: '1.0.0', remoteBuild: 3, local: '1.0.1', localBuild: 1),
        isFalse,
      );
    });
  });

  test('AppRelease.fromJson membaca manifest dan mengosongkan url kosong', () {
    final r = AppRelease.fromJson({
      'version': '1.1.0',
      'build': 7,
      'notes': 'Perbaikan absensi.',
      'android_url': 'https://contoh/app.apk',
      'windows_url': '  ',
      'mandatory': true,
    });
    expect(r.version, '1.1.0');
    expect(r.build, 7);
    expect(r.notes, 'Perbaikan absensi.');
    expect(r.androidUrl, 'https://contoh/app.apk');
    expect(r.windowsUrl, isNull);
    expect(r.mandatory, isTrue);
  });

  testWidgets('dialog pembaruan menampilkan versi, catatan, dan tombol', (tester) async {
    const release = AppRelease(
      version: '1.1.0',
      build: 7,
      notes: 'Perbaikan absensi dan penilaian.',
      androidUrl: 'https://contoh/app.apk',
    );

    var laterPressed = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: UpdatePrompt(
          release: release,
          currentVersion: '1.0.0',
          onLater: () => laterPressed = true,
          installer: (r, {onProgress}) async => null,
        ),
      ),
    ));

    expect(find.text('Versi baru tersedia'), findsOneWidget);
    expect(find.textContaining('1.1.0'), findsWidgets);
    expect(find.textContaining('1.0.0'), findsWidgets);
    expect(find.text('Perbaikan absensi dan penilaian.'), findsOneWidget);
    expect(find.text('Perbarui sekarang'), findsOneWidget);

    await tester.tap(find.text('Nanti'));
    expect(laterPressed, isTrue);
  });

  testWidgets('pembaruan wajib -> tidak ada tombol Nanti', (tester) async {
    const release = AppRelease(version: '2.0.0', build: 2, mandatory: true);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: UpdatePrompt(release: release, currentVersion: '1.0.0', installer: (r, {onProgress}) async => null),
      ),
    ));
    expect(find.text('Nanti'), findsNothing);
    expect(find.text('Perbarui sekarang'), findsOneWidget);
  });
}
