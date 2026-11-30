import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../models/track_model.dart';
import 'stream_extractor.dart';

/// Layanan unduhan offline nyata ke penyimpanan lokal aplikasi.
///
/// File audio disimpan di `{ApplicationDocumentsDirectory}/offline_audio/{videoId}.m4a`
/// beserta metadata di `manifest.json` sehingga lagu tetap tersedia dan bisa
/// diputar ulang meskipun perangkat tanpa internet.
class OfflineDownloadService {
  static const _chromeUa =
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';

  Future<Directory> _offlineDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/offline_audio');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> _manifestFile() async {
    final dir = await _offlineDir();
    return File('${dir.path}/manifest.json');
  }

  Future<File> _audioFile(String videoId) async {
    final dir = await _offlineDir();
    return File('${dir.path}/$videoId.m4a');
  }

  /// Kembalikan path lokal file audio jika sudah terunduh dan tidak kosong.
  Future<String?> getLocalAudioPath(String videoId) async {
    if (videoId.isEmpty) return null;
    try {
      final file = await _audioFile(videoId);
      if (await file.exists() && await file.length() > 0) {
        return file.path;
      }
    } catch (_) {}
    return null;
  }

  /// Muat daftar lagu yang sudah terunduh dari manifest.json lokal.
  Future<List<TrackModel>> loadDownloadedTracks() async {
    try {
      final manifest = await _manifestFile();
      if (!await manifest.exists()) return const [];
      final raw = jsonDecode(await manifest.readAsString());
      if (raw is! List) return const [];
      final valid = <TrackModel>[];
      for (final item in raw) {
        if (item is! Map<String, dynamic>) continue;
        final track = TrackModel.fromJson(item);
        if (track.videoId.isEmpty) continue;
        final local = await getLocalAudioPath(track.videoId);
        if (local != null) {
          valid.add(track);
        }
      }
      return valid;
    } catch (_) {
      return const [];
    }
  }

  Future<void> _saveManifest(List<TrackModel> tracks) async {
    try {
      final manifest = await _manifestFile();
      final encoded = jsonEncode(tracks.map(_trackToJson).toList());
      await manifest.writeAsString(encoded);
    } catch (_) {}
  }

  /// Unduh audio untuk [track] ke penyimpanan lokal dan perbarui manifest.
  /// Mengembalikan path file lokal jika berhasil.
  Future<String> downloadTrack(
    TrackModel track, {
    void Function(double progress)? onProgress,
  }) async {
    if (track.videoId.isEmpty) {
      throw StateError('Video ID kosong, tidak dapat mengunduh lagu.');
    }
    final existing = await getLocalAudioPath(track.videoId);
    if (existing != null) {
      onProgress?.call(1.0);
      return existing;
    }

    final candidates =
        await StreamExtractor.extractAudioCandidates(track.videoId);
    if (candidates.isEmpty) {
      throw StateError('Stream audio tidak ditemukan untuk diunduh.');
    }

    final targetFile = await _audioFile(track.videoId);
    final tempFile = File('${targetFile.path}.part');
    Object? lastError;

    for (final candidate in candidates) {
      final client = http.Client();
      try {
        final req = http.Request('GET', Uri.parse(candidate.url))
          ..headers['User-Agent'] = _chromeUa;
        final resp = await client.send(req).timeout(const Duration(seconds: 25));
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          lastError = HttpException('HTTP ${resp.statusCode}');
          continue;
        }
        final totalBytes = resp.contentLength ?? 0;
        var received = 0;
        final sink = tempFile.openWrite();
        try {
          await for (final chunk in resp.stream) {
            sink.add(chunk);
            received += chunk.length;
            if (totalBytes > 0) {
              onProgress?.call((received / totalBytes).clamp(0.0, 1.0));
            }
          }
          await sink.flush();
        } finally {
          await sink.close();
        }

        if (received <= 0) {
          if (await tempFile.exists()) await tempFile.delete();
          lastError = StateError('File unduhan kosong.');
          continue;
        }

        if (await targetFile.exists()) await targetFile.delete();
        await tempFile.rename(targetFile.path);
        onProgress?.call(1.0);

        final current = await loadDownloadedTracks();
        final updated = [
          track,
          ...current.where((t) => t.videoId != track.videoId),
        ];
        await _saveManifest(updated);
        return targetFile.path;
      } catch (e) {
        lastError = e;
        try {
          if (await tempFile.exists()) await tempFile.delete();
        } catch (_) {}
      } finally {
        client.close();
      }
    }

    throw StateError('Gagal mengunduh "${track.title}": $lastError');
  }

  /// Hapus file unduhan offline untuk [videoId] dan perbarui manifest.
  Future<void> deleteDownload(String videoId) async {
    if (videoId.isEmpty) return;
    try {
      final file = await _audioFile(videoId);
      if (await file.exists()) await file.delete();
    } catch (_) {}
    final current = await loadDownloadedTracks();
    await _saveManifest(
      current.where((t) => t.videoId != videoId).toList(),
    );
  }

  /// Total ukuran penyimpanan unduhan offline dalam byte.
  Future<int> totalDownloadBytes() async {
    try {
      final dir = await _offlineDir();
      var total = 0;
      await for (final entry in dir.list()) {
        if (entry is File && entry.path.endsWith('.m4a')) {
          try {
            total += await entry.length();
          } catch (_) {}
        }
      }
      return total;
    } catch (_) {
      return 0;
    }
  }

  Map<String, dynamic> _trackToJson(TrackModel t) {
    return {
      'video_id': t.videoId,
      'title': t.title,
      'artists': [
        for (final a in t.artists) {'name': a.name, 'id': a.id},
      ],
      if (t.album != null)
        'album': {'name': t.album!.name, 'id': t.album!.id},
      'duration': t.duration,
      'duration_seconds': t.durationSeconds,
      'thumbnails': [
        for (final th in t.thumbnails)
          {'url': th.url, 'width': th.width, 'height': th.height},
      ],
      'is_explicit': t.isExplicit,
      'result_type': t.resultType,
      'category': t.category,
      'audio_quality_badge': t.audioQualityBadge,
      if (t.spotifyId != null) 'spotify_id': t.spotifyId,
    };
  }
}
