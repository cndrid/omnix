import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:omnix_app/data/local_db.dart';
import 'package:omnix_app/data/stream_url_cache_repository.dart';
import 'package:omnix_app/models/track_model.dart';
import 'package:omnix_app/providers/app_providers.dart';
import 'package:omnix_app/services/api_service.dart';
import 'package:omnix_app/services/audio_handler_service.dart';
import 'package:omnix_app/services/skip_service.dart';
import 'package:omnix_app/services/stream_extractor.dart';

TrackModel _track(
  String id, {
  String? title,
  String? spotifyId,
}) {
  return TrackModel(
    videoId: id,
    spotifyId: spotifyId,
    title: title ?? 'Track ${id.isNotEmpty ? id : spotifyId}',
    artists: const [ArtistModel(name: 'Artist Test')],
    duration: '03:00',
    durationSeconds: 180,
  );
}

class _FakeAudioPlayer implements AudioPlayer {
  final StreamController<bool> playingCtrl =
      StreamController<bool>.broadcast();
  final StreamController<Duration> positionCtrl =
      StreamController<Duration>.broadcast();
  final StreamController<Duration?> durationCtrl =
      StreamController<Duration?>.broadcast();
  final StreamController<PlayerState> playerStateCtrl =
      StreamController<PlayerState>.broadcast();

  bool _playing = false;
  Duration _position = Duration.zero;
  LoopMode _loopMode = LoopMode.off;

  @override
  Stream<bool> get playingStream => playingCtrl.stream;

  @override
  Stream<Duration> get positionStream => positionCtrl.stream;

  @override
  Stream<Duration?> get durationStream => durationCtrl.stream;

  @override
  Stream<PlayerState> get playerStateStream => playerStateCtrl.stream;

  @override
  bool get playing => _playing;

  @override
  Duration get position => _position;

  @override
  LoopMode get loopMode => _loopMode;

  @override
  Future<void> setLoopMode(LoopMode mode) async {
    _loopMode = mode;
  }

  @override
  Future<void> pause() async {
    _playing = false;
    playingCtrl.add(false);
  }

  @override
  Future<void> play() async {
    _playing = true;
    playingCtrl.add(true);
  }

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    _position = position ?? Duration.zero;
    positionCtrl.add(_position);
  }

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Future<void> dispose() async {
    await playingCtrl.close();
    await positionCtrl.close();
    await durationCtrl.close();
    await playerStateCtrl.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingAudioHandler implements OmniXAudioHandler {
  final _FakeAudioPlayer _player = _FakeAudioPlayer();

  @override
  final OmniXValueStream<OmniXPlaybackState> playbackState =
      OmniXValueStream<OmniXPlaybackState>(const OmniXPlaybackState());

  @override
  final OmniXValueStream<OmniXMediaItem?> mediaItem =
      OmniXValueStream<OmniXMediaItem?>(null);

  @override
  final OmniXValueStream<List<OmniXMediaItem>> queue =
      OmniXValueStream<List<OmniXMediaItem>>(const []);

  @override
  void Function(bool recovering)? onRecoveryStateChanged;

  @override
  void Function(String message)? onRecoveryFailed;

  @override
  void Function()? onSkipNext;

  @override
  void Function()? onSkipPrevious;

  final List<({String videoId, String streamUrl})> loadAttempts = [];
  final List<({String videoId, String streamUrl})> prebufferCalls = [];
  final List<Set<String>> retainCalls = [];
  Object? Function(TrackModel track, String url)? onLoadError;

  @override
  AudioPlayer get player => _player;

  @override
  Stream<bool> get playingStream => _player.playingStream;

  @override
  Stream<Duration> get positionStream => _player.positionStream;

  @override
  Stream<Duration?> get durationStream => _player.durationStream;

  @override
  Stream<PlayerState> get playerStateStream => _player.playerStateStream;

  @override
  bool get isPlaying => _player.playing;

  @override
  Duration get position => _player.position;

  @override
  Future<void> setLoopMode(LoopMode mode) => _player.setLoopMode(mode);

  @override
  Future<void> loadAndPlay({
    required TrackModel track,
    required String streamUrl,
    String? localFilePath,
    Duration? startPosition,
    List<SkipSegment>? skipSegments,
    bool isRecoveryAttempt = false,
  }) async {
    loadAttempts.add((videoId: track.videoId, streamUrl: streamUrl));
    final err = onLoadError?.call(track, streamUrl);
    if (err != null) throw err;
    mediaItem.add(OmniXAudioHandler.mediaItemForTrack(track));
    await _player.play();
  }

  @override
  Future<void> prebufferTrack({
    required String videoId,
    required String streamUrl,
    String? localFilePath,
  }) async {
    prebufferCalls.add((videoId: videoId, streamUrl: streamUrl));
  }

  @override
  Future<void> retainPrebufferedIds(Set<String> keepIds) async {
    retainCalls.add(Set<String>.from(keepIds));
  }

  @override
  Future<void> clearPrebufferedTracks() async {
    retainCalls.add(<String>{});
  }

  @override
  Future<void> setQueueItems(
    List<OmniXMediaItem> items, {
    int currentIndex = 0,
  }) async {
    queue.add(items);
  }

  @override
  void updateSkipSegments(List<SkipSegment> segments) {}

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  @override
  Future<void> skipToNext() async => onSkipNext?.call();

  @override
  Future<void> skipToPrevious() async => onSkipPrevious?.call();

  @override
  Future<void> stop() async => _player.pause();

  @override
  Future<void> dispose() async {
    await _player.dispose();
    await playbackState.close();
    await mediaItem.close();
    await queue.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeApiService extends OmniXApiService {
  final Future<TrackModel> Function(TrackModel track)? onResolveTrack;

  _FakeApiService({this.onResolveTrack});

  @override
  Future<List<TrackModel>> getRadio(String videoId, {int limit = 20}) async =>
      const [];

  @override
  Future<SongDetailModel> getSongDetail(
    String videoId, {
    bool includeStreams = true,
    String? preferredTitle,
    String? preferredArtist,
    String? preferredAlbum,
    int? preferredDurationSeconds,
  }) async {
    return SongDetailModel(
      videoId: videoId,
      title: preferredTitle ?? 'Track $videoId',
      lengthSeconds: 180,
    );
  }

  @override
  Future<List<SkipSegment>> getSkipSegments(String videoId) async => const [];

  @override
  Future<TrackModel> resolveTrackForPlayback(TrackModel track) async {
    if (onResolveTrack != null) return onResolveTrack!(track);
    return track;
  }
}

class _InMemoryCacheStore implements StreamUrlCacheStore {
  final Map<String, List<AudioCandidate>> entries = {};
  int invalidateCount = 0;

  @override
  Future<List<AudioCandidate>?> getValidCandidates(
    String videoId, {
    DateTime? now,
  }) async =>
      entries[videoId];

  @override
  Future<void> saveCandidates(
    String videoId,
    List<AudioCandidate> candidates, {
    DateTime? now,
  }) async {
    entries[videoId] = candidates;
  }

  @override
  Future<void> invalidate(String videoId) async {
    invalidateCount++;
    entries.remove(videoId);
  }

  @override
  Future<void> clearAll() async => entries.clear();
}

void main() {
  group('StreamUrlCacheRepository (Drift)', () {
    late AppDatabase db;
    late StreamUrlCacheRepository repo;

    setUp(() {
      db = AppDatabase.memory();
      repo = StreamUrlCacheRepository(db);
    });

    tearDown(() async {
      await db.close();
    });

    test('saves and reads candidates using server expire and extracts cpn',
        () async {
      final now = DateTime.fromMillisecondsSinceEpoch(1700000000000);
      final expireSec = (now.millisecondsSinceEpoch ~/ 1000) + 3600;
      final candidates = [
        AudioCandidate(
          url:
              'https://rr1.googlevideo.com/videoplayback?expire=$expireSec&cpn=abcXYZ123&itag=140',
          mimeType: 'audio/mp4',
          bitrateKbps: 128,
          cpn: 'abcXYZ123',
        ),
      ];

      await repo.saveCandidates('vid_ok', candidates, now: now);

      final loaded = await repo.getValidCandidates(
        'vid_ok',
        now: now.add(const Duration(minutes: 30)),
      );
      expect(loaded, isNotNull);
      expect(loaded!.length, 1);
      expect(loaded.first.cpn, 'abcXYZ123');
      expect(loaded.first.bitrateKbps, 128);

      final row = await (db.select(db.streamUrlCacheLocal)
            ..where((t) => t.videoId.equals('vid_ok')))
          .getSingle();
      expect(row.expiresAtMs, expireSec * 1000);
      expect(row.cpn, 'abcXYZ123');
    });

    test('falls back to 5h TTL when expire query param is absent', () async {
      final now = DateTime.fromMillisecondsSinceEpoch(1700000000000);
      await repo.saveCandidates(
        'vid_no_exp',
        const [
          AudioCandidate(
            url: 'https://example.com/stream.m4a',
            mimeType: 'audio/mp4',
            bitrateKbps: 128,
          ),
        ],
        now: now,
      );

      final stillValid = await repo.getValidCandidates(
        'vid_no_exp',
        now: now.add(const Duration(hours: 4, minutes: 50)),
      );
      expect(stillValid, isNotNull);

      final expiredInMargin = await repo.getValidCandidates(
        'vid_no_exp',
        now: now.add(const Duration(hours: 4, minutes: 56)),
      );
      expect(expiredInMargin, isNull);
    });

    test('treats entry within 5-minute safety margin as expired and deletes it',
        () async {
      final now = DateTime.fromMillisecondsSinceEpoch(1700000000000);
      final expireSec = (now.millisecondsSinceEpoch ~/ 1000) + 600;
      await repo.saveCandidates(
        'vid_exp',
        [
          AudioCandidate(
            url: 'https://rr1.googlevideo.com/videoplayback?expire=$expireSec',
            mimeType: 'audio/mp4',
            bitrateKbps: 128,
          ),
        ],
        now: now,
      );

      final expired = await repo.getValidCandidates(
        'vid_exp',
        now: now.add(const Duration(minutes: 6)),
      );
      expect(expired, isNull);

      final row = await (db.select(db.streamUrlCacheLocal)
            ..where((t) => t.videoId.equals('vid_exp')))
          .getSingleOrNull();
      expect(row, isNull);
    });

    test('invalidate removes cached entry', () async {
      final now = DateTime.now();
      await repo.saveCandidates(
        'vid_del',
        const [
          AudioCandidate(
            url: 'https://example.com/a.m4a',
            mimeType: 'audio/mp4',
            bitrateKbps: 128,
          ),
        ],
        now: now,
      );
      await repo.invalidate('vid_del');
      expect(await repo.getValidCandidates('vid_del', now: now), isNull);
    });
  });

  group('StreamExtractor pure helpers & L2 cache integration', () {
    tearDown(() {
      StreamExtractor.attachPersistentCache(null);
      StreamExtractor.clearMemoryCache();
    });

    test('selectTopCandidates caps at 3 and prioritizes mp4, webm, muxed', () {
      const audioOnly = [
        AudioCandidate(url: 'https://u/m4a_hi', mimeType: 'audio/mp4', bitrateKbps: 128),
        AudioCandidate(url: 'https://u/m4a_lo', mimeType: 'audio/mp4', bitrateKbps: 48),
        AudioCandidate(url: 'https://u/webm_hi', mimeType: 'audio/webm', bitrateKbps: 160),
        AudioCandidate(url: 'https://u/webm_lo', mimeType: 'audio/webm', bitrateKbps: 64),
      ];
      const muxed = [
        AudioCandidate(url: 'https://u/mux_hi', mimeType: 'video/mp4', bitrateKbps: 500),
        AudioCandidate(url: 'https://u/mux_lo', mimeType: 'video/mp4', bitrateKbps: 200),
      ];

      final top = StreamExtractor.selectTopCandidates(audioOnly, muxed);
      expect(top.map((c) => c.url).toList(), [
        'https://u/m4a_hi',
        'https://u/webm_hi',
        'https://u/mux_hi',
      ]);
    });

    test('extractAudioCandidates uses persistent store on L1 miss and invalidates on forceRefresh',
        () async {
      final store = _InMemoryCacheStore();
      final futureExpire =
          (DateTime.now().millisecondsSinceEpoch ~/ 1000) + 7200;
      store.entries['cached_vid'] = [
        AudioCandidate(
          url: 'https://rr1.googlevideo.com/videoplayback?expire=$futureExpire&cpn=c1',
          mimeType: 'audio/mp4',
          bitrateKbps: 128,
          cpn: 'c1',
        ),
      ];
      StreamExtractor.attachPersistentCache(store);

      final hit = await StreamExtractor.extractAudioCandidates('cached_vid');
      expect(hit.length, 1);
      expect(hit.first.cpn, 'c1');

      await StreamExtractor.invalidateCache('cached_vid');
      expect(store.invalidateCount, 1);
      expect(store.entries.containsKey('cached_vid'), isFalse);
    });
  });

  group('PlayerController speed optimizations', () {
    test('caps candidates to 3 and retries once with forceRefresh on stale failure',
        () async {
      final handler = _RecordingAudioHandler();
      var forceRefreshCalls = 0;
      final controller = PlayerController(
        api: _FakeApiService(),
        audioHandler: handler,
        library: LibraryController(),
        resolveLocalAudioPath: (_) async => null,
        extractAudioCandidates: (videoId, {bool forceRefresh = false}) async {
          if (forceRefresh) {
            forceRefreshCalls++;
            return const [
              AudioCandidate(
                url: 'https://stale/1',
                mimeType: 'audio/mp4',
                bitrateKbps: 128,
              ),
              AudioCandidate(
                url: 'https://fresh/ok',
                mimeType: 'audio/webm',
                bitrateKbps: 160,
              ),
            ];
          }
          return const [
            AudioCandidate(url: 'https://stale/1', mimeType: 'audio/mp4', bitrateKbps: 128),
            AudioCandidate(url: 'https://stale/2', mimeType: 'audio/webm', bitrateKbps: 160),
            AudioCandidate(url: 'https://stale/3', mimeType: 'video/mp4', bitrateKbps: 500),
            AudioCandidate(url: 'https://stale/4_ignored', mimeType: 'audio/mp4', bitrateKbps: 48),
          ];
        },
      );
      addTearDown(() async {
        controller.dispose();
        await handler.dispose();
      });

      handler.onLoadError = (_, url) {
        if (url.startsWith('https://stale/')) {
          return Exception('HTTP 403 Forbidden');
        }
        return null;
      };

      await controller.selectTrack(_track('v403'));

      expect(forceRefreshCalls, 1);
      // 3 kandidat di pass pertama + 1 kandidat baru di pass refresh (https://stale/1 tidak diulang).
      expect(
        handler.loadAttempts.map((e) => e.streamUrl).toList(),
        [
          'https://stale/1',
          'https://stale/2',
          'https://stale/3',
          'https://fresh/ok',
        ],
      );
      expect(controller.state.errorMessage, isNull);
      expect(controller.state.isPlaying, isTrue);
    });

    test('does NOT forceRefresh on PlayStartException', () async {
      final handler = _RecordingAudioHandler();
      var forceRefreshCalls = 0;
      final controller = PlayerController(
        api: _FakeApiService(),
        audioHandler: handler,
        library: LibraryController(),
        resolveLocalAudioPath: (_) async => null,
        extractAudioCandidates: (videoId, {bool forceRefresh = false}) async {
          if (forceRefresh) forceRefreshCalls++;
          return const [
            AudioCandidate(url: 'https://ok/1', mimeType: 'audio/mp4', bitrateKbps: 128),
            AudioCandidate(url: 'https://ok/2', mimeType: 'audio/webm', bitrateKbps: 160),
          ];
        },
      );
      addTearDown(() async {
        controller.dispose();
        await handler.dispose();
      });

      handler.onLoadError = (_, __) => const PlayStartException('Focus denied');

      await controller.selectTrack(_track('vfocus'));

      expect(forceRefreshCalls, 0);
      expect(handler.loadAttempts.length, 1);
      expect(controller.state.errorMessage, contains('Focus denied'));
    });

    test('prefetches 2 upcoming tracks sequentially, pre-resolves Spotify, and respects dataSaverPrebuffer',
        () async {
      final handler = _RecordingAudioHandler();
      final api = _FakeApiService(
        onResolveTrack: (track) async => _track(
          'yt_from_${track.spotifyId}',
          title: track.title,
          spotifyId: track.spotifyId,
        ),
      );
      final controller = PlayerController(
        api: api,
        audioHandler: handler,
        library: LibraryController(),
        resolveLocalAudioPath: (_) async => null,
        extractAudioCandidates: (videoId, {bool forceRefresh = false}) async => [
          AudioCandidate(
            url: 'https://stream/$videoId.m4a',
            mimeType: 'audio/mp4',
            bitrateKbps: 128,
          ),
        ],
      );
      addTearDown(() async {
        controller.dispose();
        await handler.dispose();
      });

      final queue = [
        _track('t0'),
        _track('', title: 'Spotify Track 1', spotifyId: 'sp1'),
        _track('t2'),
        _track('t3'),
      ];
      await controller.selectTrack(queue.first, customQueue: queue);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(
        handler.prebufferCalls.map((c) => c.videoId).toList(),
        ['yt_from_sp1', 't2'],
      );
      expect(controller.state.queue[1].videoId, 'yt_from_sp1');

      // playNextInQueue segera prebuffer lagu baru yang disisipkan.
      handler.prebufferCalls.clear();
      await controller.playNextInQueue(_track('inserted_next'));
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(
        handler.prebufferCalls.map((c) => c.videoId).toList(),
        ['inserted_next', 'yt_from_sp1'],
      );
      expect(handler.retainCalls.last, {'inserted_next', 'yt_from_sp1'});

      // Aktifkan dataSaverPrebuffer -> cukup 1 lagu ke depan.
      handler.prebufferCalls.clear();
      controller.setDataSaverPrebuffer(true);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(
        handler.prebufferCalls.map((c) => c.videoId).toList(),
        ['inserted_next'],
      );
      expect(handler.retainCalls.last, {'inserted_next'});
    });
  });
}
