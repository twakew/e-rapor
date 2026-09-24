class EnvConfig {
  // Aplikasi ini TIDAK memakai Supabase SDK di sisi klien. Backend adalah
  // Express + PostgreSQL (lihat folder backend/), dan klien memanggil REST API
  // lewat lib/services/api_service.dart. Skema/migrasi SQL ada di
  // supabase/migrations/ (Postgres murni) — itu saja keterkaitannya.

  /// OneSignal App ID untuk push notification (dipakai oleh
  /// lib/utils/push_notification_service.dart). Bisa di-override saat build:
  ///   flutter run --dart-define=ONESIGNAL_APP_ID=xxxx
  static const String oneSignalAppId = String.fromEnvironment(
    'ONESIGNAL_APP_ID',
    defaultValue: '5265f904-6f40-41db-acf7-b7c07558dd7d',
  );
}
