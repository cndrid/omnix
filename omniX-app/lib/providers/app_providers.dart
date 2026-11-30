import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import '../data/liked_songs_repository.dart';
import '../data/play_history_repository.dart';
import '../models/track_model.dart';
import '../services/api_service.dart';
import '../services/audio_handler_service.dart';
import '../services/explore_cache_service.dart';
import '../services/offline_download_service.dart';
import '../services/skip_service.dart';
import '../services/stream_extractor.dart';
import 'data_providers.dart';

enum AppTab { beranda, cari, koleksi, profil }

enum LibrarySortMode { recentPlayed, recentAdded, alphabetical }

final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.dark);

final reducedTransparencyProvider = StateProvider<bool>((ref) => false);

final activeTabProvider = StateProvider<AppTab>((ref) => AppTab.beranda);

final railCollapsedProvider = StateProvider<bool>((ref) => false);

final homeCategoryFilterProvider = StateProvider<String>((ref) => 'Semua');

final backendBaseUrlProvider =
    StateProvider<String>((ref) => 'http://127.0.0.1:8000');

final apiServiceProvider = Provider<OmniXApiService>((ref) {
  final baseUrl = ref.watch(backendBaseUrlProvider);
  final service = OmniXApiService(baseUrl: baseUrl);
  ref.onDispose(service.dispose);
  return service;
});

// Instance handler dibuat di main.dart (Media3Bridge.init) dan
// disuntikkan lewat ProviderScope override, supaya handler yang dipakai
// UI sama dengan yang terdaftar di media session. Buat instance baru
// di sini hanya kalau aplikasi dijalankan tanpa melewati main.dart.
final audioHandlerProvider = Provider<OmniXAudioHandler>((ref) {
  final handler = OmniXAudioHandler();
  ref.onDispose(handler.dispose);
  return handler;
});

final offlineDownloadServiceProvider = Provider<OfflineDownloadService>((ref) {
  return OfflineDownloadService();
});

final exploreDataProvider = FutureProvider<ExploreDataModel>((ref) async {
  final api = ref.watch(apiServiceProvider);
  return api.getExploreData();
});

final exploreCacheServiceProvider = Provider<ExploreCacheService>((ref) {
  return const ExploreCacheService();
});

/// Controller Beranda dengan pola *stale-while-revalidate*:
/// membaca cache lokal instan sambil mengambil data terbaru di latar belakang.
class ExploreFeedController
    extends StateNotifier<AsyncValue<ExploreDataModel>> {
  final Future<ExploreDataModel> Function() _fetchFresh;
  final Future<ExploreDataModel> Function() _onRefresh;
  final ExploreCacheService _cacheService;
  int _generation = 0;

  ExploreFeedController({
    required Future<ExploreDataModel> Function() fetchFresh,
    Future<ExploreDataModel> Function()? onRefresh,
    ExploreCacheService cacheService = const ExploreCacheService(),
  })  : _fetchFresh = fetchFresh,
        _onRefresh = onRefresh ?? fetchFresh,
        _cacheService = cacheService,
        super(const AsyncValue.loading()) {
    unawaited(_loadInitial());
  }

  Future<void> _loadInitial() async {
    final gen = ++_generation;
    final freshFuture = _fetchFresh();

    final cached = await _cacheService.readCached();
    if (!mounted || gen != _generation) return;
    if (cached != null && cached.sections.isNotEmpty) {
      state = AsyncValue.data(cached);
    }

    try {
      final fresh = await freshFuture;
      if (!mounted || gen != _generation) return;
      state = AsyncValue.data(fresh);
      unawaited(_cacheService.writeCache(fresh));
    } catch (e, st) {
      if (!mounted || gen != _generation) return;
      if (!state.hasValue) {
        state = AsyncValue.error(e, st);
      }
    }
  }

  Future<void> refresh() async {
    final gen = ++_generation;
    if (!state.hasValue) {
      state = const AsyncValue.loading();
    }
    try {
      final fresh = await _onRefresh();
      if (!mounted || gen != _generation) return;
      state = AsyncValue.data(fresh);
      unawaited(_cacheService.writeCache(fresh));
    } catch (e, st) {
      if (!mounted || gen != _generation) return;
      if (!state.hasValue) {
        state = AsyncValue.error(e, st);
      }
    }
  }
}

final exploreFeedProvider = StateNotifierProvider<ExploreFeedController,
    AsyncValue<ExploreDataModel>>((ref) {
  final cache = ref.watch(exploreCacheServiceProvider);
  return ExploreFeedController(
    cacheService: cache,
    fetchFresh: () => ref.read(exploreDataProvider.future),
    onRefresh: () {
      ref.invalidate(exploreDataProvider);
      return ref.read(exploreDataProvider.future);
    },
  );
});

final searchQueryProvider = StateProvider<String>((ref) => '');

final searchFilterProvider = StateProvider<String>((ref) => 'songs');

final searchResultsProvider = FutureProvider<List<TrackModel>>((ref) async {
  final query = ref.watch(searchQueryProvider).trim();
  final filter = ref.watch(searchFilterProvider);
  if (query.isEmpty) {
    return const [];
  }
  final api = ref.watch(apiServiceProvider);
  return api.search(query: query, filter: filter);
});

class AudioEngineSettingsState {
  final String? userDisplayName;
  final String? userBio;
  final String audioQuality;
  final bool gaplessPlayback;
  final double crossfadeSeconds;
  final bool automix;
  final bool volumeNormalization;
  final bool dataSaver;
  final bool privateSession;
  final bool showFriendActivity;
  final bool explicitContentAllowed;
  final bool excludeFromTasteProfile;
  final String activeDeviceName;
  final String equalizerPreset;
  final List<double> eqBands;
  final bool jamSessionActive;
  final String jamCode;
  final List<String> jamParticipants;

  const AudioEngineSettingsState({
    this.userDisplayName,
    this.userBio,
    this.audioQuality = 'Standar',
    this.gaplessPlayback = true,
    this.crossfadeSeconds = 4.0,
    this.automix = true,
    this.volumeNormalization = true,
    this.dataSaver = false,
    this.privateSession = false,
    this.showFriendActivity = true,
    this.explicitContentAllowed = true,
    this.excludeFromTasteProfile = false,
    this.activeDeviceName = 'Perangkat ini',
    this.equalizerPreset = 'Spatial 3D',
    this.eqBands = const [2.5, 1.5, 0.5, 2.0, 3.5],
    this.jamSessionActive = false,
    this.jamCode = 'OMNIX-8824',
    this.jamParticipants = const [],
  });

  bool get hasUserProfile =>
      userDisplayName != null && userDisplayName!.trim().isNotEmpty;

  AudioEngineSettingsState copyWith({
    String? userDisplayName,
    bool clearUser = false,
    String? userBio,
    String? audioQuality,
    bool? gaplessPlayback,
    double? crossfadeSeconds,
    bool? automix,
    bool? volumeNormalization,
    bool? dataSaver,
    bool? privateSession,
    bool? showFriendActivity,
    bool? explicitContentAllowed,
    bool? excludeFromTasteProfile,
    String? activeDeviceName,
    String? equalizerPreset,
    List<double>? eqBands,
    bool? jamSessionActive,
    String? jamCode,
    List<String>? jamParticipants,
  }) {
    return AudioEngineSettingsState(
      userDisplayName:
          clearUser ? null : (userDisplayName ?? this.userDisplayName),
      userBio: clearUser ? null : (userBio ?? this.userBio),
      audioQuality: audioQuality ?? this.audioQuality,
      gaplessPlayback: gaplessPlayback ?? this.gaplessPlayback,
      crossfadeSeconds: crossfadeSeconds ?? this.crossfadeSeconds,
      automix: automix ?? this.automix,
      volumeNormalization: volumeNormalization ?? this.volumeNormalization,
      dataSaver: dataSaver ?? this.dataSaver,
      privateSession: privateSession ?? this.privateSession,
      showFriendActivity: showFriendActivity ?? this.showFriendActivity,
      explicitContentAllowed:
          explicitContentAllowed ?? this.explicitContentAllowed,
      excludeFromTasteProfile:
          excludeFromTasteProfile ?? this.excludeFromTasteProfile,
      activeDeviceName: activeDeviceName ?? this.activeDeviceName,
      equalizerPreset: equalizerPreset ?? this.equalizerPreset,
      eqBands: eqBands ?? this.eqBands,
      jamSessionActive: jamSessionActive ?? this.jamSessionActive,
      jamCode: jamCode ?? this.jamCode,
      jamParticipants: jamParticipants ?? this.jamParticipants,
    );
  }
}

class AudioEngineSettingsController
    extends StateNotifier<AudioEngineSettingsState> {
  AudioEngineSettingsController() : super(const AudioEngineSettingsState());

  void setUserProfile({required String name, String? bio}) {
    state = state.copyWith(
      userDisplayName: name.trim(),
      userBio: bio?.trim(),
    );
  }

  void clearUserProfile() {
    state = state.copyWith(clearUser: true);
  }

  void setQuality(String quality) => state = state.copyWith(audioQuality: quality);

  void toggleGapless(bool val) => state = state.copyWith(gaplessPlayback: val);

  void setCrossfade(double seconds) =>
      state = state.copyWith(crossfadeSeconds: seconds);

  void toggleAutomix(bool val) => state = state.copyWith(automix: val);

  void toggleNormalization(bool val) =>
      state = state.copyWith(volumeNormalization: val);

  void toggleDataSaver(bool val) => state = state.copyWith(dataSaver: val);

  void togglePrivateSession(bool val) =>
      state = state.copyWith(privateSession: val);

  void toggleFriendActivity(bool val) =>
      state = state.copyWith(showFriendActivity: val);

  void toggleExplicitContent(bool val) =>
      state = state.copyWith(explicitContentAllowed: val);

  void toggleExcludeTaste(bool val) =>
      state = state.copyWith(excludeFromTasteProfile: val);

  void selectDevice(String deviceName) =>
      state = state.copyWith(activeDeviceName: deviceName);

  void selectEqPreset(String preset) {
    final bands = switch (preset) {
      'Flat' => [0.0, 0.0, 0.0, 0.0, 0.0],
      'Bass Boost' => [5.0, 3.5, 0.0, 0.5, 1.0],
      'Vocal & Podcast' => [-1.0, 1.0, 4.0, 3.5, 1.0],
      'Acoustic' => [2.0, 1.5, 1.0, 3.0, 2.5],
      _ => [2.5, 1.5, 0.5, 2.0, 3.5],
    };
    state = state.copyWith(equalizerPreset: preset, eqBands: bands);
  }

  void updateEqBand(int index, double gainDb) {
    final updated = List<double>.from(state.eqBands);
    updated[index] = gainDb;
    state = state.copyWith(equalizerPreset: 'Custom', eqBands: updated);
  }

  void toggleJamSession() {
    state = state.copyWith(jamSessionActive: !state.jamSessionActive);
  }
}

final audioEngineProvider = StateNotifierProvider<AudioEngineSettingsController,
    AudioEngineSettingsState>((ref) {
  return AudioEngineSettingsController();
});

class LibraryState {
  final List<TrackModel> likedTracks;
  final List<TrackModel> recentTracks;
  final List<TrackModel> offlineDownloadedTracks;
  final List<UserPlaylistModel> playlists;
  final LibrarySortMode sortMode;
  final String activeCategoryChip;

  const LibraryState({
    this.likedTracks = const [],
    this.recentTracks = const [],
    this.offlineDownloadedTracks = const [],
    this.playlists = const [],
    this.sortMode = LibrarySortMode.recentPlayed,
    this.activeCategoryChip = 'Semua',
  });

  bool isLiked(String videoId) {
    // Guard (24 Nov 2026): videoId kosong bukan kunci like yang valid —
    // semua lagu Spotify yang belum ter-resolve berbagi '', jadi tanpa
    // ini satu baris '' membuat SEMUA lagu yang belum ter-resolve
    // terlihat disukai.
    if (videoId.isEmpty) return false;
    return likedTracks.any((t) => t.videoId == videoId);
  }

  bool isDownloaded(String videoId) {
    return offlineDownloadedTracks.any((t) => t.videoId == videoId);
  }

  double get estimatedOfflineStorageMb {
    return (offlineDownloadedTracks.length * 34.5) +
        (playlists.where((p) => p.isOfflineSynced).length * 128.0);
  }

  LibraryState copyWith({
    List<TrackModel>? likedTracks,
    List<TrackModel>? recentTracks,
    List<TrackModel>? offlineDownloadedTracks,
    List<UserPlaylistModel>? playlists,
    LibrarySortMode? sortMode,
    String? activeCategoryChip,
  }) {
    return LibraryState(
      likedTracks: likedTracks ?? this.likedTracks,
      recentTracks: recentTracks ?? this.recentTracks,
      offlineDownloadedTracks:
          offlineDownloadedTracks ?? this.offlineDownloadedTracks,
      playlists: playlists ?? this.playlists,
      sortMode: sortMode ?? this.sortMode,
      activeCategoryChip: activeCategoryChip ?? this.activeCategoryChip,
    );
  }
}

class LibraryController extends StateNotifier<LibraryState> {
  /// Repository M0 (Worker B). Null bila lapisan data belum bisa dibuat
  /// (mis. Supabase belum di-init) — controller tetap jalan in-memory.
  final LikedSongsRepository? _likedSongsRepository;
  final PlayHistoryRepository? _playHistoryRepository;
  final OfflineDownloadService? _offlineDownloadService;
  final OmniXApiService? _apiService;

  LibraryController({
    LikedSongsRepository? likedSongsRepository,
    PlayHistoryRepository? playHistoryRepository,
    OfflineDownloadService? offlineDownloadService,
    OmniXApiService? apiService,
  })  : _likedSongsRepository = likedSongsRepository,
        _playHistoryRepository = playHistoryRepository,
        _offlineDownloadService = offlineDownloadService,
        _apiService = apiService,
        super(const LibraryState()) {
    unawaited(_loadOfflineDownloads());
  }

  Future<void> _loadOfflineDownloads() async {
    final service = _offlineDownloadService;
    if (service == null) return;
    try {
      final downloaded = await service.loadDownloadedTracks();
      if (downloaded.isNotEmpty) {
        state = state.copyWith(offlineDownloadedTracks: downloaded);
      }
    } catch (_) {}
  }

  void _applyLiked(TrackModel track, bool liked) {
    // Guard (24 Nov 2026): jangan pernah menyimpan baris like dengan
    // videoId kosong (lihat isLiked di atas).
    if (track.videoId.isEmpty) return;
    if (liked) {
      if (state.isLiked(track.videoId)) return;
      state = state.copyWith(
        likedTracks: [track, ...state.likedTracks],
      );
    } else {
      state = state.copyWith(
        likedTracks: state.likedTracks
            .where((t) => t.videoId != track.videoId)
            .toList(),
      );
    }
  }

  /// Toggle like (API kompatibel, kini async + delegasi ke repository).
  ///
  /// Arah toggle ditentukan dari repository bila ada (sumber kebenaran
  /// Drift/Supabase), kalau tidak dari state in-memory. State in-memory
  /// diubah optimistic dulu, lalu repository dipanggil (tamu: Drift saja;
  /// login: Supabase + Drift). Bila sinkron gagal
  /// ([SupabaseSyncException]/[ProfileMissingException]/lainnya), state
  /// in-memory dikembalikan dan `false` dikembalikan supaya pemanggil
  /// (LikeFlow) bisa toast + hati kembali ke state semula.
  Future<bool> toggleLike(TrackModel track) async {
    // Guard (24 Nov 2026): videoId kosong bukan kunci like yang valid.
    // Jalur normal sudah resolve dulu di LikeFlow; kalau sampai sini
    // masih kosong, tolak supaya tidak ada baris '' yang tersimpan.
    if (track.videoId.isEmpty) return false;
    final repo = _likedSongsRepository;
    bool currentlyLiked;
    if (repo != null) {
      try {
        currentlyLiked = await repo.isLiked(track.videoId);
      } catch (_) {
        currentlyLiked = state.isLiked(track.videoId);
      }
    } else {
      currentlyLiked = state.isLiked(track.videoId);
    }
    final targetLiked = !currentlyLiked;
    _applyLiked(track, targetLiked);
    if (repo != null) {
      try {
        await repo.toggleLike(track);
      } catch (_) {
        // Gagal simpan: kembalikan hati ke state semula.
        _applyLiked(track, currentlyLiked);
        return false;
      }
    }
    return true;
  }

  /// Sinkronisasi awal dari repository (dipanggil sekali saat Library
  /// dibuka / setelah login). Gagal dibiarkan diam — state in-memory
  /// tetap dipakai.
  Future<void> syncLikedTracksFromRepository() async {
    final repo = _likedSongsRepository;
    if (repo == null) return;
    try {
      final tracks = await repo.getLikedTracks();
      state = state.copyWith(likedTracks: tracks);
    } catch (_) {
      // Abaikan: tampilan memakai state in-memory yang ada.
    }
  }

  Future<void> toggleOfflineDownload(TrackModel track) async {
    final service = _offlineDownloadService;
    final key = track.videoId.isNotEmpty ? track.videoId : (track.spotifyId ?? '');
    if (key.isEmpty) return;

    final exists = state.isDownloaded(track.videoId);
    if (exists) {
      state = state.copyWith(
        offlineDownloadedTracks: state.offlineDownloadedTracks
            .where((t) => t.videoId != track.videoId)
            .toList(),
      );
      if (service != null && track.videoId.isNotEmpty) {
        unawaited(service.deleteDownload(track.videoId));
      }
      return;
    }

    var target = track;
    if (target.videoId.isEmpty && target.spotifyId != null && _apiService != null) {
      try {
        target = await _apiService.resolveTrackForPlayback(target);
      } catch (_) {
        return;
      }
    }
    if (target.videoId.isEmpty) return;

    state = state.copyWith(
      offlineDownloadedTracks: [
        target,
        ...state.offlineDownloadedTracks
            .where((t) => t.videoId != target.videoId),
      ],
    );

    if (service != null) {
      try {
        await service.downloadTrack(target);
      } catch (_) {
        // Jika unduhan gagal, batalkan status tersimpan offline.
        state = state.copyWith(
          offlineDownloadedTracks: state.offlineDownloadedTracks
              .where((t) => t.videoId != target.videoId)
              .toList(),
        );
      }
    }
  }

  void recordRecent(TrackModel track) {
    final filtered = state.recentTracks
        .where((t) => t.videoId != track.videoId)
        .toList();
    state = state.copyWith(
      recentTracks: [track, ...filtered].take(30).toList(),
    );
    // Riwayat ke repository best-effort: kegagalan tidak boleh mengganggu
    // pemutaran (repository sendiri sudah best-effort untuk Supabase).
    final repo = _playHistoryRepository;
    if (repo != null) {
      unawaited(repo.recordPlay(track).catchError((_) {}));
    }
  }

  void setCategoryChip(String chip) {
    state = state.copyWith(activeCategoryChip: chip);
  }

  void setSortMode(LibrarySortMode mode) {
    state = state.copyWith(sortMode: mode);
  }

  void createPlaylist({
    required String name,
    required String description,
    bool isCollaborative = false,
    bool isPublic = true,
    List<TrackModel> tracks = const [],
  }) {
    final newPl = UserPlaylistModel(
      id: 'pl_${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      description: description,
      isCollaborative: isCollaborative,
      isPublic: isPublic,
      isOfflineSynced: true,
      tracks: tracks,
    );
    state = state.copyWith(playlists: [newPl, ...state.playlists]);
  }

  void addPlaylistModel(UserPlaylistModel playlist) {
    state = state.copyWith(playlists: [playlist, ...state.playlists]);
  }

  void createBlendWithFriend(String friendName, List<TrackModel> seedTracks) {
    final score = 88 + (friendName.length % 11);
    final blendPl = UserPlaylistModel(
      id: 'blend_${DateTime.now().millisecondsSinceEpoch}',
      name: 'Blend Musik: $friendName',
      description:
          'Playlist gabungan otomatis dengan kecocokan selera $score% (Bebas Iklan & Lossless).',
      isCollaborative: true,
      isPinned: true,
      blendMatchScore: score,
      tracks: seedTracks,
    );
    state = state.copyWith(playlists: [blendPl, ...state.playlists]);
  }

  void togglePinPlaylist(String playlistId) {
    state = state.copyWith(
      playlists: [
        for (final pl in state.playlists)
          if (pl.id == playlistId)
            pl.copyWith(isPinned: !pl.isPinned)
          else
            pl,
      ],
    );
  }

  void deletePlaylist(String playlistId) {
    state = state.copyWith(
      playlists: state.playlists.where((p) => p.id != playlistId).toList(),
    );
  }

  void removeTrackFromPlaylist(String playlistId, String videoId) {
    state = state.copyWith(
      playlists: [
        for (final pl in state.playlists)
          if (pl.id == playlistId)
            pl.copyWith(
              tracks: pl.tracks.where((t) => t.videoId != videoId).toList(),
            )
          else
            pl,
      ],
    );
  }
}

final libraryProvider =
    StateNotifierProvider<LibraryController, LibraryState>((ref) {
  LikedSongsRepository? likedRepo;
  PlayHistoryRepository? historyRepo;
  try {
    likedRepo = ref.read(likedSongsRepositoryProvider);
  } catch (_) {
    likedRepo = null;
  }
  try {
    historyRepo = ref.read(playHistoryRepositoryProvider);
  } catch (_) {
    historyRepo = null;
  }
  return LibraryController(
    likedSongsRepository: likedRepo,
    playHistoryRepository: historyRepo,
    offlineDownloadService: ref.read(offlineDownloadServiceProvider),
    apiService: ref.read(apiServiceProvider),
  );
});

class PlayerViewState {
  final TrackModel? currentTrack;
  final SongDetailModel? songDetail;
  final List<TrackModel> queue;
  final int currentIndex;
  final bool isLoadingTrack;
  final ProcessingState processingState;
  final bool isLoadingRadioQueue;
  final bool autoplayEnabled;
  final int manualQueueCount;
  final bool isPlaying;
  final ShuffleMode shuffleMode;
  final LoopMode loopMode;
  final PlaybackMode mode;
  final double playbackSpeed;
  final int? sleepTimerRemainingSeconds;
  final bool sleepStopAtEndOfTrack;
  final String? aiDjBanner;
  final Duration position;
  final Duration duration;
  final String? errorMessage;
  final bool isFullscreenOpen;

  const PlayerViewState({
    this.currentTrack,
    this.songDetail,
    this.queue = const [],
    this.currentIndex = 0,
    this.isLoadingTrack = false,
    this.processingState = ProcessingState.idle,
    this.isLoadingRadioQueue = false,
    this.autoplayEnabled = true,
    this.manualQueueCount = 0,
    this.isPlaying = false,
    this.shuffleMode = ShuffleMode.off,
    this.loopMode = LoopMode.off,
    this.mode = PlaybackMode.song,
    this.playbackSpeed = 1.0,
    this.sleepTimerRemainingSeconds,
    this.sleepStopAtEndOfTrack = false,
    this.aiDjBanner,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.errorMessage,
    this.isFullscreenOpen = false,
  });

  bool get isSleepTimerActive =>
      sleepStopAtEndOfTrack ||
      (sleepTimerRemainingSeconds != null && sleepTimerRemainingSeconds! > 0);

  String? get formattedSleepTimer {
    if (sleepStopAtEndOfTrack) return 'Akhir Lagu';
    final rem = sleepTimerRemainingSeconds;
    if (rem == null || rem <= 0) return null;
    final mins = (rem ~/ 60).toString().padLeft(2, '0');
    final secs = (rem % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  /// Spinner di tombol Play/Pause hanya muncul saat audio belum berputar
  /// DAN pemutar masih loading/buffering; begitu audio mulai berputar
  /// (`isPlaying == true`), ikon langsung berubah menjadi Pause meski sisa
  /// buffer diunduh di latar belakang.
  bool get showPlaySpinner =>
      !isPlaying &&
      (isLoadingTrack ||
          processingState == ProcessingState.loading ||
          processingState == ProcessingState.buffering);

  double get progressFraction {
    final totalMs = duration.inMilliseconds;
    if (totalMs <= 0) return 0.0;
    return (position.inMilliseconds / totalMs).clamp(0.0, 1.0);
  }

  PlayerViewState copyWith({
    TrackModel? currentTrack,
    SongDetailModel? songDetail,
    bool clearSongDetail = false,
    List<TrackModel>? queue,
    int? currentIndex,
    bool? isLoadingTrack,
    ProcessingState? processingState,
    bool? isLoadingRadioQueue,
    bool? autoplayEnabled,
    int? manualQueueCount,
    bool? isPlaying,
    ShuffleMode? shuffleMode,
    LoopMode? loopMode,
    PlaybackMode? mode,
    double? playbackSpeed,
    int? sleepTimerRemainingSeconds,
    bool clearSleepTimer = false,
    bool? sleepStopAtEndOfTrack,
    String? aiDjBanner,
    bool clearAiDjBanner = false,
    Duration? position,
    Duration? duration,
    String? errorMessage,
    bool clearError = false,
    bool? isFullscreenOpen,
  }) {
    return PlayerViewState(
      currentTrack: currentTrack ?? this.currentTrack,
      songDetail: clearSongDetail ? null : (songDetail ?? this.songDetail),
      queue: queue ?? this.queue,
      currentIndex: currentIndex ?? this.currentIndex,
      isLoadingTrack: isLoadingTrack ?? this.isLoadingTrack,
      processingState: processingState ?? this.processingState,
      isLoadingRadioQueue: isLoadingRadioQueue ?? this.isLoadingRadioQueue,
      autoplayEnabled: autoplayEnabled ?? this.autoplayEnabled,
      manualQueueCount: manualQueueCount ?? this.manualQueueCount,
      isPlaying: isPlaying ?? this.isPlaying,
      shuffleMode: shuffleMode ?? this.shuffleMode,
      loopMode: loopMode ?? this.loopMode,
      mode: mode ?? this.mode,
      playbackSpeed: playbackSpeed ?? this.playbackSpeed,
      sleepTimerRemainingSeconds: clearSleepTimer
          ? null
          : (sleepTimerRemainingSeconds ?? this.sleepTimerRemainingSeconds),
      sleepStopAtEndOfTrack: clearSleepTimer
          ? false
          : (sleepStopAtEndOfTrack ?? this.sleepStopAtEndOfTrack),
      aiDjBanner: clearAiDjBanner ? null : (aiDjBanner ?? this.aiDjBanner),
      position: position ?? this.position,
      duration: duration ?? this.duration,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      isFullscreenOpen: isFullscreenOpen ?? this.isFullscreenOpen,
    );
  }
}

class PlayerController extends StateNotifier<PlayerViewState> {
  final OmniXApiService _api;
  final OmniXAudioHandler _audioHandler;
  final LibraryController _library;
  final Future<List<AudioCandidate>> Function(
    String videoId, {
    bool forceRefresh,
  }) _extractAudioCandidates;
  final Future<String?> Function(String videoId) _resolveLocalAudioPath;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  Timer? _sleepTimer;

  /// Generasi selectTrack: naik tiap kali lagu baru dipilih. Dipakai
  /// supaya selectTrack lama (ekstraksi/detail yang masih jalan di
  /// background) tidak menimpa state milik lagu yang baru dipilih.
  int _selectGeneration = 0;

  /// Token pembatalan fetch radio RDAMVM / Autoplay latar belakang.
  int _radioFetchGeneration = 0;
  int _prefetchGeneration = 0;
  bool _isAutoplayFetching = false;
  bool _dataSaverPrebuffer;
  String _lastSyncedQueueSignature = '';

  /// Lagu yang selectTrack-nya sedang berjalan (ekstraksi/pemuatan).
  String? _selectingVideoId;

  bool get dataSaverPrebuffer => _dataSaverPrebuffer;

  void setDataSaverPrebuffer(bool enabled) {
    if (_dataSaverPrebuffer == enabled) return;
    _dataSaverPrebuffer = enabled;
    _prefetchNext();
  }

  void _clearSelecting(String videoId) {
    if (_selectingVideoId == videoId) _selectingVideoId = null;
  }

  static Future<String?> _defaultLocalPathResolver(String videoId) {
    return OfflineDownloadService().getLocalAudioPath(videoId);
  }

  static bool _isSameTrack(TrackModel a, TrackModel b) {
    if (a.videoId.isNotEmpty && b.videoId.isNotEmpty) {
      return a.videoId == b.videoId;
    }
    if (a.spotifyId != null &&
        a.spotifyId!.isNotEmpty &&
        b.spotifyId != null &&
        b.spotifyId!.isNotEmpty) {
      return a.spotifyId == b.spotifyId;
    }
    return a.title.trim().toLowerCase() == b.title.trim().toLowerCase() &&
        a.artistLine.trim().toLowerCase() == b.artistLine.trim().toLowerCase();
  }

  static String _queueSignature(PlayerViewState s) {
    final ids = s.queue
        .map((t) => t.videoId.isNotEmpty ? t.videoId : (t.spotifyId ?? t.title))
        .join('|');
    return '${s.currentIndex}::$ids';
  }

  PlayerController({
    required OmniXApiService api,
    required OmniXAudioHandler audioHandler,
    required LibraryController library,
    Future<List<AudioCandidate>> Function(String videoId, {bool forceRefresh})?
        extractAudioCandidates,
    Future<String?> Function(String videoId)? resolveLocalAudioPath,
    bool dataSaverPrebuffer = false,
  })  : _api = api,
        _audioHandler = audioHandler,
        _library = library,
        _extractAudioCandidates =
            extractAudioCandidates ?? StreamExtractor.extractAudioCandidates,
        _resolveLocalAudioPath =
            resolveLocalAudioPath ?? _defaultLocalPathResolver,
        _dataSaverPrebuffer = dataSaverPrebuffer,
        super(const PlayerViewState()) {
    _bindStreams();
    _audioHandler.onRecoveryStateChanged = (recovering) {
      state = state.copyWith(isLoadingTrack: recovering);
    };
    _audioHandler.onRecoveryFailed = (message) {
      state = state.copyWith(
        isLoadingTrack: false,
        errorMessage: message,
      );
    };
    _audioHandler.onSkipNext = () => unawaited(skipNext());
    _audioHandler.onSkipPrevious = () => unawaited(skipPrevious());
    addListener((s) {
      final sig = _queueSignature(s);
      if (sig == _lastSyncedQueueSignature) return;
      _lastSyncedQueueSignature = sig;
      unawaited(_audioHandler.setQueueItems(
        s.queue.map(OmniXAudioHandler.mediaItemForTrack).toList(),
        currentIndex: s.currentIndex,
      ));
    });
  }

  String get backendBaseUrl => _api.baseUrl;

  void _bindStreams() {
    _subscriptions.add(
      _audioHandler.playingStream.listen((playing) {
        state = state.copyWith(
          isPlaying: playing,
          isLoadingTrack: playing ? false : state.isLoadingTrack,
        );
      }),
    );
    _subscriptions.add(
      _audioHandler.positionStream.listen((pos) {
        final clearLoading =
            pos > Duration.zero && state.isPlaying && state.isLoadingTrack;
        final clearErr = pos > Duration.zero &&
            state.errorMessage != null &&
            state.currentTrack != null;
        state = state.copyWith(
          position: pos,
          isLoadingTrack: clearLoading ? false : state.isLoadingTrack,
          clearError: clearErr,
        );
      }),
    );
    _subscriptions.add(
      _audioHandler.durationStream.listen((dur) {
        if (dur != null) {
          state = state.copyWith(duration: dur);
        }
      }),
    );
    _subscriptions.add(
      _audioHandler.playerStateStream.listen((ps) {
        state = state.copyWith(
          processingState: ps.processingState,
          isPlaying: ps.playing,
          isLoadingTrack: ps.playing ? false : state.isLoadingTrack,
        );
        if (ps.processingState == ProcessingState.completed) {
          if (state.sleepStopAtEndOfTrack) {
            _audioHandler.pause();
            state = state.copyWith(clearSleepTimer: true, isPlaying: false);
          } else {
            skipNext();
          }
        }
      }),
    );
  }

  Future<void> selectTrack(
    TrackModel track, {
    List<TrackModel>? customQueue,
    bool openFullscreen = false,
    String? djCommentary,
    bool preserveCurrentQueue = false,
    int? targetQueueIndex,
  }) async {
    final selectKey = track.videoId.isNotEmpty
        ? track.videoId
        : (track.spotifyId ?? '');
    if (_selectingVideoId == selectKey) return;
    _selectingVideoId = selectKey;

    if (track.videoId.isEmpty && track.spotifyId != null) {
      try {
        track = await _api.resolveTrackForPlayback(track);
      } catch (e) {
        if (_selectingVideoId == selectKey) {
          state = state.copyWith(
            isLoadingTrack: false,
            errorMessage: e.toString(),
          );
          _clearSelecting(selectKey);
        }
        return;
      }
      if (_selectingVideoId != selectKey) {
        return;
      }
    }

    final selectStopwatch = Stopwatch()..start();

    _library.recordRecent(track);
    final generation = ++_selectGeneration;

    late final List<TrackModel> initialQueue;
    late final int resolvedIndex;
    late final int updatedManualCount;
    late final bool shouldPopulateRadio;
    int? radioToken;

    if (preserveCurrentQueue && state.queue.isNotEmpty) {
      final copy = List<TrackModel>.from(state.queue);
      var idx = targetQueueIndex != null
          ? targetQueueIndex.clamp(0, copy.length - 1)
          : copy.indexWhere((t) => _isSameTrack(t, track));
      if (idx >= 0) {
        copy[idx] = track;
      } else {
        copy.insert(0, track);
        idx = 0;
      }
      if (idx > state.currentIndex &&
          idx <= state.currentIndex + state.manualQueueCount) {
        updatedManualCount = (state.manualQueueCount - (idx - state.currentIndex))
            .clamp(0, copy.length - 1 - idx);
      } else {
        updatedManualCount = 0;
      }
      initialQueue = copy;
      resolvedIndex = idx;
      shouldPopulateRadio = false;
    } else if (customQueue != null && customQueue.isNotEmpty) {
      _radioFetchGeneration++;
      final copy = List<TrackModel>.from(customQueue);
      var idx = targetQueueIndex != null
          ? targetQueueIndex.clamp(0, copy.length - 1)
          : copy.indexWhere((t) => _isSameTrack(t, track));
      if (idx >= 0) {
        copy[idx] = track;
      } else {
        copy.insert(0, track);
        idx = 0;
      }
      initialQueue = copy;
      resolvedIndex = idx;
      updatedManualCount = 0;
      shouldPopulateRadio = false;
    } else {
      radioToken = ++_radioFetchGeneration;
      initialQueue = [track];
      resolvedIndex = 0;
      updatedManualCount = 0;
      shouldPopulateRadio = true;
    }

    state = state.copyWith(
      currentTrack: track,
      clearSongDetail: true,
      queue: initialQueue,
      currentIndex: resolvedIndex,
      manualQueueCount: updatedManualCount,
      isLoadingTrack: true,
      isLoadingRadioQueue: false,
      clearError: true,
      aiDjBanner: djCommentary,
      clearAiDjBanner: djCommentary == null,
      position: Duration.zero,
      duration: track.durationSeconds != null
          ? Duration(seconds: track.durationSeconds!)
          : Duration.zero,
      isFullscreenOpen: openFullscreen ? true : state.isFullscreenOpen,
    );

    try {
      String? localOfflinePath;
      try {
        localOfflinePath = await _resolveLocalAudioPath(track.videoId);
      } catch (_) {
        localOfflinePath = null;
      }
      if (generation != _selectGeneration) return;
      if (localOfflinePath != null) {
        await _audioHandler.loadAndPlay(
          track: track,
          streamUrl: '',
          localFilePath: localOfflinePath,
        );
        if (generation != _selectGeneration) return;
        state = state.copyWith(isLoadingTrack: false, clearError: true);
        if (shouldPopulateRadio && radioToken != null) {
          unawaited(_populateRadioQueue(
            seedTrack: track,
            generation: generation,
            radioToken: radioToken,
          ));
        } else {
          _prefetchNext();
        }
        _startAttachDetail(track, generation, null);
        return;
      }

      final candidates = await _extractAudioCandidates(track.videoId);
      debugPrint(
        '[OmniX-timing] extract ${track.videoId}: '
        '${selectStopwatch.elapsedMilliseconds} ms, '
        '${candidates.length} kandidat',
      );
      if (generation != _selectGeneration) return;
      var bestInfo = candidates.isEmpty ? null : candidates.first;

      String? lastError;
      var played = false;
      var hitPlayStartError = false;
      final attemptedUrls = <String>{};

      Future<void> tryCandidates(List<AudioCandidate> list) async {
        for (final candidate in list.take(StreamExtractor.maxCandidates)) {
          if (generation != _selectGeneration) return;
          if (!attemptedUrls.add(candidate.url)) continue;
          try {
            await _audioHandler.loadAndPlay(
              track: track,
              streamUrl: candidate.url,
            );
            played = true;
            bestInfo = candidate;
            return;
          } catch (e) {
            if (generation != _selectGeneration) return;
            lastError = e.toString();
            if (e is PlayStartException) {
              hitPlayStartError = true;
              return;
            }
          }
        }
      }

      await tryCandidates(candidates);
      if (generation != _selectGeneration) return;

      if (!played &&
          !hitPlayStartError &&
          !(_audioHandler.isPlaying &&
              _audioHandler.position > Duration.zero)) {
        final freshCandidates = await _extractAudioCandidates(
          track.videoId,
          forceRefresh: true,
        );
        if (generation != _selectGeneration) return;
        if (freshCandidates.isNotEmpty) {
          bestInfo ??= freshCandidates.first;
          await tryCandidates(freshCandidates);
          if (generation != _selectGeneration) return;
        }
      }

      if (!played) {
        if (_audioHandler.isPlaying &&
            _audioHandler.position > Duration.zero) {
          state = state.copyWith(isLoadingTrack: false, clearError: true);
          debugPrint(
            '[OmniX-timing] selectTrack ${track.videoId}: error '
            'ditahan karena posisi sudah ${_audioHandler.position}',
          );
          if (shouldPopulateRadio && radioToken != null) {
            unawaited(_populateRadioQueue(
              seedTrack: track,
              generation: generation,
              radioToken: radioToken,
            ));
          } else {
            _prefetchNext();
          }
          _startAttachDetail(track, generation, bestInfo);
          return;
        }
        debugPrint(
          '[OmniX-timing] selectTrack ${track.videoId}: gagal setelah '
          '${selectStopwatch.elapsedMilliseconds} ms: $lastError',
        );
        state = state.copyWith(
          isLoadingTrack: false,
          errorMessage: lastError ??
              'Stream audio langsung tidak tersedia untuk lagu ini.',
        );
        _startAttachDetail(track, generation, bestInfo);
        return;
      }

      state = state.copyWith(isLoadingTrack: false, clearError: true);
      debugPrint(
        '[OmniX-timing] selectTrack ${track.videoId}: mulai bunyi '
        'setelah ${selectStopwatch.elapsedMilliseconds} ms',
      );
      unawaited(_attachSkipSegments(track.videoId, generation));
      if (shouldPopulateRadio && radioToken != null) {
        unawaited(_populateRadioQueue(
          seedTrack: track,
          generation: generation,
          radioToken: radioToken,
        ));
      } else {
        _prefetchNext();
      }
      _startAttachDetail(track, generation, bestInfo);
    } catch (e) {
      if (generation != _selectGeneration) return;
      state = state.copyWith(
        isLoadingTrack: false,
        errorMessage: e.toString(),
      );
    } finally {
      _clearSelecting(selectKey);
    }
  }

  /// Auto-populate antrean radio `RDAMVM<videoId>` di latar belakang tanpa
  /// menunda pemutaran lagu utama maupun menimpa antrean manual.
  Future<void> _populateRadioQueue({
    required TrackModel seedTrack,
    required int generation,
    required int radioToken,
  }) async {
    if (seedTrack.videoId.isEmpty) return;
    if (generation != _selectGeneration || radioToken != _radioFetchGeneration) {
      return;
    }
    state = state.copyWith(isLoadingRadioQueue: true);
    try {
      final radioTracks = await _api.getRadio(seedTrack.videoId);
      if (generation != _selectGeneration ||
          radioToken != _radioFetchGeneration ||
          state.currentTrack?.videoId != seedTrack.videoId) {
        return;
      }
      final existingVideoIds = <String>{
        for (final t in state.queue)
          if (t.videoId.isNotEmpty) t.videoId,
      };
      final filtered = <TrackModel>[];
      for (final t in radioTracks) {
        if (t.videoId.isEmpty) continue;
        if (existingVideoIds.add(t.videoId)) {
          filtered.add(t);
        }
      }
      if (filtered.isNotEmpty) {
        state = state.copyWith(
          queue: [...state.queue, ...filtered],
        );
        _prefetchNext();
      }
    } catch (_) {
      // Kegagalan fetch radio tidak boleh mengganggu lagu yang sedang diputar.
    } finally {
      if (radioToken == _radioFetchGeneration &&
          generation == _selectGeneration) {
        state = state.copyWith(isLoadingRadioQueue: false);
      }
    }
  }

  /// Autoplay di akhir Album/Playlist/Queue: ambil rekomendasi `RDAMVM` dari
  /// lagu terakhir lalu lanjutkan pemutaran secara mulus.
  Future<void> _triggerEndOfQueueAutoplay() async {
    if (_isAutoplayFetching) return;
    final seedTrack = state.currentTrack;
    if (seedTrack == null || seedTrack.videoId.isEmpty) return;

    final generation = _selectGeneration;
    final radioToken = ++_radioFetchGeneration;
    _isAutoplayFetching = true;
    state = state.copyWith(isLoadingRadioQueue: true);
    try {
      final radioTracks = await _api.getRadio(seedTrack.videoId);
      if (generation != _selectGeneration ||
          radioToken != _radioFetchGeneration) {
        return;
      }
      final existingVideoIds = <String>{
        for (final t in state.queue)
          if (t.videoId.isNotEmpty) t.videoId,
      };
      final filtered = <TrackModel>[];
      for (final t in radioTracks) {
        if (t.videoId.isEmpty) continue;
        if (existingVideoIds.add(t.videoId)) {
          filtered.add(t);
        }
      }
      if (filtered.isEmpty) return;
      final firstNewIndex = state.queue.length;
      state = state.copyWith(
        queue: [...state.queue, ...filtered],
        isLoadingRadioQueue: false,
      );
      await selectTrack(
        filtered.first,
        preserveCurrentQueue: true,
        targetQueueIndex: firstNewIndex,
        djCommentary: state.aiDjBanner,
      );
    } catch (_) {
      // Autoplay gagal -> berhenti bersih di akhir antrean.
    } finally {
      _isAutoplayFetching = false;
      if (radioToken == _radioFetchGeneration) {
        state = state.copyWith(isLoadingRadioQueue: false);
      }
    }
  }

  Future<void> _attachSkipSegments(String videoId, int generation) async {
    List<SkipSegment> segments;
    try {
      segments = await _api.getSkipSegments(videoId);
    } catch (_) {
      return;
    }
    if (generation != _selectGeneration) return;
    if (state.currentTrack?.videoId != videoId) return;
    _audioHandler.updateSkipSegments(segments);
  }

  void _startAttachDetail(
    TrackModel track,
    int generation,
    AudioCandidate? bestInfo,
  ) {
    if (track.videoId.isEmpty) return;
    final detailFuture = _api.getSongDetail(
      track.videoId,
      preferredTitle: track.title,
      preferredArtist: track.artistLine,
      preferredAlbum: track.album?.name,
      preferredDurationSeconds: track.durationSeconds,
    );
    unawaited(_attachDetail(detailFuture, track, generation, bestInfo));
  }

  Future<void> _attachDetail(
    Future<SongDetailModel> detailFuture,
    TrackModel track,
    int generation,
    AudioCandidate? bestInfo,
  ) async {
    SongDetailModel detail;
    try {
      detail = await detailFuture;
    } catch (_) {
      return;
    }
    if (generation != _selectGeneration) return;
    if (state.currentTrack?.videoId != track.videoId) return;
    final enriched = bestInfo == null
        ? detail
        : detail.copyWith(
            audioMimeType: bestInfo.mimeType,
            audioBitrateKbps: bestInfo.bitrateKbps,
          );
    state = state.copyWith(
      songDetail: enriched,
      duration: detail.lengthSeconds > 0
          ? Duration(seconds: detail.lengthSeconds)
          : state.duration,
    );
  }

  void _prefetchNext() {
    final prefetchGen = ++_prefetchGeneration;
    if (state.queue.isEmpty) {
      unawaited(_audioHandler.retainPrebufferedIds(const {}));
      return;
    }

    final maxCount = _dataSaverPrebuffer ? 1 : 2;
    final slots = <({int index, TrackModel track})>[];
    final seenIndices = <int>{state.currentIndex};
    final seenVideoIds = <String>{
      if (state.currentTrack?.videoId.isNotEmpty ?? false)
        state.currentTrack!.videoId,
    };

    for (var offset = 1; offset <= maxCount; offset++) {
      var idx = state.currentIndex + offset;
      if (idx >= state.queue.length) {
        if (state.loopMode != LoopMode.all) break;
        idx = idx % state.queue.length;
      }
      if (!seenIndices.add(idx)) break;
      final track = state.queue[idx];
      if (track.videoId.isNotEmpty && !seenVideoIds.add(track.videoId)) {
        continue;
      }
      slots.add((index: idx, track: track));
    }

    final keepIds = <String>{
      for (final s in slots)
        if (s.track.videoId.isNotEmpty) s.track.videoId,
    };
    unawaited(_audioHandler.retainPrebufferedIds(keepIds));

    if (slots.isEmpty) return;
    unawaited(_runPrefetchSlots(slots, prefetchGen, _selectGeneration));
  }

  Future<void> _runPrefetchSlots(
    List<({int index, TrackModel track})> slots,
    int prefetchGen,
    int selectGen,
  ) async {
    for (final slot in slots) {
      if (!mounted ||
          prefetchGen != _prefetchGeneration ||
          selectGen != _selectGeneration) {
        return;
      }
      var target = slot.track;
      if (target.videoId.isEmpty && target.spotifyId != null) {
        try {
          target = await _api.resolveTrackForPlayback(target);
        } catch (_) {
          continue;
        }
        if (!mounted ||
            prefetchGen != _prefetchGeneration ||
            selectGen != _selectGeneration) {
          return;
        }
        if (target.videoId.isEmpty) continue;
        if (slot.index >= 0 &&
            slot.index < state.queue.length &&
            _isSameTrack(state.queue[slot.index], slot.track)) {
          final updated = List<TrackModel>.from(state.queue);
          updated[slot.index] = target;
          state = state.copyWith(queue: updated);
        }
      }

      if (target.videoId.isEmpty ||
          target.videoId == state.currentTrack?.videoId) {
        continue;
      }

      String? localPath;
      try {
        localPath = await _resolveLocalAudioPath(target.videoId);
      } catch (_) {
        localPath = null;
      }
      if (!mounted ||
          prefetchGen != _prefetchGeneration ||
          selectGen != _selectGeneration) {
        return;
      }

      if (localPath != null) {
        await _audioHandler.prebufferTrack(
          videoId: target.videoId,
          streamUrl: '',
          localFilePath: localPath,
        );
        continue;
      }

      try {
        final candidates = await _extractAudioCandidates(target.videoId);
        if (!mounted ||
            prefetchGen != _prefetchGeneration ||
            selectGen != _selectGeneration) {
          return;
        }
        if (candidates.isNotEmpty) {
          await _audioHandler.prebufferTrack(
            videoId: target.videoId,
            streamUrl: candidates.first.url,
          );
        }
      } catch (_) {}
    }
  }

  Future<void> startAiDj({String mood = 'Lofi Fokus & Energi Malam'}) async {
    state = state.copyWith(isLoadingTrack: true, clearError: true);
    try {
      final (greeting, commentary, tracks) =
          await _api.getAiDjSession(mood: mood);
      if (tracks.isEmpty) {
        state = state.copyWith(
          isLoadingTrack: false,
          errorMessage: 'AI DJ belum menemukan lagu untuk suasana "$mood".',
        );
        return;
      }
      await selectTrack(
        tracks.first,
        customQueue: tracks,
        openFullscreen: true,
        djCommentary: '$greeting $commentary',
      );
    } catch (e) {
      state = state.copyWith(
        isLoadingTrack: false,
        errorMessage: e.toString(),
      );
    }
  }

  Future<void> startSongRadio(String videoId) async {
    state = state.copyWith(isLoadingTrack: true, clearError: true);
    try {
      final radioTracks = await _api.getRadio(videoId);
      if (radioTracks.isNotEmpty) {
        await selectTrack(
          radioTracks.first,
          customQueue: radioTracks,
          openFullscreen: true,
          djCommentary:
              'Stasiun Radio Tanpa Akhir aktif (Gratis & Bebas Skip Tanpa Batas).',
        );
      } else {
        state = state.copyWith(isLoadingTrack: false);
      }
    } catch (e) {
      state = state.copyWith(
        isLoadingTrack: false,
        errorMessage: e.toString(),
      );
    }
  }

  Future<void> togglePlayPause() async {
    if (state.currentTrack == null) return;
    if (state.isPlaying) {
      await _audioHandler.pause();
    } else {
      await _audioHandler.play();
    }
  }

  Future<void> seekTo(Duration target) async {
    final maxSec = state.duration.inSeconds;
    final clamped = maxSec > 0
        ? Duration(seconds: target.inSeconds.clamp(0, maxSec))
        : target;
    state = state.copyWith(position: clamped);
    await _audioHandler.seek(clamped);
  }

  Future<void> jumpRelativeSeconds(int deltaSeconds) async {
    final target = Duration(seconds: state.position.inSeconds + deltaSeconds);
    await seekTo(target);
  }

  Future<void> setPlaybackSpeed(double speed) async {
    state = state.copyWith(playbackSpeed: speed);
    await _audioHandler.setSpeed(speed);
  }

  void setSleepTimer(int? minutes, {bool stopAtEndOfTrack = false}) {
    _sleepTimer?.cancel();
    if (stopAtEndOfTrack) {
      state = state.copyWith(
        clearSleepTimer: true,
      );
      state = state.copyWith(sleepStopAtEndOfTrack: true);
      return;
    }
    if (minutes == null || minutes <= 0) {
      state = state.copyWith(clearSleepTimer: true);
      return;
    }

    final totalSeconds = minutes * 60;
    state = state.copyWith(
      sleepTimerRemainingSeconds: totalSeconds,
      sleepStopAtEndOfTrack: false,
    );

    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final currentRem = state.sleepTimerRemainingSeconds ?? 0;
      if (currentRem <= 1) {
        timer.cancel();
        _audioHandler.pause();
        state = state.copyWith(clearSleepTimer: true, isPlaying: false);
      } else {
        state = state.copyWith(sleepTimerRemainingSeconds: currentRem - 1);
      }
    });
  }

  Future<void> skipNext() async {
    if (state.queue.isEmpty) return;
    final nextIndex = state.currentIndex + 1;
    if (nextIndex < state.queue.length) {
      await selectTrack(
        state.queue[nextIndex],
        preserveCurrentQueue: true,
        targetQueueIndex: nextIndex,
        djCommentary: state.aiDjBanner,
      );
    } else if (state.loopMode == LoopMode.all) {
      await selectTrack(
        state.queue.first,
        preserveCurrentQueue: true,
        targetQueueIndex: 0,
        djCommentary: state.aiDjBanner,
      );
    } else if (state.autoplayEnabled &&
        state.currentTrack != null &&
        state.currentTrack!.videoId.isNotEmpty) {
      await _triggerEndOfQueueAutoplay();
    }
  }

  Future<void> skipPrevious() async {
    if (state.position.inSeconds > 4) {
      await seekTo(Duration.zero);
      return;
    }
    if (state.queue.isEmpty) return;
    final prevIndex = state.currentIndex - 1;
    if (prevIndex >= 0) {
      await selectTrack(
        state.queue[prevIndex],
        preserveCurrentQueue: true,
        targetQueueIndex: prevIndex,
        djCommentary: state.aiDjBanner,
      );
    }
  }

  void setAutoplayEnabled(bool enabled) {
    if (state.autoplayEnabled == enabled) return;
    state = state.copyWith(autoplayEnabled: enabled);
  }

  void toggleAutoplay() {
    state = state.copyWith(autoplayEnabled: !state.autoplayEnabled);
  }

  void setPlaybackMode(PlaybackMode newMode) {
    if (state.mode == newMode) return;
    state = state.copyWith(mode: newMode);
  }

  void cycleShuffleMode() {
    final next = switch (state.shuffleMode) {
      ShuffleMode.off => ShuffleMode.normal,
      ShuffleMode.normal => ShuffleMode.smart,
      ShuffleMode.smart => ShuffleMode.off,
    };

    var updatedQueue = List<TrackModel>.from(state.queue);
    if (next == ShuffleMode.smart && state.songDetail != null) {
      for (final rel in state.songDetail!.relatedTracks) {
        if (!updatedQueue.any((t) => t.videoId == rel.videoId)) {
          updatedQueue.add(rel);
        }
      }
    }
    state = state.copyWith(shuffleMode: next, queue: updatedQueue);
  }

  void reorderQueue(int oldIndex, int newIndex) {
    final updated = List<TrackModel>.from(state.queue);
    if (newIndex > oldIndex) {
      newIndex -= 1;
    }
    final moved = updated.removeAt(oldIndex);
    updated.insert(newIndex, moved);
    final activeTrack = state.currentTrack;
    final newCurrentIndex = activeTrack != null
        ? updated.indexWhere((t) => _isSameTrack(t, activeTrack))
        : 0;
    final safeIdx = newCurrentIndex >= 0 ? newCurrentIndex : 0;
    final maxRemaining =
        (updated.length - 1 - safeIdx).clamp(0, updated.length);
    state = state.copyWith(
      queue: updated,
      currentIndex: safeIdx,
      manualQueueCount: state.manualQueueCount.clamp(0, maxRemaining),
    );
    _prefetchNext();
  }

  void removeFromQueue(String videoId) {
    final idx = state.queue.indexWhere((t) => t.videoId == videoId);
    if (idx < 0) return;
    final updated = List<TrackModel>.from(state.queue)..removeAt(idx);
    var nextCurrentIndex = state.currentIndex;
    var nextManualCount = state.manualQueueCount;
    if (idx < state.currentIndex) {
      nextCurrentIndex = (state.currentIndex - 1).clamp(
        0,
        updated.isEmpty ? 0 : updated.length - 1,
      );
    } else if (idx > state.currentIndex &&
        idx <= state.currentIndex + state.manualQueueCount) {
      nextManualCount = (state.manualQueueCount - 1).clamp(0, updated.length);
    }
    state = state.copyWith(
      queue: updated,
      currentIndex: nextCurrentIndex,
      manualQueueCount: nextManualCount,
    );
    _prefetchNext();
  }

  Future<void> addToQueue(TrackModel track) async {
    if (state.currentTrack == null) {
      await selectTrack(track);
      return;
    }
    final updated = List<TrackModel>.from(state.queue);
    final insertIndex =
        (state.currentIndex + 1 + state.manualQueueCount).clamp(
      0,
      updated.length,
    );
    updated.insert(insertIndex, track);
    state = state.copyWith(
      queue: updated,
      manualQueueCount: state.manualQueueCount + 1,
    );
    _prefetchNext();
  }

  Future<void> playNextInQueue(TrackModel track) async {
    if (state.currentTrack == null) {
      await selectTrack(track);
      return;
    }
    final updated = List<TrackModel>.from(state.queue);
    final insertIndex = (state.currentIndex + 1).clamp(0, updated.length);
    updated.insert(insertIndex, track);
    state = state.copyWith(
      queue: updated,
      manualQueueCount: state.manualQueueCount + 1,
    );
    _prefetchNext();
  }

  void clearUpcomingQueue() {
    _radioFetchGeneration++;
    _prefetchGeneration++;
    unawaited(_audioHandler.clearPrebufferedTracks());
    if (state.currentTrack == null) {
      state = state.copyWith(
        queue: const [],
        currentIndex: 0,
        manualQueueCount: 0,
        isLoadingRadioQueue: false,
      );
      return;
    }
    state = state.copyWith(
      queue: [state.currentTrack!],
      currentIndex: 0,
      manualQueueCount: 0,
      isLoadingRadioQueue: false,
    );
  }

  void cycleLoopMode() {
    final next = switch (state.loopMode) {
      LoopMode.off => LoopMode.all,
      LoopMode.all => LoopMode.one,
      LoopMode.one => LoopMode.off,
    };
    unawaited(_audioHandler.setLoopMode(next));
    state = state.copyWith(loopMode: next);
    _prefetchNext();
  }

  void openFullscreen() {
    if (state.currentTrack == null) return;
    state = state.copyWith(isFullscreenOpen: true);
  }

  void closeFullscreen() {
    state = state.copyWith(isFullscreenOpen: false);
  }

  @override
  void dispose() {
    _sleepTimer?.cancel();
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    // Jangan biarkan handler memanggil controller yang sudah di-dispose
    // (mis. recovery yang selesai belakangan).
    _audioHandler.onRecoveryStateChanged = null;
    _audioHandler.onRecoveryFailed = null;
    _audioHandler.onSkipNext = null;
    _audioHandler.onSkipPrevious = null;
    super.dispose();
  }
}

final playerControllerProvider =
    StateNotifierProvider<PlayerController, PlayerViewState>((ref) {
  final api = ref.watch(apiServiceProvider);
  final audioHandler = ref.watch(audioHandlerProvider);
  final library = ref.watch(libraryProvider.notifier);
  final streamCache = ref.watch(streamUrlCacheRepositoryProvider);
  StreamExtractor.attachPersistentCache(streamCache);
  return PlayerController(
    api: api,
    audioHandler: audioHandler,
    library: library,
  );
});
