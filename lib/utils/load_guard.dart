/// Penjaga agar pemuatan data tidak berjalan tumpang-tindih.
///
/// MASALAH YANG DICEGAH
/// --------------------
/// Halaman biasanya memuat data dari beberapa jalur sekaligus:
///
///   1. `initState` saat halaman dibuka
///   2. sinyal realtime (SSE) ketika ada perubahan di server
///   3. timer polling tiap beberapa detik
///   4. tarik-untuk-refresh / tombol refresh oleh pengguna
///
/// Tanpa penjaga, keempat jalur itu bisa memanggil `_fetchData()` pada saat
/// yang hampir bersamaan. Akibatnya:
///
///   - beberapa request identik dikirim sekaligus (boros kuota & lambat)
///   - respons bisa datang TIDAK berurutan, sehingga hasil lama menimpa
///     hasil baru -> daftar terlihat "berkedip" atau seolah data bertambah
///   - `setState` beruntun memicu render ulang berkali-kali
///
/// Kelas ini memastikan hanya satu pemuatan berjalan; permintaan yang datang
/// saat pemuatan berlangsung dicatat dan dijalankan SEKALI setelah selesai
/// (bukan diabaikan), supaya data tidak pernah tertinggal basi.
class LoadGuard {
  bool _running = false;
  bool _pending = false;

  /// Apakah sedang ada pemuatan berjalan.
  bool get isRunning => _running;

  /// Jalankan [task] sekarang, atau tunda sampai pemuatan sebelumnya selesai.
  ///
  /// Mengembalikan `true` bila [task] benar-benar dijalankan pada pemanggilan
  /// ini, `false` bila ditunda (akan dijalankan otomatis setelahnya).
  Future<bool> run(Future<void> Function() task) async {
    if (_running) {
      // Sudah ada yang jalan: cukup tandai perlu diulang sekali.
      _pending = true;
      return false;
    }
    _running = true;
    try {
      await task();
    } finally {
      _running = false;
    }

    // Ada permintaan yang masuk selama proses tadi: jalankan sekali lagi
    // supaya perubahan terakhir tidak terlewat.
    if (_pending) {
      _pending = false;
      return run(task);
    }
    return true;
  }

  /// Batalkan penanda "perlu diulang" (dipakai saat halaman ditutup agar
  /// tidak ada pemuatan susulan yang menyentuh state mati).
  void reset() {
    _running = false;
    _pending = false;
  }
}
