import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/track_model.dart';
import '../providers/app_providers.dart';
import '../providers/like_flow.dart';
import '../theme/omnix_theme.dart';
import 'album_detail_view.dart';
import 'widgets/liquid_glass_box.dart';
import 'widgets/track_artwork.dart';
import 'widgets/track_tile.dart';

/// Halaman detail Artis: header artis, tombol Putar Semua / Acak,
/// daftar album yang terdeteksi, dan lagu-lagu populer artis tersebut.
class ArtistDetailView extends ConsumerStatefulWidget {
  final String artistName;
  final String? avatarUrl;

  const ArtistDetailView({
    super.key,
    required this.artistName,
    this.avatarUrl,
  });

  @override
  ConsumerState<ArtistDetailView> createState() => _ArtistDetailViewState();
}

class _ArtistDetailViewState extends ConsumerState<ArtistDetailView> {
  late Future<List<TrackModel>> _tracksFuture;
  String? _resolvedAvatarUrl;

  @override
  void initState() {
    super.initState();
    _resolvedAvatarUrl = widget.avatarUrl;
    _tracksFuture = ref
        .read(apiServiceProvider)
        .getArtistTracks(widget.artistName, limit: 20);
    if (_resolvedAvatarUrl == null || _resolvedAvatarUrl!.isEmpty) {
      _loadArtistAvatar();
    }
  }

  Future<void> _loadArtistAvatar() async {
    try {
      final profile =
          await ref.read(apiServiceProvider).getArtistProfile(widget.artistName);
      if (mounted && profile != null && profile.imageUrl.isNotEmpty) {
        setState(() => _resolvedAvatarUrl = profile.imageUrl);
      }
    } catch (_) {}
  }

  void _reload() {
    setState(() {
      _tracksFuture = ref
          .read(apiServiceProvider)
          .getArtistTracks(widget.artistName, limit: 20);
    });
  }

  List<(String, TrackModel)> _extractAlbums(List<TrackModel> tracks) {
    final seen = <String>{};
    final albums = <(String, TrackModel)>[];
    for (final t in tracks) {
      final albumName = t.album?.name.trim() ?? '';
      if (albumName.isNotEmpty && seen.add(albumName.toLowerCase())) {
        albums.add((albumName, t));
      }
    }
    return albums;
  }

  @override
  Widget build(BuildContext context) {
    final playerState = ref.watch(playerControllerProvider);
    final libraryState = ref.watch(libraryProvider);
    final libraryCtrl = ref.read(libraryProvider.notifier);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.artistName,
          overflow: TextOverflow.ellipsis,
        ),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
      ),
      body: FutureBuilder<List<TrackModel>>(
        future: _tracksFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: scheme.primary),
                  const SizedBox(height: 12),
                  Text(
                    'Memuat katalog ${widget.artistName}...',
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
              ),
            );
          }

          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: LiquidGlassBox(
                  tier: GlassTier.glass2,
                  borderRadius: OmniXTokens.radiusCard,
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Gagal Memuat Halaman Artis',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        snapshot.error.toString(),
                        style: theme.textTheme.bodyMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _reload,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Coba Lagi'),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }

          final tracks = snapshot.data ?? const [];
          final albums = _extractAlbums(tracks);
          final heroTrack = tracks.isNotEmpty ? tracks.first : null;

          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
            children: [
              LiquidGlassBox(
                tier: GlassTier.glass2,
                borderRadius: OmniXTokens.radiusCard,
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    if (_resolvedAvatarUrl != null &&
                        _resolvedAvatarUrl!.isNotEmpty)
                      ClipOval(
                        child: Image.network(
                          _resolvedAvatarUrl!,
                          width: 84,
                          height: 84,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => heroTrack != null
                              ? TrackArtwork(
                                  track: heroTrack,
                                  size: 84,
                                  borderRadius: 42,
                                )
                              : CircleAvatar(
                                  radius: 42,
                                  backgroundColor: scheme.primaryContainer,
                                  child: Icon(
                                    Icons.person_rounded,
                                    size: 42,
                                    color: scheme.onPrimaryContainer,
                                  ),
                                ),
                        ),
                      )
                    else if (heroTrack != null)
                      ClipOval(
                        child: TrackArtwork(
                          track: heroTrack,
                          size: 84,
                          borderRadius: 42,
                        ),
                      )
                    else
                      CircleAvatar(
                        radius: 42,
                        backgroundColor: scheme.primaryContainer,
                        child: Icon(
                          Icons.person_rounded,
                          size: 42,
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                    const SizedBox(width: 18),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Artis',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: scheme.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            widget.artistName,
                            style: theme.textTheme.headlineSmall,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${tracks.length} lagu ditemukan',
                            style: theme.textTheme.bodyMedium,
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            children: [
                              FilledButton.icon(
                                onPressed: tracks.isEmpty
                                    ? null
                                    : () {
                                        ref
                                            .read(playerControllerProvider
                                                .notifier)
                                            .selectTrack(
                                              tracks.first,
                                              customQueue: tracks,
                                            );
                                      },
                                icon: const Icon(Icons.play_arrow_rounded),
                                label: const Text('Putar Semua'),
                              ),
                              OutlinedButton.icon(
                                onPressed: tracks.isEmpty
                                    ? null
                                    : () {
                                        final shuffled =
                                            List<TrackModel>.from(tracks)
                                              ..shuffle();
                                        ref
                                            .read(playerControllerProvider
                                                .notifier)
                                            .selectTrack(
                                              shuffled.first,
                                              customQueue: shuffled,
                                            );
                                      },
                                icon: const Icon(Icons.shuffle_rounded),
                                label: const Text('Acak'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (albums.isNotEmpty) ...[
                const SizedBox(height: 24),
                Text('Album', style: theme.textTheme.titleLarge),
                const SizedBox(height: 12),
                SizedBox(
                  height: 188,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: albums.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 12),
                    itemBuilder: (context, idx) {
                      final (albumName, sampleTrack) = albums[idx];
                      return InkWell(
                        borderRadius:
                            BorderRadius.circular(OmniXTokens.radiusCard),
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => AlbumDetailView(
                                albumName: albumName,
                                artistName: widget.artistName,
                                coverTrack: sampleTrack,
                              ),
                            ),
                          );
                        },
                        child: SizedBox(
                          width: 136,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              TrackArtwork(
                                track: sampleTrack,
                                size: 136,
                                borderRadius: OmniXTokens.radiusCard,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                albumName,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
              const SizedBox(height: 24),
              Text('Lagu Populer', style: theme.textTheme.titleLarge),
              const SizedBox(height: 12),
              if (tracks.isEmpty)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    child: Text(
                      'Belum ada lagu yang ditemukan untuk ${widget.artistName}.',
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                )
              else
                for (final tr in tracks) ...[
                  TrackTile(
                    track: tr,
                    isActive: playerState.currentTrack?.videoId == tr.videoId &&
                        tr.videoId.isNotEmpty,
                    isPlaying: playerState.isPlaying &&
                        playerState.currentTrack?.videoId == tr.videoId &&
                        tr.videoId.isNotEmpty,
                    isLiked: libraryState.isLiked(tr.videoId),
                    isDownloaded: libraryState.isDownloaded(tr.videoId),
                    onPlay: () {
                      ref.read(playerControllerProvider.notifier).selectTrack(
                            tr,
                            customQueue: tracks,
                          );
                    },
                    onToggleLike: () => LikeFlow.toggleLikeWithResult(
                      ref,
                      tr,
                      context: context,
                    ),
                    onToggleDownload: () =>
                        libraryCtrl.toggleOfflineDownload(tr),
                    onAddToQueue: () {
                      ref
                          .read(playerControllerProvider.notifier)
                          .addToQueue(tr);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Ditambahkan ke antrean: ${tr.title}'),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                ],
            ],
          );
        },
      ),
    );
  }
}
