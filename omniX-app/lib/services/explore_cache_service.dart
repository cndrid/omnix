import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models/track_model.dart';

/// Cache JSON lokal ringan untuk feed Beranda (stale-while-revalidate).
///
/// Membaca/menulis ke direktori sementara agar Beranda langsung menampilkan
/// data terakhir tanpa menunggu jaringan, lalu diperbarui diam-diam di latar
/// belakang. Seluruh operasi I/O bersifat best-effort (tidak pernah throw).
class ExploreCacheService {
  static const _fileName = 'explore_cache_v1.json';
  final Future<File> Function()? _fileResolver;

  const ExploreCacheService({
    Future<File> Function()? fileResolver,
  }) : _fileResolver = fileResolver;

  Future<File> _cacheFile() async {
    if (_fileResolver != null) return _fileResolver();
    final dir = await getTemporaryDirectory();
    return File('${dir.path}/$_fileName');
  }

  Future<ExploreDataModel?> readCached() async {
    try {
      final file = await _cacheFile();
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final model = ExploreDataModel.fromJson(decoded);
      if (model.sections.isEmpty) return null;
      return model;
    } catch (_) {
      return null;
    }
  }

  Future<void> writeCache(ExploreDataModel data) async {
    if (data.sections.isEmpty) return;
    try {
      final file = await _cacheFile();
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(data.toJson()));
    } catch (_) {
      // Cache gagal ditulis bukan error fatal.
    }
  }
}
