import 'dart:async';
import '../config/locale_controller.dart';
import '../config/app_strings.dart';
import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../services/realtime_service.dart';
import 'package:laporsekolaherapor/config/app_colors.dart';
import 'tambah_guru.dart';
import 'detail_guru.dart';
import '../utils/notification_helper.dart';
import '../utils/excel_helper.dart';
import '../widgets/profile_photo_avatar.dart';
import '../utils/load_guard.dart';

class DataGuruPage extends StatefulWidget {
  final bool isEmbedded;
  final String? userRole;
  final Function(int, {Map<String, dynamic>? teacher})? onNavigate;
  const DataGuruPage({super.key, this.isEmbedded = false, this.userRole, this.onNavigate});

  @override
  State<DataGuruPage> createState() => _DataGuruPageState();
}

class _DataGuruPageState extends State<DataGuruPage> with LocaleAwareState {
  // --- Color Palette ---
  Color get primaryTeal => AppColors.isDark ? AppColors.brand : AppColors.primary; 
  // Transparan HANYA saat embedded di dashboard (agar aurora tembus).
  // Saat dibuka standalone (mis. dari notifikasi), tetap opaque.
  Color get backgroundColor =>
      widget.isEmbedded ? AppColors.pageSurface : AppColors.backgroundColor;
  Color get textDark => AppColors.textDark;
  Color get textSecondary => AppColors.textSecondary;
  Color get textMuted => AppColors.textMuted;

  final apiService = ApiService();
  List<dynamic> _all = [];
  List<dynamic> _filtered = [];
  bool _loading = true;
  bool _showFilters = false;
  Timer? _refreshTimer;
  final LoadGuard _loadGuard = LoadGuard();
  StreamSubscription<RealtimeEvent>? _rtSub;
  final TextEditingController _searchController = TextEditingController();

  String _selectedGender = 'Semua Jenis Kelamin';
  String _selectedRole = 'Semua Jabatan';
  String _selectedSubject = 'Semua Mata Pelajaran';

  final List<String> _genders = ['Semua Jenis Kelamin', 'Laki-laki', 'Perempuan'];
  List<String> _roles = ['Semua Jabatan'];
  List<String> _subjects = ['Semua Mata Pelajaran'];

  @override
  void initState() {
    super.initState();
    _fetchData();
    _searchController.addListener(_applyFilters);
    // Realtime (SSE): muat ulang daftar guru begitu ada perubahan di server.
    _rtSub = RealtimeService.instance.events.listen((ev) {
      if (mounted && ev.touches(['teachers'])) _fetchData(isSilent: true);
    });
    // Fallback: polling jarang (60s) kalau SSE sempat terputus.
    _refreshTimer = Timer.periodic(const Duration(seconds: 60), (_) => _fetchData(isSilent: true));
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _rtSub?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  /// Wrapper ber-penjaga: initState, SSE, timer, dan tarik-refresh bisa
  /// memanggil pemuatan hampir bersamaan. Tanpa penjaga, beberapa request
  /// berjalan paralel dan respons yang tidak berurutan bisa menimpa data
  /// terbaru dengan data lama (daftar tampak berkedip / dobel).
  Future<void> _fetchData({bool isSilent = false}) {
    return _loadGuard.run(() => _fetchDataInner(isSilent: isSilent));
  }

  Future<void> _fetchDataInner({bool isSilent = false}) async {
    if (!isSilent && mounted) setState(() => _loading = true);
    try {
      List<dynamic> d = [];

      // Just fetch all teachers from the API. The API will return everything.
      d = await apiService.getTable('teachers');
      // Sort manually
      d.sort((a, b) => (a['name'] ?? '').toString().compareTo((b['name'] ?? '').toString()));

      if (mounted) {
        // Jika guru kosong (tabel kosong / RLS belum siap), biarkan data kosong.
        // Fallback ke query langsung tak jalan lagi karena RLS menolak akses anon.

        final roles = d.map((t) => (t['role'] ?? 'Guru Kelas').toString()).whereType<String>().toSet().toList()..sort();
        final subjects = d.map((t) => (t['subject'] ?? '-').toString()).whereType<String>().toSet().toList()..sort();
        
        setState(() {
          _all = d;
          _roles = ['Semua Jabatan', ...roles];
          _subjects = ['Semua Mata Pelajaran', ...subjects];
          _applyFilters();
          _loading = false;
        });
      }
    } catch (e) {
      debugPrint('Error fetching teacher data: $e');
      if (mounted) setState(() => _loading = false);
    }
  }

  void _applyFilters() {
    setState(() {
      _filtered = _all.where((t) {
        final query = _searchController.text.toLowerCase();
        final name = (t['name'] ?? '').toString().toLowerCase();
        final nip = (t['nip'] ?? '').toString().toLowerCase();
        final nik = (t['nik'] ?? '').toString().toLowerCase();
        final subject = (t['subject'] ?? '').toString().toLowerCase();

        final matchesSearch = name.contains(query) || nip.contains(query) || nik.contains(query) || subject.contains(query);
        
        // Handle gender mapping if DB stores L/P
        final genderValue = t['gender'] == 'L' ? 'Laki-laki' : (t['gender'] == 'P' ? 'Perempuan' : t['gender']);
        final matchesGender = _selectedGender == 'Semua Jenis Kelamin' || genderValue == _selectedGender;

        final matchesRole = _selectedRole == 'Semua Jabatan' || (t['role'] ?? t['position']) == _selectedRole;
        final matchesSubject = _selectedSubject == 'Semua Mata Pelajaran' || t['subject'] == _selectedSubject;

        return matchesSearch && matchesGender && matchesRole && matchesSubject;
      }).toList();
    });
  }

  Future<void> _deleteTeacher(Map<String, dynamic> teacher) async {
    // Lapis kedua: meski tombol hapus hanya tampil untuk admin, guard ini
    // memastikan role lain (mis. siswa 'User') tak bisa menghapus data guru.
    if (widget.userRole != 'Admin' && widget.userRole != 'Super Admin') return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(AppStrings.tr('Hapus Data')),
        content: Text('Apakah Anda yakin ingin menghapus data guru ${teacher['name']}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(AppStrings.tr('Batal'))),
          TextButton(
            onPressed: () => Navigator.pop(context, true), 
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: Text(AppStrings.tr('Hapus')),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await apiService.delete('teachers', teacher['id'].toString());
        if (mounted) {
          NotificationHelper.show(context, 'Data guru berhasil dihapus');
          _fetchData();
        }
      } catch (e) {
        if (mounted) NotificationHelper.show(context, 'Gagal menghapus data: $e', isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    double screenWidth = MediaQuery.of(context).size.width;
    bool isMobile = screenWidth < 600;

    return Container(
      color: backgroundColor,
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(24, isMobile ? 12 : 24, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildHeaderSection(),
                  const SizedBox(height: 24),
                  _buildFilterSection(),
                  const SizedBox(height: 24),
                  _buildMainContentCard(),
                ],
              ),
            ),
    );
  }

  Widget _buildHeaderSection() {
    double screenWidth = MediaQuery.of(context).size.width;
    bool isMobile = screenWidth < 600;

    if (isMobile) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            AppStrings.t('data_guru'),
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: textDark, letterSpacing: -0.5),
          ),
          if (widget.userRole == 'Admin' || widget.userRole == 'Super Admin') ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _headerButtonMobile(Icons.add_rounded, 'Tambah', onTap: () {
                    if (widget.onNavigate != null) {
                      widget.onNavigate!(11);
                    } else {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => const TambahGuruPage()));
                    }
                  }, isPrimary: true),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _headerButtonMobile(Icons.upload_rounded, 'Import', onTap: () async {
                    try {
                      int count = await ExcelHelper.importTeachersFromExcel();
                      if (count > 0) {
                        if (mounted) NotificationHelper.show(context, 'Berhasil mengimpor $count data guru');
                        _fetchData();
                      }
                    } catch (e) {
                      if (mounted) NotificationHelper.show(context, 'Gagal impor data: $e', isError: true);
                    }
                  }),
                ),
              ],
            ),
          ],
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(child: Text(AppStrings.t('data_guru'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: textDark))),
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: AppColors.paleBlue,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '${_filtered.length} dari ${_all.length} data',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.paleBlueText),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        // Wrap (bukan Row) supaya tombol turun baris kalau layar sempit —
        // sebelumnya Row bikin tombol terpotong di tepi layar sempit.
        if (widget.userRole == 'Admin' || widget.userRole == 'Super Admin')
          Align(
          alignment: Alignment.centerRight,
          child: Wrap(
            alignment: WrapAlignment.end,
            spacing: 12,
            runSpacing: 8,
            children: [
              _headerButton(Icons.upload_outlined, 'Import Excel', onTap: () async {
                try {
                  int count = await ExcelHelper.importTeachersFromExcel();
                  if (count > 0) {
                    if (mounted) NotificationHelper.show(context, 'Berhasil mengimpor $count data guru');
                    _fetchData();
                  }
                } catch (e) {
                  if (mounted) NotificationHelper.show(context, 'Gagal impor data: $e', isError: true);
                }
              }),
              ElevatedButton.icon(
                onPressed: () {
                  if (widget.onNavigate != null) {
                    widget.onNavigate!(11);
                  } else {
                    Navigator.push(context, MaterialPageRoute(builder: (_) => const TambahGuruPage()));
                  }
                },
                icon: const Icon(Icons.add, size: 18),
                label: Text(AppStrings.tr('Tambah Guru'), style: TextStyle(fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: primaryTeal,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  elevation: 0,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _headerButton(IconData icon, String label, {VoidCallback? onTap}) {
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 18, color: textDark),
      label: Text(label, style: TextStyle(color: textDark, fontWeight: FontWeight.w500)),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        side: BorderSide(color: AppColors.borderColor),
        backgroundColor: AppColors.cardWhite,
      ),
    );
  }

  Widget _headerButtonMobile(IconData icon, String label, {VoidCallback? onTap, bool isPrimary = false}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: BoxDecoration(
          color: isPrimary ? primaryTeal : AppColors.cardWhite,
          borderRadius: BorderRadius.circular(12),
          border: isPrimary ? null : Border.all(color: AppColors.borderColor),
          boxShadow: [
            BoxShadow(
              color: isPrimary 
                  ? primaryTeal.withValues(alpha: 0.2) 
                  : Colors.black.withValues(alpha: 0.03),
              blurRadius: 8,
              offset: const Offset(0, 4),
            )
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 16, color: isPrimary ? Colors.white : primaryTeal),
            const SizedBox(width: 6),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: TextStyle(
                    color: isPrimary ? Colors.white : textDark,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterSection() {
    double screenWidth = MediaQuery.of(context).size.width;
    bool isMobile = screenWidth < 600;

    return Container(
      padding: EdgeInsets.all(isMobile ? 12 : 20),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.borderColor),
        boxShadow: AppColors.cardShadow,
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Container(
                  height: 42,
                  decoration: BoxDecoration(
                    // Samakan dengan dropdown filter di sebelahnya (cardWhite).
                    // backgroundColor lebih gelap sehingga kotak cari tampak
                    // seperti "lubang" di dalam panel.
                    color: AppColors.cardWhite,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.borderColor),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Icon(Icons.search, size: 18, color: AppColors.textMuted),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          decoration: InputDecoration(
                            // Latar transparan: container luar yang menyediakan warna.
                            // Tanpa ini tema global (filled: true) menambah lapisan abu di dalamnya.
                            filled: false,
                            hintText: isMobile ? 'Cari...' : 'Cari nama guru, NIP, NIK, atau mata pelajaran...',
                            hintStyle: TextStyle(fontSize: 13, color: AppColors.textMuted),
                            border: InputBorder.none,
                            // Border hanya dari container luar; kalau tidak dimatikan,
                            // tema global menggambar border ungu saat fokus sehingga garisnya dobel.
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              _outlinedIconBtn(
                _showFilters ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down, 
                isMobile ? '' : (_showFilters ? 'Tutup Filter' : 'Buka Filter'),
                onTap: () => setState(() => _showFilters = !_showFilters),
              ),
            ],
          ),
          if (_showFilters) ...[
            const SizedBox(height: 16),
            if (isMobile)
              Column(
                children: [
                  Row(
                    children: [
                      _dropdownFilter(_genders, _selectedGender, (v) {
                        setState(() => _selectedGender = v!);
                        _applyFilters();
                      }),
                      const SizedBox(width: 8),
                      _dropdownFilter(_roles, _selectedRole, (v) {
                        setState(() => _selectedRole = v!);
                        _applyFilters();
                      }),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      _dropdownFilter(_subjects, _selectedSubject, (v) {
                        setState(() => _selectedSubject = v!);
                        _applyFilters();
                      }),
                    ],
                  ),
                ],
              )
            else
              Row(
                children: [
                  _dropdownFilter(_genders, _selectedGender, (v) {
                    setState(() => _selectedGender = v!);
                    _applyFilters();
                  }),
                  const SizedBox(width: 12),
                  _dropdownFilter(_roles, _selectedRole, (v) {
                    setState(() => _selectedRole = v!);
                    _applyFilters();
                  }),
                  const SizedBox(width: 12),
                  _dropdownFilter(_subjects, _selectedSubject, (v) {
                    setState(() => _selectedSubject = v!);
                    _applyFilters();
                  }),
                ],
              ),
          ],
        ],
      ),
    );
  }

  Widget _dropdownFilter(List<String> items, String selectedValue, ValueChanged<String?> onChanged) {
    return Expanded(
      child: Container(
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: AppColors.cardWhite,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.borderColor),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            // Menu bukaan diberi gaya sendiri supaya tidak memakai tampilan
            // default Material (latar abu & jarak baris lebar).
            dropdownColor: AppColors.cardWhite,
            borderRadius: BorderRadius.circular(12),
            itemHeight: 48,
            menuMaxHeight: 320,
            value: selectedValue,
            isExpanded: true,
            icon: Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: AppColors.textMuted),
            style: TextStyle(fontSize: 12, color: AppColors.textDark, fontWeight: FontWeight.w600),
            items: items.map((String value) {
              return DropdownMenuItem<String>(
                value: value,
                child: Text(value),
              );
            }).toList(),
            onChanged: onChanged,
          ),
        ),
      ),
    );
  }

  Widget _buildMainContentCard() {
    final isMobile = MediaQuery.of(context).size.width < 600;
    if (isMobile) {
      return Column(
        children: [..._filtered.map((t) => _buildTeacherMobileCard(t))],
      );
    }
    if (_filtered.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 48),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColors.cardWhite,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.borderColor),
          boxShadow: AppColors.cardShadow,
        ),
        child: Text(AppStrings.t('belum_ada_guru'), style: TextStyle(color: textMuted, fontSize: 13, fontWeight: FontWeight.w600)),
      );
    }
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor),
        boxShadow: AppColors.cardShadow,
      ),
      child: Column(
        children: [
          _buildTableHeader(),
          for (int i = 0; i < _filtered.length; i++) _buildTeacherRow(_filtered[i]),
        ],
      ),
    );
  }

  Widget _tableCell(String text, int flex, {bool bold = false, Color? color}) {
    return Expanded(
      flex: flex,
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
          color: color ?? textSecondary,
        ),
      ),
    );
  }

  Widget _buildTableHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      color: AppColors.backgroundColor,
      child: Row(
        children: [
          _tableCell('NAMA & NIP', 4, bold: true, color: textMuted),
          _tableCell('JABATAN', 2, bold: true, color: textMuted),
          _tableCell('MATA PELAJARAN', 2, bold: true, color: textMuted),
          _tableCell('WALI KELAS', 2, bold: true, color: textMuted),
          Expanded(
            flex: 2,
            child: Text(
              AppStrings.t('aksi'),
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: textMuted, letterSpacing: 0.6),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTeacherRow(Map<String, dynamic> t) {
    final bool isAdmin = widget.userRole == 'Admin' || widget.userRole == 'Super Admin';
    final bool isWali = t['wali_kelas'] != null;
    return Material(
      color: AppColors.cardWhite,
      child: InkWell(
        onTap: () {
          if (widget.onNavigate != null) {
            widget.onNavigate!(16, teacher: t);
          } else {
            Navigator.push(context, MaterialPageRoute(builder: (_) => DetailGuruPage(teacher: t, userRole: widget.userRole)));
          }
        },
        hoverColor: AppColors.brandSoft.withValues(alpha: 0.6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: AppColors.borderColor)),
          ),
          child: Row(
            children: [
              Expanded(
                flex: 4,
                child: Row(
                  children: [
                    MiniAvatar(
                      photoUrl: t['photo_url']?.toString(),
                      name: t['name']?.toString(),
                      radius: 16,
                      background: primaryTeal.withValues(alpha: 0.1),
                      foreground: primaryTeal,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            t['name'] ?? '-',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: textDark),
                          ),
                          Text(
                            (t['nik'] ?? '').toString().trim().isNotEmpty
                                ? 'NIP: ${t['nip'] ?? '-'}  •  NIK: ${t['nik']}'
                                : 'NIP: ${t['nip'] ?? '-'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11, color: textMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              _tableCell('${t['role'] ?? t['position'] ?? 'Guru Kelas'}', 2),
              _tableCell('${t['subject'] ?? '-'}', 2),
              Expanded(
                flex: 2,
                child: isWali
                    ? Text(
                        'Kelas ${t['wali_kelas']} • ${t['angkatan_wali'] ?? '-'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: primaryTeal),
                      )
                    : Text('—', style: TextStyle(fontSize: 12, color: textMuted)),
              ),
              Expanded(
                flex: 2,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isAdmin)
                        _actionBtn(Icons.edit_outlined, Colors.blue, onTap: () {
                          if (widget.onNavigate != null) {
                            widget.onNavigate!(11, teacher: t);
                          } else {
                            Navigator.push(context, MaterialPageRoute(builder: (_) => TambahGuruPage(teacher: t)));
                          }
                        }),
                      if (isAdmin) const SizedBox(width: 8),
                      if (isAdmin) _actionBtn(Icons.delete_outline, Colors.red, onTap: () => _deleteTeacher(t)),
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

  Widget _buildTeacherMobileCard(Map<String, dynamic> t) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.02), blurRadius: 12, offset: const Offset(0, 4))
        ],
        border: Border.all(color: AppColors.borderColor),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            if (widget.onNavigate != null) {
              widget.onNavigate!(16, teacher: t);
            } else {
              Navigator.push(context, MaterialPageRoute(builder: (_) => DetailGuruPage(teacher: t, userRole: widget.userRole)));
            }
          },
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                MiniAvatar(
                  photoUrl: t['photo_url']?.toString(),
                  name: t['name']?.toString(),
                  radius: 24,
                  background: primaryTeal.withValues(alpha: 0.1),
                  foreground: primaryTeal,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t['name'] ?? '-',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: textDark),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${t['role'] ?? 'Guru Kelas'} • ${t['subject'] ?? '-'}',
                        style: TextStyle(fontSize: 12, color: textSecondary),
                      ),
                      if (t['wali_kelas'] != null)
                        Text(
                          'Wali Kelas ${t['wali_kelas']} • ${t['angkatan_wali'] ?? '-'}',
                          style: TextStyle(fontSize: 11, color: primaryTeal, fontWeight: FontWeight.bold),
                        ),
                    ],
                  ),
                ),
                if (widget.userRole == 'Admin' || widget.userRole == 'Super Admin') ...[
                  _actionBtn(Icons.edit_outlined, Colors.blue, onTap: () {
                    if (widget.onNavigate != null) {
                      widget.onNavigate!(11, teacher: t);
                    } else {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => TambahGuruPage(teacher: t)));
                    }
                  }),
                  const SizedBox(width: 8),
                  _actionBtn(Icons.delete_outline, Colors.red, onTap: () => _deleteTeacher(t)),
                  const SizedBox(width: 8),
                ],
                Icon(Icons.chevron_right_rounded, color: textMuted, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _outlinedIconBtn(IconData icon, String label, {VoidCallback? onTap}) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        side: BorderSide(color: AppColors.borderColor),
        backgroundColor: AppColors.backgroundColor,
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: textDark),
          if (label.isNotEmpty) ...[
            const SizedBox(width: 8),
            Text(label, style: TextStyle(color: textDark, fontWeight: FontWeight.w500)),
          ],
        ],
      ),
    );
  }

  Widget _actionBtn(IconData icon, Color color, {VoidCallback? onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon, color: color, size: 18),
      ),
    );
  }
}