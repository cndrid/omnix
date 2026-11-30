import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:omnix_app/models/track_model.dart';
import 'package:omnix_app/providers/app_providers.dart';
import 'package:omnix_app/services/api_service.dart';
import 'package:omnix_app/services/audio_handler_service.dart';
import 'package:omnix_app/services/skip_service.dart';
import 'package:omnix_app/services/stream_extractor.dart';

TrackModel _track(String id, {String? title}) {
  return TrackModel(
    videoId: id,
    title: title ?? 'Track $id',
    artists: [ArtistModel(name: 'Artist $id')],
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

class _FakeAudioHandler implements OmniXAudioHandler {
  final _FakeAudioPlayer fakePlayer = _FakeAudioPlayer();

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

  final List<TrackModel> loadedTracks = [];
  int setQueueCallCount = 0;

  @override
  AudioPlayer get player => fakePlayer;

  @override
  Stream<bool> get playingStream => fakePlayer.playingStream;

  @override
  Stream<Duration> get positionStream => fakePlayer.positionStream;

  @override
  Stream<Duration?> get durationStream => fakePlayer.durationStream;

  @override
  Stream<PlayerState> get playerStateStream => fakePlayer.playerStateStream;

  @override
  bool get isPlaying => fakePlayer.playing;

  @override
  Duration get position => fakePlayer.position;

  @override
  Future<void> setLoopMode(LoopMode mode) => fakePlayer.setLoopMode(mode);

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
  Future<void> loadAndPlay({
    required TrackModel track,
    required String streamUrl,
    String? localFilePath,
    Duration? startPosition,
    List<SkipSegment>? skipSegments,
    bool isRecoveryAttempt = false,
  }) async {
    loadedTracks.add(track);
    mediaItem.add(OmniXAudioHandler.mediaItemForTrack(track));
    await fakePlayer.play();
  }

  @override
  Future<void> setQueueItems(
    List<OmniXMediaItem> items, {
    int currentIndex = 0,
  }) async {
    setQueueCallCount++;
    queue.add(items);
    playbackState.add(
      OmniXPlaybackState(
        playing: fakePlayer.playing,
        processingState: OmniXProcessingState.ready,
        queueIndex: items.isEmpty ? 0 : currentIndex.clamp(0, items.length - 1),
      ),
    );
  }

  @override
  void updateSkipSegments(List<SkipSegment> segments) {}

  @override
  Future<void> pause() => fakePlayer.pause();

  @override
  Future<void> play() => fakePlayer.play();

  @override
  Future<void> seek(Duration position) => fakePlayer.seek(position);

  @override
  Future<void> setSpeed(double speed) => fakePlayer.setSpeed(speed);

  @override
  Future<void> skipToNext() async {
    onSkipNext?.call();
  }

  @override
  Future<void> skipToPrevious() async {
    onSkipPrevious?.call();
  }

  @override
  Future<void> dispose() async {
    await fakePlayer.dispose();
    await playbackState.close();
    await mediaItem.close();
    await queue.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeApiService extends OmniXApiService {
  final Future<List<TrackModel>> Function(String videoId) onGetRadio;

  _FakeApiService({required this.onGetRadio});

  @override
  Future<List<TrackModel>> getRadio(String videoId, {int limit = 20}) {
    return onGetRadio(videoId);
  }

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
      artists: [ArtistModel(name: preferredArtist ?? 'Artist $videoId')],
      lengthSeconds: 180,
      relatedTracks: const [],
    );
  }

  @override
  Future<List<SkipSegment>> getSkipSegments(String videoId) async => const [];
}

PlayerController _createController({
  required _FakeApiService api,
  required _FakeAudioHandler handler,
}) {
  return PlayerController(
    api: api,
    audioHandler: handler,
    library: LibraryController(),
    resolveLocalAudioPath: (_) async => null,
    extractAudioCandidates: (videoId, {bool forceRefresh = false}) async => [
      AudioCandidate(
        url: 'https://example.com/$videoId.m4a',
        mimeType: 'audio/mp4',
        bitrateKbps: 128,
      ),
    ],
  );
}

void main() {
  test(
    'Single-track seed starts zero-latency, deduplicates seed, and syncs handler queue',
    () async {
      final radioCompleter = Completer<List<TrackModel>>();
      final radioCalls = <String>[];
      final handler = _FakeAudioHandler();
      final api = _FakeApiService(
        onGetRadio: (vid) {
          radioCalls.add(vid);
          return radioCompleter.future;
        },
      );
      final controller = _createController(api: api, handler: handler);
      addTearDown(() async {
        controller.dispose();
        await handler.dispose();
      });

      await controller.selectTrack(_track('seed1'));

      // Pemutaran langsung berjalan dengan queue hanya [seed1] sebelum fetch radio selesai.
      expect(handler.loadedTracks.map((t) => t.videoId), ['seed1']);
      expect(controller.state.queue.map((t) => t.videoId), ['seed1']);
      expect(radioCalls, ['seed1']);

      radioCompleter.complete([
        _track('seed1'), // duplikat seed harus difilter
        _track('rad1'),
        _track('rad2'),
        _track('rad1'), // duplikat intra-radio harus difilter
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(
        controller.state.queue.map((t) => t.videoId).toList(),
        ['seed1', 'rad1', 'rad2'],
      );
      expect(
        handler.queue.value.map((m) => m.id).toList(),
        ['seed1', 'rad1', 'rad2'],
      );
    },
  );

  test(
    'Rapid track switch cancels stale in-flight RDAMVM radio response',
    () async {
      final completerA = Completer<List<TrackModel>>();
      final completerB = Completer<List<TrackModel>>();
      final handler = _FakeAudioHandler();
      final api = _FakeApiService(
        onGetRadio: (vid) {
          if (vid == 'trackA') return completerA.future;
          return completerB.future;
        },
      );
      final controller = _createController(api: api, handler: handler);
      addTearDown(() async {
        controller.dispose();
        await handler.dispose();
      });

      await controller.selectTrack(_track('trackA'));
      await controller.selectTrack(_track('trackB'));

      // Respons terlambat dari trackA harus diabaikan.
      completerA.complete([_track('stale1'), _track('stale2')]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(controller.state.queue.map((t) => t.videoId), ['trackB']);

      completerB.complete([_track('freshB1'), _track('freshB2')]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(
        controller.state.queue.map((t) => t.videoId).toList(),
        ['trackB', 'freshB1', 'freshB2'],
      );
    },
  );

  test(
    'Manual addToQueue and playNextInQueue stay ahead of background RDAMVM tracks',
    () async {
      final radioCompleter = Completer<List<TrackModel>>();
      final handler = _FakeAudioHandler();
      final api = _FakeApiService(onGetRadio: (_) => radioCompleter.future);
      final controller = _createController(api: api, handler: handler);
      addTearDown(() async {
        controller.dispose();
        await handler.dispose();
      });

      await controller.selectTrack(_track('seed'));
      await controller.addToQueue(_track('manualEnd'));
      await controller.playNextInQueue(_track('manualNext'));

      expect(
        controller.state.queue.map((t) => t.videoId).toList(),
        ['seed', 'manualNext', 'manualEnd'],
      );

      radioCompleter.complete([
        _track('manualNext'), // sudah ada di antrean manual -> tidak duplikat
        _track('radio1'),
        _track('radio2'),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(
        controller.state.queue.map((t) => t.videoId).toList(),
        ['seed', 'manualNext', 'manualEnd', 'radio1', 'radio2'],
      );
    },
  );

  test(
    'Collection queue preserves order and autoplays RDAMVM at end when enabled',
    () async {
      final radioCalls = <String>[];
      final handler = _FakeAudioHandler();
      final api = _FakeApiService(
        onGetRadio: (vid) async {
          radioCalls.add(vid);
          return [_track('auto1'), _track('auto2')];
        },
      );
      final controller = _createController(api: api, handler: handler);
      addTearDown(() async {
        controller.dispose();
        await handler.dispose();
      });

      final albumTracks = [_track('col1'), _track('col2')];
      await controller.selectTrack(albumTracks.first, customQueue: albumTracks);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Konteks koleksi tidak memicu radio saat start.
      expect(radioCalls, isEmpty);
      expect(
        controller.state.queue.map((t) => t.videoId).toList(),
        ['col1', 'col2'],
      );

      // Lanjut ke lagu terakhir koleksi.
      await controller.skipNext();
      expect(controller.state.currentTrack?.videoId, 'col2');
      expect(controller.state.currentIndex, 1);

      // Lagu terakhir selesai -> Autoplay aktif memicu RDAMVM dari col2.
      handler.fakePlayer.playerStateCtrl.add(
        PlayerState(false, ProcessingState.completed),
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(radioCalls, ['col2']);
      expect(controller.state.currentTrack?.videoId, 'auto1');
      expect(
        controller.state.queue.map((t) => t.videoId).toList(),
        ['col1', 'col2', 'auto1', 'auto2'],
      );

      // Matikan Autoplay -> akhir antrean tidak lagi memanggil getRadio.
      controller.setAutoplayEnabled(false);
      await controller.skipNext(); // auto2 (indeks terakhir)
      expect(controller.state.currentTrack?.videoId, 'auto2');
      await controller.skipNext();
      expect(radioCalls.length, 1);
      expect(controller.state.currentTrack?.videoId, 'auto2');
    },
  );
}
