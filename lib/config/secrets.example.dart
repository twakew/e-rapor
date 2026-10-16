// ============================================================
// secrets.example.dart — SALIN jadi `secrets.dart` lalu isi.
// ============================================================
// `secrets.dart` di-.gitignore (repo publik). File contoh ini aman di-commit.
//
// Ambil token webhook di laptop server:
//     cat ~/n8n/bridge/webhook_token.txt

class AppSecrets {
  /// Token webhook n8n (header X-API-Token) untuk Raport AI / narasi BSB.
  static const String raportToken = 'ISI_TOKEN_DI_SINI';
}
