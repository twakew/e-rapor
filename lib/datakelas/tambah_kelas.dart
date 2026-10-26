import 'package:flutter/material.dart';
import '../config/locale_controller.dart';
import '../config/app_strings.dart';
import '../services/api_service.dart';
import 'package:laporsekolaherapor/config/app_colors.dart';
import '../utils/notification_helper.dart';

class TambahKelasPage extends StatefulWidget {
  final Map<String, dynamic>? classData;
  final bool isEmbedded;
  final VoidCallback? onBack;

  const TambahKelasPage({super.key, this.classData, this.isEmbedded = false, this.onBack});

  @override
  State<TambahKelasPage> createState() => _TambahKelasPageState();
}

class _TambahKelasPageState extends State<TambahKelasPage> with LocaleAwareState {
  final _formKey = GlobalKey<FormState>();
  bool _isLoading = false;
  final apiService = ApiService();

  final _nameCtrl = TextEditingController();
  final _rombelCtrl = TextEditingController();
  /// Nama kelas yang tampil ke pengguna (pengganti istilah "Rombel").
  /// Bebas diisi, mis. "Kelas Bintang" atau "TKA A".
  final _classNameCtrl = TextEditingController();
  final _batchCtrl = TextEditingController();

  List<Map<String, dynamic>> _teachers = [];
  /// Wali kelas bisa lebih dari satu — disimpan sebagai daftar guru terpilih.
  List<Map<String, dynamic>> _selectedTeachers = [];
  bool _isFetchingTeachers = true;

  Color get primaryTeal => AppColors.isDark ? AppColors.brand : AppColors.primary;
  // Transparan HANYA saat embedded di dashboard (agar aurora tembus).
  // Saat dibuka standalone (mis. dari notifikasi), tetap opaque.
  Color get backgroundColor =>
      widget.isEmbedded ? AppColors.pageSurface : AppColors.backgroundColor;
  Color get textDark => AppColors.textDark;
  Color get textSecondary => AppColors.textSecondary;
  Color get textMuted => AppColors.textMuted;
  Color get borderColor => AppColors.borderColor;
  Color get errorRed => AppColors.errorRed;

  @override
  void initState() {
    super.initState();
    _fetchTeachers();
    if (widget.classData != null) {
      _nameCtrl.text = widget.classData!['name'] ?? widget.classData!['kelas'] ?? '';
      _rombelCtrl.text = widget.classData!['rombel'] ?? '';
      _batchCtrl.text = widget.classData!['batch'] ?? widget.classData!['angkatan'] ?? '';
      // class_name = nama kelas yang ditampilkan (pengganti istilah Rombel).
      // Data lama belum punya -> pakai gabungan jenjang + rombel.
      final existing = (widget.classData!['class_name'] ?? '').toString().trim();
      _classNameCtrl.text = existing.isNotEmpty
          ? existing
          : '${_nameCtrl.text.trim()} ${_rombelCtrl.text.trim()}'.trim();
    }
  }

  Future<void> _fetchTeachers() async {
    try {
      final res = await apiService.getTable('teachers');
      final List<Map<String, dynamic>> teachers = List<Map<String, dynamic>>.from(res);
      teachers.sort((a, b) => (a['name'] ?? '').toString().compareTo((b['name'] ?? '').toString()));
      
      // Ambil wali dari tabel relasi (bisa lebih dari satu) — dilakukan di
      // luar setState karena berupa await. Kalau kosong, jatuh ke kolom lama.
      List<Map<String, dynamic>> matched = [];
      if (widget.classData != null) {
        String superClean(dynamic val) {
          if (val == null || val.toString().isEmpty || val.toString() == '-') return '';
          return val.toString().toLowerCase()
              .replaceAll('tk', '')
              .replaceAll('kelompok', '')
              .replaceAll('kelas', '')
              .replaceAll('rombel', '')
              .replaceAll('angkatan', '')
              .replaceAll(RegExp(r'[^a-z0-9]'), '')
              .trim();
        }

        final cid = widget.classData!['id']?.toString();
        if (cid != null && cid.isNotEmpty) {
          try {
            final rel = await apiService.getClassTeachers(cid);
            matched = List<Map<String, dynamic>>.from(rel);
          } catch (_) {}
        }
        if (matched.isEmpty) {
          final scClass = superClean(widget.classData!['name'] ?? widget.classData!['kelas']);
          final scRombel = superClean(widget.classData!['rombel']);
          final scBatch = superClean(widget.classData!['batch'] ?? widget.classData!['angkatan']);
          matched = teachers.where((t) {
            final tw = superClean(t['wali_kelas']);
            final tr = superClean(t['rombel_wali']);
            final tb = superClean(t['angkatan_wali']);
            return (tw == scClass && tr == scRombel && tb == scBatch) ||
                   (tw == scClass && tr == scRombel) ||
                   (tw == scClass);
          }).toList();
        }
      }

      if (mounted) {
        setState(() {
          _teachers = teachers;
          _selectedTeachers = matched;
          _isFetchingTeachers = false;
        });
      }
    } catch (e) {
      debugPrint('Error fetching teachers: $e');
      if (mounted) setState(() => _isFetchingTeachers = false);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _rombelCtrl.dispose();
    _classNameCtrl.dispose();
    _batchCtrl.dispose();
    super.dispose();
  }

  /// Simpan daftar wali kelas ke tabel relasi (bisa lebih dari satu).
  /// Kalau kelas baru, cari dulu id-nya berdasarkan name+rombel+batch.
  Future<void> _saveClassTeachers(String className, String rombel, String batch) async {
    if (_selectedTeachers.isEmpty) return;
    try {
      String? classId = widget.classData?['id']?.toString();
      if (classId == null || classId.isEmpty) {
        final rows = await apiService.getTable('classes', queryParameters: {
          'name': className,
          'rombel': rombel,
          'batch': batch,
        });
        if (rows.isNotEmpty) {
          classId = rows.first['id']?.toString();
        }
      }
      if (classId == null || classId.isEmpty) return;

      await apiService.setClassTeachers(
        classId,
        _selectedTeachers.map((t) => t['id'].toString()).toList(),
      );
    } catch (e) {
      debugPrint('Gagal menyimpan wali kelas: $e');
    }
  }

  Future<void> _saveClass() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);

    try {
      final className = _nameCtrl.text.trim();
      final rombel = _rombelCtrl.text.trim();
      final batch = _batchCtrl.text.trim();
      final displayName = _classNameCtrl.text.trim().isEmpty
          ? '$className $rombel'.trim()
          : _classNameCtrl.text.trim();

      final data = {
        'name': className,
        'rombel': rombel,
        'batch': batch,
        'class_name': displayName,
      };

      if (widget.classData != null && widget.classData!['id'] != null) {
        // 1. Get old data to clear previous assignments
        final oldClassName = widget.classData!['name'] ?? widget.classData!['kelas'];
        final oldRombel = widget.classData!['rombel'];
        final oldBatch = widget.classData!['batch'] ?? widget.classData!['angkatan'];

        // 2. Update class data
        await apiService.update('classes', widget.classData!['id'].toString(), data);
        
        // 4. Update student records as well (if they exist and depend on these fields)
        final matchingStudents = await apiService.getTable('students', queryParameters: {
          'class': oldClassName,
          'rombel': oldRombel,
          'batch': oldBatch,
        });
        for (var s in matchingStudents) {
          await apiService.update('students', s['id'].toString(), {
            'class': className, 'rombel': rombel, 'batch': batch
          });
        }

        if (mounted) NotificationHelper.show(context, 'Berhasil memperbarui data kelas');
      } else {
        await apiService.insert('classes', data);
        if (mounted) NotificationHelper.show(context, 'Berhasil menambah kelas baru');
      }

      // Simpan daftar wali kelas (bisa lebih dari satu) lewat endpoint khusus
      // supaya relasi class_teachers + kolom lama di teachers tetap sinkron.
      await _saveClassTeachers(className, rombel, batch);

      if (mounted) {
        if (widget.onBack != null) {
          widget.onBack!();
        } else {
          Navigator.pop(context, true);
        }
      }
    } catch (e) {
      if (mounted) NotificationHelper.show(context, 'Terjadi kesalahan: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _deleteClass() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(AppStrings.tr('Hapus Kelas')),
        content: Text(AppStrings.tr('Apakah Anda yakin ingin menghapus data kelas ini?')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(AppStrings.tr('Batal'))),
          TextButton(
            onPressed: () => Navigator.pop(context, true), 
            style: TextButton.styleFrom(foregroundColor: errorRed),
            child: Text(AppStrings.tr('Hapus')),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      if (mounted) setState(() => _isLoading = true);
      try {
        final oldClassName = widget.classData!['name'] ?? widget.classData!['kelas'];
        final oldRombel = widget.classData!['rombel'];
        final oldBatch = widget.classData!['batch'] ?? widget.classData!['angkatan'];

        // 1. Clear homeroom teacher assignment
        final matchingTeachers = await apiService.getTable('teachers', queryParameters: {
          'wali_kelas': oldClassName,
          'rombel_wali': oldRombel,
          'angkatan_wali': oldBatch,
        });
        for (var t in matchingTeachers) {
          await apiService.update('teachers', t['id'].toString(), {
            'wali_kelas': null, 'rombel_wali': null, 'angkatan_wali': null
          });
        }

        // 2. Delete class
        await apiService.delete('classes', widget.classData!['id'].toString());
        
        if (mounted) {
          NotificationHelper.show(context, 'Kelas berhasil dihapus');
          if (widget.onBack != null) {
            widget.onBack!();
          } else {
            Navigator.pop(context, true);
          }
        }
      } catch (e) {
        if (mounted) NotificationHelper.show(context, 'Gagal menghapus kelas: $e', isError: true);
      } finally {
        if (mounted) setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget content = Column(
      children: [
        _buildHeader(),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Form(
              key: _formKey,
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: AppColors.cardWhite,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: borderColor),
                  boxShadow: AppColors.cardShadow,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _field(AppStrings.tr('Jenjang'), _nameCtrl, 'Contoh: TKA', required: true, icon: Icons.meeting_room_rounded),
                    const SizedBox(height: 20),
                    _field(AppStrings.tr('Nama Kelas'), _classNameCtrl,
                        'Contoh: Kelas Bintang atau TKA A', required: true,
                        icon: Icons.groups_3_rounded),
                    const SizedBox(height: 20),
                    _field(AppStrings.tr('Angkatan / Tahun Ajaran'), _batchCtrl, 'Contoh: 2024/2025', required: true, icon: Icons.calendar_today_rounded),
                    const SizedBox(height: 20),
                    _teachersPicker(),
                    const SizedBox(height: 32),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: _isLoading ? null : _saveClass,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primaryTeal,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 20),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: _isLoading 
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                          : Text(widget.classData != null ? 'Simpan Perubahan' : 'Tambah Kelas', style: const TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );

    if (widget.isEmbedded) return Container(color: backgroundColor, child: content);

    return Scaffold(
      backgroundColor: backgroundColor,
      body: SafeArea(child: content),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 12, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              widget.classData != null ? 'Edit Kelas' : 'Tambah Kelas Baru',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: textDark),
            ),
          ),
          const SizedBox(width: 8),
          Row(
            children: [
              if (widget.classData != null && widget.classData!['id'] != null) ...[
                IconButton(
                  onPressed: _deleteClass,
                  icon: Icon(Icons.delete_outline_rounded, color: errorRed),
                  tooltip: AppStrings.tr('Hapus Kelas'),
                ),
                const SizedBox(width: 8),
              ],
              OutlinedButton.icon(
                onPressed: () => widget.onBack != null ? widget.onBack!() : Navigator.pop(context),
                icon: const Icon(Icons.arrow_back, size: 16),
                label: Text(AppStrings.tr('Batal')),
                style: OutlinedButton.styleFrom(
                  foregroundColor: textDark,
                  side: BorderSide(color: borderColor),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Pemilih wali kelas — bisa lebih dari satu (semua berperan sama).
  Widget _teachersPicker() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(AppStrings.tr('Wali Kelas'),
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: textDark)),
            const SizedBox(width: 8),
            if (_selectedTeachers.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: primaryTeal.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text('${_selectedTeachers.length}',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: primaryTeal)),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (_selectedTeachers.isNotEmpty) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _selectedTeachers
                .map((t) => Chip(
                      avatar: CircleAvatar(
                        backgroundColor: primaryTeal.withValues(alpha: 0.15),
                        child: Text(
                          (t['name'] ?? '?').toString().isNotEmpty
                              ? t['name'].toString()[0].toUpperCase()
                              : '?',
                          style: TextStyle(fontSize: 11, color: primaryTeal, fontWeight: FontWeight.bold),
                        ),
                      ),
                      label: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 150),
                        child: Text(t['name'] ?? '-',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12)),
                      ),
                      onDeleted: () => setState(() => _selectedTeachers.remove(t)),
                      deleteIcon: const Icon(Icons.close_rounded, size: 16),
                      backgroundColor: AppColors.cardWhite,
                      side: BorderSide(color: borderColor),
                    ))
                .toList(),
          ),
          const SizedBox(height: 10),
        ],
        OutlinedButton.icon(
          onPressed: _isFetchingTeachers ? null : _showTeacherPicker,
          icon: const Icon(Icons.add_rounded, size: 18),
          label: Text(_selectedTeachers.isEmpty
              ? AppStrings.tr('Pilih Wali Kelas')
              : AppStrings.tr('Tambah Wali Kelas')),
          style: OutlinedButton.styleFrom(
            foregroundColor: primaryTeal,
            side: BorderSide(color: primaryTeal.withValues(alpha: 0.5)),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          AppStrings.tr('Bisa pilih lebih dari satu wali kelas.'),
          style: TextStyle(fontSize: 11, color: textMuted),
        ),
      ],
    );
  }

  Future<void> _showTeacherPicker() async {
    final result = await showDialog<List<Map<String, dynamic>>>(
      context: context,
      builder: (ctx) {
        final temp = <Map<String, dynamic>>[..._selectedTeachers];
        return StatefulBuilder(
          builder: (ctx, setDlg) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            title: Text(AppStrings.tr('Pilih Wali Kelas'),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            content: SizedBox(
              width: MediaQuery.of(ctx).size.width < 480
                  ? MediaQuery.of(ctx).size.width * 0.82
                  : 420,
              height: MediaQuery.of(ctx).size.height < 700 ? 360 : 420,
              child: _teachers.isEmpty
                  ? Center(child: Text(AppStrings.tr('Belum ada data guru')))
                  : ListView.builder(
                      itemCount: _teachers.length,
                      itemBuilder: (_, i) {
                        final t = _teachers[i];
                        final sel = temp.any((x) => x['id'] == t['id']);
                        return CheckboxListTile(
                          value: sel,
                          onChanged: (v) {
                            setDlg(() {
                              if (v == true) {
                                temp.add(t);
                              } else {
                                temp.removeWhere((x) => x['id'] == t['id']);
                              }
                            });
                          },
                          dense: true,
                          title: Text(t['name'] ?? '-', style: const TextStyle(fontSize: 13)),
                          subtitle: Text(
                            '${t['role'] ?? 'Guru'}${(t['subject'] ?? '').toString().isNotEmpty ? ' • ${t['subject']}' : ''}',
                            style: TextStyle(fontSize: 11, color: textMuted),
                          ),
                        );
                      },
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(AppStrings.tr('Batal')),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, temp),
                style: ElevatedButton.styleFrom(backgroundColor: primaryTeal, foregroundColor: Colors.white),
                child: Text(AppStrings.tr('Simpan')),
              ),
            ],
          ),
        );
      },
    );
    if (result != null && mounted) {
      setState(() => _selectedTeachers = result);
    }
  }

  Widget _field(String label, TextEditingController ctrl, String hint, {bool required = false, IconData? icon}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: textDark)),
        SizedBox(height: 8),
        TextFormField(
          controller: ctrl,
          decoration: InputDecoration(
            hintText: hint,
            prefixIcon: icon != null ? Icon(icon, color: primaryTeal, size: 20) : null,
            filled: true,
            fillColor: AppColors.backgroundColor,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: borderColor)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: borderColor)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: primaryTeal)),
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          ),
          validator: required ? (v) => v == null || v.isEmpty ? 'Wajib diisi' : null : null,
        ),
      ],
    );
  }
}