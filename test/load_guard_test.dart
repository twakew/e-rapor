import 'package:flutter_test/flutter_test.dart';
import 'package:laporsekolaherapor/utils/load_guard.dart';

void main() {
  group('LoadGuard', () {
    test('menjalankan task dan mengembalikan true saat tidak sibuk', () async {
      final g = LoadGuard();
      var count = 0;
      final ok = await g.run(() async => count++);
      expect(ok, isTrue);
      expect(count, 1);
    });

    test('pemanggilan saat sibuk ditunda lalu dijalankan sekali lagi', () async {
      final g = LoadGuard();
      var count = 0;

      // Task pertama sengaja lambat supaya pemanggilan kedua masuk saat sibuk.
      final first = g.run(() async {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        count++;
      });
      await Future<void>.delayed(const Duration(milliseconds: 5));

      // Tiga permintaan susulan saat sibuk -> hanya SATU yang dijalankan.
      final second = g.run(() async => count++);
      final third = g.run(() async => count++);
      final fourth = g.run(() async => count++);

      expect(await second, isFalse);
      expect(await third, isFalse);
      expect(await fourth, isFalse);

      expect(await first, isTrue);
      // Beri kesempatan pemuatan susulan selesai.
      await Future<void>.delayed(const Duration(milliseconds: 60));

      // 1 dari task pertama + 1 dari susulan = 2, bukan 4.
      expect(count, 2);
    });

    test('setelah selesai, pemanggilan berikutnya berjalan normal', () async {
      final g = LoadGuard();
      var count = 0;
      await g.run(() async => count++);
      await g.run(() async => count++);
      expect(count, 2);
      expect(g.isRunning, isFalse);
    });

    test('task yang melempar error tetap melepas kunci', () async {
      final g = LoadGuard();
      await expectLater(
        g.run(() async => throw StateError('gagal')),
        throwsA(isA<StateError>()),
      );
      expect(g.isRunning, isFalse);
      // Masih bisa dipakai lagi setelah error.
      var count = 0;
      expect(await g.run(() async => count++), isTrue);
      expect(count, 1);
    });

    test('reset menghentikan pemuatan susulan', () async {
      final g = LoadGuard();
      var count = 0;
      final first = g.run(() async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        count++;
      });
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await g.run(() async => count++); // ditunda
      g.reset(); // halaman ditutup
      await first;
      await Future<void>.delayed(const Duration(milliseconds: 40));
      // Hanya task pertama yang jalan; susulan dibatalkan.
      expect(count, 1);
    });
  });
}
