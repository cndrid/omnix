import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:omnix_app/models/track_model.dart';
import 'package:omnix_app/providers/app_providers.dart';
import 'package:omnix_app/services/api_service.dart';
import 'package:omnix_app/services/audio_handler_service.dart';
import 'package:omnix_app/services/explore_cache_service.dart';
import 'package:omnix_app/services/skip_service.dart';
import 'package:omnix_app/services/stream_extractor.dart';

class _StubAudioPlayer implements AudioPlayer {
  final StreamController<bool> playingCtrl = StreamController<bool>.broadcast();
  final StreamController<Duration> positionCtrl =
      StreamController<Duration>.broadcast();
  final StreamController<Duration?> durationCtrl =
      StreamController<Duration?>.broadcast();
  final StreamController<PlayerState> playerStateCtrl =
      StreamController<PlayerState>.broadcast();

  bool _playing = false;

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
  Duration get position => Duration.zero;

  @override
  Future<void> play() async {
    _playing = true;
    playingCtrl.add(true);
  }

  @override
  Future<void> pause() async {
    _playing = false;
    playingCtrl.add(false);
  }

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

class _StubAudioHandler implements OmniXAudioHandler {
  final _StubAudioPlayer _player = _StubAudioPlayer();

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
  Future<void> setLoopMode(LoopMode mode) async {}

  @override
  Future<void> prebufferTrack({
    required String videoId,
    required String streamUrl,
    String? localFilePath,
  }) async {}

  @override
  Future<void> retainPrebufferedIds(Set<String> keepIds) async {}

  @override
  Future<void> clearPrebufferedTracks() async {}

  @override
  Future<void> setQueueItems(
    List<OmniXMediaItem> items, {
    int currentIndex = 0,
  }) async {
    queue.add(items);
  }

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

class _StubApiService extends OmniXApiService {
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
    return SongDetailModel(videoId: videoId, title: 'Stub', lengthSeconds: 180);
  }

  @override
  Future<List<SkipSegment>> getSkipSegments(String videoId) async => const [];
}

void main() {
  test('PlayerViewState.showPlaySpinner hides spinner as soon as playing=true',
      () {
    const bufferingIdle = PlayerViewState(
      isPlaying: false,
      isLoadingTrack: false,
      processingState: ProcessingState.buffering,
    );
    expect(bufferingIdle.showPlaySpinner, isTrue);

    const bufferingWhilePlaying = PlayerViewState(
      isPlaying: true,
      isLoadingTrack: true,
      processingState: ProcessingState.buffering,
    );
    expect(bufferingWhilePlaying.showPlaySpinner, isFalse);

    const readyPaused = PlayerViewState(
      isPlaying: false,
      isLoadingTrack: false,
      processingState: ProcessingState.ready,
    );
    expect(readyPaused.showPlaySpinner, isFalse);

    const manualLoadingNotPlaying = PlayerViewState(
      isPlaying: false,
      isLoadingTrack: true,
      processingState: ProcessingState.ready,
    );
    expect(manualLoadingNotPlaying.showPlaySpinner, isTrue);
  });

  test('PlayerController clears isLoadingTrack when player starts playing',
      () async {
    final handler = _StubAudioHandler();
    final ctrl = PlayerController(
      api: _StubApiService(),
      audioHandler: handler,
      library: LibraryController(),
      resolveLocalAudioPath: (_) async => null,
      extractAudioCandidates: (_, {bool forceRefresh = false}) async =>
          const <AudioCandidate>[],
    );
    addTearDown(() async {
      ctrl.dispose();
      await handler.dispose();
    });

    handler._player.playerStateCtrl.add(
      PlayerState(true, ProcessingState.buffering),
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(ctrl.state.isPlaying, isTrue);
    expect(ctrl.state.processingState, ProcessingState.buffering);
    expect(ctrl.state.isLoadingTrack, isFalse);
    expect(ctrl.state.showPlaySpinner, isFalse);
  });

  test('ExploreDataModel JSON roundtrip and stale-while-revalidate cache',
      () async {
    final tmpDir = await Directory.systemTemp.createTemp('omnix_explore_cache_');
    addTearDown(() => tmpDir.delete(recursive: true));
    final cacheFile = File('${tmpDir.path}/cache.json');
    final cacheService = ExploreCacheService(fileResolver: () async => cacheFile);

    const cachedModel = ExploreDataModel(
      sections: [
        ExploreSectionModel(
          title: 'Trending',
          category: 'music',
          items: [
            TrackModel(
              videoId: 'v_cached',
              title: 'Lagu Cache',
              artists: [ArtistModel(name: 'Artis Cache')],
              durationSeconds: 200,
            ),
          ],
        ),
      ],
      trendingTags: ['#PopIndo'],
      topArtists: [ArtistModel(name: 'Artis Cache')],
    );
    await cacheService.writeCache(cachedModel);

    final readBack = await cacheService.readCached();
    expect(readBack, isNotNull);
    expect(readBack!.sections.first.items.first.videoId, 'v_cached');

    final freshCompleter = Completer<ExploreDataModel>();
    final feedCtrl = ExploreFeedController(
      cacheService: cacheService,
      fetchFresh: () => freshCompleter.future,
    );
    addTearDown(feedCtrl.dispose);

    // Cache lokal langsung muncul sebelum fetch jaringan selesai.
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(feedCtrl.state.hasValue, isTrue);
    expect(feedCtrl.state.value!.sections.first.items.first.title, 'Lagu Cache');

    const freshModel = ExploreDataModel(
      sections: [
        ExploreSectionModel(
          title: 'Fresh Section',
          category: 'music',
          items: [
            TrackModel(
              videoId: 'v_fresh',
              title: 'Lagu Terbaru',
              artists: [ArtistModel(name: 'Artis Baru')],
              durationSeconds: 215,
            ),
          ],
        ),
      ],
    );
    freshCompleter.complete(freshModel);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(feedCtrl.state.value!.sections.first.items.first.videoId, 'v_fresh');
    final updatedCache = await cacheService.readCached();
    expect(updatedCache!.sections.first.items.first.videoId, 'v_fresh');
  });

  test('ExploreFeedController keeps stale cache on network error', () async {
    final tmpDir = await Directory.systemTemp.createTemp('omnix_explore_err_');
    addTearDown(() => tmpDir.delete(recursive: true));
    final cacheService = ExploreCacheService(
      fileResolver: () async => File('${tmpDir.path}/cache.json'),
    );
    await cacheService.writeCache(
      const ExploreDataModel(
        sections: [
          ExploreSectionModel(
            title: 'Cached',
            items: [TrackModel(videoId: 'v1', title: 'Tetap Ada')],
          ),
        ],
      ),
    );

    final feedCtrl = ExploreFeedController(
      cacheService: cacheService,
      fetchFresh: () async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        throw Exception('Offline');
      },
    );
    addTearDown(feedCtrl.dispose);

    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(feedCtrl.state.hasValue, isTrue);
    expect(feedCtrl.state.value!.sections.first.items.first.title, 'Tetap Ada');
  });

  test('OmniXPlaybackState & OmniXMediaItem hold sync speed and duration', () {
    const state = OmniXPlaybackState(
      playing: true,
      processingState: OmniXProcessingState.ready,
      updatePosition: Duration(seconds: 42),
      bufferedPosition: Duration(seconds: 120),
      speed: 1.25,
      queueIndex: 2,
    );
    expect(state.updatePosition, const Duration(seconds: 42));
    expect(state.bufferedPosition, const Duration(seconds: 120));
    expect(state.speed, 1.25);
    expect(state.queueIndex, 2);

    const item = OmniXMediaItem(id: 'abc', title: 'Lagu');
    final synced = item.copyWith(duration: const Duration(seconds: 245));
    expect(synced.duration, const Duration(seconds: 245));
    expect(synced.id, 'abc');
  });
}
