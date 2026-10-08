import 'package:flutter/material.dart';
import '../config/locale_controller.dart';
import '../config/app_strings.dart';
import 'package:laporsekolaherapor/config/app_colors.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:jwt_decoder/jwt_decoder.dart';
import '../services/api_service.dart';
import '../utils/notification_helper.dart';

/// Form tambah / ubah pengumuman. Mengembalikan `true` ke halaman list
/// bila penyimpanan berhasil (agar list me-refresh).
class FormPengumumanPage extends StatefulWidget {
  const FormPengumumanPage({super.key, this.existing});

  final Map<String, dynamic>? existing;

  @override
  State<FormPengumumanPage> createState() => _FormPengumumanPageState();
}

class _FormPengumumanPageState extends State<FormPengumumanPage> with LocaleAwareState {
  final apiService = ApiService();
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _bodyController = TextEditingController();

  String _category = 'Info';
  bool _isPinned = false;
  bool _saving = false;

  static const List<String> _categories = ['Info', 'Umum', 'Penting', 'Akademik', 'Kegiatan'];

  Color get textDark => AppColors.textDark;
  Color get textSecondary => AppColors.textSecondary;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _titleController.text = e['title']?.toString() ?? '';
      _bodyController.text = e['body']?.toString() ?? '';
      final cat = e['category']?.toString();
      _category = _categories.contains(cat) ? cat! : 'Info';
      _isPinned = e['is_pinned'] == true;
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _bodyController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      // Sertakan pembuat pengumuman (dari sesi login) supaya jejak siapa yang
      // membuat/mengubah pengumuman tidak hilang. `created_by` hanya diisi saat
      // membuat baru (bukan saat edit) agar tidak menimpa pembuat aslinya.
      String? myId;
      try {
        final prefs = await SharedPreferences.getInstance();
        final token = prefs.getString('jwt_token');
        if (token != null && token.isNotEmpty) {
          myId = JwtDecoder.decode(token)['id']?.toString();
        }
      } catch (_) {}

      final data = {
        'title': _titleController.text.trim(),
        'body': _bodyController.text.trim(),
        'category': _category,
        'is_pinned': _isPinned,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };
      if (widget.existing == null) {
        await apiService.insert('announcements', {
          ...data,
          if (myId != null) 'created_by': myId,
        });
      } else {
        await apiService.update('announcements', widget.existing!['id'].toString(), data);
      }
      if (mounted) {
        NotificationHelper.show(context, widget.existing == null ? 'Pengumuman dibuat' : 'Pengumuman diperbarui');
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) NotificationHelper.show(context, 'Gagal menyimpan: $e', isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 600;
    final isEdit = widget.existing != null;
    return Scaffold(
      backgroundColor: AppColors.backgroundColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        iconTheme: IconThemeData(color: textDark),
        title: Text(
          isEdit ? 'Ubah Pengumuman' : 'Buat Pengumuman',
          style: TextStyle(color: textDark, fontWeight: FontWeight.w900, fontSize: 19, letterSpacing: -0.4),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: EdgeInsets.fromLTRB(isMobile ? 16 : 24, 8, isMobile ? 16 : 24, 32),
          children: [
            _label('Judul'),
            TextFormField(
              controller: _titleController,
              style: TextStyle(color: textDark, fontWeight: FontWeight.w600),
              decoration: _dec('Contoh: Rapat Wali Murid', Icons.title_rounded),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Judul wajib diisi' : null,
            ),
            const SizedBox(height: 18),

            _label('Kategori'),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: _categories.map((c) {
                final selected = _category == c;
                return GestureDetector(
                  onTap: () => setState(() => _category = c),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    decoration: BoxDecoration(
                      gradient: selected ? AppColors.brandGradient : null,
                      color: selected ? null : AppColors.cardWhite,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: selected ? Colors.transparent : AppColors.borderColor),
                      boxShadow: selected
                          ? [BoxShadow(color: AppColors.brand.withValues(alpha: 0.35), blurRadius: 12, offset: const Offset(0, 4))]
                          : null,
                    ),
                    child: Text(
                      c,
                      style: TextStyle(
                        color: selected ? Colors.white : textSecondary,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 18),

            _label('Isi Pengumuman'),
            TextFormField(
              controller: _bodyController,
              maxLines: 6,
              style: TextStyle(color: textDark, height: 1.5),
              decoration: _dec('Tulis detail pengumuman di sini...', Icons.notes_rounded),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Isi pengumuman wajib diisi' : null,
            ),
            const SizedBox(height: 18),

            // Toggle pin
            Container(
              decoration: BoxDecoration(
                color: AppColors.cardWhite,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.borderColor),
              ),
              child: SwitchListTile(
                value: _isPinned,
                onChanged: (v) => setState(() => _isPinned = v),
                activeThumbColor: Colors.white,
                activeTrackColor: AppColors.brand,
                secondary: Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(color: AppColors.brandSoft, borderRadius: BorderRadius.circular(11)),
                  child: Icon(Icons.push_pin_rounded, color: AppColors.brand, size: 20),
                ),
                title: Text(AppStrings.tr('Sematkan di atas'), style: TextStyle(color: textDark, fontWeight: FontWeight.w700, fontSize: 14)),
                subtitle: Text(AppStrings.tr('Pengumuman penting tampil paling atas'), style: TextStyle(color: textSecondary, fontSize: 12)),
              ),
            ),
            const SizedBox(height: 28),

            // Tombol simpan (gradient + glow, konsisten dengan tema).
            Container(
              height: 54,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                gradient: AppColors.brandGradient,
                boxShadow: [
                  BoxShadow(color: AppColors.sky.withValues(alpha: 0.35), blurRadius: 18, offset: const Offset(0, 8)),
                ],
              ),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: _saving ? null : _save,
                  child: Center(
                    child: _saving
                        ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                        : Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.check_rounded, color: Colors.white, size: 20),
                              const SizedBox(width: 8),
                              Text(
                                isEdit ? 'Simpan Perubahan' : 'Terbitkan',
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15),
                              ),
                            ],
                          ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 8),
        child: Text(t, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: textDark)),
      );

  InputDecoration _dec(String hint, IconData icon) => InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: AppColors.textMuted, fontSize: 13.5),
        prefixIcon: Icon(icon, color: AppColors.brand, size: 20),
        filled: true,
        fillColor: AppColors.cardWhite,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AppColors.borderColor)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AppColors.borderColor)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AppColors.brand, width: 1.6)),
      );
}
