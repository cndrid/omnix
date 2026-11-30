import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/track_model.dart';
import '../providers/app_providers.dart';
import '../providers/like_flow.dart';
import '../theme/omnix_theme.dart';
import 'artist_detail_view.dart';
import 'widgets/liquid_glass_box.dart';
import 'widgets/track_artwork.dart';
import 'widgets/track_tile.dart';

/// Halaman detail Album: sampul album, tautan ke halaman artis,
/// tombol Putar Semua & Unduh Semua, dan daftar lagu album.
class AlbumDetailView extends ConsumerStatefulWidget {
  final String albumName;
  final String? artistName;
  final TrackModel? coverTrack;

  const AlbumDetailView({
    super.key,
    required this.albumName,
    this.artistName,
    this.coverTrack,
  });

  @override
  ConsumerState<AlbumDetailView> createState() => _AlbumDetailViewState();
}

class _AlbumDetailViewState extends ConsumerState<AlbumDetailView> {
  late Future<List<TrackModel>> _tracksFuture;

  @override
  void initState() {
    super.initState();
    _tracksFuture = ref.read(apiServiceProvider).getAlbumTracks(
          widget.albumName,
          artistName: widget.artistName,
          limit: 20,
        );
  }

  void _reload() {
    setState(() {
      _tracksFuture = ref.read(apiServiceProvider).getAlbumTracks(
            widget.albumName,
            artistName: widget.artistName,
            limit: 20,
          );
    });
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
          widget.albumName,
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
              child: CircularProgressIndicator(color: scheme.primary),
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
                        'Gagal Memuat Album',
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
          final cover = widget.coverTrack ?? (tracks.isNotEmpty ? tracks.first : null);
          final resolvedArtist = widget.artistName ??
              (tracks.isNotEmpty ? tracks.first.artistLine : null);

          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
            children: [
              LiquidGlassBox(
                tier: GlassTier.glass2,
                borderRadius: OmniXTokens.radiusCard,
                padding: const EdgeInsets.all(20),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (cover != null)
                      TrackArtwork(
                        track: cover,
                        size: 96,
                        borderRadius: OmniXTokens.radiusCard,
                      )
                    else
                      Container(
                        width: 96,
                        height: 96,
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          borderRadius:
                              BorderRadius.circular(OmniXTokens.radiusCard),
                        ),
                        child: Icon(
                          Icons.album_rounded,
                          size: 44,
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                    const SizedBox(width: 18),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Album',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: scheme.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            widget.albumName,
                            style: theme.textTheme.headlineSmall,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (resolvedArtist != null &&
                              resolvedArtist.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            InkWell(
                              onTap: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => ArtistDetailView(
                                      artistName: resolvedArtist,
                                    ),
                                  ),
                                );
                              },
                              child: Text(
                                resolvedArtist,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  color: scheme.primary,
                                  decoration: TextDecoration.underline,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 6),
                          Text(
                            '${tracks.length} lagu',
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
                                label: const Text('Putar Album'),
                              ),
                              OutlinedButton.icon(
                                onPressed: tracks.isEmpty
                                    ? null
                                    : () {
                                        for (final tr in tracks) {
                                          if (!libraryState
                                              .isDownloaded(tr.videoId)) {
                                            libraryCtrl
                                                .toggleOfflineDownload(tr);
                                          }
                                        }
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          const SnackBar(
                                            content: Text(
                                              'Mengunduh lagu album untuk pemutaran offline...',
                                            ),
                                          ),
                                        );
                                      },
                                icon: const Icon(
                                    Icons.download_for_offline_outlined),
                                label: const Text('Unduh Semua'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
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
                  onToggleDownload: () => libraryCtrl.toggleOfflineDownload(tr),
                  onAddToQueue: () {
                    ref.read(playerControllerProvider.notifier).addToQueue(tr);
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
