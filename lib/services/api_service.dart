import 'dart:io';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart';

class ApiService {
  static final ApiService _instance = ApiService._internal();
  factory ApiService() => _instance;
  ApiService._internal();

  // Deteksi platform secara otomatis:
  // - Windows/Linux/macOS (desktop): pakai localhost
  // - Android Emulator: pakai 10.0.2.2
  // - Android fisik: ganti dengan IP lokal komputer Anda (e.g. 192.168.1.5)
  // Base URL bisa di-override tanpa edit kode:
  //   flutter run --dart-define=API_BASE_URL=https://contoh.com
  // Produksi wajib HTTPS; default di bawah hanya untuk dev lokal.
  static const String _envBaseUrl = String.fromEnvironment('API_BASE_URL');

  static String _getBaseUrl() {
    if (_envBaseUrl.isNotEmpty) return _envBaseUrl;
    if (kIsWeb) return 'http://localhost:3000';
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      return 'http://localhost:3000';
    }
    // R-1/R-2 (KEAMANAN): JANGAN hardcode IP + JANGAN pakai HTTP polos.
    // Token JWT dikirim di setiap request; lewat HTTP biasa token bisa disadap
    // di jaringan yang sama. Build rilis WAJIB memberi --dart-define:
    //   flutter build apk --dart-define=API_BASE_URL=https://domain-anda
    // Default di bawah hanya untuk dev (emulator).
    assert(
      _envBaseUrl.isNotEmpty,
      'API_BASE_URL belum diset. Jalankan dengan '
      '--dart-define=API_BASE_URL=https://<domain-server>',
    );
    return _envBaseUrl;
  }

  static String get baseUrl => _getBaseUrl();

  /// Normalisasi URL media (gambar/video) agar selalu memakai host server yang
  /// SEDANG aktif. URL disimpan di DB memakai IP saat upload, jadi kalau IP PC
  /// berubah (DHCP), gambar jadi rusak. Fungsi ini mengganti skema+host+port
  /// dengan [baseUrl] tapi mempertahankan path-nya.
  ///
  /// - URL absolut (http/https) -> host diganti, path dipertahankan.
  /// - Path relatif ("/uploads/x.jpg") -> ditempeli baseUrl.
  /// - String kosong / null -> dikembalikan apa adanya.
  static String mediaUrl(dynamic raw) {
    final s = (raw ?? '').toString().trim();
    if (s.isEmpty) return '';
    // Data URI / blob dibiarkan.
    if (s.startsWith('data:') || s.startsWith('blob:')) return s;
    // Path relatif.
    if (s.startsWith('/')) return '${_getBaseUrl()}$s';
    final uri = Uri.tryParse(s);
    if (uri == null || !uri.hasScheme) return s;
    final base = Uri.parse(_getBaseUrl());
    return Uri(
      scheme: base.scheme,
      host: base.host,
      port: base.hasPort ? base.port : null,
      path: uri.path,
      query: uri.hasQuery ? uri.query : null,
    ).toString();
  }

  /// Normalisasi daftar URL yang dipisah koma (kolom image_url assessments).
  static String mediaUrlList(dynamic raw) {
    final s = (raw ?? '').toString().trim();
    if (s.isEmpty) return '';
    return s
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .map((e) => mediaUrl(e))
        .join(',');
  }

  /// T-3: file upload kini butuh token. Image.network tidak bisa mengirim
  /// header, jadi token ditempel sebagai query ?token=... .
  /// Pakai [mediaUrlAuth] untuk SEMUA gambar/video dari server.
  static String? _cachedToken;
  static String? get cachedToken => _cachedToken;

  static String mediaUrlAuth(dynamic raw) {
    final u = mediaUrl(raw);
    if (u.isEmpty) return u;
    final t = _cachedToken;
    if (t == null || t.isEmpty) return u;
    if (u.contains('token=')) return u;
    final sep = u.contains('?') ? '&' : '?';
    return '$u${sep}token=${Uri.encodeQueryComponent(t)}';
  }

  static String mediaUrlListAuth(dynamic raw) {
    final s = (raw ?? '').toString().trim();
    if (s.isEmpty) return '';
    return s
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .map((e) => mediaUrlAuth(e))
        .join(',');
  }

  late Dio _dio;
  String? _token;

  /// True bila server terakhir menjawab 401 (token kedaluwarsa / tidak sah).
  /// Halaman memakai ini untuk membedakan "sesi habis" dari "data kosong".
  bool _sessionExpired = false;
  bool get sessionExpired => _sessionExpired;

  /// Callback yang dipanggil saat sesi kedaluwarsa, supaya lapisan UI bisa
  /// menampilkan dialog "sesi berakhir, silakan masuk ulang".
  void Function()? _onSessionExpired;
  set onSessionExpired(void Function()? fn) => _onSessionExpired = fn;

  Future<void> init() async {
    final url = _getBaseUrl();
    if (kDebugMode) debugPrint('[API] Initializing with baseUrl: $url');

    _dio = Dio(
      BaseOptions(
        baseUrl: url,
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 10),
        headers: {'Content-Type': 'application/json'},
      ),
    );

    // Load token
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString('jwt_token');
    _cachedToken = _token;

    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          // Refresh token from storage setiap request
          final prefs = await SharedPreferences.getInstance();
          final currentToken = prefs.getString('jwt_token');
          if (currentToken != null) {
            options.headers['Authorization'] = 'Bearer $currentToken';
          }
          return handler.next(options);
        },
        onResponse: (resp, handler) {
          // Perpanjangan sesi bergulir: server mengirim token baru di header
          // ini begitu token lama berumur >= 7 hari. Simpan supaya sesi tidak
          // pernah berakhir selama aplikasi masih dipakai (server: routes/api.js).
          final fresh = resp.headers.value('x-refresh-token');
          if (fresh != null && fresh.isNotEmpty) {
            _token = fresh;
            _cachedToken = fresh;
            SharedPreferences.getInstance()
                .then((p) => p.setString('jwt_token', fresh))
                .ignore();
          }
          return handler.next(resp);
        },
        onError: (e, handler) async {
          // Sesi kedaluwarsa: beri sinyal ke UI supaya pengguna diminta masuk
          // ulang, alih-alih dibiarkan melihat daftar kosong tanpa penjelasan.
          //
          // Ini kini jalur CADANGAN: token staf berlaku 30 hari dan diperpanjang
          // otomatis tiap dipakai, jadi 401 hanya muncul kalau akun benar-benar
          // tidak dipakai lebih dari 30 hari (atau token dicabut).
          if (e.response?.statusCode == 401) {
            _sessionExpired = true;
            _onSessionExpired?.call();
          }
          return handler.next(e);
        },
      ),
    );
  }

  // --- AUTH ---
  /// Ambil pesan `error` dari response backend; kalau tidak ada, pakai fallback.
  /// Tanpa ini pesan server (belum diverifikasi, rate limit, dst.) hilang
  /// di balik DioException dan user melihat pesan generik yang salah.
  static String _serverError(DioException e, {required String fallback}) {
    final data = e.response?.data;
    if (data is Map && data['error'] is String) return data['error'] as String;
    if (e.response == null) return 'Koneksi gagal. Cek jaringan Anda.';
    return fallback;
  }

  Future<Map<String, dynamic>> login(String email, String password) async {
    try {
      final response = await _dio.post(
        '/auth/login',
        data: {'email': email, 'password': password},
      );

      if (response.statusCode == 200) {
        _token = response.data['token'];
        _cachedToken = _token;
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('jwt_token', _token!);
        return response.data;
      } else {
        throw Exception('Login gagal');
      }
    } on DioException catch (e) {
      throw Exception(_serverError(e, fallback: 'Login gagal'));
    }
  }

  /// Login siswa via NIS (endpoint publik /auth/student-login).
  /// Mengembalikan data user siswa dan menyimpan token sesi siswa.
  Future<Map<String, dynamic>> studentLogin(String nis, String password) async {
    try {
      final response = await _dio.post(
        '/auth/student-login',
        data: {'nis': nis, 'password': password},
      );
      if (response.statusCode == 200) {
        _token = response.data['token'];
        _cachedToken = _token;
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('jwt_token', _token!);
        return response.data;
      }
      throw Exception('Login gagal');
    } on DioException catch (e) {
      throw Exception(_serverError(e, fallback: 'Login gagal'));
    }
  }

  Future<void> logout() async {
    _token = null;
    _cachedToken = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('jwt_token');
  }

  Future<Map<String, dynamic>> register(
    String email,
    String password,
    String fullName,
  ) async {
    try {
      final response = await _dio.post(
        '/auth/register',
        data: {'email': email, 'password': password, 'full_name': fullName},
      );
      return response.data;
    } on DioException catch (e) {
      throw Exception(_serverError(e, fallback: 'Register gagal'));
    }
  }

  /// Minta kode reset kata sandi dikirim ke email akun.
  /// Selalu sukses dari sisi UI (server tidak membocorkan apakah email ada).
  Future<void> forgotPassword(String email) async {
    try {
      await _dio.post('/auth/forgot-password', data: {'email': email});
    } on DioException catch (e) {
      throw Exception(_serverError(e, fallback: 'Gagal mengirim kode reset'));
    }
  }

  /// Ganti kata sandi memakai kode dari email.
  Future<void> resetPassword(String email, String code, String newPassword) async {
    try {
      await _dio.post('/auth/reset-password', data: {
        'email': email,
        'code': code,
        'password': newPassword,
      });
    } on DioException catch (e) {
      throw Exception(_serverError(e, fallback: 'Gagal mengubah kata sandi'));
    }
  }

  Future<void> updatePassword(String newPassword) async {
    try {
      await _dio.post('/auth/update-password', data: {'password': newPassword});
    } on DioException catch (e) {
      throw Exception(_serverError(e, fallback: 'Gagal memperbarui kata sandi'));
    }
  }

  bool get isLoggedIn => _token != null;

  // --- CRUD API ---
  Future<List<dynamic>> getTable(
    String table, {
    Map<String, dynamic>? queryParameters,
  }) async {
    final response = await _dio.get(
      '/api/$table',
      queryParameters: queryParameters,
    );
    return response.data;
  }

  Future<Map<String, dynamic>> getRow(String table, String id) async {
    final response = await _dio.get('/api/$table/$id');
    return response.data;
  }

  Future<dynamic> insert(String table, dynamic data) async {
    final response = await _dio.post('/api/$table', data: data);
    return response.data;
  }

  Future<Map<String, dynamic>> update(
    String table,
    String id,
    Map<String, dynamic> data,
  ) async {
    final response = await _dio.put('/api/$table/$id', data: data);
    return response.data;
  }

  Future<List<dynamic>> updateBulk(
    String table,
    Map<String, dynamic> where,
    Map<String, dynamic> updates,
  ) async {
    final response = await _dio.put(
      '/api/$table/bulk',
      data: {'where': where, 'updates': updates},
    );
    return response.data;
  }

  Future<Map<String, dynamic>?> delete(
    String table,
    String id, {
    bool hard = false,
  }) async {
    final res = await _dio.delete(
      '/api/$table/$id',
      // hard=true -> hapus permanen. Tanpa ini backend melakukan soft delete
      // (students: status jadi 'Nonaktif', data nilai & absensi dipertahankan).
      queryParameters: hard ? {'hard': 'true'} : null,
    );
    return res.data is Map ? Map<String, dynamic>.from(res.data) : null;
  }

  Future<void> deleteBulk(String table, Map<String, dynamic> where) async {
    // K-2: backend mewajibkan confirm:true untuk hapus massal.
    await _dio.delete('/api/$table/bulk', data: {'where': where, 'confirm': true});
  }

  /// Get the first row of a table (equivalent to .limit(1).maybeSingle())
  Future<Map<String, dynamic>?> getFirstRow(
    String table, {
    Map<String, dynamic>? queryParameters,
  }) async {
    final params = {...?queryParameters, 'limit': 1};
    final response = await _dio.get('/api/$table', queryParameters: params);
    final data = response.data;
    if (data is List && data.isNotEmpty) {
      return Map<String, dynamic>.from(data.first);
    }
    if (data is Map) return Map<String, dynamic>.from(data);
    return null;
  }

  /// Upsert (insert or update on conflict)
  Future<dynamic> upsert(
    String table,
    List<Map<String, dynamic>> records, {
    String? conflictColumn,
  }) async {
    final response = await _dio.post(
      '/api/$table/upsert',
      data: {
        'records': records,
        if (conflictColumn != null) 'conflict': conflictColumn,
      },
    );
    return response.data;
  }

  /// Update token after login elsewhere
  void setToken(String token) {
    _token = token;
    _cachedToken = token;
    _dio.options.headers['Authorization'] = 'Bearer $token';
  }

  // --- PUSH NOTIFICATION (FCM) ---
  /// Daftarkan token FCM perangkat ini ke backend supaya server bisa
  /// mengirim notifikasi ke perangkat yang tepat.
  Future<void> saveDeviceToken(String token, {String? userId}) async {
    try {
      await _dio.post('/api/device-tokens', data: {
        'token': token,
        if (userId != null) 'user_id': userId,
      });
    } catch (e) {
      debugPrint('[API] Gagal simpan FCM token: $e');
    }
  }

  /// Hapus token FCM (dipanggil saat logout).
  Future<void> removeDeviceToken(String token, {String? userId}) async {
    try {
      await _dio.delete('/api/device-tokens', data: {
        'token': token,
        if (userId != null) 'user_id': userId,
      });
    } catch (e) {
      debugPrint('[API] Gagal hapus FCM token: $e');
    }
  }

  // --- STORAGE ---
  Future<String> uploadFile(String bucket, File file) async {
    String fileName = file.path.split('/').last;
    FormData formData = FormData.fromMap({
      "file": await MultipartFile.fromFile(file.path, filename: fileName),
    });

    final response = await _dio.post('/storage/upload', data: formData);
    if (response.statusCode == 200) {
      return response.data['url'];
    } else {
      throw Exception('Upload gagal');
    }
  }

  // --- WALI KELAS (bisa lebih dari satu) ---
  /// Daftar wali kelas untuk satu kelas.
  Future<List<dynamic>> getClassTeachers(String classId) async {
    final response = await _dio.get('/api/classes/$classId/teachers');
    return response.data is List ? response.data as List : <dynamic>[];
  }

  /// Ganti seluruh daftar wali kelas sebuah kelas.
  Future<void> setClassTeachers(String classId, List<String> teacherIds) async {
    await _dio.put('/api/classes/$classId/teachers', data: {
      'teacher_ids': teacherIds,
    });
  }

  // Untuk menggantikan fungsi RPC Supabase
  Future<dynamic> callRpc(
    String rpcName, {
    Map<String, dynamic>? params,
  }) async {
    try {
      // Log detail hanya saat debug — jangan cetak params/response (data siswa)
      // di build rilis.
      if (kDebugMode) debugPrint('[API] callRpc: $rpcName');

      final response = await _dio.post('/api/rpc/$rpcName', data: params);

      if (kDebugMode) debugPrint('[API] callRpc $rpcName -> ${response.statusCode}');
      return response.data;
    } catch (e) {
      debugPrint('[API] callRpc error ($rpcName): $e');
      rethrow;
    }
  }
}
