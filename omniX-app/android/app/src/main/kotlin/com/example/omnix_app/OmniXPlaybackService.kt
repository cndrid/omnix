package com.example.omnix_app

import android.app.PendingIntent
import android.content.Intent
import android.os.Looper
import androidx.core.content.ContextCompat
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import com.google.common.base.Function
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture

/**
 * MediaSessionService Media3 untuk OmniX.
 *
 * Satu-satunya tugas service ini: memegang [MediaSession] yang player-nya
 * [DartMirroringPlayer] (cermin state Dart), lalu mendaftarkannya lewat
 * [addSession] agar MediaNotificationManager milik Media3 otomatis
 * memposting notifikasi media dan mempromosikan service ke foreground
 * saat audio mulai diputar.
 */
class OmniXPlaybackService : MediaSessionService() {

    private var mediaSession: MediaSession? = null
    private var player: DartMirroringPlayer? = null

    override fun onCreate() {
        super.onCreate()
        val dartPlayer = DartMirroringPlayer(Looper.getMainLooper())
        player = dartPlayer

        // Ketuk notifikasi membuka aplikasi kembali.
        val sessionActivity =
            PendingIntent.getActivity(
                this,
                0,
                Intent(this, MainActivity::class.java).apply {
                    flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
                },
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )

        val session =
            MediaSession.Builder(this, dartPlayer)
                .setSessionActivity(sessionActivity)
                .build()
        mediaSession = session

        // WAJIB: daftarkan session ke MediaSessionService supaya
        // MediaNotificationManager langsung memantau player dan memposting
        // notifikasi media tanpa harus menunggu MediaController eksternal.
        addSession(session)

        // Terapkan state terakhir dari Dart (termasuk mediaItem & playing)
        // SETELAH addSession agar listener MediaNotificationManager menerima
        // invalidasi state pertama.
        Media3Bridge.registerPlayer(dartPlayer)
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? {
        return mediaSession
    }

    /**
     * Lepas foreground saat dijeda (hemat baterai, tidak ada notif
     * "aplikasi berjalan"), tetapi JANGAN pernah memanggil stopForeground
     * saat [startInForegroundRequired] bernilai true atau player sedang
     * memutar agar tidak melanggar kontrak foreground service Android.
     */
    @OptIn(UnstableApi::class)
    override fun onUpdateNotificationAsync(
        session: MediaSession,
        startInForegroundRequired: Boolean,
    ): ListenableFuture<Void?> {
        val future = super.onUpdateNotificationAsync(session, startInForegroundRequired)
        return Futures.transform(
            future,
            Function<Void?, Void?> {
                if (!startInForegroundRequired && !session.player.isPlaying) {
                    stopForeground(STOP_FOREGROUND_DETACH)
                }
                null
            },
            ContextCompat.getMainExecutor(this),
        )
    }

    override fun onDestroy() {
        mediaSession?.let {
            removeSession(it)
            it.release()
        }
        mediaSession = null
        Media3Bridge.unregisterPlayer()
        player?.release()
        player = null
        super.onDestroy()
    }
}
