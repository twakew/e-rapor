import 'package:flutter/material.dart';
import '../config/locale_controller.dart';
import '../config/app_strings.dart';
import '../services/api_service.dart';
import 'package:laporsekolaherapor/config/app_colors.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:screenshot/screenshot.dart';
import 'package:gal/gal.dart';
import 'dart:typed_data';
import '../utils/notification_helper.dart';
import '../widgets/profile_photo_avatar.dart';

class DetailSiswaPage extends StatefulWidget {
  final dynamic student;
  final String userRole;
  final String? studentNis;
  final bool isEmbedded;
  final Function(int, {Map<String, dynamic>? student})? onNavigate;
  final int returnIndex;
  final String returnLabel;

  const DetailSiswaPage({
    super.key, 
    this.student, 
    required this.userRole, 
    this.studentNis,
    this.isEmbedded = false,
    this.onNavigate,
    this.returnIndex = 1,
    this.returnLabel = 'Data Siswa',
  });

  @override
  State<DetailSiswaPage> createState() => _DetailSiswaPageState();
}

class _DetailSiswaPageState extends State<DetailSiswaPage> with LocaleAwareState, SingleTickerProviderStateMixin {
  // --- Color Palette ---
  Color get primaryTeal => AppColors.isDark ? AppColors.brand : AppColors.primary; 
  // Transparan HANYA saat embedded di dashboard (agar aurora tembus).
  // Saat dibuka standalone (mis. dari notifikasi), tetap opaque.
  Color get backgroundColor =>
      widget.isEmbedded ? AppColors.pageSurface : AppColors.backgroundColor;
  Color get textDark => AppColors.textDark;
  Color get textSecondary => AppColors.textSecondary;
  Color get textMuted => AppColors.textMuted;
  Color get borderColor => AppColors.borderColor;

  late dynamic _student;
  final ScreenshotController _screenshotController = ScreenshotController();
  late TabController _tabController;
  
  // Attendance Stats
  int _hadir = 0;
  int _izin = 0;
  int _sakit = 0;
  bool _loadingAttendance = false;

  // Nama wali kelas siswa ini — diambil dari data guru nyata (kolom wali_kelas /
  // rombel_wali), bukan nama hardcoded. Kosong -> tampil '-'.
  String _waliKelasName = '-';
  // Foto wali kelas (photo_url dari tabel teachers). Null -> tampilkan inisial.
  // Dulu baris "Wali Kelas" memakai logo sekolah assets/tk-it.png, bukan foto
  // guru yang sebenarnya — tidak konsisten dengan Data Guru / Profil.
  String? _waliKelasPhotoUrl;

  @override
  void initState() {
    super.initState();
    _student = widget.student;
    _tabController = TabController(length: 2, vsync: this);
    _refreshStudentData();
    _fetchWaliKelas();
  }

  /// Cari nama wali kelas dari daftar guru (get_public_teachers).
  /// Cocokkan kolom `wali_kelas` (nama kelas) atau `rombel_wali` (nama rombel)
  /// dengan data siswa. Kalau tidak ketemu, tetap '-'.
  Future<void> _fetchWaliKelas() async {
    try {
      final res = await ApiService().callRpc('get_public_teachers');
      if (!mounted || res is! List) return;
      final myClass = (_student?['class'] ?? '').toString().trim().toLowerCase();
      final myRombel = (_student?['rombel'] ?? '').toString().trim().toLowerCase();
      if (myClass.isEmpty && myRombel.isEmpty) return;
      // Normalisasi: "TK A" == "TKA", "tk-b" == "TKB". Data di database tidak
      // seragam (sebagian pakai spasi, sebagian tidak), tanpa ini wali kelas
      // tidak ketemu walau datanya ada.
      String norm(String v) =>
          v.trim().toLowerCase().replaceAll(RegExp(r'[\s\-_]'), '');
      final nClass = norm(myClass);
      final nRombel = norm(myRombel);
      String found = '-';
      String? foundPhoto;
      for (final t in res) {
        if (t is! Map) continue;
        final wk = norm((t['wali_kelas'] ?? '').toString());
        final rw = norm((t['rombel_wali'] ?? '').toString());
        // Cocok bila salah satu kolom guru sama dengan kelas/rombel siswa.
        // Juga tangani kasus guru menulis "TKA A" (kelas + rombel sekaligus).
        final matchClass = wk.isNotEmpty &&
            (wk == nClass ||
                wk == nRombel ||
                wk == '$nClass$nRombel' ||
                wk == '$nRombel$nClass');
        final matchRombel = rw.isNotEmpty &&
            (rw == nRombel ||
                rw == nClass ||
                rw == '$nClass$nRombel' ||
                rw == '$nRombel$nClass');
        if (matchClass || matchRombel) {
          found = (t['name'] ?? '-').toString();
          final p = (t['photo_url'] ?? '').toString().trim();
          if (p.isNotEmpty) foundPhoto = p;
          break;
        }
      }
      if (mounted && found != '-') {
        setState(() {
          _waliKelasName = found;
          _waliKelasPhotoUrl = foundPhoto;
        });
      }
    } catch (_) {
      // Gagal mengambil wali kelas tidak boleh mengganggu halaman.
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  /// Simpan URL foto profil ke tabel students. String kosong = hapus foto.
  Future<void> _savePhoto(String url) async {
    final id = _student?['id'];
    if (id == null) return;
    try {
      final apiService = ApiService();
      await apiService.update('students', id.toString(), {
        'photo_url': url.isEmpty ? null : url,
      });
      if (!mounted) return;
      setState(() {
        _student = Map<String, dynamic>.from(_student!)..['photo_url'] = url.isEmpty ? null : url;
      });
    } catch (e) {
      if (mounted) {
        NotificationHelper.show(context, 'Gagal menyimpan foto', isError: true);
      }
      rethrow;
    }
  }

  Future<void> _refreshStudentData() async {
    if (_student == null && widget.studentNis == null) return;
    
    try {
      final apiService = ApiService();
      final studentId = _student?['id'];

      if (widget.userRole == 'Admin' || widget.userRole == 'Guru' || widget.userRole == 'Super Admin') {
        if (studentId != null) {
          final response = await apiService.getRow('students', studentId.toString());
          if (!mounted) return;
          setState(() {
            _student = response;
          });
          _fetchAttendance(studentId);
        }
      } else if (widget.studentNis != null) {
        final response = await apiService.callRpc('get_my_profile', params: {'p_nis': widget.studentNis});
        if (!mounted) return;
        if (response != null && (response as List).isNotEmpty) {
          setState(() {
            _student = response.first;
          });
          if (_student['id'] != null) {
            _fetchAttendance(_student['id']);
          }
        }
      }
    } catch (e) {
      debugPrint('Error refreshing student data: $e');
            if (mounted) NotificationHelper.show(context, 'Gagal memperbarui data siswa', isError: true);
      }
  }

  Future<void> _fetchAttendance(dynamic studentId) async {
    setState(() => _loadingAttendance = true);
    try {
      // Siswa memakai RPC absensi sendiri (tabel attendance staff-only).
      final bool isUser = widget.userRole == 'User' && widget.studentNis != null;
      final response = isUser
          ? await ApiService().callRpc('get_my_attendance', params: {'p_nis': widget.studentNis})
          : await ApiService().getTable('attendance', queryParameters: {'student_id': studentId.toString()});

      int h = 0, i = 0, s = 0;
      for (var row in response) {
        final status = row['status'];
        if (status == 'Hadir') {
          h++;
        } else if (status == 'Izin') {
          i++;
        } else if (status == 'Sakit') {
          s++;
        }
      }

      if (mounted) {
        setState(() {
          _hadir = h;
          _izin = i;
          _sakit = s;
          _loadingAttendance = false;
        });
      }
    } catch (e) {
      debugPrint('Error fetching attendance: $e');
      if (mounted) setState(() => _loadingAttendance = false);
    }
  }

  String _calculateAge(String? birthDateStr) {
    if (birthDateStr == null || birthDateStr.isEmpty) return '-';
    try {
      DateTime birthDate = DateTime.parse(birthDateStr);
      DateTime today = DateTime.now();
      int years = today.year - birthDate.year;
      int months = today.month - birthDate.month;
      if (today.day < birthDate.day) {
        months--;
      }
      if (months < 0) {
        years--;
        months += 12;
      }
      return '$years Tahun $months Bulan';
    } catch (e) {
      return '-';
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_student == null) {
      return Center(child: Text(AppStrings.tr('Data siswa tidak ditemukan')));
    }

    Widget content = _buildBody();

    if (widget.isEmbedded) {
      return content;
    }

    return Scaffold(
      backgroundColor: backgroundColor,
      body: content,
    );
  }

  Widget _buildBody() {
    double screenWidth = MediaQuery.of(context).size.width;
    bool isMobile = screenWidth < 700;

    return SingleChildScrollView(
      padding: EdgeInsets.all(isMobile ? 16 : 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeaderSection(),
          const SizedBox(height: 24),
          _buildProfileHeaderCard(),
          const SizedBox(height: 24),
          _buildTabsSection(),
        ],
      ),
    );
  }

  Widget _buildHeaderSection() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(AppStrings.tr('Detail Siswa'), style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: textDark)),
          ],
        ),
        OutlinedButton.icon(
          onPressed: () {
            if (widget.onNavigate != null) {
              widget.onNavigate!(widget.returnIndex); 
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
    );
  }

  Widget _buildProfileHeaderCard() {
    double screenWidth = MediaQuery.of(context).size.width;
    bool isMobile = screenWidth < 800;

    if (isMobile) {
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppColors.cardWhite,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor),
          boxShadow: AppColors.cardShadow,
        ),
        child: Column(
          children: [
            Row(
              children: [
                Column(
                  children: [
                    ProfilePhotoAvatar(
                      photoUrl: _student['photo_url']?.toString(),
                      name: _student['name']?.toString(),
                      size: 70,
                      editable: widget.userRole != 'User',
                      onSaved: (url) => _savePhoto(url),
                    ),
                    const SizedBox(height: 8),
                    _statusBadge(_student['status']),
                  ],
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_student['name'] ?? '-', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: textDark)),
                      const SizedBox(height: 4),
                      Text('NIS: ${_student['nis'] ?? '-'}', style: TextStyle(fontSize: 13, color: textSecondary)),
                      const SizedBox(height: 6),
                      _genderBadge(_student['gender']),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _headerInfoItemCompact(Icons.book_outlined, _student['class'] ?? '-'),
                  const SizedBox(width: 12),
                  _headerInfoItemCompact(Icons.calendar_today_outlined, _student['batch'] ?? '-'),
                  const SizedBox(width: 12),
                  _headerInfoItemCompact(Icons.access_time, _calculateAge(_student['birth_date'])),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const Divider(),
            const SizedBox(height: 16),
            Row(
              children: [
                if (widget.userRole != 'User')
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        if (widget.onNavigate != null) {
                          widget.onNavigate!(10, student: _student);
                        }
                      },
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      label: Text(AppStrings.tr('Edit Data')),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primaryTeal,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                if (widget.userRole != 'User') const SizedBox(width: 8),
                _iconActionBtn(Icons.message_outlined, onTap: () => _launchWhatsApp(_student['parent_phone'] ?? '')),
                const SizedBox(width: 8),
                _iconActionBtn(Icons.qr_code_scanner_outlined, onTap: () => _showQRCode()),
                if (widget.userRole != 'User') ...[
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTapDown: (details) => _showMoreMenu(details.globalPosition),
                    child: _iconActionBtn(Icons.more_vert),
                  ),
                ],
              ],
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
        boxShadow: AppColors.cardShadow,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ProfilePhotoAvatar(
                photoUrl: _student['photo_url']?.toString(),
                name: _student['name']?.toString(),
                size: 85,
                editable: widget.userRole != 'User',
                onSaved: (url) => _savePhoto(url),
              ),
              const SizedBox(height: 8),
              _statusBadge(_student['status']),
            ],
          ),
          const SizedBox(width: 24),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(_student['name'] ?? '-', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: textDark)),
                    const SizedBox(width: 12),
                    Text('NIS: ${_student['nis'] ?? '-'}', style: TextStyle(fontSize: 13, color: textSecondary)),
                    const SizedBox(width: 12),
                    _genderBadge(_student['gender']),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 24,
                  runSpacing: 12,
                  children: [
                    _headerInfoItem(Icons.book_outlined, 'Kelas', _student['class'] ?? '-'),
                    _headerInfoItem(Icons.category_outlined, 'Nama Kelas', _student['rombel'] ?? '-'),
                    _headerInfoItem(Icons.calendar_today_outlined, 'Angkatan', _student['batch'] ?? '-'),
                    _headerInfoItem(Icons.location_on_outlined, 'Tempat, Tgl Lahir', '${_student['birth_place'] ?? '-'}, ${_student['birth_date'] ?? '-'}'),
                    _headerInfoItem(Icons.access_time, 'Usia', _calculateAge(_student['birth_date'])),
                  ],
                ),
              ],
            ),
          ),
          Row(
            children: [
              if (widget.userRole != 'User') ...[
                OutlinedButton.icon(
                  onPressed: () {
                    if (widget.onNavigate != null) {
                      widget.onNavigate!(10, student: _student);
                    }
                  },
                  icon: const Icon(Icons.edit_outlined, size: 14),
                  label: Text(AppStrings.tr('Edit Data'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    side: BorderSide(color: borderColor),
                    foregroundColor: textDark,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              _iconActionBtn(Icons.message_outlined, onTap: () => _launchWhatsApp(_student['parent_phone'] ?? '')),
              const SizedBox(width: 8),
              _iconActionBtn(Icons.qr_code_scanner_outlined, onTap: () => _showQRCode()),
              if (widget.userRole != 'User') ...[
                const SizedBox(width: 8),
                GestureDetector(
                  onTapDown: (details) => _showMoreMenu(details.globalPosition),
                  child: _iconActionBtn(Icons.more_vert),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _headerInfoItemCompact(IconData icon, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.backgroundColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.borderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: primaryTeal),
          const SizedBox(width: 6),
          Text(value, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: textDark)),
        ],
      ),
    );
  }

  Widget _statusBadge(String? status) {
    bool isActive = status == 'Aktif';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      decoration: BoxDecoration(
        color: isActive ? AppColors.paleGreen : AppColors.surfaceGray,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        status ?? 'Aktif',
        style: TextStyle(
          color: isActive ? AppColors.paleGreenText : AppColors.textSecondary,
          fontSize: 11,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _genderBadge(String? gender) {
    bool isMale = gender == 'L';
    Color color = isMale ? const Color(0xFF3B82F6) : const Color(0xFFEC4899);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(isMale ? Icons.male : Icons.female, size: 14, color: color),
          const SizedBox(width: 4),
          Text(isMale ? 'Laki-laki' : 'Perempuan', style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Widget _headerInfoItem(IconData icon, String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: textMuted),
            const SizedBox(width: 6),
            Text(label, style: TextStyle(fontSize: 11, color: textSecondary, fontWeight: FontWeight.w500)),
          ],
        ),
        const SizedBox(height: 2),
        Padding(
          padding: const EdgeInsets.only(left: 20),
          child: Text(value, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: textDark)),
        ),
      ],
    );
  }

  Widget _iconActionBtn(IconData icon, {VoidCallback? onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: AppColors.cardWhite,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: borderColor),
        ),
        child: Icon(icon, size: 20, color: textSecondary),
      ),
    );
  }

  Future<void> _launchWhatsApp(String phone) async {
    if (phone.isEmpty) {
      NotificationHelper.show(context, 'Nomor HP tidak ditemukan', isError: true);
      return;
    }
    final cleanPhone = phone.replaceAll(RegExp(r'[^0-9]'), '');
    String formattedPhone = cleanPhone;
    if (formattedPhone.startsWith('0')) {
      formattedPhone = '62${formattedPhone.substring(1)}';
    }
    final url = Uri.parse("https://wa.me/$formattedPhone");
    if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
      if (!mounted) return;
      NotificationHelper.show(context, 'Gagal membuka WhatsApp', isError: true);
    }
  }

  void _showMoreMenu(Offset offset) {
    final RenderBox overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    
    showMenu(
      context: context,
      position: RelativeRect.fromRect(
        offset & const Size(40, 40),
        Offset.zero & overlay.size,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      items: [
        PopupMenuItem(
          onTap: () => _sendReadingNotice(),
          child: Row(
            children: [
              Icon(Icons.menu_book_rounded, color: primaryTeal, size: 20),
              SizedBox(width: 12),
              Text(AppStrings.tr('Kirim Pemberitahuan Belajar'),
                  style: TextStyle(color: AppColors.brandDark, fontWeight: FontWeight.w500)),
            ],
          ),
        ),
        PopupMenuItem(
          onTap: () => _setStudentPassword(),
          child: Row(
            children: [
              Icon(Icons.key_rounded, color: primaryTeal, size: 20),
              SizedBox(width: 12),
              Text(AppStrings.tr('Atur Kata Sandi'), style: TextStyle(color: AppColors.brandDark, fontWeight: FontWeight.w500)),
            ],
          ),
        ),
        PopupMenuItem(
          onTap: () => _deleteStudent(),
          child: Row(
            children: [
              Icon(Icons.delete_outline, color: Colors.red, size: 20),
              SizedBox(width: 12),
              Text(AppStrings.tr('Hapus Siswa'), style: TextStyle(color: Colors.red, fontWeight: FontWeight.w500)),
            ],
          ),
        ),
      ],
    );
  }

  /// Pemberitahuan belajar ke akun siswa (dan orang tua) — mis. "Ananda sudah
  /// mulai bisa membaca". Guru memilih salah satu teks siap pakai, teksnya
  /// masih bisa diedit sebelum dikirim.
  ///
  /// Kirim lewat RPC send-push-notification dengan user_id = NIS: siswa login
  /// memakai NIS, jadi perangkatnya terdaftar di device_tokens dengan user_id
  /// itu (lihat PushNotificationService.login).
  Future<void> _sendReadingNotice() async {
    // Defense-in-depth: menu ini hanya muncul untuk staf, tapi fungsinya juga
    // dijaga sendiri supaya tidak bisa dipanggil dari jalur lain.
    if (widget.userRole == 'User') return;

    final nis = _student['nis']?.toString() ?? '';
    final nama = _student['name']?.toString() ?? 'Siswa';
    if (nis.isEmpty) {
      NotificationHelper.show(context, 'NIS siswa tidak ditemukan', isError: true);
      return;
    }

    final presets = <String, String>{
      'Sudah mulai bisa membaca':
          'Ananda $nama sudah mulai bisa membaca. Terima kasih atas dukungan Ayah/Bunda di rumah.',
      'Sudah lancar membaca':
          'Ananda $nama sudah lancar membaca. Terima kasih atas bimbingan Ayah/Bunda di rumah.',
      'Masih perlu latihan membaca':
          'Ananda $nama masih perlu latihan membaca. Mohon bantu dampingi latihan di rumah ya.',
      'Rajin mengikuti pembelajaran':
          'Ananda $nama rajin mengikuti pembelajaran di sekolah. Terima kasih atas dukungannya.',
    };

    final ctrl = TextEditingController(text: presets.values.first);
    String terpilih = presets.keys.first;
    bool busy = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              Icon(Icons.menu_book_rounded, color: primaryTeal),
              const SizedBox(width: 10),
              Expanded(child: Text(AppStrings.tr('Pemberitahuan Belajar'))),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Siswa: $nama ($nis)',
                    style: TextStyle(fontSize: 12, color: textMuted)),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: presets.keys.map((k) {
                    return ChoiceChip(
                      label: Text(k, style: const TextStyle(fontSize: 12)),
                      selected: terpilih == k,
                      onSelected: busy ? null : (_) {
                        setSt(() {
                          terpilih = k;
                          ctrl.text = presets[k]!;
                        });
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: ctrl,
                  maxLines: 4,
                  minLines: 3,
                  enabled: !busy,
                  decoration: InputDecoration(
                    labelText: AppStrings.tr('Isi pemberitahuan'),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Notifikasi langsung masuk ke akun siswa (terlihat juga oleh orang tua).',
                  style: TextStyle(fontSize: 11, color: textMuted),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(ctx),
              child: Text(AppStrings.tr('Batal')),
            ),
            FilledButton.icon(
              onPressed: busy
                  ? null
                  : () async {
                      final teks = ctrl.text.trim();
                      if (teks.isEmpty) {
                        NotificationHelper.show(ctx, 'Isi pemberitahuan masih kosong', isError: true);
                        return;
                      }
                      setSt(() => busy = true);
                      try {
                        final res = await ApiService().callRpc('send-push-notification', params: {
                          'user_id': nis,
                          'title': '📖 Info Belajar Ananda',
                          'message': teks,
                          'data': {'screen': 'beranda'},
                        });
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        if (!mounted) return;

                        // Bedakan tiga kemungkinan: push tidak aktif di server,
                        // siswa belum pernah membuka aplikasi di HP (token belum
                        // terdaftar), atau benar-benar terkirim.
                        final map = res is Map ? res : const {};
                        final skipped = map['skipped'] == true;
                        final terkirim = (map['sent'] is num) ? (map['sent'] as num).toInt() : -1;
                        if (skipped) {
                          NotificationHelper.show(context,
                              'Pemberitahuan tersimpan, tapi push belum aktif di server.', isError: true);
                        } else if (terkirim == 0) {
                          NotificationHelper.show(context,
                              '$nama belum pernah membuka aplikasi di HP, jadi notifikasi belum terkirim.',
                              isError: true);
                        } else {
                          NotificationHelper.show(context, 'Pemberitahuan terkirim ke $nama.');
                        }
                      } catch (e) {
                        if (!ctx.mounted) return;
                        setSt(() => busy = false);
                        NotificationHelper.show(ctx, 'Gagal mengirim: $e', isError: true);
                      }
                    },
              icon: const Icon(Icons.send_rounded, size: 18),
              label: Text(AppStrings.tr('Kirim')),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
  }

  /// K-1: siswa sekarang WAJIB punya kata sandi sendiri (login dengan NIS
  /// sebagai password sudah dihapus). Guru/admin mengatur kata sandi di sini.
  Future<void> _setStudentPassword() async {
    final nis = _student['nis']?.toString() ?? '';
    if (nis.isEmpty) return;
    final ctrl = TextEditingController();
    bool busy = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(AppStrings.tr('Atur Kata Sandi')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Siswa: ${_student['name']} ($nis)',
                  style: TextStyle(fontSize: 12, color: textMuted)),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: AppStrings.tr('Kata sandi baru'),
                  hintText: 'Minimal 8 karakter',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
              const SizedBox(height: 10),
              Text('Kosongkan untuk membuat kata sandi acak otomatis.',
                  style: TextStyle(fontSize: 11, color: textMuted)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(ctx),
              child: Text(AppStrings.tr('Batal')),
            ),
            FilledButton(
              onPressed: busy ? null : () async {
                final pwd = ctrl.text.trim();
                if (pwd.isNotEmpty && pwd.length < 8) {
                  NotificationHelper.show(ctx, 'Kata sandi minimal 8 karakter', isError: true);
                  return;
                }
                setSt(() => busy = true);
                try {
                  final res = await ApiService().callRpc('set_student_password', params: {
                    'p_nis': nis,
                    if (pwd.isEmpty) 'p_auto': true else 'p_password': pwd,
                  });
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  final generated = (res is Map) ? res['password']?.toString() : null;
                  if (generated != null && generated.isNotEmpty) {
                    // Tampilkan sekali — tidak disimpan di mana pun.
                    if (!mounted) return;
                    await showDialog(
                      context: context,
                      builder: (c2) => AlertDialog(
                        title: Text(AppStrings.tr('Kata Sandi Dibuat')),
                        content: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Catat dan berikan ke siswa/orang tua:'),
                            const SizedBox(height: 12),
                            SelectableText(generated,
                                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, letterSpacing: 2, color: primaryTeal)),
                          ],
                        ),
                        actions: [TextButton(onPressed: () => Navigator.pop(c2), child: Text('OK'))],
                      ),
                    );
                  } else {
                    if (!mounted) return;
                    NotificationHelper.show(context, 'Kata sandi siswa berhasil diatur');
                  }
                } catch (e) {
                  if (!ctx.mounted) return;
                  setSt(() => busy = false);
                  NotificationHelper.show(ctx, 'Gagal mengatur kata sandi: $e', isError: true);
                }
              },
              child: busy
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(AppStrings.tr('Simpan')),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteStudent() async {
    // Konfirmasi — format sama seperti Data Guru.
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(AppStrings.tr('Hapus Data')),
        content: Text('Apakah Anda yakin ingin menghapus data siswa ${_student['name']}?'),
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

    if (confirmed != true) return;

    try {
      // hard: true -> benar-benar dihapus dari database.
      await ApiService().delete('students', _student['id'].toString(), hard: true);

      if (!mounted) return;
      NotificationHelper.show(context, 'Siswa ${_student['name']} berhasil dihapus');
      if (widget.onNavigate != null) {
        widget.onNavigate!(1); // Back to list
      } else {
        Navigator.pop(context);
      }
    } catch (e) {
      debugPrint('Error deleting student: $e');
      if (!mounted) return;
      NotificationHelper.show(context, 'Gagal menghapus data siswa', isError: true);
    }
  }

  void _showQRCode() {
    final String nisData = _student['nis']?.toString() ?? '';
    
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(AppStrings.tr('QR Code Siswa'), textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Screenshot(
              controller: _screenshotController,
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppColors.cardWhite,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.borderColor),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // QR Code dengan wrapper ukuran pasti
                    SizedBox(
                      width: 200,
                      height: 200,
                      child: QrImageView(
                        data: nisData.isEmpty ? 'Data Kosong' : nisData,
                        version: QrVersions.auto,
                        size: 200.0,
                        gapless: false,
                        backgroundColor: AppColors.cardWhite,
                        // Gunakan warna hitam default dulu agar pasti muncul
                        eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Colors.black),
                        dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Colors.black),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(_student['name'] ?? 'Siswa', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                    const SizedBox(height: 4),
                    Text('NIS: $nisData', style: TextStyle(color: textSecondary, fontSize: 14)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: _downloadQRCode,
              icon: const Icon(Icons.download_rounded),
              label: Text(AppStrings.tr('Simpan ke Galeri'), style: TextStyle(fontWeight: FontWeight.bold)),
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryTeal,
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 50),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                elevation: 0,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _downloadQRCode() async {
    try {
      final Uint8List? image = await _screenshotController.capture();
      if (image != null) {
        await Gal.putImageBytes(image, name: "QR_${_student['name']}");
        if (!mounted) return;
        NotificationHelper.show(context, 'QR Code berhasil disimpan ke galeri');
      }
    } catch (e) {
      debugPrint('Error saving QR Code: $e');
      if (!mounted) return;
      NotificationHelper.show(context, 'Gagal menyimpan QR Code', isError: true);
    }
  }

  Widget _buildTabsSection() {
    double screenWidth = MediaQuery.of(context).size.width;
    bool isMobile = screenWidth < 700;

    return Column(
      children: [
        Container(
          width: double.infinity,
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: borderColor, width: 1)),
          ),
          child: TabBar(
            controller: _tabController,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: primaryTeal,
            unselectedLabelColor: textSecondary,
            indicatorColor: primaryTeal,
            indicatorWeight: 3,
            dividerColor: Colors.transparent,
            labelPadding: const EdgeInsets.symmetric(horizontal: 20),
            labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, letterSpacing: 0.3),
            unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 13),
            tabs: [
              Tab(height: 45, child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.person_outline, size: 18), const SizedBox(width: 8), Text(AppStrings.tr('Data Pribadi'))])),
              Tab(height: 45, child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.group_outlined, size: 18), SizedBox(width: 8), Text(AppStrings.tr('Orang Tua / Wali'))])),
            ],
          ),
        ),
        const SizedBox(height: 24),
        // Lepas batasan tinggi kaku, gunakan Column di HP agar bisa scroll alami
        if (isMobile)
          Column(
            children: [
              if (_tabController.index == 0) _buildDataPribadiTab(),
              if (_tabController.index == 1) _buildOrangTuaTab(),
            ],
          )
        else
          SizedBox(
            height: 500,
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildDataPribadiTab(),
                _buildOrangTuaTab(),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildOrangTuaTab() {
    double screenWidth = MediaQuery.of(context).size.width;
    bool isMobile = screenWidth < 700; // Disamakan ke 700

    if (isMobile) {
      return Column(
        children: [
          _buildInfoSection('Data Ayah & Ibu', [
            _dataRow('Nama Ayah', _student['father_name']),
            _dataRow('Pekerjaan Ayah', _student['father_job'] ?? '-'),
            const Divider(height: 32),
            _dataRow('Nama Ibu', _student['mother_name']),
            _dataRow('Pekerjaan Ibu', _student['mother_job'] ?? '-'),
          ]),
          const SizedBox(height: 24),
          _buildInfoSection('Kontak & Alamat', [
            _dataRow('No. HP Orang Tua', _student['parent_phone']),
            _dataRow('Alamat Orang Tua', _student['parent_address'] ?? '-'),
            _dataRow('Kecamatan', _student['parent_district'] ?? '-'),
            _dataRow('Kabupaten / Kota', _student['parent_city'] ?? '-'),
            _dataRow('Provinsi', _student['parent_province'] ?? '-'),
          ]),
        ],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 5,
          child: _buildInfoSection('Data Ayah & Ibu', [
            _dataRow('Nama Ayah', _student['father_name']),
            _dataRow('Pekerjaan Ayah', _student['father_job'] ?? '-'),
            const Divider(height: 32),
            _dataRow('Nama Ibu', _student['mother_name']),
            _dataRow('Pekerjaan Ibu', _student['mother_job'] ?? '-'),
          ]),
        ),
        const SizedBox(width: 24),
        Expanded(
          flex: 4,
          child: _buildInfoSection('Kontak & Alamat', [
            _dataRow('No. HP Orang Tua', _student['parent_phone']),
            _dataRow('Alamat Orang Tua', _student['parent_address'] ?? '-'),
            _dataRow('Kecamatan', _student['parent_district'] ?? '-'),
            _dataRow('Kabupaten / Kota', _student['parent_city'] ?? '-'),
            _dataRow('Provinsi', _student['parent_province'] ?? '-'),
          ]),
        ),
      ],
    );
  }

  Widget _buildDataPribadiTab() {
    double screenWidth = MediaQuery.of(context).size.width;
    bool isMobile = screenWidth < 700; // Disamakan ke 700

    if (isMobile) {
      return Column(
        children: [
          _buildInfoSection('Informasi Pribadi', [
            _dataRow('Nama Lengkap', _student['name']),
            _dataRow('Nama Panggilan', _student['nickname'] ?? '-'),
            _dataRow('NIS', _student['nis']),
            _dataRow('NIK', _student['nik']),
            _dataRow('Jenis Kelamin', _student['gender'] == 'L' ? 'Laki-laki' : 'Perempuan'),
            _dataRow('Tempat, Tgl Lahir', '${_student['birth_place'] ?? '-'}, ${_student['birth_date'] ?? '-'}'),
            _dataRow('Agama', _student['religion']),
            _dataRow('Kewarganegaraan', _student['citizenship'] ?? 'Indonesia'),
            _dataRow('Anak Ke', '${_student['child_number'] ?? '-'}'),
            _dataRow('Bahasa Sehari-hari', _student['language'] ?? 'Indonesia'),
            _dataRow('Asal Sekolah', _student['school_of_origin'] ?? '-'),
            _dataRow('Alamat', '${_student['address'] ?? '-'}, RT ${_student['rt'] ?? '-'}/RW ${_student['rw'] ?? '-'}, Kel. ${_student['village'] ?? '-'}${(_student['district'] ?? '').toString().isNotEmpty ? ', Kec. ${_student['district']}' : ''}'),
            _dataRow('Status', _student['status'], isBadge: true),
          ]),
          const SizedBox(height: 24),
          _buildInfoSection('Informasi Kelas', [
            _dataRow('Angkatan', _student['batch']),
            _dataRow('Kelas', _student['class']),
            _dataRow('Nama Kelas', _student['rombel']),
            _dataRow('Wali Kelas', _waliKelasName, isTeacher: true),
          ]),
          const SizedBox(height: 24),
          _buildKehadiranSection(),
        ],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 5,
          child: _buildInfoSection('Informasi Pribadi', [
            _dataRow('Nama Lengkap', _student['name']),
            _dataRow('Nama Panggilan', _student['nickname'] ?? '-'),
            _dataRow('NIS', _student['nis']),
            _dataRow('NIK', _student['nik']),
            _dataRow('Jenis Kelamin', _student['gender'] == 'L' ? 'Laki-laki' : 'Perempuan'),
            _dataRow('Tempat, Tgl Lahir', '${_student['birth_place'] ?? '-'}, ${_student['birth_date'] ?? '-'}'),
            _dataRow('Agama', _student['religion']),
            _dataRow('Kewarganegaraan', _student['citizenship'] ?? 'Indonesia'),
            _dataRow('Anak Ke', '${_student['child_number'] ?? '-'}'),
            _dataRow('Bahasa Sehari-hari', _student['language'] ?? 'Indonesia'),
            _dataRow('Asal Sekolah', _student['school_of_origin'] ?? '-'),
            _dataRow('Alamat', '${_student['address'] ?? '-'}, RT ${_student['rt'] ?? '-'}/RW ${_student['rw'] ?? '-'}, Kel. ${_student['village'] ?? '-'}${(_student['district'] ?? '').toString().isNotEmpty ? ', Kec. ${_student['district']}' : ''}'),
            _dataRow('Status', _student['status'], isBadge: true),
          ]),
        ),
        const SizedBox(width: 24),
        Expanded(
          flex: 4,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildInfoSection('Informasi Kelas', [
                _dataRow('Angkatan', _student['batch']),
                _dataRow('Kelas', _student['class']),
                _dataRow('Nama Kelas', _student['rombel']),
                _dataRow('Wali Kelas', _waliKelasName, isTeacher: true),
              ]),
              const SizedBox(height: 24), 
              _buildKehadiranSection(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildInfoSection(String title, List<Widget> children) {
    return Container(
      padding: const EdgeInsets.all(16), // Further reduced padding
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: textDark)),
          const SizedBox(height: 12), // Reduced spacing
          ...children,
        ],
      ),
    );
  }

  Widget _dataRow(String label, dynamic value, {bool isBadge = false, bool isTeacher = false}) {
    double screenWidth = MediaQuery.of(context).size.width;
    bool isMobile = screenWidth < 700; // Disamakan ke 700

    if (isMobile) {
      IconData getIcon() {
        switch (label.toLowerCase()) {
          case 'nama lengkap': return Icons.person_outline_rounded;
          case 'nama panggilan': return Icons.face_outlined;
          case 'nis': return Icons.badge_outlined;
      case 'nik': return Icons.assignment_ind_outlined;
          case 'jenis kelamin': return Icons.wc_rounded;
          case 'tempat, tgl lahir': return Icons.cake_outlined;
          case 'agama': return Icons.auto_awesome_outlined;
          case 'kewarganegaraan': return Icons.flag_outlined;
          case 'anak ke': return Icons.format_list_numbered_rounded;
          case 'bahasa sehari-hari': return Icons.translate_rounded;
          case 'alamat': return Icons.location_on_outlined;
          case 'angkatan': return Icons.calendar_today_outlined;
          case 'kelas': return Icons.school_outlined;
          case 'rombel': return Icons.category_outlined;
          case 'wali kelas': return Icons.supervisor_account_outlined;
          case 'nama ayah': return Icons.person_pin_rounded;
          case 'nama ibu': return Icons.person_pin_rounded;
          case 'pekerjaan ayah': return Icons.work_outline_rounded;
          case 'pekerjaan ibu': return Icons.work_outline_rounded;
          case 'no. hp orang tua': return Icons.phone_android_rounded;
          case 'alamat orang tua': return Icons.home_outlined;
          default: return Icons.info_outline_rounded;
        }
      }

      return Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.backgroundColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.borderColor),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: primaryTeal.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(getIcon(), size: 18, color: primaryTeal),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: TextStyle(fontSize: 11, color: textSecondary, fontWeight: FontWeight.w500, letterSpacing: 0.2)),
                  const SizedBox(height: 4),
                  if (isBadge) 
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(color: AppColors.paleGreen, borderRadius: BorderRadius.circular(20)),
                      child: Text(value?.toString() ?? '-', style: TextStyle(color: AppColors.successGreen, fontSize: 11, fontWeight: FontWeight.bold)),
                    )
                  else if (isTeacher)
                    Row(
                      children: [
                        // Foto wali kelas asli (sama seperti di Data Guru/Profil).
                        MiniAvatar(
                          photoUrl: _waliKelasPhotoUrl,
                          name: _waliKelasName,
                          radius: 13,
                        ),
                        const SizedBox(width: 8),
                        Expanded(child: Text(value?.toString() ?? '-', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: textDark))),
                      ],
                    )
                  else
                    Text(value?.toString() ?? '-', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: textDark, height: 1.4)),
                ],
              ),
            ),
          ],
        ),
      );
    }

    // Tampilan Desktop (Kembali ke format Row semula)
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(label, style: TextStyle(fontSize: 13, color: textSecondary)),
          ),
          Text(':', style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
          const SizedBox(width: 16),
          Expanded(
            child: isBadge 
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(color: AppColors.paleGreen, borderRadius: BorderRadius.circular(20)),
                      child: Text(value?.toString() ?? '-', style: TextStyle(color: AppColors.successGreen, fontSize: 11, fontWeight: FontWeight.bold)),
                    ),
                  )
                : isTeacher 
                    ? Row(
                        children: [
                          // Foto wali kelas asli (sama seperti di Data Guru/Profil).
                          MiniAvatar(
                            photoUrl: _waliKelasPhotoUrl,
                            name: _waliKelasName,
                            radius: 13,
                          ),
                          const SizedBox(width: 8),
                          Text(value?.toString() ?? '-', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: textDark)),
                        ],
                      )
                    : Text(value?.toString() ?? '-', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: textDark)),
          ),
        ],
      ),
    );
  }

  Widget _buildKehadiranSection() {
    int total = _hadir + _izin + _sakit;
    String getPercent(int count) {
      if (total == 0) return '0%';
      return '${((count / total) * 100).toStringAsFixed(0)}%';
    }

    return Container(
      padding: const EdgeInsets.all(16), // Reduced padding
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Kehadiran', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: textDark)),
          const SizedBox(height: 16), // Reduced spacing
          if (_loadingAttendance)
            const Center(child: LinearProgressIndicator())
          else
            Row(
              children: [
                _kehadiranCard(_hadir.toString(), 'Hadir', getPercent(_hadir), const Color(0xFF22C55E), Icons.event_available_outlined),
                const SizedBox(width: 12),
                _kehadiranCard(_izin.toString(), 'Izin', getPercent(_izin), const Color(0xFFF59E0B), Icons.assignment_outlined),
                const SizedBox(width: 12),
                _kehadiranCard(_sakit.toString(), 'Sakit', getPercent(_sakit), const Color(0xFFEF4444), Icons.calendar_today_outlined),
              ],
            ),
        ],
      ),
    );
  }

  Widget _kehadiranCard(String count, String label, String percent, Color color, IconData icon) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.cardWhite,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.1)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(color: color.withValues(alpha: 0.05), borderRadius: BorderRadius.circular(8)),
              child: Icon(icon, color: color, size: 18),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(count, style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: textDark)),
                        const SizedBox(width: 4),
                        Text(label, style: TextStyle(fontSize: 11, color: textSecondary)),
                      ],
                    ),
                  ),
                  Text(percent, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: color)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}