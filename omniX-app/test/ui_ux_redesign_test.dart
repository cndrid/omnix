import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:omnix_app/data/local_db.dart';
import 'package:omnix_app/models/track_model.dart';
import 'package:omnix_app/providers/app_providers.dart';
import 'package:omnix_app/providers/data_providers.dart';
import 'package:omnix_app/services/api_service.dart';
import 'package:omnix_app/services/audio_handler_service.dart';
import 'package:omnix_app/services/explore_cache_service.dart';
import 'package:omnix_app/services/skip_service.dart';
import 'package:omnix_app/services/stream_extractor.dart';
import 'package:omnix_app/theme/omnix_theme.dart';
import 'package:omnix_app/views/explore_view.dart';
import 'package:omnix_app/views/fullscreen_player_view.dart';
import 'package:omnix_app/views/widgets/liquid_glass_box.dart';
import 'package:omnix_app/views/widgets/omnix_ambient_backdrop.dart';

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
  Future<void> loadAndPlay({
    required TrackModel track,
    required String streamUrl,
    String? localFilePath,
    Duration? startPosition,
    List<SkipSegment>? skipSegments,
    bool isRecoveryAttempt = false,
  }) async {
    mediaItem.add(OmniXAudioHandler.mediaItemForTrack(track));
    await _player.play();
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
  Future<void> dispose() async {
    await _player.dispose();
    await playbackState.close();
    await mediaItem.close();
    await queue.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoopExploreCacheService extends ExploreCacheService {
  const _NoopExploreCacheService();

  @override
  Future<ExploreDataModel?> readCached() async => null;

  @override
  Future<void> writeCache(ExploreDataModel data) async {}
}

class _FakeApiService extends OmniXApiService {
  @override
  Future<List<TrackModel>> getRadio(String videoId, {int limit = 20}) async =>
      const [];

  @override
  Future<SpotifyArtist?> getArtistProfile(String artistName) async {
    return SpotifyArtist(
      id: 'sp_art_1',
      name: artistName,
      genres: const ['indonesian pop'],
      followers: 1200000,
    );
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
      title: preferredTitle ?? 'Hati-Hati di Jalan',
      lengthSeconds: 242,
      audioMimeType: 'audio/mp4',
      audioBitrateKbps: 128,
      hasSyncedLyrics: true,
      syncedLyrics: const [
        LyricLineModel(timeSeconds: 0, text: 'Perjalanan membawamu'),
        LyricLineModel(timeSeconds: 10, text: 'Bertemu denganku'),
        LyricLineModel(timeSeconds: 20, text: 'Sepertimu yang kucari'),
        LyricLineModel(timeSeconds: 30, text: 'Konon aku juga seperti yang kaucari'),
      ],
      credits: const SongCreditsModel(
        writers: ['Tulus', 'Ari Renaldi'],
        producers: ['Ari Renaldi'],
        label: 'TulusCompany',
        releaseYear: '2022',
        artistBio: 'Penyanyi-penulis lagu Indonesia.',
      ),
    );
  }

  @override
  Future<List<SkipSegment>> getSkipSegments(String videoId) async => const [];
}

void main() {
  testWidgets(
      'LiquidGlassBox and OmniXAmbientBackdrop render zero BackdropFilter widgets',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: OmniXTheme.dark(),
          home: const OmniXAmbientBackdrop(
            child: Scaffold(
              body: Center(
                child: LiquidGlassBox(
                  tier: GlassTier.glass2,
                  borderRadius: 20,
                  padding: EdgeInsets.all(16),
                  child: Text('Solid UI'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.text('Solid UI'), findsOneWidget);
  });

  test('ArtistModel preserves imageUrl in JSON roundtrip and handles omission',
      () {
    const withImage = ArtistModel(
      name: 'Tulus',
      id: 'sp_1',
      imageUrl: 'https://i.scdn.co/image/artist123',
    );
    final json = withImage.toJson();
    expect(json['image_url'], 'https://i.scdn.co/image/artist123');

    final decoded = ArtistModel.fromJson(json);
    expect(decoded.name, 'Tulus');
    expect(decoded.id, 'sp_1');
    expect(decoded.imageUrl, 'https://i.scdn.co/image/artist123');

    final legacy = ArtistModel.fromJson(const {'name': 'Hindia'});
    expect(legacy.name, 'Hindia');
    expect(legacy.imageUrl, isNull);
  });

  testWidgets(
      'FullscreenPlayerView shows clean hero, minimized Lyrics without Tersinkron, and vertical scroll sections',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final db = AppDatabase.memory();
    final handler = _StubAudioHandler();
    final api = _FakeApiService();
    final controller = PlayerController(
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

    addTearDown(() async {
      await handler.dispose();
      await db.close();
    });

    const tracks = [
      TrackModel(
        videoId: 'v1',
        title: 'Hati-Hati di Jalan',
        artists: [ArtistModel(name: 'Tulus')],
        album: AlbumModel(name: 'Manusia'),
        duration: '04:02',
        durationSeconds: 242,
      ),
      TrackModel(
        videoId: 'v2',
        title: 'Bertaut',
        artists: [ArtistModel(name: 'Nadin Amizah')],
        duration: '05:16',
        durationSeconds: 316,
      ),
    ];

    await controller.selectTrack(tracks.first, customQueue: tracks);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          apiServiceProvider.overrideWithValue(api),
          audioHandlerProvider.overrideWithValue(handler),
          playerControllerProvider.overrideWith((_) => controller),
        ],
        child: MaterialApp(
          theme: OmniXTheme.dark(),
          home: const FullscreenPlayerView(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // Tidak ada kata "Tersinkron" maupun tab dock ANTREAN/TERKAIT.
    expect(find.textContaining('Tersinkron'), findsNothing);
    expect(find.text('ANTREAN'), findsNothing);
    expect(find.text('TERKAIT'), findsNothing);

    // Lirik awal minimize: tombol maximize ikon saja muncul.
    expect(find.text('Lyrics'), findsOneWidget);
    expect(find.byIcon(Icons.open_in_full_rounded), findsOneWidget);
    expect(find.byIcon(Icons.close_fullscreen_rounded), findsNothing);
    expect(find.text('Konon aku juga seperti yang kaucari'), findsNothing);

    // Ketuk tombol maximize -> lirik penuh tampil, ikon berubah jadi minimize.
    await tester.ensureVisible(find.byIcon(Icons.open_in_full_rounded));
    await tester.tap(find.byIcon(Icons.open_in_full_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byIcon(Icons.close_fullscreen_rounded), findsOneWidget);
    expect(find.text('Konon aku juga seperti yang kaucari'), findsOneWidget);

    // Scroll ke bawah -> About the artist, Up Next, Credits muncul.
    await tester.ensureVisible(find.text('About the artist'));
    await tester.pump();
    expect(find.text('About the artist'), findsOneWidget);

    await tester.ensureVisible(find.text('Up Next'));
    await tester.pump();
    expect(find.text('Up Next'), findsOneWidget);
    expect(find.text('Bertaut'), findsOneWidget);

    await tester.ensureVisible(find.text('Credits'));
    await tester.pump();
    expect(find.text('Credits'), findsOneWidget);
    expect(find.text('TulusCompany (2022)'), findsOneWidget);

    // Unmount ProviderScope cleanly before addTearDown disposes handler & db.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('ExploreView displays Trending Saat Ini horizontal cards',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          exploreCacheServiceProvider
              .overrideWithValue(const _NoopExploreCacheService()),
          exploreDataProvider.overrideWith((ref) async {
            return const ExploreDataModel(
              sections: [
                ExploreSectionModel(
                  title: 'Trending Indonesia',
                  items: [
                    TrackModel(
                      videoId: 'v1',
                      title: 'Hati-Hati di Jalan',
                      artists: [ArtistModel(name: 'Tulus')],
                      duration: '04:02',
                      durationSeconds: 242,
                    ),
                    TrackModel(
                      videoId: 'v2',
                      title: 'Komang',
                      artists: [ArtistModel(name: 'Raim Laode')],
                      duration: '03:42',
                      durationSeconds: 222,
                    ),
                  ],
                ),
              ],
              topArtists: [
                ArtistModel(name: 'Tulus'),
              ],
            );
          }),
        ],
        child: MaterialApp(
          theme: OmniXTheme.dark(),
          home: const Scaffold(
            body: ExploreView(bottomSafePadding: 100),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Trending Saat Ini'), findsOneWidget);
    expect(find.text('#1 Trending'), findsOneWidget);
    expect(find.text('#2 Trending'), findsOneWidget);
    expect(find.text('Komang'), findsWidgets);
  });

  testWidgets(
      'FullscreenPlayerView adapts vinyl-to-controls spacing across phone and tablet heights',
      (tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final viewSizes = <Size>[
      const Size(360, 640),
      const Size(412, 915),
      const Size(768, 1024),
    ];

    for (final size in viewSizes) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      final db = AppDatabase.memory();
      final handler = _StubAudioHandler();
      final api = _FakeApiService();
      final controller = PlayerController(
        api: api,
        audioHandler: handler,
        library: LibraryController(),
        resolveLocalAudioPath: (_) async => null,
        extractAudioCandidates: (videoId, {bool forceRefresh = false}) async =>
            [
          AudioCandidate(
            url: 'https://example.com/$videoId.m4a',
            mimeType: 'audio/mp4',
            bitrateKbps: 128,
          ),
        ],
      );

      const track = TrackModel(
        videoId: 'v1',
        title: 'Teh Hijau',
        artists: [ArtistModel(name: 'Tulus')],
        album: AlbumModel(name: 'Gajah'),
        duration: '04:00',
        durationSeconds: 240,
      );

      await controller.selectTrack(track, customQueue: const [track]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            apiServiceProvider.overrideWithValue(api),
            audioHandlerProvider.overrideWithValue(handler),
            playerControllerProvider.overrideWith((_) => controller),
          ],
          child: MaterialApp(
            theme: OmniXTheme.dark(),
            home: const FullscreenPlayerView(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final vinylBottom = tester
          .getBottomLeft(find.byKey(const ValueKey('fullscreen_vinyl_ring')))
          .dy;
      final headerTop = tester
          .getTopLeft(find.byKey(const ValueKey('fullscreen_track_header')))
          .dy;
      final gap = headerTop - vinylBottom;

      expect(
        gap,
        greaterThanOrEqualTo(20.0),
        reason: 'Jarak terlalu sempit pada ukuran $size (gap=$gap)',
      );
      expect(
        gap,
        lessThanOrEqualTo(44.5),
        reason: 'Jarak terlalu jauh pada ukuran $size (gap=$gap)',
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await handler.dispose();
      await db.close();
    }
  });
}
