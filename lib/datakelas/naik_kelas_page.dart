import 'dart:async';
import 'package:flutter/material.dart';
import '../config/app_colors.dart';
import '../config/app_strings.dart';
import '../config/locale_controller.dart';
import '../services/api_service.dart';
import '../services/realtime_service.dart';
import '../utils/notification_helper.dart';

/// Halaman Naik Kelas & Kelulusan.
///
/// Alur: pilih kelas sumber (kelas + rombel + angkatan) -> pilih aksi
/// (Naik Kelas / Luluskan) -> isi tujuan (untuk naik kelas) -> konfirmasi.
/// Semua siswa berstatus 'Aktif' di kelas itu ikut diproses sekaligus,
/// dan bisa dibatalkan per-siswa lewat daftar centang.
class NaikKelasPage extends StatefulWidget {
  final String? userRole;
  final bool isEmbedded;
  final Function(int)? onNavigate;

  const NaikKelasPage({
    super.key,
    this.userRole,
    this.isEmbedded = false,
    this.onNavigate,
  });

  @override
  State<NaikKelasPage> createState() => _NaikKelasPageState();
}

class _NaikKelasPageState extends State<NaikKelasPage> with LocaleAwareState {
  final apiService = ApiService();

  bool _loading = true;
  bool _processing = false;

  List<dynamic> _students = [];
  List<dynamic> _classes = [];
  StreamSubscription<RealtimeEvent>? _rtSub;

  // Sumber
  String? _srcClass;
  String? _srcRombel;
  String? _srcBatch;

  // Tujuan (naik kelas)
  String? _dstClass;
  String? _dstRombel;
  String? _dstBatch;

  // Mode: 'naik' atau 'lulus'
  String _mode = 'naik';

  // Siswa terpilih (NIS). Null = semua siswa di kelas.
  final Set<String> _selectedNis = {};
  bool _selectAll = true;

  Color get _primary => AppColors.isDark ? AppColors.brand : AppColors.primary;
  Color get _textDark => AppColors.textDark;
  Color get _textSecondary => AppColors.textSecondary;
  Color get _border => AppColors.borderColor;
  Color get _card => AppColors.cardWhite;
  Color get _surface =>
      widget.isEmbedded ? AppColors.pageSurface : AppColors.backgroundColor;

  @override
  void initState() {
    super.initState();
    _fetchData();
    // Realtime: siswa/kelas baru langsung muncul tanpa perlu buka ulang halaman.
    _rtSub = RealtimeService.instance.events.listen((ev) {
      if (mounted && ev.touches(['students', 'classes'])) {
        _fetchData();
      }
    });
  }

  @override
  void dispose() {
    _rtSub?.cancel();
    super.dispose();
  }

  Future<void> _fetchData() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        apiService.getTable('students'),
        apiService.getTable('classes'),
      ]);
      _students = results[0];
      _classes = results[1];
    } catch (e) {
      if (mounted) {
        NotificationHelper.show(context, 'Gagal memuat data', isError: true);
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  /// Normalisasi nama kelas: "TK A", "TKA", "tk-a", "TK  A" -> "TKA".
  ///
  /// Kenapa perlu: data di database tidak seragam. Ada siswa tersimpan sebagai
  /// "TKA" (19 siswa) dan ada yang "TK A" (12 siswa). Tanpa normalisasi,
  /// siswa berformat "TK A" TIDAK PERNAH cocok dengan kelas "TKA" dari tabel
  /// classes, sehingga mereka tidak muncul di daftar Naik Kelas / Kelulusan.
  static String _normClass(dynamic raw) {
    return (raw ?? '')
        .toString()
        .toUpperCase()
        .replaceAll(RegExp(r'[\s\-_]+'), '');
  }

  /// Normalisasi angkatan: "2025/2026" -> "2025" (ambil tahun pertama),
  /// "2025" -> "2025", kosong -> ''.
  ///
  /// Data campur: sebagian siswa punya batch "2025", sebagian "2025/2026",
  /// dan 8 siswa belum punya batch sama sekali. Tanpa ini, siswa dengan
  /// "2025/2026" tidak cocok dengan filter "2025".
  static String _normBatch(dynamic raw) {
    final s = (raw ?? '').toString().trim();
    if (s.isEmpty) return '';
    final m = RegExp(r'(\d{4})').firstMatch(s);
    return m != null ? m.group(1)! : s;
  }

  /// Daftar angkatan (batch) unik dari data siswa + kelas.
  /// Batch kosong ditampilkan sebagai "(Belum diisi)" agar siswa tanpa
  /// angkatan tetap bisa diproses, tidak menghilang dari daftar.
  List<String> get _batches {
    final s = <String>{};
    for (final x in _students) {
      final b = _normBatch(x['batch']);
      s.add(b.isEmpty ? _noBatch : b);
    }
    for (final x in _classes) {
      final b = _normBatch(x['batch']);
      if (b.isNotEmpty) s.add(b);
    }
    final list = s.toList()..sort((a, b) => b.compareTo(a));
    return list;
  }

  static const String _noBatch = '(Belum diisi)';

  /// Daftar nama kelas dari tabel classes (fallback: dari data siswa),
  /// dinormalisasi & di-dedupe supaya "TKA" dan "TK A" tidak muncul dua kali.
  List<String> get _classNames {
    final s = <String>{};
    for (final x in _classes) {
      final n = _normClass(x['name']);
      if (n.isNotEmpty) s.add(n);
    }
    for (final x in _students) {
      final n = _normClass(x['class']);
      if (n.isNotEmpty) s.add(n);
    }
    final list = s.toList()..sort();
    return list;
  }

  /// Rombel yang tersedia untuk kelas + angkatan terpilih.
  /// Perbandingan memakai nilai ternormalisasi agar "TK A" ikut terdeteksi.
  List<String> get _rombelsForSource {
    if (_srcClass == null) return [];
    final s = <String>{};
    final wantClass = _normClass(_srcClass);
    final wantBatch = _srcBatch == null
        ? null
        : (_srcBatch == _noBatch ? '' : _normBatch(_srcBatch));

    for (final x in _classes) {
      if (_normClass(x['name']) != wantClass) continue;
      if (wantBatch != null && _normBatch(x['batch']) != wantBatch) continue;
      final r = (x['rombel'] ?? '').toString().trim();
      if (r.isNotEmpty) s.add(r);
    }
    for (final x in _students) {
      if (_normClass(x['class']) != wantClass) continue;
      if (wantBatch != null && _normBatch(x['batch']) != wantBatch) continue;
      final r = (x['rombel'] ?? '').toString().trim();
      if (r.isNotEmpty) s.add(r);
    }
    final list = s.toList()..sort();
    return list;
  }

  /// Peta nilai rombel -> label nama kelas yang ditampilkan ke pengguna.
  /// Nilai yang dikirim ke API tetap rombel mentah; hanya tampilannya berubah.
  Map<String, String> get _rombelLabels {
    final m = <String, String>{};
    for (final x in _classes) {
      final r = (x['rombel'] ?? '').toString().trim();
      final cn = (x['class_name'] ?? '').toString().trim();
      if (r.isNotEmpty && cn.isNotEmpty && cn != r) m[r] = cn;
    }
    return m;
  }

  /// Siswa yang cocok dengan filter sumber & masih Aktif.
  ///
  /// Semua perbandingan memakai nilai yang sudah dinormalisasi, sehingga
  /// siswa dengan data "TK A"/"2025/2026"/rombel kosong tetap ikut terpilih.
  ///
  /// Angkatan WAJIB dipilih: tanpa angkatan, preview akan menampilkan semua
  /// batch padahal backend memproses batch kosong saja (preview != hasil).
  List<dynamic> get _matchedStudents {
    if (_srcClass == null || _srcBatch == null) return [];
    return _students.where((s) {
      // Kelas: bandingkan setelah normalisasi ("TK A" == "TKA").
      if (_normClass(s['class']) != _normClass(_srcClass)) return false;

      // Angkatan: "(Belum diisi)" menangkap siswa tanpa batch.
      if (_srcBatch != null) {
        final sb = _normBatch(s['batch']);
        final want = _srcBatch == _noBatch ? '' : _normBatch(_srcBatch);
        if (sb != want) return false;
      }

      // Nama kelas / rombel: bandingkan ternormalisasi juga.
      if (_srcRombel != null && _srcRombel!.isNotEmpty) {
        if (_normClass(s['rombel']) != _normClass(_srcRombel)) return false;
      }

      final st = (s['status'] ?? 'Aktif').toString();
      return st == 'Aktif';
    }).toList();
  }

  /// Tahun ajaran berikutnya dari angkatan terpilih (mis. 2025 -> 2026).
  String? get _nextBatch {
    if (_srcBatch == null) return null;
    final n = int.tryParse(_srcBatch!);
    if (n == null) return null;
    return (n + 1).toString();
  }

  void _resetSelection() {
    _selectedNis.clear();
    _selectAll = true;
  }

  Future<void> _submit() async {
    final matched = _matchedStudents;
    if (matched.isEmpty) {
      NotificationHelper.show(context, 'Tidak ada siswa aktif di kelas ini', isError: true);
      return;
    }

    final targets = _selectAll
        ? matched
        : matched
            .where((s) => _selectedNis.contains((s['nis'] ?? '').toString()))
            .toList();

    if (targets.isEmpty) {
      NotificationHelper.show(context, 'Pilih minimal satu siswa', isError: true);
      return;
    }

    if (_mode == 'naik') {
      if (_dstClass == null || _dstClass!.isEmpty) {
        NotificationHelper.show(context, 'Kelas tujuan wajib dipilih', isError: true);
        return;
      }
    }

    // Konfirmasi
    final label = _mode == 'naik'
        ? 'Naik Kelas ke $_dstClass ${_rombelLabels[_dstRombel] ?? _dstRombel ?? ''} ${_dstBatch ?? _nextBatch ?? ''}'
        : 'Luluskan';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(AppStrings.tr(label), style: TextStyle(fontWeight: FontWeight.bold)),
        content: Text(
          '${targets.length} siswa akan diproses.\n\n'
          '${_mode == 'naik' ? 'Siswa akan dipindahkan ke kelas tujuan.' : 'Status siswa berubah menjadi Lulus. Kelas terakhir tetap tersimpan.'}\n\n'
          'Tindakan ini mengubah data siswa secara massal.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(AppStrings.tr('Batal')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: _primary),
            child: Text(AppStrings.tr('Ya, Lanjutkan'),
                style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    if (ok != true) return;

    setState(() => _processing = true);
    try {
      final nisList = targets.map((s) => (s['nis'] ?? '').toString()).toList();

      // "(Belum diisi)" adalah label tampilan, bukan nilai database.
      // Kirim string kosong supaya backend mencocokkan siswa ber-batch kosong.
      final srcBatchParam =
          (_srcBatch == _noBatch || _srcBatch == null) ? '' : _srcBatch;
      // Sama untuk tujuan: jangan pernah kirim label "(Belum diisi)" ke server.
      final rawDst = _dstBatch ?? _nextBatch;
      final dstBatchParam =
          (rawDst == _noBatch || rawDst == null) ? '' : rawDst;

      dynamic res;
      if (_mode == 'naik') {
        res = await apiService.callRpc('naik_kelas', params: {
          'p_class': _srcClass,
          'p_rombel': _srcRombel,
          'p_batch': srcBatchParam,
          'p_to_class': _dstClass,
          'p_to_rombel': _dstRombel,
          'p_to_batch': dstBatchParam,
          'p_nis_list': nisList,
        });
      } else {
        res = await apiService.callRpc('luluskan', params: {
          'p_class': _srcClass,
          'p_rombel': _srcRombel,
          'p_batch': srcBatchParam,
          'p_nis_list': nisList,
        });
      }

      final n = _mode == 'naik'
          ? (res['moved'] ?? 0)
          : (res['graduated'] ?? 0);

      if (mounted) {
        NotificationHelper.show(
          context,
          _mode == 'naik'
              ? '$n siswa berhasil naik kelas'
              : '$n siswa dinyatakan lulus',
        );
        _resetSelection();
        await _fetchData();
      }
    } catch (e) {
      if (mounted) {
        NotificationHelper.show(context, 'Gagal memproses: ${_humanError(e)}', isError: true);
      }
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  String _humanError(Object e) {
    final s = e.toString();
    if (s.contains('403')) return 'Anda tidak punya izin';
    if (s.contains('400')) return 'Data tidak lengkap';
    if (s.contains('SocketException') || s.contains('timeout')) {
      return 'Koneksi ke server gagal';
    }
    return 'Terjadi kesalahan';
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 900;

    if (widget.userRole == 'User') {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            AppStrings.tr('Halaman ini hanya untuk staf sekolah'),
            textAlign: TextAlign.center,
            style: TextStyle(color: _textSecondary),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: _surface,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _fetchData,
              color: _primary,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.all(isMobile ? 16 : 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildHeader(),
                    const SizedBox(height: 24),
                    _buildModeSelector(isMobile),
                    const SizedBox(height: 20),
                    _buildSourceCard(isMobile),
                    if (_srcClass != null && _srcBatch != null) ...[
                      const SizedBox(height: 20),
                      if (_mode == 'naik') _buildDestinationCard(isMobile),
                      if (_mode == 'naik') const SizedBox(height: 20),
                      _buildStudentPreview(isMobile),
                      const SizedBox(height: 20),
                      _buildSubmitBar(isMobile),
                    ],
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildHeader() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          AppStrings.tr('Naik Kelas & Kelulusan'),
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w900,
            color: _textDark,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          AppStrings.tr('Proses kenaikan kelas dan kelulusan siswa secara massal'),
          style: TextStyle(fontSize: 13, color: _textSecondary),
        ),
      ],
    );
  }

  Widget _buildModeSelector(bool isMobile) {
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: AppColors.surfaceGray,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
      ),
      child: Row(
        children: [
          Expanded(
            child: _modeTab(
              'naik',
              Icons.arrow_upward_rounded,
              AppStrings.tr('Naik Kelas'),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _modeTab(
              'lulus',
              Icons.school_rounded,
              AppStrings.tr('Luluskan'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _modeTab(String value, IconData icon, String label) {
    final active = _mode == value;
    return GestureDetector(
      onTap: () => setState(() {
        _mode = value;
        _resetSelection();
      }),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: BoxDecoration(
          color: active ? _card : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          boxShadow: active
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  )
                ]
              : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon,
                size: 17, color: active ? _primary : _textSecondary),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                  color: active ? _textDark : _textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cardShell({required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _border),
        boxShadow: AppColors.cardShadow,
      ),
      child: child,
    );
  }

  Widget _buildSourceCard(bool isMobile) {
    return _cardShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.filter_alt_outlined, size: 18, color: _primary),
              const SizedBox(width: 8),
              Text(
                AppStrings.tr('Pilih Kelas Sumber'),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: _textDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (isMobile) ...[
            _dropdown(
              label: AppStrings.tr('Kelas'),
              value: _srcClass,
              items: _classNames,
              onChanged: (v) => setState(() {
                _srcClass = v;
                _srcRombel = null;
                _resetSelection();
              }),
            ),
            const SizedBox(height: 12),
            _dropdown(
              label: AppStrings.tr('Angkatan'),
              value: _srcBatch,
              items: _batches,
              onChanged: (v) => setState(() {
                _srcBatch = v;
                _resetSelection();
              }),
            ),
            const SizedBox(height: 12),
            _dropdown(
              label: AppStrings.tr('Nama Kelas'),
              value: _srcRombel,
              items: _rombelsForSource,
              labels: _rombelLabels,
              onChanged: (v) => setState(() {
                _srcRombel = v;
                _resetSelection();
              }),
              allowEmpty: true,
            ),
          ] else
            Row(
              children: [
                Expanded(
                  child: _dropdown(
                    label: AppStrings.tr('Kelas'),
                    value: _srcClass,
                    items: _classNames,
                    onChanged: (v) => setState(() {
                      _srcClass = v;
                      _srcRombel = null;
                      _resetSelection();
                    }),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _dropdown(
                    label: AppStrings.tr('Nama Kelas'),
                    value: _srcRombel,
                    items: _rombelsForSource,
                    labels: _rombelLabels,
                    onChanged: (v) => setState(() {
                      _srcRombel = v;
                      _resetSelection();
                    }),
                    allowEmpty: true,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _dropdown(
                    label: AppStrings.tr('Angkatan'),
                    value: _srcBatch,
                    items: _batches,
                    onChanged: (v) => setState(() {
                      _srcBatch = v;
                      _resetSelection();
                    }),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildDestinationCard(bool isMobile) {
    return _cardShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.flag_outlined, size: 18, color: _primary),
              const SizedBox(width: 8),
              Text(
                AppStrings.tr('Tujuan Naik Kelas'),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: _textDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (isMobile) ...[
            _dropdown(
              label: AppStrings.tr('Kelas Tujuan'),
              value: _dstClass,
              items: _classNames,
              onChanged: (v) => setState(() => _dstClass = v),
            ),
            const SizedBox(height: 12),
            _dropdown(
              label: AppStrings.tr('Nama Kelas Tujuan'),
              value: _dstRombel,
              items: _rombelsForSource,
              labels: _rombelLabels,
              onChanged: (v) => setState(() => _dstRombel = v),
              allowEmpty: true,
            ),
            const SizedBox(height: 12),
            _dropdown(
              label: AppStrings.tr('Angkatan Tujuan'),
              value: _dstBatch,
              items: _batches,
              onChanged: (v) => setState(() => _dstBatch = v),
              allowEmpty: true,
            ),
          ] else
            Row(
              children: [
                Expanded(
                  child: _dropdown(
                    label: AppStrings.tr('Kelas Tujuan'),
                    value: _dstClass,
                    items: _classNames,
                    onChanged: (v) => setState(() => _dstClass = v),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _dropdown(
                    label: AppStrings.tr('Nama Kelas Tujuan'),
                    value: _dstRombel,
                    items: _rombelsForSource,
                    labels: _rombelLabels,
                    onChanged: (v) => setState(() => _dstRombel = v),
                    allowEmpty: true,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _dropdown(
                    label: AppStrings.tr('Angkatan Tujuan'),
                    value: _dstBatch,
                    items: _batches,
                    onChanged: (v) => setState(() => _dstBatch = v),
                    allowEmpty: true,
                  ),
                ),
              ],
            ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.paleBlue,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Icon(Icons.info_outline, size: 15, color: AppColors.paleBlueText),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Angkatan tujuan default: ${_nextBatch ?? '-'} (tahun ajaran berikutnya)',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppColors.paleBlueText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStudentPreview(bool isMobile) {
    final matched = _matchedStudents;
    final selected = _selectAll
        ? matched.length
        : matched
            .where((s) => _selectedNis.contains((s['nis'] ?? '').toString()))
            .length;

    return _cardShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.groups_outlined, size: 18, color: _primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${AppStrings.tr('Siswa Terdampak')} (${matched.length})',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: _textDark,
                  ),
                ),
              ),
              Text(
                '$selected ${AppStrings.tr('dipilih')}',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: _primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Checkbox(
                value: _selectAll,
                activeColor: _primary,
                onChanged: (v) => setState(() {
                  _selectAll = v ?? false;
                  _selectedNis.clear();
                }),
              ),
              Text(
                AppStrings.tr('Pilih semua'),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: _textDark,
                ),
              ),
            ],
          ),
          if (matched.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  AppStrings.tr('Tidak ada siswa aktif di kelas ini'),
                  style: TextStyle(fontSize: 12.5, color: _textSecondary),
                ),
              ),
            )
          else
            Container(
              constraints: const BoxConstraints(maxHeight: 320),
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    for (final s in matched)
                      _studentRow(s, isMobile),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Ubah status centang satu siswa.
  ///
  /// Kasus penting: saat `_selectAll` masih true, `_selectedNis` kosong karena
  /// "semua" tidak disimpan sebagai daftar. Kalau user melepas centang SATU
  /// siswa, kita harus mengisi `_selectedNis` dengan siswa LAIN dulu — kalau
  /// tidak, semua siswa ikut ter-uncheck dan hanya 1 yang dihitung terpilih.
  void _toggleStudent(String nis) {
    if (_selectAll) {
      _selectedNis
        ..clear()
        ..addAll(_matchedStudents
            .map((s) => (s['nis'] ?? '').toString())
            .where((n) => n.isNotEmpty && n != nis));
      _selectAll = false;
      return;
    }
    if (_selectedNis.contains(nis)) {
      _selectedNis.remove(nis);
    } else {
      _selectedNis.add(nis);
    }
    // Semua siswa tercentang lagi -> kembalikan ke mode "pilih semua".
    if (_selectedNis.length == _matchedStudents.length &&
        _matchedStudents.isNotEmpty) {
      _selectAll = true;
      _selectedNis.clear();
    }
  }

  Widget _studentRow(dynamic s, bool isMobile) {
    final nis = (s['nis'] ?? '').toString();
    final name = (s['name'] ?? '-').toString();
    final checked = _selectAll || _selectedNis.contains(nis);

    return InkWell(
      onTap: () => setState(() => _toggleStudent(nis)),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Row(
          children: [
            Checkbox(
              value: checked,
              activeColor: _primary,
              onChanged: (v) => setState(() => _toggleStudent(nis)),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: _textDark,
                    ),
                  ),
                  Text(
                    'NIS $nis',
                    style: TextStyle(fontSize: 11, color: _textSecondary),
                  ),
                ],
              ),
            ),
            if (!isMobile)
              Text(
                '${s['class'] ?? '-'} ${s['rombel'] ?? ''}',
                style: TextStyle(fontSize: 11.5, color: _textSecondary),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSubmitBar(bool isMobile) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: _processing ? null : _fetchData,
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
              side: BorderSide(color: _border),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Text(
              AppStrings.tr('Muat Ulang'),
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: _textDark,
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 2,
          child: ElevatedButton.icon(
            onPressed: _processing ? null : _submit,
            icon: _processing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Icon(
                    _mode == 'naik'
                        ? Icons.arrow_upward_rounded
                        : Icons.school_rounded,
                    size: 18,
                  ),
            label: Text(
              _processing
                  ? AppStrings.tr('Memproses...')
                  : (_mode == 'naik'
                      ? AppStrings.tr('Proses Naik Kelas')
                      : AppStrings.tr('Proses Kelulusan')),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: _primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 16),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _dropdown({
    required String label,
    required String? value,
    required List<String> items,
    required Function(String?) onChanged,
    bool allowEmpty = false,
    /// Opsional: ubah teks yang tampil tanpa mengubah nilai yang dikirim.
    Map<String, String>? labels,
  }) {
    final valid = items.contains(value) ? value : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: _textSecondary,
            letterSpacing: 0.2,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: AppColors.surfaceGray,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: _border),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              // Menu bukaan diberi gaya sendiri supaya tidak memakai tampilan
              // default Material (latar abu & jarak baris lebar).
              dropdownColor: AppColors.cardWhite,
              borderRadius: BorderRadius.circular(12),
              itemHeight: 48,
              menuMaxHeight: 320,
              value: valid,
              isExpanded: true,
              hint: Text(
                allowEmpty ? AppStrings.tr('Semua') : AppStrings.tr('Pilih'),
                style: TextStyle(fontSize: 13, color: _textSecondary),
              ),
              icon: Icon(Icons.expand_more, size: 18, color: _textSecondary),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: _textDark,
              ),
              items: [
                if (allowEmpty)
                  DropdownMenuItem<String>(
                    value: '',
                    child: Text(AppStrings.tr('Semua'),
                        style: TextStyle(
                            fontSize: 13,
                            color: _textSecondary,
                            fontWeight: FontWeight.w600)),
                  ),
                ...items.map(
                  (e) => DropdownMenuItem<String>(
                    value: e,
                    child: Text(labels?[e] ?? e, overflow: TextOverflow.ellipsis),
                  ),
                ),
              ],
              onChanged: (v) => onChanged(v == '' ? null : v),
            ),
          ),
        ),
      ],
    );
  }
}
