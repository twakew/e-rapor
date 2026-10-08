// ============================================================
// raport_ai_page.dart
// Halaman "Raport AI" — pakai 5 endpoint n8n (raport_service.dart).
//  - Generate : deskripsi raport per siswa
//  - Kelas    : ringkasan per kelas
//  - Resmi    : file raport resmi per siswa (kop sekolah) -> simpan PDF
//  - Export   : 1 file PDF/Word (tabel + catatan) -> simpan
//  - Kategori : narasi per kategori
// Desain mengikuti tema aplikasi (AppColors, dark mode tenang).
// ============================================================

import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../config/app_colors.dart';
import '../config/app_strings.dart';
import '../services/file_save_service.dart';
import '../services/raport_service.dart';

class RaportAiPage extends StatefulWidget {
  const RaportAiPage({super.key, this.isEmbedded = false});

  final bool isEmbedded;

  @override
  State<RaportAiPage> createState() => _RaportAiPageState();
}

class _RaportAiPageState extends State<RaportAiPage> {
  int _semester = 1;
  bool _loading = false;
  String? _error;

  // Hasil per tab
  RaportResult? _generate;
  KelasResult? _kelas;
  KategoriResult? _kategori;

  final TextEditingController _nisCtrl = TextEditingController();
  final TextEditingController _kelasCtrl = TextEditingController();

  Color get _bg => widget.isEmbedded ? AppColors.pageSurface : AppColors.backgroundColor;

  @override
  void dispose() {
    _nisCtrl.dispose();
    _kelasCtrl.dispose();
    super.dispose();
  }

  void _setBusy(bool v) {
    if (mounted) setState(() { _loading = v; if (v) _error = null; });
  }

  // ---------- 1. Generate ----------
  Future<void> _doGenerate() async {
    _setBusy(true);
    try {
      final nis = _nisCtrl.text.trim();
      final r = await RaportService.generate(
        semester: _semester,
        nis: nis.isEmpty ? null : nis,
      );
      if (!mounted) return;
      setState(() => _generate = r);
    } on RaportException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Terjadi kesalahan: $e');
    } finally {
      _setBusy(false);
    }
  }

  // ---------- 2. Ringkasan Kelas ----------
  Future<void> _doKelas() async {
    final k = _kelasCtrl.text.trim();
    if (k.isEmpty) {
      setState(() => _error = 'Isi nama kelas dulu (contoh: TKA / TKB).');
      return;
    }
    _setBusy(true);
    try {
      final r = await RaportService.kelas(semester: _semester, kelas: k);
      if (!mounted) return;
      setState(() => _kelas = r);
    } on RaportException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Terjadi kesalahan: $e');
    } finally {
      _setBusy(false);
    }
  }

  // ---------- 3. Raport Resmi (simpan PDF per siswa) ----------
  Future<void> _doResmi() async {
    final nis = _nisCtrl.text.trim();
    if (nis.isEmpty) {
      setState(() => _error = 'Isi NIS siswa dulu untuk raport resmi.');
      return;
    }
    _setBusy(true);
    try {
      final r = await RaportService.resmi(semester: _semester, nis: nis);
      if (r.files.isEmpty) {
        if (mounted) setState(() => _error = 'Tidak ada file yang dihasilkan.');
        return;
      }
      final saved = <String>[];
      for (final f in r.files) {
        final name = f.filename.replaceAll(RegExp(r'\.(pdf|docx)$'), '');
        final path = await FileSaveService.savePdf(
          fileName: name,
          bytes: Uint8List.fromList(f.bytes),
        );
        saved.add(path);
      }
      if (mounted) {
        _snack(r.files.length == 1
            ? 'Raport resmi tersimpan: ${saved.first}'
            : '${r.files.length} raport resmi tersimpan (1 file/siswa)');
      }
    } on RaportException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Terjadi kesalahan: $e');
    } finally {
      _setBusy(false);
    }
  }

  // ---------- 4. Export (1 file tabel + catatan) ----------
  Future<void> _doExport() async {
    final nis = _nisCtrl.text.trim();
    _setBusy(true);
    try {
      final r = await RaportService.export(
        semester: _semester,
        nis: nis.isEmpty ? null : nis,
      );
      final name = r.filename.replaceAll(RegExp(r'\.(pdf|docx)$'), '');
      final path = await FileSaveService.savePdf(
        fileName: name,
        bytes: Uint8List.fromList(r.bytes),
      );
      if (mounted) _snack('Export tersimpan: $path');
    } on RaportException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Terjadi kesalahan: $e');
    } finally {
      _setBusy(false);
    }
  }

  // ---------- 5. Deskripsi per Kategori ----------
  Future<void> _doKategori() async {
    _setBusy(true);
    try {
      final r = await RaportService.kategori(semester: _semester);
      if (!mounted) return;
      setState(() => _kategori = r);
    } on RaportException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Terjadi kesalahan: $e');
    } finally {
      _setBusy(false);
    }
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 900;
    return Material(
      color: _bg,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(isMobile),
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(isMobile ? 14 : 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!RaportConfig.hasToken) _tokenWarning(),
                    _controls(isMobile),
                    const SizedBox(height: 16),
                    _actions(isMobile),
                    const SizedBox(height: 18),
                    if (_error != null) _errorBox(),
                    if (_loading) _loadingBox(),
                    if (!_loading) ...[
                      if (_generate != null) _generateCard(),
                      if (_kelas != null) _kelasCard(),
                      if (_kategori != null) _kategoriCard(),
                    ],
                    const SizedBox(height: 40),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(bool isMobile) {
    return Padding(
      padding: EdgeInsets.fromLTRB(isMobile ? 14 : 24, isMobile ? 14 : 20, isMobile ? 14 : 24, 0),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.brand.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.auto_awesome, color: AppColors.brand, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppStrings.tr('Raport AI'),
                  style: TextStyle(
                    fontSize: isMobile ? 18 : 22,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textDark,
                  ),
                ),
                Text(
                  AppStrings.tr('Deskripsi raport otomatis dari data nilai & kehadiran'),
                  style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tokenWarning() {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.paleYellow.withValues(alpha: AppColors.isDark ? 0.16 : 1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.warningAmber.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(Icons.key_off_outlined, color: AppColors.warningAmber, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              AppStrings.tr('Token webhook belum diisi. Jalankan aplikasi dengan '
                  '--dart-define=RAPORT_TOKEN=<token>.'),
              style: TextStyle(fontSize: 12, color: AppColors.textDark),
            ),
          ),
        ],
      ),
    );
  }

  Widget _controls(bool isMobile) {
    final semPicker = _labeled(
      AppStrings.tr('Semester'),
      DropdownButtonFormField<int>(
        initialValue: _semester,
        decoration: _dec(Icons.calendar_today_outlined),
        items: const [
          DropdownMenuItem(value: 1, child: Text('1')),
          DropdownMenuItem(value: 2, child: Text('2')),
        ],
        onChanged: _loading ? null : (v) => setState(() => _semester = v ?? 1),
      ),
    );

    final nisField = _labeled(
      AppStrings.tr('NIS (opsional)'),
      TextField(
        controller: _nisCtrl,
        enabled: !_loading,
        style: TextStyle(color: AppColors.textDark, fontSize: 14),
        decoration: _dec(Icons.badge_outlined).copyWith(hintText: 'Kosong = semua siswa'),
      ),
    );

    final kelasField = _labeled(
      AppStrings.tr('Nama Kelas'),
      TextField(
        controller: _kelasCtrl,
        enabled: !_loading,
        style: TextStyle(color: AppColors.textDark, fontSize: 14),
        decoration: _dec(Icons.groups_outlined).copyWith(hintText: 'Contoh: TKA / TKB'),
      ),
    );

    return Wrap(
      spacing: 12,
      runSpacing: 12,
      crossAxisAlignment: WrapCrossAlignment.end,
      children: [
        SizedBox(width: isMobile ? 120 : 150, child: semPicker),
        SizedBox(width: isMobile ? 180 : 220, child: nisField),
        SizedBox(width: isMobile ? 180 : 220, child: kelasField),
      ],
    );
  }

  Widget _labeled(String label, Widget child) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label,
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
        const SizedBox(height: 6),
        child,
      ],
    );
  }

  InputDecoration _dec(IconData icon) => InputDecoration(
        isDense: true,
        prefixIcon: Icon(icon, size: 18, color: AppColors.brand),
        filled: true,
        fillColor: AppColors.cardWhite,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: AppColors.borderColor)),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: AppColors.borderColor)),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: AppColors.brand, width: 1.5)),
      );

  Widget _actions(bool isMobile) {
    final buttons = <Widget>[
      _actionButton(Icons.auto_awesome, AppStrings.tr('Generate Deskripsi'), _doGenerate),
      _actionButton(Icons.groups_outlined, AppStrings.tr('Ringkasan Kelas'), _doKelas),
      _actionButton(Icons.workspace_premium_outlined, AppStrings.tr('Raport Resmi (PDF)'), _doResmi),
      _actionButton(Icons.download_outlined, AppStrings.tr('Export PDF/Word'), _doExport),
      _actionButton(Icons.category_outlined, AppStrings.tr('Deskripsi per Kategori'), _doKategori),
    ];
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: buttons
          .map((b) => SizedBox(width: isMobile ? double.infinity : null, child: b))
          .toList(),
    );
  }

  Widget _actionButton(IconData icon, String label, VoidCallback onTap) {
    return ElevatedButton.icon(
      onPressed: _loading ? null : onTap,
      icon: Icon(icon, size: 16),
      label: Text(label),
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.brandSolid,
        foregroundColor: Colors.white,
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  Widget _errorBox() {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.errorRed.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.errorRed.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, color: AppColors.errorRed, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(_error!,
                style: TextStyle(color: AppColors.textDark, fontSize: 13, height: 1.4)),
          ),
        ],
      ),
    );
  }

  Widget _loadingBox() {
    return Container(
      padding: const EdgeInsets.all(28),
      alignment: Alignment.center,
      child: Column(
        children: [
          CircularProgressIndicator(color: AppColors.brand),
          const SizedBox(height: 14),
          Text(AppStrings.tr('AI sedang menyusun raport... (1 siswa ±3-5 dtk)'),
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
        ],
      ),
    );
  }

  Widget _card({required Widget child}) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: AppColors.cardWhite,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.borderColor),
        ),
        child: child,
      );

  Widget _cardTitle(IconData icon, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          children: [
            Icon(icon, size: 18, color: AppColors.brand),
            const SizedBox(width: 8),
            Text(text,
                style: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textDark)),
          ],
        ),
      );

  Widget _generateCard() {
    final r = _generate!;
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardTitle(Icons.description_outlined,
              '${AppStrings.tr('Deskripsi Raport')} · ${r.jumlahSiswa} siswa · Sem ${r.semester}'),
          if (r.siswa.isEmpty)
            SelectableText(
              r.deskripsiRaport.isEmpty ? '(kosong)' : r.deskripsiRaport,
              style: TextStyle(fontSize: 14, height: 1.6, color: AppColors.textDark),
            )
          else
            ...r.siswa.map(_siswaBlock),
        ],
      ),
    );
  }

  /// Satu blok per siswa: nama + kelas + deskripsi paragrafnya.
  Widget _siswaBlock(SiswaNilai s) {
    final teks = _generate?.deskripsiUntuk(s.nama) ?? '';
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceGray,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  s.nama,
                  style: TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.textDark),
                ),
              ),
              if (s.absensi != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.brand.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    s.absensi!.ringkas,
                    style: TextStyle(
                        fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.brandText),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            'NIS ${s.nis}${s.kelas != null ? ' · ${s.kelas}' : ''}${s.rombel != null ? ' · ${s.rombel}' : ''}',
            style: TextStyle(fontSize: 11, color: AppColors.textMuted),
          ),
          const SizedBox(height: 8),
          if (teks.isNotEmpty)
            SelectableText(
              teks,
              style: TextStyle(fontSize: 13.5, height: 1.6, color: AppColors.textDark),
            )
          else if (s.nilai.isNotEmpty)
            // Deskripsi AI kosong (server sedang rate-limit) -> tampilkan nilai apa adanya.
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: s.nilai.entries
                  .map((e) => Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('• ',
                                style: TextStyle(fontSize: 13, color: AppColors.brand)),
                            Expanded(
                              child: Text(
                                '${e.key}: ${e.value}',
                                style: TextStyle(
                                    fontSize: 12.5, height: 1.5, color: AppColors.textDark),
                              ),
                            ),
                          ],
                        ),
                      ))
                  .toList(),
            )
          else
            Text('(tidak ada deskripsi)',
                style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
        ],
      ),
    );
  }

  Widget _kelasCard() {
    final r = _kelas!;
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardTitle(Icons.groups_outlined,
              '${AppStrings.tr('Ringkasan Kelas')} ${r.kelas}${r.rombel != null ? ' · ${r.rombel}' : ''} · ${r.jumlahSiswa} siswa'),
          SelectableText(
            r.ringkasanKelas.isEmpty ? '(kosong)' : r.ringkasanKelas,
            style: TextStyle(fontSize: 14, height: 1.6, color: AppColors.textDark),
          ),
        ],
      ),
    );
  }

  Widget _kategoriCard() {
    final r = _kategori!;
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardTitle(Icons.category_outlined,
              '${AppStrings.tr('Deskripsi per Kategori')} · ${r.jumlahKategori} kategori'),
          if (r.kategori.isNotEmpty) ...[
            ...r.kategori.map((k) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      Icon(Icons.chevron_right, size: 16, color: AppColors.brand),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(k.category,
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textDark)),
                      ),
                      Text('${k.jumlahSiswa} siswa · ${k.variasiSkor}',
                          style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
                    ],
                  ),
                )),
            const Divider(height: 24),
          ],
          SelectableText(
            r.deskripsiKategori.isEmpty ? '(kosong)' : r.deskripsiKategori,
            style: TextStyle(fontSize: 14, height: 1.6, color: AppColors.textDark),
          ),
        ],
      ),
    );
  }
}
