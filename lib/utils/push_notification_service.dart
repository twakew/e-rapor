import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:laporsekolaherapor/services/api_service.dart';
import '../pengaturan/verifikasi_akun_page.dart';
import '../penilaian/penilaian_page.dart';
import '../absensi/absensi_page.dart';
import '../dokumentasi/dokumentasi_page.dart';

/// Handler notifikasi saat aplikasi di background/tertutup.
/// WAJIB top-level function (bukan method) — dipanggil oleh isolate terpisah.
@pragma('vm:entry-point')
Future<void> _firebaseBackgroundHandler(RemoteMessage message) async {
  // Android menampilkan notifikasi bertipe "notification" otomatis lewat
  // sistem (lihat meta-data default_notification_channel_id di manifest).
  try {
    await Firebase.initializeApp();
  } catch (_) {}
}

/// Layanan push notification berbasis **Firebase Cloud Messaging (FCM)**.
///
/// Menggantikan OneSignal. Seluruh API publik dipertahankan sama supaya
/// halaman lain (login, register, penilaian, dll) tidak perlu diubah.
///
/// PENTING: FCM butuh `android/app/google-services.json`. Kalau file itu
/// belum ada, [initialize] gagal dengan aman (fitur push nonaktif) dan
/// aplikasi tetap berjalan normal — lihat README_FCM.md.
class PushNotificationService {
  static const String channelId = 'lapor_sekolah_channel';
  static const String channelName = 'Notifikasi Sekolah';
  static const String channelDesc =
      'Pemberitahuan nilai, absensi, pengumuman, dan aktivitas sekolah.';

  static final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();

  static GlobalKey<NavigatorState>? _navigatorKey;
  static bool _ready = false;

  /// FCM siap dipakai? (platform didukung)
  static bool get isSupported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// True kalau Firebase berhasil diinisialisasi (google-services.json ada).
  static bool get isReady => _ready;

  // ---------------------------------------------------------------------------
  // INISIALISASI
  // ---------------------------------------------------------------------------
  static Future<void> initialize() async {
    if (!isSupported) return;

    try {
      await Firebase.initializeApp();
    } catch (e) {
      // google-services.json belum ada / konfigurasi salah → push nonaktif.
      debugPrint('FCM nonaktif (Firebase belum dikonfigurasi): $e');
      return;
    }

    // Channel lokal untuk menampilkan notifikasi saat app dibuka (foreground).
    const androidInit = AndroidInitializationSettings('@mipmap/launcher_icon');
    const initSettings = InitializationSettings(android: androidInit);
    await _local.initialize(
      settings: initSettings,
      onDidReceiveNotificationResponse: (resp) {
        final payload = resp.payload;
        if (payload != null && payload.isNotEmpty) {
          _handleNavigation({'screen': payload});
        }
      },
    );

    await _createChannel();

    // Izin notifikasi (Android 13+ / iOS).
    await requestPermission();

    // Handler background harus didaftarkan sebelum listen.
    FirebaseMessaging.onBackgroundMessage(_firebaseBackgroundHandler);

    // Notifikasi diklik saat app di background.
    FirebaseMessaging.onMessageOpenedApp.listen((msg) {
      _handleNavigation(msg.data);
    });

    // Notifikasi yang membuka app dari kondisi tertutup (cold start).
    final initial = await FirebaseMessaging.instance.getInitialMessage();
    if (initial != null) {
      Future.delayed(const Duration(milliseconds: 800), () {
        _handleNavigation(initial.data);
      });
    }

    _ready = true;
    await _syncToken();
  }

  static Future<void> _createChannel() async {
    const channel = AndroidNotificationChannel(
      channelId,
      channelName,
      description: channelDesc,
      importance: Importance.high,
    );
    await _local
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(channel);
  }

  /// Ambil token FCM lalu simpan ke backend (agar server bisa mengirim
  /// notifikasi ke perangkat ini). Dipanggil ulang setiap login.
  static Future<void> _syncToken() async {
    if (!_ready) return;
    try {
      final settings = await FirebaseMessaging.instance.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) return;

      final token = await FirebaseMessaging.instance.getToken();
      if (token == null || token.isEmpty) return;

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('fcm_token', token);

      // Simpan ke backend supaya server punya daftar perangkat aktif.
      final userId = prefs.getString('jwt_user_id');
      await ApiService().saveDeviceToken(token, userId: userId);

      // Token bisa berubah (refresh) — pastikan selalu terbaru.
      FirebaseMessaging.instance.onTokenRefresh.listen((newToken) async {
        await prefs.setString('fcm_token', newToken);
        await ApiService().saveDeviceToken(newToken, userId: userId);
      });

      debugPrint('FCM token tersimpan (perangkat terdaftar)');
    } catch (e) {
      debugPrint('Gagal sinkron FCM token: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // IDENTITAS USER (pengganti OneSignal.login / tags)
  // ---------------------------------------------------------------------------
  /// Simpan identitas user agar notifikasi bisa ditargetkan per-user.
  static Future<void> login(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('jwt_user_id', userId);
      await _syncToken(); // daftarkan ulang token dengan user id terbaru
      debugPrint('FCM user terdaftar');
    } catch (e) {
      debugPrint('Gagal set FCM user: $e');
    }
  }

  static Future<void> logout() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('fcm_token');
      final userId = prefs.getString('jwt_user_id');
      if (token != null) {
        await ApiService().removeDeviceToken(token, userId: userId);
      }
      await prefs.remove('jwt_user_id');
      if (_ready) await FirebaseMessaging.instance.deleteToken();
      debugPrint('FCM logout: token dihapus');
    } catch (e) {
      debugPrint('Gagal logout FCM: $e');
    }
  }

  /// "Tag" dulu fitur OneSignal. Kini disimpan lokal saja agar pemanggil
  /// lama tetap jalan; server menargetkan penerima lewat role di database.
  static void setTag(String key, String value) {
    SharedPreferences.getInstance().then((p) => p.setString('tag_$key', value));
    debugPrint('FCM tag lokal diset: $key');
  }

  static void removeTag(String key) {
    SharedPreferences.getInstance().then((p) => p.remove('tag_$key'));
  }

  static Future<void> requestPermission() async {
    if (!_ready) return;
    await FirebaseMessaging.instance.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
  }

  // ---------------------------------------------------------------------------
  // KIRIM NOTIFIKASI (lewat backend → FCM)
  // ---------------------------------------------------------------------------
  /// Kirim notifikasi. [userId] = penerima spesifik (kosong = semua staf).
  static Future<void> sendNotification({
    required String? userId,
    required String title,
    required String message,
    Map<String, dynamic>? data,
  }) async {
    try {
      await ApiService().callRpc('send-push-notification', params: {
        'user_id': userId,
        'title': title,
        'message': message,
        if (data != null) 'data': data,
      });
      debugPrint('Notifikasi dikirim ke: ${userId ?? "semua staf"}');
    } catch (e) {
      debugPrint('Gagal mengirim notifikasi: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // TAMPILKAN + NAVIGASI
  // ---------------------------------------------------------------------------
  static void listenNotifications(GlobalKey<NavigatorState> navigatorKey) {
    _navigatorKey = navigatorKey;
    if (!isSupported) return;

    // Notifikasi masuk saat app dibuka (foreground) → tampilkan manual lewat
    // channel lokal, sebab Android tidak menampilkannya otomatis.
    FirebaseMessaging.onMessage.listen((msg) {
      final n = msg.notification;
      if (n == null) return;
      _showLocal(
        title: n.title ?? 'Notifikasi',
        body: n.body ?? '',
        payload: msg.data['screen']?.toString(),
      );
    });
  }

  static Future<void> _showLocal({
    required String title,
    required String body,
    String? payload,
  }) async {
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: channelDesc,
        importance: Importance.high,
        priority: Priority.high,
        icon: '@mipmap/launcher_icon',
      ),
    );
    await _local.show(
      id: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      title: title,
      body: body,
      notificationDetails: details,
      payload: payload,
    );
  }

  static void _handleNavigation(Map<String, dynamic>? data) {
    if (data == null) return;
    final screen = data['screen']?.toString();
    if (screen == null || screen.isEmpty) return;

    Future.delayed(const Duration(milliseconds: 500), () {
      final nav = _navigatorKey?.currentState;
      if (nav == null) {
        debugPrint('NavigatorState belum siap, lewati navigasi notifikasi');
        return;
      }
      if (screen == 'verifikasi') {
        nav.push(MaterialPageRoute(builder: (_) => const VerifikasiAkunPage()));
      } else if (screen == 'penilaian') {
        nav.push(MaterialPageRoute(builder: (_) => const PenilaianPage()));
      } else if (screen == 'absensi') {
        nav.push(MaterialPageRoute(
          builder: (_) => AbsensiPage(
            studentNis: data['student_nis']?.toString(),
            studentClass: data['student_class']?.toString(),
          ),
        ));
      } else if (screen == 'dokumentasi') {
        nav.push(MaterialPageRoute(builder: (_) => const DokumentasiPage()));
      }
    });
  }
}
