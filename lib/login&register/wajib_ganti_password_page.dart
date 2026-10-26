import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:laporsekolaherapor/config/app_colors.dart';
import 'package:laporsekolaherapor/services/api_service.dart';
import '../utils/notification_helper.dart';
import '../dasbhor/dasbhor.dart';

/// Halaman WAJIB ganti kata sandi untuk akun SISWA.
///
/// Kenapa ada: kata sandi awal siswa = NIS (mis. 1001). NIS mudah ditebak
/// (berurutan), jadi kalau dibiarkan, siapa pun bisa masuk ke akun siswa lain
/// hanya dengan mencoba 1001, 1002, 1003, ...
///
/// Alur: login pertama -> halaman ini muncul dan TIDAK bisa dilewati
/// (tombol kembali dimatikan) -> siswa membuat kata sandi sendiri ->
/// server menghapus tanda must_change_password -> masuk dashboard.
class WajibGantiPasswordPage extends StatefulWidget {
  final String studentNis;
  final String studentName;
  final String? studentClass;

  const WajibGantiPasswordPage({
    super.key,
    required this.studentNis,
    required this.studentName,
    this.studentClass,
  });

  @override
  State<WajibGantiPasswordPage> createState() => _WajibGantiPasswordPageState();
}

class _WajibGantiPasswordPageState extends State<WajibGantiPasswordPage> {
  final _baruController = TextEditingController();
  final _ulangController = TextEditingController();
  bool _loading = false;
  bool _obscureBaru = true;
  bool _obscureUlang = true;

  @override
  void dispose() {
    _baruController.dispose();
    _ulangController.dispose();
    super.dispose();
  }

  /// Kekuatan kata sandi: minimal 8 karakter, ada huruf & angka.
  String? _validasi() {
    final baru = _baruController.text;
    final ulang = _ulangController.text;
    if (baru.length < 8) return 'Kata sandi minimal 8 karakter';
    if (!RegExp(r'[A-Za-z]').hasMatch(baru)) return 'Kata sandi harus mengandung huruf';
    if (!RegExp(r'[0-9]').hasMatch(baru)) return 'Kata sandi harus mengandung angka';
    if (baru == widget.studentNis) return 'Kata sandi tidak boleh sama dengan NIS';
    if (baru != ulang) return 'Ulangi kata sandi tidak sama';
    return null;
  }

  Future<void> _simpan() async {
    final err = _validasi();
    if (err != null) {
      NotificationHelper.show(context, err, isError: true);
      return;
    }
    setState(() => _loading = true);
    try {
      await ApiService().updatePassword(_baruController.text);
      // Tandai sudah ganti supaya tidak muncul lagi walau app dibuka ulang.
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('must_change_password', false);
      if (!mounted) return;
      NotificationHelper.show(context, 'Kata sandi berhasil diganti');
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => DasbhorPage(
            initialRole: 'User',
            studentName: widget.studentName,
            studentNis: widget.studentNis,
            studentClass: widget.studentClass,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      NotificationHelper.show(context, 'Gagal menyimpan: $e', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Tidak boleh kembali: akun belum aman sampai kata sandi diganti.
      canPop: false,
      child: Scaffold(
        backgroundColor: AppColors.pageSurface,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        color: AppColors.brand.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.lock_reset_rounded,
                          size: 36, color: AppColors.brand),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Ganti Kata Sandi Dulu',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        color: AppColors.textDark,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Halo ${widget.studentName}. Demi keamanan akun, '
                      'kata sandi awal (NIS) harus diganti sebelum melanjutkan.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 28),
                    TextField(
                      controller: _baruController,
                      obscureText: _obscureBaru,
                      decoration: InputDecoration(
                        labelText: 'Kata Sandi Baru',
                        hintText: 'Minimal 8 karakter (huruf + angka)',
                        prefixIcon: const Icon(Icons.lock_outline_rounded),
                        suffixIcon: IconButton(
                          icon: Icon(_obscureBaru
                              ? Icons.visibility_off_rounded
                              : Icons.visibility_rounded),
                          onPressed: () =>
                              setState(() => _obscureBaru = !_obscureBaru),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _ulangController,
                      obscureText: _obscureUlang,
                      decoration: InputDecoration(
                        labelText: 'Ulangi Kata Sandi',
                        prefixIcon: const Icon(Icons.lock_outline_rounded),
                        suffixIcon: IconButton(
                          icon: Icon(_obscureUlang
                              ? Icons.visibility_off_rounded
                              : Icons.visibility_rounded),
                          onPressed: () =>
                              setState(() => _obscureUlang = !_obscureUlang),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      height: 52,
                      child: ElevatedButton(
                        onPressed: _loading ? null : _simpan,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.brand,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: _loading
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  color: Colors.white,
                                ),
                              )
                            : const Text(
                                'Simpan & Lanjutkan',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
