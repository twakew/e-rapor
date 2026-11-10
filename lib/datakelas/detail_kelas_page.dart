import 'package:flutter/material.dart';
import '../config/locale_controller.dart';
import '../config/app_strings.dart';
import '../services/api_service.dart';
import 'package:laporsekolaherapor/config/app_colors.dart';
import '../datasiwa/detail_siswa.dart';
import '../dataguru/detail_guru.dart';
import '../utils/notification_helper.dart';
import '../widgets/profile_photo_avatar.dart';

class DetailKelasPage extends StatefulWidget {
  final Map<String, dynamic> classData;
  final String? userRole;
  final String? studentNis;
  final bool isEmbedded;
  final Function(int, {Map<String, dynamic>? student})? onNavigate;

  const DetailKelasPage({super.key, required this.classData, this.userRole, this.studentNis, this.isEmbedded = false, this.onNavigate});

  @override
  State<DetailKelasPage> createState() => _DetailKelasPageState();
}

class _DetailKelasPageState extends State<DetailKelasPage> with LocaleAwareState {
  final apiService = ApiService();
  bool _loading = true;

  bool get _isMobile => MediaQuery.of(context).size.width < 900;

  List<dynamic> _students = [];
  List<dynamic> _filteredStudents = [];
  /// Wali kelas bisa lebih dari satu — semua ditampilkan di kartu profil.
  List<Map<String, dynamic>> _teacherList = [];
  /// Semua guru (dipakai dialog pilih wali kelas saat edit).
  List<Map<String, dynamic>> _allTeachers = [];
  bool _savingTeachers = false;
  final TextEditingController _searchController = TextEditingController();

  // Stats
  // Realtime Data from Student DB
  double _rataKehadiran = 0;

  Color get primaryBlue => AppColors.infoBlue;
  Color get darkNavy => AppColors.textDark;
  // Transparan HANYA saat embedded di dashboard (agar aurora tembus).
  // Saat dibuka standalone (mis. dari notifikasi), tetap opaque.
  Color get backgroundColor =>
      widget.isEmbedded ? AppColors.pageSurface : AppColors.backgroundColor;
  Color get textDark => AppColors.textDark;
  Color get textSecondary => AppColors.textSecondary;
  Color get textMuted => AppColors.textMuted;
  Color get borderColor => AppColors.borderColor;

  @override
  void initState() {
    super.initState();
    _fetchData();
    _searchController.addListener(_filterStudents);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _fetchData() async {
    try {
      String superClean(dynamic val) {
        if (val == null || val.toString().isEmpty || val.toString() == '-') return '';
        return val.toString().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '').trim();
      }

      final scClass = superClean(widget.classData['kelas']);
      final scRombel = superClean(widget.classData['rombel']);
      final scBatch = superClean(widget.classData['angkatan']);

      // 1. Fetch Students
      List<dynamic> students = [];
      try {
        if (widget.userRole == 'User') {
          final res = await apiService.callRpc('get_my_classmates', params: {'p_nis': widget.studentNis ?? ''});
          List allS = res is List ? res : [];

          // Filter manual dengan toleransi tinggi
          students = allS.where((s) {
            final sClass = superClean(s['class'] ?? s['class_name']);
            final sRombel = superClean(s['rombel'] ?? s['rombel_name']);
            final sBatch = superClean(s['batch'] ?? s['angkatan'] ?? s['batch_name']);
            
            // Cocokkan setidaknya Kelas dan Angkatan (Rombel seringkali null/berbeda format)
            bool match = sClass == scClass && sBatch == scBatch;
            if (scRombel.isNotEmpty) {
              match = match && sRombel == scRombel;
            }
            return match;
          }).toList();
        } else {
          students = await apiService.getTable('students', queryParameters: {
            'class': widget.classData['kelas'],
            'rombel': widget.classData['rombel'],
            'batch': widget.classData['angkatan'],
          });
          students.sort((a, b) => (a['name'] ?? '').toString().compareTo((b['name'] ?? '').toString()));
        }
      } catch (e) {
        debugPrint('Students fetch error: $e');
              if (mounted) NotificationHelper.show(context, 'Gagal memuat data siswa', isError: true);
      }

      // 2. Fetch Teacher Data (Wali Kelas) — bisa lebih dari satu.
      Map<String, dynamic>? teacher;
      List<Map<String, dynamic>> teacherList = [];
      List<Map<String, dynamic>> allTeachersCache = [];
      try {
        List<dynamic> teachersData = [];
        if (widget.userRole == 'User') {
          // Fallback to table if rpc doesn't exist on rest api
          try {
            teachersData = await apiService.callRpc('get_public_teachers');
          } catch (e) {
            teachersData = await apiService.getTable('teachers');
          }
        } else {
          teachersData = await apiService.getTable('teachers');
        }
        
        final List allTeachers = teachersData;
        allTeachersCache = List<Map<String, dynamic>>.from(
          teachersData.map((e) => Map<String, dynamic>.from(e as Map)),
        );
        _allTeachers = allTeachersCache;
        final scTClass = superClean(widget.classData['kelas']);
        final scTRombel = superClean(widget.classData['rombel']);
        final scTBatch = superClean(widget.classData['angkatan']);

        // TIER 1: Match Everything (Cleaned)
        var matches = allTeachers.where((t) => 
          superClean(t['wali_kelas']) == scTClass && 
          superClean(t['rombel_wali']) == scTRombel && 
          superClean(t['angkatan_wali']) == scTBatch
        ).toList();

        // TIER 2: Match Kelas & Angkatan
        if (matches.isEmpty) {
          matches = allTeachers.where((t) => 
            superClean(t['wali_kelas']) == scTClass && 
            superClean(t['angkatan_wali']) == scTBatch
          ).toList();
        }

        if (matches.isNotEmpty) {
          teacher = matches.first;
        }

        // Wali dari tabel relasi (bisa lebih dari satu) diutamakan.
        final cid = widget.classData['id']?.toString();
        if (cid != null && cid.isNotEmpty) {
          try {
            final rel = await apiService.getClassTeachers(cid);
            if (rel.isNotEmpty) {
              teacherList = List<Map<String, dynamic>>.from(rel);
              teacher = teacherList.first;
            }
          } catch (_) {}
        }
        if (teacherList.isEmpty && teacher != null) {
          teacherList = [teacher];
        }
      } catch (e) {
        debugPrint('Error fetching teacher: $e');
      }

      // 3. Fetch Realtime Attendance (staff saja — siswa tak boleh dump absensi kelas)
      List<dynamic> attendance = [];
      try {
        final studentIds = students.map((s) => s['id']).where((id) => id != null).toList();
        if (widget.userRole != 'User' && studentIds.isNotEmpty) {
          final now = DateTime.now();
          final firstDay = DateTime(now.year, now.month, 1).toIso8601String();
          final lastDay = DateTime(now.year, now.month + 1, 0).toIso8601String();
          
          // Fetch all attendance for now, filter in dart if backend doesn't support complex filters
          final allAtt = await apiService.getTable('attendance');
          attendance = allAtt.where((a) {
            if (!studentIds.contains(a['student_id'])) return false;
            try {
              final d = DateTime.parse(a['date']);
              final dFirst = DateTime.parse(firstDay);
              final dLast = DateTime.parse(lastDay);
              return d.isAfter(dFirst.subtract(const Duration(days: 1))) && d.isBefore(dLast.add(const Duration(days: 1)));
            } catch (_) {
              return false;
            }
          }).toList();
        }
      } catch (e) {
        debugPrint('Attendance fetch error: $e');
              if (mounted) NotificationHelper.show(context, 'Gagal memuat absensi', isError: true);
      }

      if (mounted) {
        setState(() {
          _students = students;
          _filteredStudents = students;
          _teacherList = teacherList;
          
          if (attendance.isNotEmpty) {
            int totalAtt = attendance.length;
            int hadir = attendance.where((a) => a['status'] == 'Hadir').length;
            _rataKehadiran = (hadir / totalAtt) * 100;
          } else {
            _rataKehadiran = 0.0;
          }

          _loading = false;
        });
      }
    } catch (e) {
      debugPrint('Error fetching class data: $e');
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Dialog untuk menambah/mengurangi wali kelas langsung dari Detail Kelas.
  Future<void> _showEditWaliDialog() async {
    final classId = widget.classData['id']?.toString();
    if (classId == null || classId.isEmpty) {
      NotificationHelper.show(context, 'Data kelas belum tersimpan, tidak bisa diubah', isError: true);
      return;
    }

    // Pastikan daftar guru sudah dimuat.
    if (_allTeachers.isEmpty) {
      try {
        final rows = await apiService.getTable('teachers');
        _allTeachers = List<Map<String, dynamic>>.from(
          rows.map((e) => Map<String, dynamic>.from(e as Map)),
        );
      } catch (e) {
        if (mounted) {
          NotificationHelper.show(context, 'Gagal memuat data guru', isError: true);
        }
        return;
      }
    }
    if (!mounted) return;

    final result = await showDialog<List<Map<String, dynamic>>>(
      context: context,
      builder: (ctx) {
        final temp = <Map<String, dynamic>>[..._teacherList];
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
              child: _allTeachers.isEmpty
                  ? Center(child: Text(AppStrings.tr('Belum ada data guru')))
                  : ListView.builder(
                      itemCount: _allTeachers.length,
                      itemBuilder: (_, i) {
                        final t = _allTeachers[i];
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
                style: ElevatedButton.styleFrom(
                  backgroundColor: primaryBlue,
                  foregroundColor: Colors.white,
                ),
                child: Text(AppStrings.tr('Simpan')),
              ),
            ],
          ),
        );
      },
    );

    if (result == null || !mounted) return;

    setState(() => _savingTeachers = true);
    try {
      await apiService.setClassTeachers(
        classId,
        result.map((t) => t['id'].toString()).toList(),
      );
      if (!mounted) return;
      setState(() {
        _teacherList = result;
        _savingTeachers = false;
      });
      NotificationHelper.show(context, 'Wali kelas berhasil diperbarui');
      // Muat ulang supaya data wali dari server sinkron.
      _fetchData();
    } catch (e) {
      if (!mounted) return;
      setState(() => _savingTeachers = false);
      NotificationHelper.show(context, 'Gagal menyimpan wali kelas', isError: true);
    }
  }

  void _filterStudents() {
    final query = _searchController.text.toLowerCase();
    setState(() {
      _filteredStudents = _students.where((s) {
        final name = (s['name'] ?? '').toString().toLowerCase();
        final nis = (s['nis'] ?? '').toString().toLowerCase();
        final parent = (s['father_name'] ?? s['mother_name'] ?? '').toString().toLowerCase();
        
        return name.contains(query) || nis.contains(query) || parent.contains(query);
      }).toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return widget.isEmbedded
          ? const Center(child: CircularProgressIndicator())
          : Scaffold(
              backgroundColor: backgroundColor,
              body: const Center(child: CircularProgressIndicator()),
            );
    }

    Widget content = Column(
      children: [
        _buildHeader(),
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(_isMobile ? 16 : 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildMainInfoCard(),
                if (!_isMobile) ...[
                  const SizedBox(height: 24),
                  _buildStatsRow(),
                ],
                const SizedBox(height: 24),
                _buildStudentListCard(),
              ],
            ),
          ),
        ),
      ],
    );

    if (widget.isEmbedded) {
      return Container(
        color: backgroundColor,
        child: content,
      );
    }

    return Scaffold(
      backgroundColor: backgroundColor,
      body: SafeArea(child: content),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: EdgeInsets.fromLTRB(_isMobile ? 16 : 40, _isMobile ? 48 : 60, _isMobile ? 16 : 40, 24),
      color: Colors.transparent,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            AppStrings.tr('Detail Kelas'),
            style: TextStyle(
              fontSize: _isMobile ? 24 : 32,
              fontWeight: FontWeight.bold,
              color: darkNavy,
            ),
          ),
          OutlinedButton.icon(
            onPressed: () {
              if (widget.onNavigate != null) {
                widget.onNavigate!(12); // Kembali ke Data Kelas
              } else {
                Navigator.pop(context);
              }
            },
            icon: Icon(Icons.arrow_back, size: 16, color: textDark),
            label: Text(AppStrings.tr('Kembali'), style: TextStyle(color: textDark, fontWeight: FontWeight.w500, fontSize: 13)),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              side: BorderSide(color: borderColor),
              backgroundColor: AppColors.cardWhite,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMainInfoCard() {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 20, offset: const Offset(0, 4))],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: primaryBlue.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.meeting_room_rounded, color: primaryBlue, size: 30),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.classData['kelas'], 
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: darkNavy)
                    ),
                    Text(
                      'Angkatan ${widget.classData['angkatan']}', 
                      style: TextStyle(fontSize: 14, color: textSecondary, fontWeight: FontWeight.w500)
                    ),
                  ],
                ),
              ),
              _statusBadge(widget.classData['status']),
              if (widget.userRole != 'User') ...[
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: _savingTeachers ? null : _showEditWaliDialog,
                  icon: _savingTeachers
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(Icons.edit_rounded, size: 15, color: textDark),
                  label: Text(
                    AppStrings.tr('Edit Wali'),
                    style: TextStyle(color: textDark, fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    side: BorderSide(color: borderColor),
                    backgroundColor: AppColors.cardWhite,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 20),
          // Daftar wali kelas — bisa lebih dari satu, semua bisa diklik.
          if (_teacherList.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  MiniAvatar(
                    photoUrl: null,
                    name: widget.classData['wali']?.toString(),
                    radius: 20,
                    background: primaryBlue.withValues(alpha: 0.1),
                    foreground: primaryBlue,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      widget.classData['wali'] ?? 'Wali Kelas belum ditentukan',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: darkNavy),
                    ),
                  ),
                ],
              ),
            )
          else
            Column(
              children: _teacherList.map((t) {
                return InkWell(
                  onTap: () {
                    Navigator.push(context, MaterialPageRoute(builder: (_) => DetailGuruPage(
                      teacher: t,
                      userRole: widget.userRole ?? 'Admin',
                    )));
                  },
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        MiniAvatar(
                          photoUrl: t['photo_url']?.toString(),
                          name: t['name']?.toString(),
                          radius: 20,
                          background: primaryBlue.withValues(alpha: 0.1),
                          foreground: primaryBlue,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                t['name'] ?? '-',
                                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: darkNavy),
                              ),
                              Text(
                                'Wali Kelas • Klik untuk profil',
                                style: TextStyle(fontSize: 11, color: textSecondary),
                              ),
                            ],
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded, color: textMuted, size: 20),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }

  Widget _buildStatsRow() {
    if (_isMobile) {
      return GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: 2,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 1.6,
        children: [
          _statCard('Total Siswa', _students.length.toString(), 'Siswa', Icons.groups_rounded, const Color(0xFF0D9488)),
          _statCard('Kehadiran', '${_rataKehadiran.toInt()}%', 'Avg', Icons.calendar_month_rounded, const Color(0xFFF59E0B)),
        ],
      );
    }
    return Row(
      children: [
        _statCard('Total Siswa', _students.length.toString(), 'Siswa', Icons.groups_rounded, const Color(0xFF0D9488)),
        const SizedBox(width: 16),
        _statCard('Kehadiran Bulan Ini', '${_rataKehadiran.toInt()}%', 'Rata-rata', Icons.calendar_month_rounded, const Color(0xFFF59E0B)),
      ],
    );
  }

  Widget _statCard(String label, String value, String unit, IconData icon, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppColors.cardWhite,
          borderRadius: BorderRadius.circular(16),
          boxShadow: AppColors.cardShadow,
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, color: color, size: 24),
            ),
            const SizedBox(width: 16),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(fontSize: 12, color: textSecondary, fontWeight: FontWeight.w500)),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: textDark)),
                    const SizedBox(width: 4),
                    Text(unit, style: TextStyle(fontSize: 12, color: textMuted)),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStudentListCard() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.02), blurRadius: 12)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(20),
            child: _isMobile 
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Daftar Siswa ${widget.classData['kelas']}', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: textDark)),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _searchController,
                    decoration: InputDecoration(
                      // Latar transparan: container luar yang menyediakan warna.
                      // Tanpa ini tema global (filled: true) menambah lapisan abu di dalamnya.
                      filled: false,
                      hintText: AppStrings.tr('Cari siswa...'),
                      hintStyle: const TextStyle(fontSize: 12),
                      prefixIcon: const Icon(Icons.search_rounded, size: 18),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(20)),
                      isDense: true,
                    ),
                  ),
                ],
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Daftar Siswa ${widget.classData['kelas']}', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: textDark)),
                  Row(
                    children: [
                      Container(
                        width: 200,
                        height: 40,
                        decoration: BoxDecoration(
                          color: backgroundColor,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: AppColors.borderColor),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _searchController,
                                decoration: InputDecoration(
                                  // Latar transparan: container luar yang menyediakan warna.
                                  // Tanpa ini tema global (filled: true) menambah lapisan abu di dalamnya.
                                  filled: false,
                                  hintText: AppStrings.tr('Cari siswa...'),
                                  hintStyle: TextStyle(fontSize: 12),
                                  border: InputBorder.none,
                                  // Border hanya dari container luar; kalau tidak dimatikan,
                                  // tema global menggambar border ungu saat fokus sehingga garisnya dobel.
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  isDense: true,
                                ),
                              ),
                            ),
                            Icon(Icons.search_rounded, size: 18, color: textMuted),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
          ),
          _buildStudentMobileList(),
          _buildTablePagination(),
        ],
      ),
    );
  }

  Widget _buildStudentMobileList() {
    if (_filteredStudents.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 40),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.person_off_rounded, size: 48, color: textMuted.withValues(alpha: 0.5)),
              const SizedBox(height: 12),
              Text(
                AppStrings.tr('Tidak ada siswa ditemukan di kelas ini'),
                style: TextStyle(color: textSecondary, fontWeight: FontWeight.w500, fontSize: 13),
              ),
            ],
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: _filteredStudents.map((s) {
          bool isLulus = s['status']?.toString().toLowerCase() == 'lulus';
          
          final bool isAdmin = widget.userRole == 'Admin' || widget.userRole == 'Guru' || widget.userRole == 'Super Admin';
          final bool isOwnProfile = widget.studentNis == s['nis']?.toString();
          final bool canAccess = isAdmin || isOwnProfile;

          return InkWell(
            onTap: () {
              if (!canAccess) {
                NotificationHelper.show(context, 'Hanya bisa melihat profil Anda sendiri', isError: true);
                return;
              }
              
              if (widget.isEmbedded && widget.onNavigate != null) {
                widget.onNavigate!(15, student: s as Map<String, dynamic>);
              } else {
                Navigator.push(context, MaterialPageRoute(builder: (_) => DetailSiswaPage(
                  student: s, 
                  userRole: widget.userRole ?? 'Admin',
                  studentNis: widget.studentNis,
                )));
              }
            },
            borderRadius: BorderRadius.circular(16),
            child: Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isLulus ? AppColors.paleGreen : AppColors.cardWhite,
                borderRadius: BorderRadius.circular(16),
                boxShadow: AppColors.cardShadow,
                border: Border.all(color: isLulus ? AppColors.paleGreen : AppColors.borderColor),
              ),
              child: Row(
                children: [
                  MiniAvatar(
                    photoUrl: s['photo_url']?.toString(),
                    name: s['name']?.toString(),
                    radius: 24,
                    background: primaryBlue.withValues(alpha: 0.1),
                    foreground: primaryBlue,
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s['name'] ?? '-',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: textDark),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${s['class'] ?? '-'} • ${s['batch'] ?? '-'}',
                          style: TextStyle(fontSize: 12, color: textSecondary),
                        ),
                      ],
                    ),
                  ),
                  if (canAccess) ...[
                    _actionBtn(Icons.visibility_outlined, const Color(0xFF3B82F6), onTap: () {
                      if (widget.isEmbedded && widget.onNavigate != null) {
                        widget.onNavigate!(15, student: s as Map<String, dynamic>);
                      } else {
                        Navigator.push(context, MaterialPageRoute(builder: (context) => DetailSiswaPage(
                          student: s, 
                          userRole: widget.userRole ?? 'Admin',
                          studentNis: widget.studentNis,
                        )));
                      }
                    }),
                    const SizedBox(width: 8),
                    Icon(Icons.chevron_right_rounded, color: textMuted, size: 20),
                  ] else
                    Icon(Icons.lock_outline_rounded, color: textMuted.withValues(alpha: 0.5), size: 18),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildTablePagination() {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Row(
        children: [
          Text('Menampilkan 1 - ${_filteredStudents.length} dari ${_filteredStudents.length} siswa', style: TextStyle(fontSize: 12, color: textSecondary)),
          const Spacer(),
          _pageBtn('<', false, () {}),
          const SizedBox(width: 4),
          _pageBtn('1', true, () {}),
          const SizedBox(width: 4),
          _pageBtn('>', false, () {}),
        ],
      ),
    );
  }

  Widget _pageBtn(String label, bool active, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: active ? primaryBlue : AppColors.cardWhite,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: active ? primaryBlue : AppColors.borderColor),
        ),
        child: Center(
          child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: active ? Colors.white : darkNavy)),
        ),
      ),
    );
  }

  Widget _statusBadge(String status) {
    bool isActive = status.toLowerCase() == 'aktif';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: isActive ? AppColors.paleGreen : AppColors.surfaceGray,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        status,
        style: TextStyle(
          color: isActive ? AppColors.paleGreenText : textSecondary, 
          fontSize: 11, 
          fontWeight: FontWeight.w600
        ),
      ),
    );
  }

  Widget _actionBtn(IconData icon, Color color, {VoidCallback? onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
        child: Icon(icon, color: color, size: 16),
      ),
    );
  }

}