import 'dart:async';

import 'package:flutter/services.dart';

import 'audio_handler_service.dart';

/// Jembatan Dart -> Media3 native (tanpa pustaka audio_service).
///
/// Audio di OmniX diputar oleh just_audio lewat [OmniXAudioHandler];
/// Media3 (MediaSessionService + MediaSession) di sisi Android mencerminkan
/// state handler ke notifikasi media sistem dan meneruskan ketukan tombol
/// media (play/pause/next/prev/seek) kembali ke handler.
class Media3Bridge {
  static const _channel = MethodChannel('com.example.omnix_app/media3');

  static bool _initialized = false;
  static final List<StreamSubscription<dynamic>> _subscriptions = [];

  /// Pasang handler perintah native -> Dart dan mulai meneruskan state
  /// handler ke native. Dipanggil sekali dari main().
  static Future<void> init(OmniXAudioHandler handler) async {
    if (_initialized) return;
    _initialized = true;

    _channel.setMethodCallHandler((call) async {
      try {
        switch (call.method) {
          case 'play':
            await handler.play();
          case 'pause':
            await handler.pause();
          case 'seekTo':
            final positionMs =
                (call.arguments as Map?)?['positionMs'] as num?;
            if (positionMs != null) {
              await handler.seek(Duration(milliseconds: positionMs.toInt()));
            }
          case 'skipToNext':
            await handler.skipToNext();
          case 'skipToPrevious':
            await handler.skipToPrevious();
        }
      } catch (_) {
        // Perintah dari notifikasi tidak boleh melempar kembali ke native.
      }
    });

    _subscriptions.addAll([
      handler.playbackState.listen(
        (state) {
          unawaited(_send('updateState', _stateMap(state)));
        },
        onError: (_) {},
      ),
      handler.mediaItem.listen(
        (item) {
          unawaited(_send('updateMediaItem', _mediaItemMap(item)));
        },
        onError: (_) {},
      ),
      handler.queue.listen(
        (queue) {
          unawaited(_send('updateQueue', {
            'items': queue.map(_mediaItemMap).toList(),
          }));
        },
        onError: (_) {},
      ),
    ]);
  }

  static Future<void> _send(String method, Object? arguments) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } catch (_) {
      // Sisi native belum siap (mis. di desktop/test) -> bukan fatal.
    }
  }

  static Map<String, Object?> _stateMap(OmniXPlaybackState state) {
    return {
      'playing': state.playing,
      'processingState': _processingStateName(state.processingState),
      'positionMs': state.updatePosition.inMilliseconds,
      'bufferedPositionMs': state.bufferedPosition.inMilliseconds,
      'speed': state.speed,
    };
  }

  static String _processingStateName(OmniXProcessingState state) {
    switch (state) {
      case OmniXProcessingState.idle:
        return 'idle';
      case OmniXProcessingState.loading:
        return 'loading';
      case OmniXProcessingState.buffering:
        return 'buffering';
      case OmniXProcessingState.ready:
        return 'ready';
      case OmniXProcessingState.completed:
        return 'completed';
      case OmniXProcessingState.error:
        return 'error';
    }
  }

  static Map<String, Object?>? _mediaItemMap(OmniXMediaItem? item) {
    if (item == null) return null;
    return {
      'id': item.id,
      'title': item.title,
      'artist': item.artist,
      'album': item.album,
      'durationMs': item.duration?.inMilliseconds,
      'artUri': item.artUri?.toString(),
    };
  }
}
