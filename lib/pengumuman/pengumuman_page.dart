import 'dart:async';
import '../config/locale_controller.dart';
import '../config/app_strings.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:laporsekolaherapor/config/app_colors.dart';
import '../services/api_service.dart';
import '../services/realtime_service.dart';
import '../utils/notification_helper.dart';
import 'form_pengumuman.dart';

/// Halaman Pengumuman — sesuai mockup "vibe coding":
/// kartu berita dengan ikon kategori, timestamp relatif, dan badge "X BARU".
/// Admin dapat menambah / mengubah / menghapus pengumuman.
class PengumumanPage extends StatefulWidget {
  const PengumumanPage({
    super.key,
    this.userRole,
    this.isEmbedded = false,
    this.onNavigate,
  });

  final String? userRole;
  final bool isEmbedded;
  final Function(int)? onNavigate;

  @override
  State<PengumumanPage> createState() => _PengumumanPageState();
}

class _PengumumanPageState extends State<PengumumanPage> with LocaleAwareState {
  final apiService = ApiService();
  List<Map<String, dynamic>> _items = [];
  bool _isLoading = true;
  Timer? _refreshTimer;
  StreamSubscription<RealtimeEvent>? _rtSub;

  Color get accent => AppColors.brand;
  Color get textDark => AppColors.textDark;
  Color get textSecondary => AppColors.textSecondary;
  Color get textMuted => AppColors.textMuted;

  bool get _isAdmin => widget.userRole == 'Admin' || widget.userRole == 'Super Admin';

  @override
  void initState() {
    super.initState();
    _load();
    // Realtime (SSE): pengumuman baru langsung muncul tanpa reload manual.
    _rtSub = RealtimeService.instance.events.listen((ev) {
      if (mounted && ev.touches(['announcements'])) _load(isSilent: true);
    });
    // Fallback: polling jarang (60s) kalau SSE sempat terputus.
    _refreshTimer = Timer.periodic(const Duration(seconds: 60), (_) => _load(isSilent: true));
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _rtSub?.cancel();
    super.dispose();
  }

  Future<void> _load({bool isSilent = false}) async {
    if (!isSilent) setState(() => _isLoading = true);
    try {
      final rows = await apiService.getTable('announcements');
      final list = List<Map<String, dynamic>>.from(rows);
      // Pin di atas, lalu terbaru.
      list.sort((a, b) {
        final pa = (a['is_pinned'] == true) ? 1 : 0;
        final pb = (b['is_pinned'] == true) ? 1 : 0;
        if (pa != pb) return pb - pa;
        final da = DateTime.tryParse(a['created_at']?.toString() ?? '') ?? DateTime(2000);
        final db = DateTime.tryParse(b['created_at']?.toString() ?? '') ?? DateTime(2000);
        return db.compareTo(da);
      });
      if (mounted) setState(() { _items = list; _isLoading = false; });
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        NotificationHelper.show(context, 'Gagal memuat pengumuman: $e', isError: true);
      }
    }
  }

  Future<void> _openForm({Map<String, dynamic>? existing}) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => FormPengumumanPage(existing: existing)),
    );
    if (changed == true) _load();
  }

  Future<void> _delete(Map<String, dynamic> item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.tr('Hapus Pengumuman')),
        content: Text('Hapus "${item['title']}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.tr('Batal'))),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(AppStrings.tr('Hapus'), style: TextStyle(color: Color(0xFFEF4444))),
          ),
        ],
      ),
    );
    if (ok != true) return;
    // Lapis kedua: hanya admin yang boleh menghapus (tombolnya pun hanya
    // tampil untuk admin). Siswa 'User' diblokir di sini.
    if (!_isAdmin) return;
    try {
      await apiService.delete('announcements', item['id'].toString());
      if (mounted) NotificationHelper.show(context, 'Pengumuman dihapus');
      _load();
    } catch (e) {
      if (mounted) NotificationHelper.show(context, 'Gagal menghapus: $e', isError: true);
    }
  }

  // --- Kategori -> warna & ikon (sesuai mockup: border kiri berwarna) ---
  Map<String, dynamic> _catStyle(String? cat) {
    switch (cat) {
      case 'Penting':
        return {'color': const Color(0xFFEF4444), 'icon': Icons.priority_high_rounded};
      case 'Akademik':
        return {'color': AppColors.sky, 'icon': Icons.school_rounded};
      case 'Kegiatan':
        return {'color': const Color(0xFFF472B6), 'icon': Icons.celebration_rounded};
      case 'Info':
        return {'color': const Color(0xFFFBBF24), 'icon': Icons.info_outline_rounded};
      default:
        return {'color': AppColors.brand, 'icon': Icons.campaign_rounded};
    }
  }

  String _relativeTime(String? iso) {
    if (iso == null) return '';
    final dt = DateTime.tryParse(iso);
    if (dt == null) return '';
    final diff = DateTime.now().difference(dt.toLocal());
    if (diff.inMinutes < 1) return 'baru saja';
    if (diff.inMinutes < 60) return '${diff.inMinutes} menit lalu';
    if (diff.inHours < 24) return '${diff.inHours} jam lalu';
    if (diff.inDays < 30) return '${diff.inDays} hari lalu';
    return DateFormat('d MMM yyyy', 'id_ID').format(dt.toLocal());
  }

  int get _baruCount {
    final now = DateTime.now();
    return _items.where((e) {
      final dt = DateTime.tryParse(e['created_at']?.toString() ?? '');
      if (dt == null) return false;
      return now.difference(dt.toLocal()).inDays < 3;
    }).length;
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 600;
    return Scaffold(
      backgroundColor: widget.isEmbedded ? AppColors.pageSurface : AppColors.backgroundColor,
      floatingActionButton: _isAdmin
          ? FloatingActionButton.extended(
              onPressed: () => _openForm(),
              backgroundColor: AppColors.brand,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Buat', style: TextStyle(fontWeight: FontWeight.w700)),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: _load,
        color: AppColors.brand,
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, isMobile ? 12 : 20, 16, 90),
          children: [
            // Header
            Row(
              children: [
                if (widget.isEmbedded)
                  IconButton(
                    icon: Icon(Icons.arrow_back_ios_new_rounded, color: textDark, size: 20),
                    onPressed: () {
                      if (widget.onNavigate != null) widget.onNavigate!(0);
                    },
                  ),
                Text(
                  AppStrings.tr('Pengumuman'),
                  style: TextStyle(fontSize: isMobile ? 22 : 26, fontWeight: FontWeight.w900, color: textDark, letterSpacing: -0.6),
                ),
                const SizedBox(width: 10),
                if (_baruCount > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      gradient: AppColors.brandGradient,
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: [
                        BoxShadow(color: AppColors.brand.withValues(alpha: 0.4), blurRadius: 12),
                      ],
                    ),
                    child: Text(
                      '$_baruCount BARU',
                      style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 0.4),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),

            if (_isLoading)
              Padding(
                padding: const EdgeInsets.only(top: 60),
                child: Center(child: CircularProgressIndicator(color: AppColors.brand)),
              )
            else if (_items.isEmpty)
              _emptyState()
            else
              ..._items.map(_buildCard),
          ],
        ),
      ),
    );
  }

  Widget _emptyState() {
    return Padding(
      padding: const EdgeInsets.only(top: 70),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: AppColors.brandSoft,
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.campaign_outlined, size: 46, color: AppColors.brand),
          ),
          const SizedBox(height: 16),
          Text(AppStrings.tr('Belum ada pengumuman'), style: TextStyle(color: textSecondary, fontWeight: FontWeight.w700, fontSize: 15)),
          const SizedBox(height: 4),
          Text(
            _isAdmin ? 'Tekan "Buat" untuk menambah pengumuman.' : 'Pengumuman dari sekolah akan tampil di sini.',
            style: TextStyle(color: textMuted, fontSize: 12.5),
          ),
        ],
      ),
    );
  }

  Widget _buildCard(Map<String, dynamic> item) {
    final style = _catStyle(item['category']?.toString());
    final Color catColor = style['color'];
    final IconData catIcon = style['icon'];
    final bool pinned = item['is_pinned'] == true;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.borderColor),
        boxShadow: AppColors.cardShadow,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Border kiri berwarna sesuai kategori (sesuai mockup).
              Container(width: 5, color: catColor),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 8, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: catColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(11),
                            ),
                            child: Icon(catIcon, color: catColor, size: 18),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        item['title']?.toString() ?? '-',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: textDark, letterSpacing: -0.2),
                                      ),
                                    ),
                                    if (pinned)
                                      Padding(
                                        padding: const EdgeInsets.only(left: 6),
                                        child: Icon(Icons.push_pin_rounded, size: 15, color: AppColors.brand),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: catColor.withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        item['category']?.toString() ?? 'Info',
                                        style: TextStyle(color: catColor, fontSize: 10, fontWeight: FontWeight.w800),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      _relativeTime(item['created_at']?.toString()),
                                      style: TextStyle(color: textMuted, fontSize: 11, fontWeight: FontWeight.w600),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          if (_isAdmin)
                            PopupMenuButton<String>(
                              icon: Icon(Icons.more_vert_rounded, color: textMuted, size: 20),
                              onSelected: (v) {
                                if (v == 'edit') _openForm(existing: item);
                                if (v == 'delete') _delete(item);
                              },
                              itemBuilder: (_) => [
                                const PopupMenuItem(value: 'edit', child: Row(children: [Icon(Icons.edit_outlined, size: 18), SizedBox(width: 8), Text('Ubah')])),
                                PopupMenuItem(value: 'delete', child: Row(children: [const Icon(Icons.delete_outline_rounded, size: 18, color: Color(0xFFEF4444)), SizedBox(width: 8), Text(AppStrings.tr('Hapus'), style: TextStyle(color: Color(0xFFEF4444)))])),
                              ],
                            ),
                        ],
                      ),
                      if ((item['body']?.toString() ?? '').isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: Text(
                            item['body'].toString(),
                            style: TextStyle(fontSize: 12.5, height: 1.5, color: textSecondary),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
