import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'api_service.dart';

/// Sinyal perubahan data dari server (SSE).
///
/// `table` = nama tabel yang berubah ('students', 'announcements', dst.)
/// `type`  = 'insert' | 'update' | 'delete' | 'upsert' | 'connected'
/// `actor` = id user yang melakukan perubahan (null bila tak diketahui).
///           Dipakai untuk MEMBUANG notifikasi atas aksi sendiri.
class RealtimeEvent {
  final String type;
  final String table;
  final String? actor;
  /// Pesan manusiawi dari server (mis. "Pengumuman: Kegiatan Pramuka" atau
  /// "Absensi: Ahmad Fauzi — Hadir"). Null bila server tak mengirimkannya.
  final String? message;
  const RealtimeEvent({
    required this.type,
    required this.table,
    this.actor,
    this.message,
  });

  /// Apakah event ini menyangkut salah satu tabel yang diminta halaman.
  bool touches(List<String> tables) => tables.isEmpty || tables.contains(table);
}

/// Layanan realtime berbasis Server-Sent Events (SSE).
///
/// Server MENDORONG sinyal kecil ke klien tiap ada mutasi data, lalu halaman
/// memuat ulang datanya sendiri. Jadi data ter-update **seketika** tanpa
/// polling dan tanpa tarik-refresh manual.
///
/// Singleton: satu koneksi dipakai bersama semua halaman.
class RealtimeService {
  RealtimeService._internal();
  static final RealtimeService instance = RealtimeService._internal();

  final StreamController<RealtimeEvent> _controller =
      StreamController<RealtimeEvent>.broadcast();

  /// Stream sinyal perubahan — halaman tinggal `listen`.
  Stream<RealtimeEvent> get events => _controller.stream;

  bool _connected = false;
  bool get isConnected => _connected;

  http.Client? _client;
  StreamSubscription<String>? _sub;
  Timer? _retryTimer;
  bool _started = false;
  bool _stopped = false;

  /// Mulai koneksi SSE. Aman dipanggil berkali-kali (idempotent).
  void start() {
    if (_started) return;
    _started = true;
    _stopped = false;
    _connect();
  }

  Future<void> _connect() async {
    if (_stopped) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('jwt_token');
      if (token == null || token.isEmpty) {
        _scheduleRetry();
        return;
      }

      _client?.close();
      _client = http.Client();
      final uri = Uri.parse('${ApiService.baseUrl}/api/events');
      final request = http.Request('GET', uri);
      request.headers['Authorization'] = 'Bearer $token';
      request.headers['Accept'] = 'text/event-stream';
      request.headers['Cache-Control'] = 'no-cache';

      final response = await _client!.send(request);
      if (response.statusCode != 200) {
        if (kDebugMode) debugPrint('[Realtime] SSE status ${response.statusCode}');
        _scheduleRetry();
        return;
      }

      _connected = true;
      if (kDebugMode) debugPrint('[Realtime] SSE terhubung');

      // Baca baris stream. Format SSE: baris "data: {...}" dipisah baris kosong.
      final lines = response.stream.transform(utf8.decoder).transform(const LineSplitter());
      _sub = lines.listen(
        (line) {
          if (!line.startsWith('data:')) return;
          final payload = line.substring(5).trim();
          if (payload.isEmpty) return;
          try {
            final map = jsonDecode(payload) as Map<String, dynamic>;
            final ev = RealtimeEvent(
              type: (map['type'] ?? '').toString(),
              table: (map['table'] ?? '').toString(),
              actor: map['actor']?.toString(),
              message: map['message']?.toString(),
            );
            if (ev.type != 'connected' && !_controller.isClosed) {
              _controller.add(ev);
            }
          } catch (e) {
            if (kDebugMode) debugPrint('[Realtime] parse error: $e');
          }
        },
        onError: (e) {
          if (kDebugMode) debugPrint('[Realtime] SSE error: $e');
          _onDisconnected();
        },
        onDone: _onDisconnected,
        cancelOnError: true,
      );
    } catch (e) {
      if (kDebugMode) debugPrint('[Realtime] connect gagal: $e');
      _onDisconnected();
    }
  }

  void _onDisconnected() {
    _connected = false;
    _sub?.cancel();
    _sub = null;
    _scheduleRetry();
  }

  void _scheduleRetry() {
    if (_stopped) return;
    _retryTimer?.cancel();
    // Coba sambung ulang tiap 5 detik sampai berhasil.
    _retryTimer = Timer(const Duration(seconds: 5), _connect);
  }

  /// Hentikan koneksi (mis. saat logout).
  void stop() {
    _stopped = true;
    _started = false;
    _connected = false;
    _retryTimer?.cancel();
    _sub?.cancel();
    _sub = null;
    _client?.close();
    _client = null;
  }
}
