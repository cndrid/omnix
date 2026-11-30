import 'dart:async';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import 'shared_stream_client.dart';

/// Kandidat audio beserta info formatnya (untuk label format asli).
class AudioCandidate {
  final String url;
  final String mimeType;
  final int bitrateKbps;
  final String? cpn;

  const AudioCandidate({
    required this.url,
    required this.mimeType,
    required this.bitrateKbps,
    this.cpn,
  });

  Map<String, dynamic> toJson() => {
        'url': url,
        'mimeType': mimeType,
        'bitrateKbps': bitrateKbps,
        if (cpn != null) 'cpn': cpn,
      };

  factory AudioCandidate.fromJson(Map<String, dynamic> json) {
    final rawBitrate = json['bitrateKbps'];
    return AudioCandidate(
      url: (json['url'] as String?) ?? '',
      mimeType: (json['mimeType'] as String?) ?? '',
      bitrateKbps: rawBitrate is num ? rawBitrate.toInt() : 0,
      cpn: json['cpn'] as String?,
    );
  }
}

/// Kontrak cache persisten URL stream audio (diimplementasikan di Drift).
/// Dipisahkan dari layanan agar [StreamExtractor] tetap lepas dari Flutter/Drift.
abstract class StreamUrlCacheStore {
  Future<List<AudioCandidate>?> getValidCandidates(
    String videoId, {
    DateTime? now,
  });

  Future<void> saveCandidates(
    String videoId,
    List<AudioCandidate> candidates, {
    DateTime? now,
  });

  Future<void> invalidate(String videoId);

  Future<void> clearAll();
}

class _CachedCandidates {
  final List<AudioCandidate> candidates;
  final int expiresAtMs;
  final DateTime fetchedAt;

  const _CachedCandidates({
    required this.candidates,
    required this.expiresAtMs,
    required this.fetchedAt,
  });
}

/// Ekstraksi direct stream URL langsung di HP pengguna.
///
/// Alasan: IP server Fly.io diblokir platform untuk pengambilan stream,
/// sedangkan request dari IP HP (Wi-Fi rumah / seluler) tidak diblokir.
/// Sejak arsitektur client-side, SEMUA logika (pencarian, metadata,
/// ekstraksi) jalan di HP — tidak ada lagi backend di tengah jalan.
///
/// Optimasi kecepatan putar & cache:
/// - Memakai client mobile InnerTube (`androidSdkless`, `ios`, `androidVr`)
///   dengan `requireWatchPage: false` lebih dulu agar tidak mengunduh halaman
///   watch penuh maupun menjalankan JS deciphering di jalur start.
/// - Deduplikasi request `in-flight` per `videoId` supaya prefetch dan
///   pemutaran tidak memanggil `getManifest` dua kali bersamaan.
/// - Cache L1 di memori + L2 persisten di Drift dibatasi `expire` asli server
///   (fallback 5 jam) dengan margin aman 5 menit.
/// - Kandidat dibatasi maks. 3 pilihan terbaik (`mp4`, `webm`, dan `muxed`).
class StreamExtractor {
  static const _fastClientTimeout = Duration(seconds: 6);
  static const _fallbackTimeout = Duration(seconds: 10);

  static const Duration _expirySafetyMargin = Duration(minutes: 5);
  static const Duration _fallbackCacheTtl = Duration(hours: 5);
  static const int maxCandidates = 3;
  static const _maxCachedVideoIds = 200;

  static final Map<String, _CachedCandidates> _candidatesCache = {};
  static final Map<String, Future<List<AudioCandidate>>> _inFlight = {};
  static StreamUrlCacheStore? _persistentCache;

  /// Pasang store cache persisten (Drift) saat inisialisasi aplikasi.
  static void attachPersistentCache(StreamUrlCacheStore? store) {
    _persistentCache = store;
  }

  /// Bersihkan cache URL di memori (mis. saat clear cache atau unit test).
  static void clearMemoryCache() {
    _candidatesCache.clear();
  }

  /// Hapus cache L1 (memori) & L2 (Drift) untuk satu [videoId].
  static Future<void> invalidateCache(String videoId) async {
    _candidatesCache.remove(videoId);
    final store = _persistentCache;
    if (store != null) {
      try {
        await store.invalidate(videoId);
      } catch (_) {}
    }
  }

  /// Ambil timestamp kedaluwarsa (ms epoch) dari parameter `expire` URL server;
  /// fallback 5 jam ke depan bila tidak ada.
  static int resolveExpiresAtMs(
    List<AudioCandidate> candidates, {
    DateTime? now,
  }) {
    for (final c in candidates) {
      final rawExpire = Uri.tryParse(c.url)?.queryParameters['expire'];
      if (rawExpire == null || rawExpire.isEmpty) continue;
      final expireSec = int.tryParse(rawExpire);
      if (expireSec != null && expireSec > 0) {
        return expireSec * 1000;
      }
    }
    final base = now ?? DateTime.now();
    return base.millisecondsSinceEpoch + _fallbackCacheTtl.inMilliseconds;
  }

  /// Ekstrak parameter `cpn` dari URL stream bila tersedia.
  static String? extractCpn(String url) {
    final v = Uri.tryParse(url)?.queryParameters['cpn'];
    return (v == null || v.isEmpty) ? null : v;
  }

  /// True bila timestamp [expiresAtMs] masih berada di luar margin aman 5 menit.
  static bool isNotExpired(int expiresAtMs, {DateTime? now}) {
    final currentMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
    return expiresAtMs > currentMs + _expirySafetyMargin.inMilliseconds;
  }

  /// Pilih maksimal [maxCount] kandidat beragam (prioritas: `audio/mp4`
  /// terbaik, `audio/webm` terbaik, `muxed` terbaik, lalu sisa bitrate tinggi).
  static List<AudioCandidate> selectTopCandidates(
    List<AudioCandidate> audioOnly,
    List<AudioCandidate> muxed, {
    int maxCount = maxCandidates,
  }) {
    if (maxCount <= 0) return const [];
    final selected = <AudioCandidate>[];
    final seenUrls = <String>{};

    void tryAdd(AudioCandidate? candidate) {
      if (candidate == null || selected.length >= maxCount) return;
      if (candidate.url.isEmpty) return;
      if (seenUrls.add(candidate.url)) {
        selected.add(candidate);
      }
    }

    AudioCandidate? firstMatching(
      List<AudioCandidate> list,
      bool Function(AudioCandidate c) test,
    ) {
      for (final c in list) {
        if (test(c) && !seenUrls.contains(c.url)) return c;
      }
      return null;
    }

    final bestMp4 = firstMatching(
      audioOnly,
      (c) => c.mimeType.toLowerCase().contains('mp4'),
    );
    tryAdd(bestMp4 ?? (audioOnly.isNotEmpty ? audioOnly.first : null));

    final bestWebm = firstMatching(
      audioOnly,
      (c) => c.mimeType.toLowerCase().contains('webm'),
    );
    tryAdd(bestWebm ?? firstMatching(audioOnly, (_) => true));

    if (muxed.isNotEmpty) {
      tryAdd(muxed.first);
    }

    for (final c in audioOnly) {
      if (selected.length >= maxCount) break;
      tryAdd(c);
    }
    for (final c in muxed) {
      if (selected.length >= maxCount) break;
      tryAdd(c);
    }
    return selected;
  }

  /// URL audio-only terbaik untuk [videoId], atau null kalau gagal.
  static Future<String?> extractAudioUrl(String videoId) async {
    final urls = await extractAudioUrls(videoId);
    return urls.isEmpty ? null : urls.first;
  }

  /// Info format audio terbaik (URL + mime + bitrate asli), atau null.
  static Future<AudioCandidate?> extractBestAudioInfo(
    String videoId,
  ) async {
    final candidates = await extractAudioCandidates(videoId);
    return candidates.isEmpty ? null : candidates.first;
  }

  /// Daftar kandidat URL audio untuk [videoId], terurut dari yang terbaik.
  static Future<List<String>> extractAudioUrls(String videoId) async {
    final candidates = await extractAudioCandidates(videoId);
    return candidates.map((c) => c.url).toList();
  }

  /// Ambil kandidat stream audio untuk [videoId] dari L1 (memori), L2 (Drift),
  /// atau ekstraksi InnerTube client-side dengan deduplikasi in-flight.
  ///
  /// [forceRefresh] = true mengabaikan L1 & L2 serta menghapus entri lama.
  /// Tidak pernah throw: gagal total -> list kosong.
  static Future<List<AudioCandidate>> extractAudioCandidates(
    String videoId, {
    bool forceRefresh = false,
  }) async {
    if (videoId.isEmpty) return const [];

    if (forceRefresh) {
      _candidatesCache.remove(videoId);
      final store = _persistentCache;
      if (store != null) {
        unawaited(store.invalidate(videoId).catchError((_) {}));
      }
    } else {
      final cached = _candidatesCache[videoId];
      if (cached != null) {
        if (isNotExpired(cached.expiresAtMs)) {
          return cached.candidates;
        }
        _candidatesCache.remove(videoId);
      }

      final store = _persistentCache;
      if (store != null) {
        try {
          final persisted = await store.getValidCandidates(videoId);
          if (persisted != null && persisted.isNotEmpty) {
            _candidatesCache[videoId] = _CachedCandidates(
              candidates: persisted,
              expiresAtMs: resolveExpiresAtMs(persisted),
              fetchedAt: DateTime.now(),
            );
            _pruneMemoryCache();
            return persisted;
          }
        } catch (_) {}
      }

      final existingFlight = _inFlight[videoId];
      if (existingFlight != null) {
        return await existingFlight;
      }
    }

    late final Future<List<AudioCandidate>> flight;
    flight = _fetchAndCache(videoId);
    _inFlight[videoId] = flight;
    try {
      return await flight;
    } finally {
      if (identical(_inFlight[videoId], flight)) {
        _inFlight.remove(videoId);
      }
    }
  }

  static Future<List<AudioCandidate>> _fetchAndCache(String videoId) async {
    final candidates = await _directCandidates(videoId);
    if (candidates.isNotEmpty) {
      final now = DateTime.now();
      final expiresAtMs = resolveExpiresAtMs(candidates, now: now);
      _candidatesCache[videoId] = _CachedCandidates(
        candidates: candidates,
        expiresAtMs: expiresAtMs,
        fetchedAt: now,
      );
      _pruneMemoryCache();
      final store = _persistentCache;
      if (store != null) {
        unawaited(
          store.saveCandidates(videoId, candidates, now: now).catchError((_) {}),
        );
      }
    }
    return candidates;
  }

  static void _pruneMemoryCache() {
    if (_candidatesCache.length <= _maxCachedVideoIds) return;
    final sorted = _candidatesCache.entries.toList()
      ..sort((a, b) => a.value.fetchedAt.compareTo(b.value.fetchedAt));
    for (final e in sorted.take(
      _candidatesCache.length - _maxCachedVideoIds + 50,
    )) {
      _candidatesCache.remove(e.key);
    }
  }

  static List<AudioCandidate> _manifestToCandidates(StreamManifest manifest) {
    final audioOnly = manifest.audioOnly.toList();
    audioOnly.sort((a, b) {
      final aMp4 = a.container.name == 'mp4' ? 0 : 1;
      final bMp4 = b.container.name == 'mp4' ? 0 : 1;
      if (aMp4 != bMp4) return aMp4 - bMp4;
      return b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond);
    });
    final audioCandidates = audioOnly.map((s) {
      final url = s.url.toString();
      return AudioCandidate(
        url: url,
        mimeType: 'audio/${s.container.name}',
        bitrateKbps: s.bitrate.bitsPerSecond ~/ 1000,
        cpn: extractCpn(url),
      );
    }).toList();

    final muxed = manifest.muxed.toList();
    muxed.sort(
      (a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond),
    );
    final muxedCandidates = muxed.map((s) {
      final url = s.url.toString();
      return AudioCandidate(
        url: url,
        mimeType: 'video/${s.container.name}',
        bitrateKbps: s.bitrate.bitsPerSecond ~/ 1000,
        cpn: extractCpn(url),
      );
    }).toList();

    return selectTopCandidates(audioCandidates, muxedCandidates);
  }

  static Future<List<AudioCandidate>> _directCandidates(
    String videoId,
  ) async {
    final streamsClient = SharedStreamClient.instance.videos.streamsClient;
    final fastClients = <YoutubeApiClient>[
      YoutubeApiClient.androidSdkless,
      YoutubeApiClient.ios,
      YoutubeApiClient.androidVr,
    ];

    for (final client in fastClients) {
      try {
        final manifest = await streamsClient
            .getManifest(
              videoId,
              ytClients: [client],
              requireWatchPage: false,
            )
            .timeout(_fastClientTimeout);
        final candidates = _manifestToCandidates(manifest);
        if (candidates.isNotEmpty) return candidates;
      } catch (_) {
        continue;
      }
    }

    try {
      final manifest =
          await streamsClient.getManifest(videoId).timeout(_fallbackTimeout);
      return _manifestToCandidates(manifest);
    } catch (_) {
      return const [];
    }
  }

  /// URL video muxed (audio + video dalam satu file, itag 18/22) terbaik
  /// untuk [videoId], atau null kalau gagal / tidak ada stream muxed.
  static Future<String?> extractVideoUrl(String videoId) async {
    try {
      final manifest = await SharedStreamClient
          .instance.videos.streamsClient
          .getManifest(
            videoId,
            ytClients: [YoutubeApiClient.androidSdkless, YoutubeApiClient.ios],
            requireWatchPage: false,
          )
          .timeout(_fallbackTimeout);
      final muxed = manifest.muxed.toList();
      if (muxed.isEmpty) return null;
      muxed.sort(
        (a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond),
      );
      return muxed.first.url.toString();
    } catch (_) {
      return null;
    }
  }
}
