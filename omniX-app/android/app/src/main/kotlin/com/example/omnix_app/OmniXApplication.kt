package com.example.omnix_app

import android.app.Application
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugins.GeneratedPluginRegistrant

/**
 * Application OmniX — WAJIB ADA, jangan dihapus.
 *
 * MainActivity memakai cached engine ([MainActivity.ENGINE_ID]) supaya
 * isolate Dart — dan dengan itu just_audio — tetap hidup saat activity
 * di-swipe dari recent-apps.
 *
 * Urutan inisialisasi WAJIB:
 * 1. Buat FlutterEngine.
 * 2. Daftarkan semua plugin (GeneratedPluginRegistrant) dan pasang
 *    MethodChannel Media3 ([Media3Bridge.attach]) SEBELUM Dart mulai
 *    dijalankan, supaya panggilan pertama dari main() (just_audio,
 *    Media3Bridge.init, path_provider, dsb.) tidak kena MissingPluginException
 *    atau kehilangan update state awal.
 * 3. Jalankan entrypoint Dart (main.dart).
 * 4. Simpan engine ke FlutterEngineCache.
 */
class OmniXApplication : Application() {

    override fun onCreate() {
        super.onCreate()
        val engine = FlutterEngine(this)
        GeneratedPluginRegistrant.registerWith(engine)
        Media3Bridge.attach(
            engine.dartExecutor.binaryMessenger,
            applicationContext,
        )
        engine.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint.createDefault(),
        )
        FlutterEngineCache.getInstance().put(MainActivity.ENGINE_ID, engine)
    }
}
