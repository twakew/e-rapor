package com.alhanif.laporsekolaherapor

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ContentValues
import android.media.AudioAttributes
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "lapor/files"

    companion object {
        // Harus SAMA dengan default_notification_channel_id di AndroidManifest
        // dan channelId pada payload FCM backend.
        const val CHANNEL_ID = "lapor_sekolah_v2"
    }

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        createNotificationChannel()
    }

    /**
     * Buat channel notifikasi dengan importance TINGGI secara eksplisit.
     *
     * Tanpa ini, FCM membuat channel default (importance DEFAULT) saat push
     * pertama tiba. Channel itu "userSet=true" sehingga tidak bisa dinaikkan
     * lagi oleh aplikasi — akibatnya notifikasi masuk ke arsip TAPI tidak
     * muncul sebagai popup/banner di layar (persis bug yang dilaporkan).
     *
     * Channel yang dibuat di sini memakai importance HIGH + suara + getar,
     * jadi notifikasi absensi/rapor/dokumentasi tampil walau app tertutup.
     */
    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val mgr = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        // ID baru (v2): channel lama "lapor_sekolah_channel" sudah terlanjur
        // diturunkan importance-nya oleh sistem/user (userSet=true) sehingga
        // TIDAK bisa dinaikkan lagi. Channel baru memaksa importance HIGH.
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Notifikasi Sekolah",
            NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = "Absensi, rapor, dokumentasi, dan pengumuman sekolah"
            enableLights(true)
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 400, 200, 400)
            setShowBadge(true)
            lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
            setSound(
                android.provider.Settings.System.DEFAULT_NOTIFICATION_URI,
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
            )
        }
        mgr.createNotificationChannel(channel)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveToDownloads" -> {
                        val fileName = call.argument<String>("fileName")
                        val bytes = call.argument<ByteArray>("bytes")
                        val mime = call.argument<String>("mimeType") ?: "application/pdf"
                        if (fileName == null || bytes == null) {
                            result.error("INVALID_ARGS", "fileName/bytes null", null)
                        } else {
                            try {
                                result.success(saveToDownloads(fileName, bytes, mime))
                            } catch (e: Exception) {
                                result.error("SAVE_FAILED", e.message, null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Simpan file ke folder Download publik agar mudah ditemukan pengguna.
     * Android 10+ memakai MediaStore (tanpa izin runtime); versi lama menulis
     * langsung ke direktori Download.
     */
    private fun saveToDownloads(fileName: String, bytes: ByteArray, mime: String): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = applicationContext.contentResolver
            val collection = MediaStore.Downloads.EXTERNAL_CONTENT_URI
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                put(MediaStore.Downloads.MIME_TYPE, mime)
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val uri = resolver.insert(collection, values)
                ?: throw Exception("Gagal membuat entri MediaStore")
            resolver.openOutputStream(uri).use { out ->
                out ?: throw Exception("Gagal membuka output stream")
                out.write(bytes)
                out.flush()
            }
            values.clear()
            values.put(MediaStore.Downloads.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            return "/storage/emulated/0/Download/$fileName"
        } else {
            val dir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            if (!dir.exists()) dir.mkdirs()
            val file = File(dir, fileName)
            file.writeBytes(bytes)
            return file.absolutePath
        }
    }
}
