import 'dart:async';
import 'dart:io';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import '../models/track_model.dart';
import 'skip_service.dart';
import 'stream_extractor.dart';

/// Status pemrosesan pemutar audio (pengganti AudioProcessingState milik
/// pustaka lama audio_service yang sudah dihapus total).
enum OmniXProcessingState {
  idle,
  loading,
  buffering,
  ready,
  completed,
  error,
}

/// Metadata satu lagu untuk Media3 / notifikasi sistem.
class OmniXMediaItem {
  final String id;
  final String title;
  final String? artist;
  final String? album;
  final Duration? duration;
  final Uri? artUri;

  const OmniXMediaItem({
    required this.id,
    required this.title,
    this.artist,
    this.album,
    this.duration,
    this.artUri,
  });

  OmniXMediaItem copyWith({
    Duration? duration,
  }) {
    return OmniXMediaItem(
      id: id,
      title: title,
      artist: artist,
      album: album,
      duration: duration ?? this.duration,
      artUri: artUri,
    );
  }
}

/// Ringkasan status pemutaran yang dikirim ke Media3Bridge.
class OmniXPlaybackState {
  final bool playing;
  final OmniXProcessingState processingState;
  final Duration updatePosition;
  final Duration bufferedPosition;
  final double speed;
  final int queueIndex;

  const OmniXPlaybackState({
    this.playing = false,
    this.processingState = OmniXProcessingState.idle,
    this.updatePosition = Duration.zero,
    this.bufferedPosition = Duration.zero,
    this.speed = 1.0,
    this.queueIndex = 0,
  });
}

/// Stream broadcast ringan dengan nilai terakhir (pengganti BehaviorSubject
/// bawaan audio_service). Setiap subscriber baru langsung menerima nilai
/// terakhir tanpa menunggu event baru.
class OmniXValueStream<T> {
  T _value;
  final StreamController<T> _controller = StreamController<T>.broadcast();

  OmniXValueStream(this._value);

  T get value => _value;

  void add(T newValue) {
    _value = newValue;
    if (!_controller.isClosed) {
      _controller.add(newValue);
    }
  }

  StreamSubscription<T> listen(
    void Function(T event) onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    // Kirim nilai terakhir segera secara microtask agar sinkronisasi
    // Media3Bridge.init langsung mendapat state awal.
    scheduleMicrotask(() {
      if (!_controller.isClosed) {
        onData(_value);
      }
    });
    return _controller.stream.listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  Future<void> close() => _controller.close();
}

/// Gagal memulai pemutaran karena `play()` tidak kembali (biasanya audio
/// focus Android ditolak / platform tidak merespons), BUKAN karena URL-nya
/// jelek.
class PlayStartException implements Exception {
  final String message;
  const PlayStartException(this.message);

  @override
  String toString() => message;
}

class _PrebufferedEntry {
  final String videoId;
  final String streamUrl;
  final String? localFilePath;
  final AudioPlayer player;
  bool ready = false;
  Future<bool>? loadFuture;

  _PrebufferedEntry({
    required this.videoId,
    required this.streamUrl,
    required this.localFilePath,
    required this.player,
  });
}

/// Handler audio OmniX: just_audio + Media3Bridge native (tanpa audio_service).
///
/// Fitur utama:
/// - Fast start: streaming `AudioSource.uri` langsung dengan
///   `useProxyForRequestHeaders: false` (tanpa bottleneck proxy HTTP lokal)
///   dan `bufferForPlaybackDuration: Duration.zero`.
/// - Standby pre-buffer pool hingga 2 lagu berikutnya (`_standbyPool`) tanpa
///   mengaktifkan AudioSession sampai lagu benar-benar ditukar ke aktif.
/// - Manajemen `AudioSession` terpusat untuk fokus audio & interupsi.
/// - Pelepas idle hemat baterai: setelah jeda 10 menit, player & audio focus
///   dilepas; ketukan play berikutnya memuat ulang dari posisi terakhir.
/// - Pemutaran file offline lokal jika lagu sudah diunduh ke penyimpanan.
/// - Auto-recovery maks. 3x bila stream putus di tengah lagu.
class OmniXAudioHandler {
  static const _chromeUa =
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';

  static const int maxStandbyPlayers = 2;

  AudioPlayer _createPlayer() {
    return AudioPlayer(
      userAgent: _chromeUa,
      useProxyForRequestHeaders: false,
      handleInterruptions: false,
      handleAudioSessionActivation: false,
      audioLoadConfiguration: const AudioLoadConfiguration(
        androidLoadControl: AndroidLoadControl(
          minBufferDuration: Duration(seconds: 60),
          maxBufferDuration: Duration(seconds: 200),
          bufferForPlaybackDuration: Duration.zero,
          bufferForPlaybackAfterRebufferDuration: Duration.zero,
        ),
        darwinLoadControl: DarwinLoadControl(
          automaticallyWaitsToMinimizeStalling: false,
        ),
      ),
    );
  }

  late AudioPlayer _activePlayer;

  final StreamController<bool> _playingForwardCtrl =
      StreamController<bool>.broadcast();
  final StreamController<Duration> _positionForwardCtrl =
      StreamController<Duration>.broadcast();
  final StreamController<Duration?> _durationForwardCtrl =
      StreamController<Duration?>.broadcast();
  final StreamController<PlayerState> _playerStateForwardCtrl =
      StreamController<PlayerState>.broadcast();

  final OmniXValueStream<OmniXPlaybackState> playbackState =
      OmniXValueStream<OmniXPlaybackState>(const OmniXPlaybackState());
  final OmniXValueStream<OmniXMediaItem?> mediaItem =
      OmniXValueStream<OmniXMediaItem?>(null);
  final OmniXValueStream<List<OmniXMediaItem>> queue =
      OmniXValueStream<List<OmniXMediaItem>>(const []);

  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<ProcessingState>? _processingStateSub;
  StreamSubscription<bool>? _playingSub;
  StreamSubscription<Duration?>? _durationSub;
  StreamSubscription<double>? _speedSub;
  StreamSubscription<PlaybackEvent>? _playbackEventSub;
  StreamSubscription<PlaybackEvent>? _playbackErrorSub;
  StreamSubscription<Duration>? _positionForwardSub;
  StreamSubscription<PlayerState>? _playerStateForwardSub;

  AudioSession? _audioSession;
  StreamSubscription<AudioInterruptionEvent>? _interruptionSub;
  StreamSubscription<void>? _becomingNoisySub;
  bool _pausedByInterruption = false;

  List<SkipSegment> _skipSegments = const [];
  LoopMode _loopMode = LoopMode.off;
  double _playbackSpeed = 1.0;

  final Map<String, _PrebufferedEntry> _standbyPool = {};

  // --- Auto-recovery ---
  static const _stallThreshold = Duration(seconds: 10);
  static const _maxRecoveryAttempts = 3;
  Timer? _stallTimer;
  bool _hasStartedPlaying = false;
  bool _recovering = false;
  int _loadGeneration = 0;
  TrackModel? _currentTrack;
  String? _currentStreamUrl;
  String? _currentLocalFilePath;

  void Function(bool recovering)? onRecoveryStateChanged;
  void Function(String message)? onRecoveryFailed;
  void Function()? onSkipNext;
  void Function()? onSkipPrevious;

  int _queueIndex = 0;

  // --- Pelepas idle hemat baterai (10 menit) ---
  static const _idleReleaseAfter = Duration(minutes: 10);
  Timer? _idleReleaseTimer;
  bool _idleReleased = false;
  Duration _idlePosition = Duration.zero;

  AudioPlayer get player => _activePlayer;

  Stream<bool> get playingStream => _playingForwardCtrl.stream;
  Stream<Duration> get positionStream => _positionForwardCtrl.stream;
  Stream<Duration?> get durationStream => _durationForwardCtrl.stream;
  Stream<PlayerState> get playerStateStream => _playerStateForwardCtrl.stream;

  bool get isPlaying => _activePlayer.playing;
  Duration get position => _activePlayer.position;

  OmniXAudioHandler() {
    _activePlayer = _createPlayer();
    _attachActivePlayer(_activePlayer);
    unawaited(_initAudioSession());
    unawaited(_migrateCacheLocation());
  }

  void _attachActivePlayer(AudioPlayer nextPlayer) {
    unawaited(_playbackEventSub?.cancel());
    unawaited(_processingStateSub?.cancel());
    unawaited(_durationSub?.cancel());
    unawaited(_speedSub?.cancel());
    unawaited(_playingSub?.cancel());
    unawaited(_playbackErrorSub?.cancel());
    unawaited(_positionForwardSub?.cancel());
    unawaited(_playerStateForwardSub?.cancel());
    unawaited(_positionSub?.cancel());
    _positionSub = null;

    _activePlayer = nextPlayer;
    if (_loopMode != LoopMode.off) {
      unawaited(_activePlayer.setLoopMode(_loopMode).catchError((_) {}));
    }
    if (_playbackSpeed != 1.0) {
      unawaited(_activePlayer.setSpeed(_playbackSpeed).catchError((_) {}));
    }

    _playbackEventSub = _activePlayer.playbackEventStream.listen(
      (_) => playbackState.add(_transformEvent()),
      onError: (_) {},
    );
    _processingStateSub =
        _activePlayer.processingStateStream.listen(_onProcessingState);
    _durationSub = _activePlayer.durationStream.listen((dur) {
      _syncMediaItemDuration(dur);
      if (!_durationForwardCtrl.isClosed) {
        _durationForwardCtrl.add(dur);
      }
    });
    _speedSub = _activePlayer.speedStream.listen((_) {
      playbackState.add(_transformEvent());
    });
    _playingSub = _activePlayer.playingStream.listen((playing) {
      if (playing) {
        _hasStartedPlaying = true;
        _cancelIdleReleaseTimer();
      } else if (_currentTrack != null && !_idleReleased) {
        _startIdleReleaseTimer();
      }
      if (!_playingForwardCtrl.isClosed) {
        _playingForwardCtrl.add(playing);
      }
      playbackState.add(_transformEvent());
    });
    _playbackErrorSub = _activePlayer.playbackEventStream.listen(
      (_) {},
      onError: (_) => _onPlaybackError(),
    );
    _positionForwardSub = _activePlayer.positionStream.listen(
      (pos) {
        if (!_positionForwardCtrl.isClosed) {
          _positionForwardCtrl.add(pos);
        }
      },
      onError: (_) {},
    );
    _playerStateForwardSub = _activePlayer.playerStateStream.listen(
      (ps) {
        if (!_playerStateForwardCtrl.isClosed) {
          _playerStateForwardCtrl.add(ps);
        }
      },
      onError: (_) {},
    );

    if (!_durationForwardCtrl.isClosed && _activePlayer.duration != null) {
      _durationForwardCtrl.add(_activePlayer.duration);
    }
    if (!_positionForwardCtrl.isClosed) {
      _positionForwardCtrl.add(_activePlayer.position);
    }
    if (!_playerStateForwardCtrl.isClosed) {
      _playerStateForwardCtrl.add(_activePlayer.playerState);
    }
    playbackState.add(_transformEvent());
  }

  Future<void> _initAudioSession() async {
    try {
      final session = await AudioSession.instance;
      _audioSession = session;
      await session.configure(const AudioSessionConfiguration.music());
      await _becomingNoisySub?.cancel();
      _becomingNoisySub = session.becomingNoisyEventStream.listen((_) {
        unawaited(pause());
      });
      await _interruptionSub?.cancel();
      _interruptionSub = session.interruptionEventStream.listen((event) {
        if (event.begin) {
          switch (event.type) {
            case AudioInterruptionType.duck:
              unawaited(_activePlayer.setVolume(0.3).catchError((_) {}));
            case AudioInterruptionType.pause:
            case AudioInterruptionType.unknown:
              if (_activePlayer.playing) {
                _pausedByInterruption = true;
                unawaited(_activePlayer.pause().catchError((_) {}));
              }
          }
        } else {
          unawaited(_activePlayer.setVolume(1.0).catchError((_) {}));
          if (event.type == AudioInterruptionType.pause &&
              _pausedByInterruption) {
            _pausedByInterruption = false;
            unawaited(_activePlayer.play().catchError((_) {}));
          } else {
            _pausedByInterruption = false;
          }
        }
      });
    } catch (_) {
      // Lingkungan test / desktop tanpa plugin audio_session -> abaikan.
    }
  }

  Future<void> _activateAudioSession() async {
    try {
      var session = _audioSession;
      if (session == null) {
        session = await AudioSession.instance;
        _audioSession = session;
        await session.configure(const AudioSessionConfiguration.music());
      }
      await session.setActive(true);
    } catch (_) {}
  }

  static const maxCacheFiles = 20;
  static const maxCacheBytes = 200 * 1024 * 1024;

  Future<Directory> _cacheDir() async {
    final tmp = await getTemporaryDirectory();
    final dir = Directory('${tmp.path}/audio_cache');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<Directory> _legacyCacheDir() async {
    final docs = await getApplicationDocumentsDirectory();
    return Directory('${docs.path}/audio_cache');
  }

  Future<void> _migrateCacheLocation() async {
    try {
      final legacy = await _legacyCacheDir();
      if (await legacy.exists()) {
        await legacy.delete(recursive: true);
      }
    } catch (_) {}
    await _pruneCache();
  }

  /// Pilih file cache yang harus dihapus supaya sisa file memenuhi DUA
  /// batas: maks. [maxCacheFiles] file terbaru DAN total maks.
  /// [maxCacheBytes]. File terlama dihapus dulu.
  static List<File> selectCacheFilesToDelete(List<File> files) {
    int fileSize(File f) {
      try {
        return f.lengthSync();
      } catch (_) {
        return 0;
      }
    }

    DateTime fileTime(File f) {
      try {
        return f.lastModifiedSync();
      } catch (_) {
        return DateTime.fromMillisecondsSinceEpoch(0);
      }
    }

    final sorted = List<File>.from(files)
      ..sort((a, b) => fileTime(b).compareTo(fileTime(a)));
    final toDelete = <File>[];
    var keptCount = 0;
    var keptBytes = 0;
    for (final f in sorted) {
      final size = fileSize(f);
      final fitsCount = keptCount < maxCacheFiles;
      final fitsBytes = keptBytes + size <= maxCacheBytes;
      if (keptCount == 0 || (fitsCount && fitsBytes)) {
        keptCount++;
        keptBytes += size;
      } else {
        toDelete.add(f);
      }
    }
    return toDelete;
  }

  Future<void> _pruneCache() async {
    try {
      final dir = await _cacheDir();
      final files = await dir
          .list()
          .where((e) => e is File)
          .cast<File>()
          .toList();
      for (final f in selectCacheFilesToDelete(files)) {
        try {
          await f.delete();
        } catch (_) {}
      }
    } catch (_) {}
  }

  File? _currentCacheFile(Directory dir) {
    final track = _currentTrack;
    final url = _currentStreamUrl;
    if (track == null || url == null) return null;
    final key = _cacheKeyFor(track.videoId, url);
    if (key == null) return null;
    return File('${dir.path}/$key.cache');
  }

  Future<void> clearAudioCache() async {
    StreamExtractor.clearMemoryCache();
    for (final getDir in [_cacheDir(), _legacyCacheDir()]) {
      try {
        final dir = await getDir;
        if (!await dir.exists()) continue;
        final keep = _currentCacheFile(dir);
        await for (final e in dir.list()) {
          if (e is File && e.path != keep?.path) {
            try {
              await e.delete();
            } catch (_) {}
          }
        }
      } catch (_) {}
    }
  }

  Future<int> audioCacheSizeBytes() async {
    var total = 0;
    for (final getDir in [_cacheDir(), _legacyCacheDir()]) {
      try {
        final dir = await getDir;
        if (!await dir.exists()) continue;
        await for (final e in dir.list()) {
          if (e is File) {
            try {
              total += await e.length();
            } catch (_) {}
          }
        }
      } catch (_) {}
    }
    return total;
  }

  String? _cacheKeyFor(String videoId, String streamUrl) {
    final m = RegExp(r'[?&]itag=(\d+)').firstMatch(streamUrl);
    if (m == null) return null;
    return '$videoId-${m.group(1)}';
  }

  Future<void> _discardPartialCache() async {
    final track = _currentTrack;
    final url = _currentStreamUrl;
    if (track == null || url == null) return;
    final key = _cacheKeyFor(track.videoId, url);
    if (key == null) return;
    try {
      final dir = await _cacheDir();
      final file = File('${dir.path}/$key.cache');
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  void _onProcessingState(ProcessingState state) {
    _stallTimer?.cancel();
    _stallTimer = null;
    if (state == ProcessingState.completed) {
      unawaited(_pruneCache());
    }
    if (state == ProcessingState.buffering &&
        _hasStartedPlaying &&
        !_recovering &&
        _currentTrack != null &&
        _currentLocalFilePath == null) {
      _stallTimer = Timer(_stallThreshold, () {
        unawaited(_recoverStall());
      });
    }
  }

  void _onPlaybackError() {
    if (_recovering || !_hasStartedPlaying || _currentTrack == null) return;
    if (_currentLocalFilePath != null) return;
    if (!_activePlayer.playing) return;
    unawaited(_recoverStall());
  }

  Future<void> _recoverStall() async {
    final track = _currentTrack;
    if (track == null || _recovering) return;
    if (!_activePlayer.playing) return;
    final generation = _loadGeneration;
    _recovering = true;
    onRecoveryStateChanged?.call(true);
    try {
      var recovered = false;
      for (var attempt = 1;
          attempt <= _maxRecoveryAttempts;
          attempt++) {
        if (generation != _loadGeneration) return;
        final resumePosition = _activePlayer.position;
        await _discardPartialCache();
        final candidates = await StreamExtractor.extractAudioCandidates(
          track.videoId,
          forceRefresh: true,
        );
        if (generation != _loadGeneration) return;
        for (final candidate in candidates.take(StreamExtractor.maxCandidates)) {
          if (generation != _loadGeneration) return;
          try {
            await loadAndPlay(
              track: track,
              streamUrl: candidate.url,
              startPosition: resumePosition,
              skipSegments: _skipSegments,
              isRecoveryAttempt: true,
            );
            recovered = true;
            break;
          } catch (_) {
            continue;
          }
        }
        if (recovered) break;
      }
      if (!recovered && generation == _loadGeneration) {
        onRecoveryFailed?.call(
          'Koneksi putus dan stream tidak bisa dipulihkan. Coba lagi.',
        );
      }
    } finally {
      _recovering = false;
      if (generation == _loadGeneration) {
        onRecoveryStateChanged?.call(false);
      }
    }
  }

  void _syncMediaItemDuration(Duration? dur) {
    final current = mediaItem.value;
    if (dur == null || dur <= Duration.zero || current == null) return;
    if (current.duration != dur) {
      mediaItem.add(current.copyWith(duration: dur));
    }
    playbackState.add(_transformEvent());
  }

  /// Siapkan dan pre-buffer [videoId] ke standby [AudioPlayer] terpisah di
  /// background tanpa mengaktifkan AudioSession, sehingga pergantian lagu
  /// berikutnya berlangsung instan.
  Future<void> prebufferTrack({
    required String videoId,
    required String streamUrl,
    String? localFilePath,
  }) async {
    if (videoId.isEmpty || videoId == _currentTrack?.videoId) return;
    final hasLocal = localFilePath != null && await File(localFilePath).exists();
    if (!hasLocal && streamUrl.isEmpty) return;

    final existing = _standbyPool[videoId];
    if (existing != null) {
      final sameTarget = hasLocal
          ? existing.localFilePath == localFilePath
          : existing.localFilePath == null && existing.streamUrl == streamUrl;
      if (sameTarget) {
        if (!existing.ready && existing.loadFuture != null) {
          await existing.loadFuture;
        }
        return;
      }
      _standbyPool.remove(videoId);
      unawaited(existing.player.dispose().catchError((_) {}));
    }

    while (_standbyPool.length >= maxStandbyPlayers) {
      final oldestKey = _standbyPool.keys.first;
      final evicted = _standbyPool.remove(oldestKey);
      if (evicted != null) {
        unawaited(evicted.player.dispose().catchError((_) {}));
      }
    }

    final standbyPlayer = _createPlayer();
    final entry = _PrebufferedEntry(
      videoId: videoId,
      streamUrl: streamUrl,
      localFilePath: hasLocal ? localFilePath : null,
      player: standbyPlayer,
    );
    _standbyPool[videoId] = entry;

    final source = hasLocal
        ? AudioSource.file(localFilePath)
        : AudioSource.uri(Uri.parse(streamUrl));

    final future = () async {
      try {
        await standbyPlayer
            .setAudioSource(source, preload: true)
            .timeout(const Duration(seconds: 6));
        if (!identical(_standbyPool[videoId], entry)) {
          unawaited(standbyPlayer.dispose().catchError((_) {}));
          return false;
        }
        entry.ready = true;
        return true;
      } catch (_) {
        if (identical(_standbyPool[videoId], entry)) {
          _standbyPool.remove(videoId);
        }
        unawaited(standbyPlayer.dispose().catchError((_) {}));
        return false;
      }
    }();

    entry.loadFuture = future;
    await future;
  }

  /// Pertahankan hanya standby player untuk [keepIds]; buang sisanya agar
  /// memori dan koneksi tidak terbuang saat antrean berubah.
  Future<void> retainPrebufferedIds(Set<String> keepIds) async {
    final toRemove =
        _standbyPool.keys.where((id) => !keepIds.contains(id)).toList();
    for (final id in toRemove) {
      final removed = _standbyPool.remove(id);
      if (removed != null) {
        unawaited(removed.player.dispose().catchError((_) {}));
      }
    }
  }

  Future<void> clearPrebufferedTracks() => retainPrebufferedIds(const {});

  Future<void> loadAndPlay({
    required TrackModel track,
    required String streamUrl,
    String? localFilePath,
    Duration? startPosition,
    List<SkipSegment>? skipSegments,
    bool isRecoveryAttempt = false,
  }) async {
    final item = mediaItemForTrack(track);
    mediaItem.add(item);

    _skipSegments = skipSegments ?? const [];
    await _positionSub?.cancel();
    _positionSub = null;
    _idleReleased = false;
    _pausedByInterruption = false;
    _cancelIdleReleaseTimer();

    _hasStartedPlaying = false;
    _stallTimer?.cancel();
    _stallTimer = null;
    if (!isRecoveryAttempt) _loadGeneration++;
    final myGeneration = _loadGeneration;
    _currentTrack = track;
    _currentStreamUrl = streamUrl;
    _currentLocalFilePath = localFilePath;

    final hasLocalFile =
        localFilePath != null && await File(localFilePath).exists();

    if (!isRecoveryAttempt && myGeneration != _loadGeneration) {
      throw StateError('Pemuatan dibatalkan: lagu lain sudah dipilih.');
    }

    // Cek apakah lagu ini sudah di-prebuffer di standby pool.
    if (!isRecoveryAttempt &&
        startPosition == null &&
        track.videoId.isNotEmpty &&
        _standbyPool.containsKey(track.videoId)) {
      final entry = _standbyPool.remove(track.videoId)!;
      final compatible = hasLocalFile
          ? entry.localFilePath == localFilePath
          : entry.localFilePath == null && entry.streamUrl == streamUrl;
      var readyToSwap = false;
      if (compatible) {
        if (entry.ready) {
          readyToSwap = true;
        } else if (entry.loadFuture != null) {
          try {
            readyToSwap = await entry.loadFuture!
                .timeout(const Duration(seconds: 2), onTimeout: () => false);
          } catch (_) {
            readyToSwap = false;
          }
        }
      }

      if (!isRecoveryAttempt && myGeneration != _loadGeneration) {
        unawaited(entry.player.dispose().catchError((_) {}));
        throw StateError('Pemuatan dibatalkan: lagu lain sudah dipilih.');
      }

      if (readyToSwap) {
        final oldPlayer = _activePlayer;
        if (oldPlayer.playing) {
          try {
            await oldPlayer
                .pause()
                .timeout(const Duration(milliseconds: 500));
          } catch (_) {}
        }
        _attachActivePlayer(entry.player);
        unawaited(oldPlayer.dispose().catchError((_) {}));
        _syncMediaItemDuration(_activePlayer.duration);

        if (!isRecoveryAttempt && myGeneration != _loadGeneration) {
          throw StateError('Pemuatan dibatalkan: lagu lain sudah dipilih.');
        }

        await _activateAudioSession();
        final started = await _playWithTimeout();
        if (!started) {
          throw const PlayStartException(
            'Pemutaran tidak dimulai (audio focus ditolak atau pemutar tidak merespons).',
          );
        }
        _watchSkipSegments();
        return;
      } else {
        unawaited(entry.player.dispose().catchError((_) {}));
      }
    }

    final AudioSource source = hasLocalFile
        ? AudioSource.file(localFilePath)
        : AudioSource.uri(Uri.parse(streamUrl));

    // Pertahankan pause() sebelum setAudioSource untuk mencegah bug klik
    // play 2x, namun hanya bila sedang playing dan dengan timeout singkat.
    if (_activePlayer.playing) {
      try {
        await _activePlayer
            .pause()
            .timeout(const Duration(milliseconds: 500));
      } catch (_) {}
    }

    if (!isRecoveryAttempt && myGeneration != _loadGeneration) {
      throw StateError('Pemuatan dibatalkan: lagu lain sudah dipilih.');
    }

    final resolvedDuration = await _activePlayer
        .setAudioSource(source, initialPosition: startPosition)
        .timeout(const Duration(seconds: 5));
    _syncMediaItemDuration(resolvedDuration ?? _activePlayer.duration);

    if (!isRecoveryAttempt && myGeneration != _loadGeneration) {
      throw StateError('Pemuatan dibatalkan: lagu lain sudah dipilih.');
    }

    await _activateAudioSession();
    final started = await _playWithTimeout();
    if (!started) {
      throw const PlayStartException(
        'Pemutaran tidak dimulai (audio focus ditolak atau pemutar tidak merespons).',
      );
    }
    _watchSkipSegments();
  }

  Future<bool> _playWithTimeout() async {
    try {
      await _activePlayer.play().timeout(const Duration(seconds: 5));
      return true;
    } on TimeoutException {
      try {
        await _activePlayer
            .pause()
            .timeout(const Duration(milliseconds: 500));
      } catch (_) {}
      try {
        await _activePlayer.play().timeout(const Duration(seconds: 5));
        return true;
      } catch (_) {
        return false;
      }
    } catch (_) {
      return false;
    }
  }

  static OmniXMediaItem mediaItemForTrack(TrackModel track) {
    return OmniXMediaItem(
      id: track.videoId.isNotEmpty ? track.videoId : (track.spotifyId ?? ''),
      title: track.title,
      artist: track.artistLine,
      album: track.album?.name,
      duration: track.durationSeconds != null
          ? Duration(seconds: track.durationSeconds!)
          : null,
      artUri: track.bestThumbnailUrl.isNotEmpty
          ? Uri.tryParse(track.bestThumbnailUrl)
          : null,
    );
  }

  Future<void> setQueueItems(
    List<OmniXMediaItem> items, {
    int currentIndex = 0,
  }) async {
    _queueIndex =
        items.isEmpty ? 0 : currentIndex.clamp(0, items.length - 1);
    queue.add(items);
    playbackState.add(_transformEvent());
  }

  void updateSkipSegments(List<SkipSegment> segments) {
    _skipSegments = segments;
    if (_currentTrack != null) {
      _watchSkipSegments();
    }
  }

  void _watchSkipSegments() {
    if (_skipSegments.isEmpty) return;
    unawaited(_positionSub?.cancel());
    _positionSub = null;
    _positionSub = _activePlayer.positionStream.listen((pos) {
      for (final seg in _skipSegments) {
        final start = Duration(
          milliseconds: (seg.startSeconds * 1000).round(),
        );
        final end = Duration(
          milliseconds: (seg.endSeconds * 1000).round(),
        );
        if (pos >= start && pos < end - const Duration(milliseconds: 300)) {
          unawaited(_activePlayer.seek(end));
          break;
        }
      }
    });
  }

  Future<void> play() async {
    if (_idleReleased && _currentTrack != null) {
      final track = _currentTrack!;
      final savedUrl = _currentStreamUrl;
      final savedLocal = _currentLocalFilePath;
      try {
        if (savedLocal != null && await File(savedLocal).exists()) {
          await loadAndPlay(
            track: track,
            streamUrl: savedUrl ?? '',
            localFilePath: savedLocal,
            startPosition: _idlePosition,
            skipSegments: _skipSegments,
          );
          return;
        }
        if (savedUrl != null && savedUrl.isNotEmpty) {
          await loadAndPlay(
            track: track,
            streamUrl: savedUrl,
            startPosition: _idlePosition,
            skipSegments: _skipSegments,
          );
          return;
        }
      } catch (_) {
        // URL kemungkinan sudah kedaluwarsa setelah jeda lama: ekstrak ulang.
        if (track.videoId.isNotEmpty) {
          try {
            final fresh = await StreamExtractor.extractAudioCandidates(
              track.videoId,
              forceRefresh: true,
            );
            for (final candidate
                in fresh.take(StreamExtractor.maxCandidates)) {
              try {
                await loadAndPlay(
                  track: track,
                  streamUrl: candidate.url,
                  startPosition: _idlePosition,
                  skipSegments: _skipSegments,
                );
                return;
              } catch (_) {
                continue;
              }
            }
          } catch (_) {}
        }
        _idleReleased = true;
      }
      return;
    }
    await _activateAudioSession();
    await _playWithTimeout();
  }

  Future<void> pause() {
    _pausedByInterruption = false;
    return _activePlayer.pause();
  }

  Future<void> skipToNext() async {
    onSkipNext?.call();
  }

  Future<void> skipToPrevious() async {
    onSkipPrevious?.call();
  }

  Future<void> seek(Duration position) => _activePlayer.seek(position);

  Future<void> setSpeed(double speed) async {
    _playbackSpeed = speed;
    await _activePlayer.setSpeed(speed);
    playbackState.add(_transformEvent());
  }

  Future<void> setLoopMode(LoopMode mode) async {
    _loopMode = mode;
    await _activePlayer.setLoopMode(mode);
  }

  Future<void> stop() async {
    _stallTimer?.cancel();
    _stallTimer = null;
    _cancelIdleReleaseTimer();
    _idleReleased = false;
    _pausedByInterruption = false;
    _currentTrack = null;
    _currentLocalFilePath = null;
    _loadGeneration++;
    await clearPrebufferedTracks();
    await _positionSub?.cancel();
    await _activePlayer.stop();
    try {
      final session = _audioSession ?? await AudioSession.instance;
      await session.setActive(false);
    } catch (_) {}
    playbackState.add(_transformEvent());
  }

  void _startIdleReleaseTimer() {
    _cancelIdleReleaseTimer();
    _idleReleaseTimer = Timer(_idleReleaseAfter, () {
      unawaited(_releaseIdleResources());
    });
  }

  void _cancelIdleReleaseTimer() {
    _idleReleaseTimer?.cancel();
    _idleReleaseTimer = null;
  }

  Future<void> _releaseIdleResources() async {
    if (_activePlayer.playing || _currentTrack == null || _idleReleased) return;
    _idlePosition = _activePlayer.position;
    _idleReleased = true;
    try {
      await _activePlayer.stop();
    } catch (_) {}
    try {
      final session = _audioSession ?? await AudioSession.instance;
      await session.setActive(false);
    } catch (_) {}
    playbackState.add(_transformEvent());
  }

  OmniXPlaybackState _transformEvent() {
    return OmniXPlaybackState(
      processingState: const {
        ProcessingState.idle: OmniXProcessingState.idle,
        ProcessingState.loading: OmniXProcessingState.loading,
        ProcessingState.buffering: OmniXProcessingState.buffering,
        ProcessingState.ready: OmniXProcessingState.ready,
        ProcessingState.completed: OmniXProcessingState.completed,
      }[_activePlayer.processingState]!,
      playing: _activePlayer.playing,
      updatePosition: _activePlayer.position,
      bufferedPosition: _activePlayer.bufferedPosition,
      speed: _activePlayer.speed,
      queueIndex: _queueIndex,
    );
  }

  Future<void> dispose() async {
    _stallTimer?.cancel();
    _cancelIdleReleaseTimer();
    await clearPrebufferedTracks();
    await _interruptionSub?.cancel();
    await _becomingNoisySub?.cancel();
    await _processingStateSub?.cancel();
    await _playingSub?.cancel();
    await _durationSub?.cancel();
    await _speedSub?.cancel();
    await _playbackEventSub?.cancel();
    await _playbackErrorSub?.cancel();
    await _positionForwardSub?.cancel();
    await _playerStateForwardSub?.cancel();
    await _positionSub?.cancel();
    onRecoveryStateChanged = null;
    onRecoveryFailed = null;
    onSkipNext = null;
    onSkipPrevious = null;
    await _playingForwardCtrl.close();
    await _positionForwardCtrl.close();
    await _durationForwardCtrl.close();
    await _playerStateForwardCtrl.close();
    await playbackState.close();
    await mediaItem.close();
    await queue.close();
    await _activePlayer.dispose();
  }
}
