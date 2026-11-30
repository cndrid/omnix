package com.example.omnix_app

import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.SimpleBasePlayer
import androidx.media3.common.util.UnstableApi
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture

/** Satu lagu sebagaimana dikirim Dart (lihat Media3Bridge di sisi Dart). */
data class DartMediaItem(
    val id: String,
    val title: String,
    val artist: String?,
    val album: String?,
    val durationMs: Long?,
    val artUri: String?,
)

/** Status putar sebagaimana dikirim Dart (lihat Media3Bridge di sisi Dart). */
data class DartPlaybackState(
    val playing: Boolean,
    /** 'idle' | 'loading' | 'buffering' | 'ready' | 'completed' | 'error'. */
    val processingState: String,
    val positionMs: Long,
    val bufferedPositionMs: Long,
    val speed: Float = 1.0f,
)

/**
 * Player Media3 yang tidak memutar audio sendiri, hanya mencerminkan
 * state pemutar Dart (just_audio lewat OmniXAudioHandler) agar
 * MediaSession / notifikasi media sistem menampilkan judul, cover,
 * progress seek bar, dan tombol next/prev/play/pause yang benar.
 */
@OptIn(UnstableApi::class)
class DartMirroringPlayer(
    private val appLooper: Looper,
) : SimpleBasePlayer(appLooper) {

    private val appHandler = Handler(appLooper)

    private var state = DartPlaybackState(
        playing = false,
        processingState = "idle",
        positionMs = 0L,
        bufferedPositionMs = 0L,
    )
    private var currentItem: DartMediaItem? = null
    private var queue: List<DartMediaItem> = emptyList()

    private val availableCommands: Player.Commands =
        Player.Commands.Builder()
            .add(Player.COMMAND_PLAY_PAUSE)
            .add(Player.COMMAND_PREPARE)
            .add(Player.COMMAND_STOP)
            .add(Player.COMMAND_SEEK_TO_DEFAULT_POSITION)
            .add(Player.COMMAND_SEEK_TO_NEXT)
            .add(Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM)
            .add(Player.COMMAND_SEEK_TO_PREVIOUS)
            .add(Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM)
            .add(Player.COMMAND_SEEK_BACK)
            .add(Player.COMMAND_SEEK_FORWARD)
            .add(Player.COMMAND_SEEK_IN_CURRENT_MEDIA_ITEM)
            .add(Player.COMMAND_GET_CURRENT_MEDIA_ITEM)
            .add(Player.COMMAND_GET_TIMELINE)
            .add(Player.COMMAND_GET_METADATA)
            .add(Player.COMMAND_GET_VOLUME)
            .add(Player.COMMAND_GET_AUDIO_ATTRIBUTES)
            .add(Player.COMMAND_GET_TRACKS)
            .build()

    // --- Update dari Dart -------------------------------------------------

    fun updateState(newState: DartPlaybackState) {
        runOnAppThread {
            state = newState
            invalidateState()
        }
    }

    fun updateMediaItem(item: DartMediaItem?) {
        runOnAppThread {
            currentItem = item
            invalidateState()
        }
    }

    fun updateQueue(items: List<DartMediaItem>) {
        runOnAppThread {
            queue = items
            invalidateState()
        }
    }

    // --- SimpleBasePlayer -------------------------------------------------

    override fun getState(): State {
        val (items, currentIndex) = currentPlaylist()
        val playlist = items.mapIndexed { index, dartItem -> dartItem.toMediaItemData(index) }

        var playbackState =
            when (state.processingState) {
                "loading", "buffering" -> Player.STATE_BUFFERING
                "ready" -> Player.STATE_READY
                "completed" -> Player.STATE_ENDED
                else -> Player.STATE_IDLE
            }
        if (playlist.isEmpty() && playbackState != Player.STATE_ENDED) {
            playbackState = Player.STATE_IDLE
        }
        val isLoading =
            !state.playing &&
                playbackState == Player.STATE_BUFFERING &&
                (state.processingState == "loading" || state.processingState == "buffering")

        val durationMs = items.getOrNull(currentIndex)?.durationMs
        val validDurationMs = if (durationMs != null && durationMs > 0L) durationMs else null
        val positionMs =
            if (playlist.isEmpty()) {
                C.TIME_UNSET
            } else if (validDurationMs != null) {
                state.positionMs.coerceIn(0L, validDurationMs)
            } else {
                state.positionMs.coerceAtLeast(0L)
            }
        val bufferedMs =
            if (playlist.isEmpty()) {
                C.TIME_UNSET
            } else {
                state.bufferedPositionMs.coerceAtLeast(0L)
            }

        return State.Builder()
            .setAvailableCommands(availableCommands)
            .setPlayWhenReady(
                state.playing,
                Player.PLAY_WHEN_READY_CHANGE_REASON_USER_REQUEST,
            )
            .setPlaybackState(playbackState)
            .setPlaybackParameters(PlaybackParameters(state.speed.coerceAtLeast(0.1f)))
            .setIsLoading(isLoading)
            .setPlaylist(playlist)
            .setCurrentMediaItemIndex(
                if (playlist.isEmpty()) C.INDEX_UNSET else currentIndex,
            )
            .setContentPositionMs(positionMs)
            .setContentBufferedPositionMs(
                SimpleBasePlayer.PositionSupplier.getConstant(bufferedMs),
            )
            .setTotalBufferedDurationMs(
                SimpleBasePlayer.PositionSupplier.getConstant(
                    if (bufferedMs == C.TIME_UNSET || positionMs == C.TIME_UNSET) {
                        0L
                    } else {
                        (bufferedMs - positionMs).coerceAtLeast(0L)
                    },
                ),
            )
            .build()
    }

    override fun handleSetPlayWhenReady(playWhenReady: Boolean): ListenableFuture<*> {
        Media3Bridge.sendToDart(if (playWhenReady) "play" else "pause")
        return Futures.immediateVoidFuture()
    }

    override fun handlePrepare(): ListenableFuture<*> {
        return Futures.immediateVoidFuture()
    }

    override fun handleStop(): ListenableFuture<*> {
        Media3Bridge.sendToDart("pause")
        return Futures.immediateVoidFuture()
    }

    override fun handleSeek(
        mediaItemIndex: Int,
        positionMs: Long,
        seekCommand: Int,
    ): ListenableFuture<*> {
        when (seekCommand) {
            Player.COMMAND_SEEK_TO_NEXT,
            Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM,
            -> Media3Bridge.sendToDart("skipToNext")

            Player.COMMAND_SEEK_TO_PREVIOUS,
            Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM,
            -> Media3Bridge.sendToDart("skipToPrevious")

            Player.COMMAND_SEEK_TO_DEFAULT_POSITION -> {
                Media3Bridge.sendToDart("seekTo", mapOf("positionMs" to 0L))
            }

            Player.COMMAND_SEEK_IN_CURRENT_MEDIA_ITEM,
            Player.COMMAND_SEEK_BACK,
            Player.COMMAND_SEEK_FORWARD,
            -> {
                if (positionMs != C.TIME_UNSET) {
                    Media3Bridge.sendToDart("seekTo", mapOf("positionMs" to positionMs))
                }
            }

            else -> Unit
        }
        return Futures.immediateVoidFuture()
    }

    // --- Bantuan ----------------------------------------------------------

    private fun runOnAppThread(block: () -> Unit) {
        if (Looper.myLooper() == appLooper) {
            block()
        } else {
            appHandler.post(block)
        }
    }

    private fun currentPlaylist(): Pair<List<DartMediaItem>, Int> {
        val queueItems = queue
        val current = currentItem
        return when {
            queueItems.isEmpty() -> {
                if (current == null) {
                    emptyList<DartMediaItem>() to C.INDEX_UNSET
                } else {
                    listOf(current) to 0
                }
            }
            current == null -> queueItems to 0
            else -> {
                val index = queueItems.indexOfFirst { it.id == current.id }
                if (index >= 0) {
                    // Pastikan durasi / metadata terbaru dari currentItem dipakai.
                    val merged = queueItems.toMutableList()
                    merged[index] = current
                    merged to index
                } else {
                    listOf(current) + queueItems to 0
                }
            }
        }
    }

    private fun DartMediaItem.toMediaItemData(index: Int): SimpleBasePlayer.MediaItemData {
        val durationUs =
            if (durationMs != null && durationMs > 0L) durationMs * 1000L else C.TIME_UNSET
        val mediaItem =
            MediaItem.Builder()
                .setMediaId(id)
                .setMediaMetadata(
                    MediaMetadata.Builder()
                        .setTitle(title)
                        .setArtist(artist)
                        .setAlbumTitle(album)
                        .setArtworkUri(artUri?.let { Uri.parse(it) })
                        .build(),
                )
                .build()
        return SimpleBasePlayer.MediaItemData.Builder("$index:$id")
            .setMediaItem(mediaItem)
            .setDurationUs(durationUs)
            .setIsSeekable(true)
            .build()
    }
}
