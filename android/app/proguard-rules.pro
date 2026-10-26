# =============================================================================
# Aturan ProGuard/R8 untuk e-Rapor TK IT Alhanif Ledeng
# =============================================================================
# Tujuan: menyamarkan kode aplikasi agar sulit di-decompile & diambil alih
# (pembajakan APK), TANPA merusak Flutter, Firebase, atau plugin notifikasi.

# --- Flutter -----------------------------------------------------------------
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-dontwarn io.flutter.**

# --- Firebase / FCM ----------------------------------------------------------
-keep class com.google.firebase.** { *; }
-keep class com.google.android.gms.** { *; }
-dontwarn com.google.firebase.**
-dontwarn com.google.android.gms.**

# --- Plugin yang dipakai aplikasi -------------------------------------------
-keep class com.baseflow.** { *; }          # geolocator/path (jika ada)
-keep class dev.fluttercommunity.** { *; }  # flutter_local_notifications
-keep class com.dexterous.** { *; }         # local notifications
-keep class io.flutter.plugin.editing.** { *; }

# --- Model data (refleksi JSON) ---------------------------------------------
# Kelas model yang dibaca via refleksi tidak boleh dihapus/di-rename.
-keep class * extends java.util.List { *; }
-keepclassmembers class * {
    @com.google.gson.annotations.SerializedName <fields>;
}

# --- Jangan hapus info baris (untuk laporan crash) ---------------------------
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile

# --- Sembunyikan peringatan library pihak ketiga ----------------------------
-dontwarn javax.annotation.**
-dontwarn org.bouncycastle.**
-dontwarn org.conscrypt.**
-dontwarn org.openjsse.**
