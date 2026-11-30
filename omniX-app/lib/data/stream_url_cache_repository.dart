import 'dart:convert';
import 'package:drift/drift.dart';

import '../services/stream_extractor.dart';
import 'local_db.dart';

/// Cache persisten URL stream audio di Drift (SQLite HP).
///
/// Menyimpan daftar kandidat URL per `videoId` dengan batas kedaluwarsa sesuai
/// parameter `expire` dari server (fallback 5 jam) agar putar ulang setelah
/// aplikasi ditutup-buka tetap 0 ms tanpa ekstraksi ulang.
class StreamUrlCacheRepository implements StreamUrlCacheStore {
  static const int maxCachedEntries = 200;

  final AppDatabase _db;

  StreamUrlCacheRepository(this._db);

  @override
  Future<List<AudioCandidate>?> getValidCandidates(
    String videoId, {
    DateTime? now,
  }) async {
    final row = await (_db.select(_db.streamUrlCacheLocal)
          ..where((t) => t.videoId.equals(videoId)))
        .getSingleOrNull();
    if (row == null) return null;

    if (!StreamExtractor.isNotExpired(row.expiresAtMs, now: now)) {
      await invalidate(videoId);
      return null;
    }

    try {
      final decoded = jsonDecode(row.candidatesJson);
      if (decoded is! List) {
        await invalidate(videoId);
        return null;
      }
      final candidates = <AudioCandidate>[];
      for (final item in decoded) {
        if (item is Map<String, dynamic>) {
          final parsed = AudioCandidate.fromJson(item);
          if (parsed.url.isNotEmpty) {
            candidates.add(parsed);
          }
        } else if (item is Map) {
          final parsed = AudioCandidate.fromJson(
            item.map((k, v) => MapEntry(k.toString(), v)),
          );
          if (parsed.url.isNotEmpty) {
            candidates.add(parsed);
          }
        }
      }
      if (candidates.isEmpty) {
        await invalidate(videoId);
        return null;
      }
      return candidates;
    } catch (_) {
      await invalidate(videoId);
      return null;
    }
  }

  @override
  Future<void> saveCandidates(
    String videoId,
    List<AudioCandidate> candidates, {
    DateTime? now,
  }) async {
    if (videoId.isEmpty || candidates.isEmpty) return;

    final current = now ?? DateTime.now();
    final nowMs = current.millisecondsSinceEpoch;
    final expiresAtMs = StreamExtractor.resolveExpiresAtMs(
      candidates,
      now: current,
    );
    String? cpn;
    for (final c in candidates) {
      cpn = c.cpn ?? StreamExtractor.extractCpn(c.url);
      if (cpn != null && cpn.isNotEmpty) break;
    }

    final payload = jsonEncode(candidates.map((c) => c.toJson()).toList());
    await _db.into(_db.streamUrlCacheLocal).insertOnConflictUpdate(
          StreamUrlCacheLocalCompanion.insert(
            videoId: videoId,
            candidatesJson: payload,
            expiresAtMs: expiresAtMs,
            cpn: Value(cpn),
            fetchedAtMs: nowMs,
          ),
        );

    await _pruneIfNeeded(current);
  }

  Future<void> _pruneIfNeeded(DateTime now) async {
    final allRows = await (_db.select(_db.streamUrlCacheLocal)
          ..orderBy([(t) => OrderingTerm.asc(t.fetchedAtMs)]))
        .get();
    if (allRows.length <= maxCachedEntries) return;

    final idsToDelete = <String>[];
    var remaining = allRows.length;

    for (final row in allRows) {
      if (!StreamExtractor.isNotExpired(row.expiresAtMs, now: now)) {
        idsToDelete.add(row.videoId);
        remaining--;
      }
    }

    if (remaining > maxCachedEntries) {
      for (final row in allRows) {
        if (remaining <= maxCachedEntries) break;
        if (idsToDelete.contains(row.videoId)) continue;
        idsToDelete.add(row.videoId);
        remaining--;
      }
    }

    if (idsToDelete.isNotEmpty) {
      await (_db.delete(_db.streamUrlCacheLocal)
            ..where((t) => t.videoId.isIn(idsToDelete)))
          .go();
    }
  }

  @override
  Future<void> invalidate(String videoId) async {
    await (_db.delete(_db.streamUrlCacheLocal)
          ..where((t) => t.videoId.equals(videoId)))
        .go();
  }

  @override
  Future<void> clearAll() async {
    await _db.delete(_db.streamUrlCacheLocal).go();
  }
}
