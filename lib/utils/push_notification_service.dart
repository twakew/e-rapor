import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:laporsekolaherapor/services/api_service.dart';
import 'package:laporsekolaherapor/services/realtime_service.dart';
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

/// Layanan notifikasi dengan DUA jalur yang saling melengkapi:
///
/// 1. **Notifikasi lokal via SSE** — SELALU aktif, tanpa kredensial apa pun.
///    Server mendorong sinyal begitu ada data berubah → HP langsung
///    menampilkan notifikasi. Bekerja selama aplikasi dibuka.
///
/// 2. **Firebase Cloud Messaging (FCM)** — aktif hanya kalau
///    `android/app/google-services.json` sudah dipasang. Dipakai server untuk
///    menembus HP saat aplikasi tertutup/background.
///
/// Jalur 1 tidak butuh Firebase sama sekali, jadi fitur notifikasi sudah
/// berfungsi walau kredensial Firebase belum ada. Jalur 2 gagal dengan aman.
class PushNotificationService {
  static const String channelId = 'lapor_sekolah_channel';
  static const String channelName = 'Notifikasi Sekolah';
  static const String channelDesc =
      'Pemberitahuan nilai, absensi, pengumuman, dan aktivitas sekolah.';

  static final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();

  static GlobalKey<NavigatorState>? _navigatorKey;
  static bool _ready = false;      // Firebase/FCM siap
  static bool _localReady = false; // notifikasi

  // --- Anti-notifikasi-dobel -------------------------------------------------
  // Server mengirim SATU kejadian lewat DUA jalur sekaligus: FCM (push) dan
  // SSE (realtime). Saat app sedang terbuka keduanya sampai, sehingga user
  // melihat notifikasi yang sama dua kali. Simpan sidik pesan terakhir dan
  // tolak duplikat dalam rentang waktu singkat.
  static final List<String> _recentKeys = [];
  static const int _dedupWindowMs = 8000;

  /// Catat sidik pesan; return false bila sudah pernah tampil baru-baru ini.
  static bool _shouldShow(String title, String body) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _recentKeys.removeWhere((e) {
      final parts = e.split('|');
      return parts.length < 2 || now - int.parse(parts[0]) > _dedupWindowMs;
    });
    // Hanya bandingkan body (isi pesan) — judul bisa berbeda (FCM: 'Data Siswa',
    // SSE: '👥 Data Siswa'). Yang penting isi pesannya sama.
    for (final e in _recentKeys) {
      final parts = e.split('|');
      if (parts.length >= 3 && parts[2] == body) {
        return false; // duplikat isi pesan
      }
    }
    _recentKeys.add('$now|$title|$body');
    return true;
  }
  static StreamSubscription<RealtimeEvent>? _rtSub;
  static String? _myUserId;        // untuk membuang notifikasi aksi sendiri
  static bool _notifEnabled = true; // preferensi user: notifikasi aktif?
  static const String _prefNotifKey = 'notif_enabled';

  /// Judul + emoji per tabel (dipakai notifikasi lokal SSE).
  static const Map<String, List<String>> _tableInfo = {
    'students': ['Data Siswa Diperbarui', '👥'],
    'teachers': ['Data Guru Diperbarui', '👨‍🏫'],
    'classes': ['Data Kelas Diperbarui', '🏫'],
    'assessments': ['Penilaian Diperbarui', '📝'],
    'attendance': ['Absensi Diperbarui', '✅'],
    'announcements': ['Pengumuman Baru', '📢'],
    'documentation': ['Dokumentasi Diperbarui', '📷'],
    'school_data': ['Profil Sekolah Diperbarui', '🏫'],
    'batches': ['Data Angkatan Diperbarui', '📅'],
  };

  /// Notifikasi didukung di platform ini?
  ///
  /// Android & iOS: jalur lengkap (lokal SSE + FCM).
  /// Desktop (Windows/Linux/macOS): notifikasi LOKAL saja (SSE). FCM memang
  /// hanya untuk mobile, tapi toast desktop tetap berguna — dulu desktop
  /// dimatikan total sehingga tidak pernah ada notifikasi sama sekali.
  static bool get isSupported =>
      !kIsWeb &&
      (Platform.isAndroid ||
          Platform.isIOS ||
          Platform.isWindows ||
          Platform.isLinux ||
          Platform.isMacOS);

  /// Desktop = tanpa FCM (hanya notifikasi lokal via SSE).
  static bool get isDesktop =>
      !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  /// True kalau Firebase berhasil diinisialisasi (google-services.json ada).
  static bool get isReady => _ready;

  /// Notifikasi aktif? (preferensi pengguna, tersimpan di SharedPreferences)
  static bool get notifEnabled => _notifEnabled;

  /// Aktif/matikan notifikasi (baik lokal SSE maupun FCM).
  static Future<void> setNotifEnabled(bool value) async {
    _notifEnabled = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefNotifKey, value);
    if (!value) {
      // Bersihkan notifikasi yang masih tampil supaya tidak mengganggu.
      try {
        await _local.cancelAll();
      } catch (_) {}
    }
  }

  // ---------------------------------------------------------------------------
  // INISIALISASI
  // ---------------------------------------------------------------------------
  static Future<void> initialize() async {
    if (!isSupported) return;

    // --- Jalur 1: notifikasi lokal (TIDAK butuh Firebase) ---
    await _initLocal();

    // Minta izin notifikasi SEGERA (Android 13+). Penting: dilakukan di sini
    // supaya tetap diminta walau Firebase belum dikonfigurasi.
    await requestPermission();

    // --- Jalur 2: FCM (opsional; gagal aman bila belum dikonfigurasi) ---
    await _initFirebase();
  }

  static Future<void> _initLocal() async {
    try {
      // Android & iOS: konfigurasi masing-masing.
      const androidInit = AndroidInitializationSettings('@mipmap/launcher_icon');
      const darwinInit = DarwinInitializationSettings();

      // Desktop: plugin flutter_local_notifications mendukung Windows/Linux/
      // macOS. Di Windows WAJIB ada appName + appUserModelId + guid (GUID
      // tetap milik aplikasi ini, dipakai untuk callback saat toast diklik).
      const windowsInit = WindowsInitializationSettings(
        appName: 'Lapor Sekolah E-Rapor',
        appUserModelId: 'com.alhanif.laporsekolaherapor',
        // GUID tetap (bukan rahasia) — identitas callback notifikasi app ini.
        guid: 'e4b1c2a3-7d45-4f8e-9a10-2b3c4d5e6f70',
      );
      const linuxInit = LinuxInitializationSettings(
        defaultActionName: 'Buka',
      );
      const macosInit = DarwinInitializationSettings();

      const initSettings = InitializationSettings(
        android: androidInit,
        iOS: darwinInit,
        macOS: macosInit,
        linux: linuxInit,
        windows: windowsInit,
      );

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

      // Muat user aktif (kalau sudah pernah login) supaya notifikasi atas
      // aksi sendiri langsung bisa disaring sejak app dibuka.
      final prefs = await SharedPreferences.getInstance();
      _myUserId = prefs.getString('jwt_user_id');
      _notifEnabled = prefs.getBool(_prefNotifKey) ?? true;

      _localReady = true;
      debugPrint('Notifikasi lokal siap (${Platform.operatingSystem})');
    } catch (e) {
      debugPrint('Notifikasi lokal gagal init: $e');
    }
  }

  static Future<void> _initFirebase() async {
    // FCM hanya untuk mobile. Di desktop kita lewati supaya tidak memicu
    // error Firebase (Firebase Messaging tidak mendukung Windows/Linux).
    if (isDesktop) return;
    try {
      await Firebase.initializeApp();
    } catch (e) {
      // google-services.json belum ada → FCM nonaktif. Ini NORMAL, bukan
      // error; notifikasi lokal via SSE tetap berjalan.
      debugPrint('FCM nonaktif (Firebase belum dikonfigurasi)');
      return;
    }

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
    // Channel hanya konsep Android; desktop tidak perlu.
    if (!Platform.isAndroid) return;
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

      // WAJIB menyertakan user_id: server memakainya untuk menentukan ROLE
      // perangkat (staf via profiles.id, siswa via students.nis). Tanpa
      // user_id, perangkat dianggap anonim dan tetap menerima push data
      // internal (siswa/guru/kelas/nilai) yang seharusnya hanya untuk staf.
      final userId = prefs.getString('jwt_user_id');
      if (userId == null || userId.isEmpty) {
        debugPrint('FCM token ditunda: user_id belum ada (belum login)');
        return;
      }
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
      _myUserId = userId;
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
      _myUserId = null;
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

  /// Minta izin notifikasi. Lewat plugin LOKAL supaya tetap bekerja walau
  /// Firebase belum dikonfigurasi (Android 13+ butuh izin runtime).
  static Future<void> requestPermission() async {
    if (!isSupported) return;
    // Desktop: tidak ada izin runtime — langsung keluar.
    if (isDesktop) return;
    try {
      await _local
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
    } catch (_) {}
    if (_ready) {
      try {
        await FirebaseMessaging.instance.requestPermission(
          alert: true, badge: true, sound: true,
        );
      } catch (_) {}
    }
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

    // FCM: notifikasi masuk saat app dibuka (hanya bila FCM aktif).
    try {
      FirebaseMessaging.onMessage.listen((msg) {
        final n = msg.notification;
        if (n == null) return;
        _showLocal(
          title: n.title ?? 'Notifikasi',
          body: n.body ?? '',
          payload: msg.data['screen']?.toString(),
        );
      });
    } catch (_) {
      // FCM belum dikonfigurasi — abaikan; SSE tetap jalan.
    }

    // SSE: notifikasi lokal tiap ada data berubah (selalu aktif).
    _startRealtimeNotifications();
  }

  /// Dengarkan SSE lalu tampilkan notifikasi lokal. Pengganti push
  /// notification yang tidak butuh kredensial/Firebase sama sekali.
  static void _startRealtimeNotifications() {
    _rtSub?.cancel();
    _rtSub = RealtimeService.instance.events.listen((ev) {
      if (ev.table.isEmpty) return;

      // Pengguna mematikan notifikasi lewat Pengaturan -> jangan tampilkan
      // apa pun (data tetap ter-refresh lewat SSE).
      if (!_notifEnabled) return;

      // Notifikasi saat MENGHAPUS data tidak perlu (mengganggu) — user meminta
      // begini. Data tetap ter-refresh otomatis lewat SSE (halaman tetap
      // mendengarkan event 'delete' untuk memperbarui daftar).
      if (ev.type == 'delete') return;

      // Jangan beri tahu user atas aksinya SENDIRI (baru tekan Simpan).
      final myId = _myUserId;
      if (myId != null && ev.actor != null && ev.actor == myId) return;

      // CEGAH NOTIFIKASI DOBEL.
      //
      // Server mengirim DUA jalur untuk setiap perubahan:
      //   1) SSE  -> app yang sedang TERBUKA menampilkan notifikasi lokal
      //   2) FCM  -> push yang tampil walau app tertutup/background
      //
      // Kalau keduanya aktif bersamaan (app di background, SSE masih nyambung),
      // user menerima DUA notifikasi untuk satu kejadian. Karena FCM sudah
      // menangani SEMUA tabel (lihat sendPush() di backend), notifikasi lokal
      // dari SSE tidak diperlukan lagi — cukup refresh data (sudah ditangani
      // tiap halaman lewat RealtimeService).
      //
      // Catatan: kalau FCM tidak tersedia (mis. desktop, atau google-services
      // belum dipasang), _fcmReady=false dan notifikasi lokal tetap dipakai
      // supaya fitur tidak hilang.
      if (_ready) return;

      final info = _tableInfo[ev.table];
      if (info == null) return;

      final action = switch (ev.type) {
        'insert' => 'ditambahkan',
        'delete' => 'dihapus',
        'update' || 'upsert' => 'diperbarui',
        _ => 'berubah',
      };

      // Server bisa mengirim pesan manusiawi (mis. "Absensi: Ahmad Fauzi —
      // Hadir" atau "Pengumuman: Kegiatan Pramuka"). Pakai itu bila ada
      // supaya user langsung tahu APA yang berubah, bukan kalimat generik.
      final msg = (ev.message != null && ev.message!.trim().isNotEmpty)
          ? ev.message!.trim()
          : 'Data ${_tableLabel(ev.table)} telah $action.';

      _showLocal(
        title: '${info[1]} ${info[0]}',
        body: msg,
      );
    });
  }

  static String _tableLabel(String table) => switch (table) {
    'students' => 'siswa',
    'teachers' => 'guru',
    'classes' => 'kelas',
    'assessments' => 'penilaian',
    'attendance' => 'absensi',
    'announcements' => 'pengumuman',
    'documentation' => 'dokumentasi',
    'school_data' => 'profil sekolah',
    'batches' => 'angkatan',
    _ => table,
  };

  static Future<void> _showLocal({
    required String title,
    required String body,
    String? payload,
  }) async {
    if (!_localReady) return;
    // Tolak notifikasi kembar (FCM + SSE untuk kejadian yang sama).
    if (!_shouldShow(title, body)) {
      debugPrint('Notifikasi dobel dicegah: $title');
      return;
    }
    final details = NotificationDetails(
      android: const AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: channelDesc,
        importance: Importance.high,
        priority: Priority.high,
        icon: '@mipmap/launcher_icon',
      ),
      // Desktop: toast bawaan OS. Durasi panjang supaya sempat dibaca.
      windows: const WindowsNotificationDetails(
        duration: WindowsNotificationDuration.long,
      ),
      linux: const LinuxNotificationDetails(),
      macOS: const DarwinNotificationDetails(),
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
