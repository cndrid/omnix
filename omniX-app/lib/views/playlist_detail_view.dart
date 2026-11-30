import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/track_model.dart';
import '../providers/app_providers.dart';
import '../providers/like_flow.dart';
import '../theme/omnix_theme.dart';
import 'widgets/liquid_glass_box.dart';
import 'widgets/track_artwork.dart';
import 'widgets/track_tile.dart';

/// Halaman detail Playlist: mendukung playlist buatan pengguna
/// ([userPlaylistId]) maupun playlist eksternal dari hasil pencarian
/// ([externalPlaylistId] + [externalTitle]).
class PlaylistDetailView extends ConsumerStatefulWidget {
  final String? userPlaylistId;
  final String? externalPlaylistId;
  final String? externalTitle;

  const PlaylistDetailView.user({
    super.key,
    required String playlistId,
  })  : userPlaylistId = playlistId,
        externalPlaylistId = null,
        externalTitle = null;

  const PlaylistDetailView.external({
    super.key,
    required String playlistId,
    required String title,
  })  : userPlaylistId = null,
        externalPlaylistId = playlistId,
        externalTitle = title;

  @override
  ConsumerState<PlaylistDetailView> createState() => _PlaylistDetailViewState();
}

class _PlaylistDetailViewState extends ConsumerState<PlaylistDetailView> {
  Future<List<TrackModel>>? _externalFuture;

  @override
  void initState() {
    super.initState();
    if (widget.externalPlaylistId != null) {
      _externalFuture = ref
          .read(apiServiceProvider)
          .getPlaylistVideos(widget.externalPlaylistId!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final libraryState = ref.watch(libraryProvider);
    final libraryCtrl = ref.read(libraryProvider.notifier);
    final playerState = ref.watch(playerControllerProvider);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (widget.userPlaylistId != null) {
      final matching = libraryState.playlists
          .where((p) => p.id == widget.userPlaylistId)
          .toList();
      if (matching.isEmpty) {
        return Scaffold(
          appBar: AppBar(title: const Text('Playlist')),
          body: const Center(child: Text('Playlist sudah dihapus.')),
        );
      }
      final playlist = matching.first;
      return _buildContent(
        context: context,
        title: playlist.name,
        description: playlist.description,
        tracks: playlist.tracks,
        isUserPlaylist: true,
        userPlaylist: playlist,
        playerState: playerState,
        libraryState: libraryState,
        libraryCtrl: libraryCtrl,
        theme: theme,
        scheme: scheme,
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.externalTitle ?? 'Playlist',
          overflow: TextOverflow.ellipsis,
        ),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
      ),
      body: FutureBuilder<List<TrackModel>>(
        future: _externalFuture,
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
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Gagal memuat isi playlist.',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: () {
                        setState(() {
                          _externalFuture = ref
                              .read(apiServiceProvider)
                              .getPlaylistVideos(widget.externalPlaylistId!);
                        });
                      },
                      icon: const Icon(Icons.refresh),
                      label: const Text('Coba Lagi'),
                    ),
                  ],
                ),
              ),
            );
          }
          final tracks = snapshot.data ?? const [];
          return _buildBody(
            context: context,
            title: widget.externalTitle ?? 'Playlist',
            description: '${tracks.length} lagu dari katalog',
            tracks: tracks,
            isUserPlaylist: false,
            userPlaylist: null,
            playerState: playerState,
            libraryState: libraryState,
            libraryCtrl: libraryCtrl,
            theme: theme,
            scheme: scheme,
          );
        },
      ),
    );
  }

  Widget _buildContent({
    required BuildContext context,
    required String title,
    required String description,
    required List<TrackModel> tracks,
    required bool isUserPlaylist,
    required UserPlaylistModel? userPlaylist,
    required PlayerViewState playerState,
    required LibraryState libraryState,
    required LibraryController libraryCtrl,
    required ThemeData theme,
    required ColorScheme scheme,
  }) {
    return Scaffold(
      appBar: AppBar(
        title: Text(title, overflow: TextOverflow.ellipsis),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
      ),
      body: _buildBody(
        context: context,
        title: title,
        description: description,
        tracks: tracks,
        isUserPlaylist: isUserPlaylist,
        userPlaylist: userPlaylist,
        playerState: playerState,
        libraryState: libraryState,
        libraryCtrl: libraryCtrl,
        theme: theme,
        scheme: scheme,
      ),
    );
  }

  Widget _buildBody({
    required BuildContext context,
    required String title,
    required String description,
    required List<TrackModel> tracks,
    required bool isUserPlaylist,
    required UserPlaylistModel? userPlaylist,
    required PlayerViewState playerState,
    required LibraryState libraryState,
    required LibraryController libraryCtrl,
    required ThemeData theme,
    required ColorScheme scheme,
  }) {
    final hero = tracks.isNotEmpty ? tracks.first : null;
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
              if (hero != null)
                TrackArtwork(
                  track: hero,
                  size: 92,
                  borderRadius: OmniXTokens.radiusCard,
                )
              else
                Container(
                  width: 92,
                  height: 92,
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius:
                        BorderRadius.circular(OmniXTokens.radiusCard),
                  ),
                  child: Icon(
                    Icons.queue_music_rounded,
                    size: 42,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isUserPlaylist ? 'Playlist Anda' : 'Playlist',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      title,
                      style: theme.textTheme.headlineSmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (description.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        description,
                        style: theme.textTheme.bodyMedium,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    const SizedBox(height: 6),
                    Text(
                      '${tracks.length} lagu',
                      style: theme.textTheme.bodySmall,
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
                                      .read(playerControllerProvider.notifier)
                                      .selectTrack(
                                        tracks.first,
                                        customQueue: tracks,
                                      );
                                },
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: const Text('Putar'),
                        ),
                        OutlinedButton.icon(
                          onPressed: tracks.isEmpty
                              ? null
                              : () {
                                  final shuffled =
                                      List<TrackModel>.from(tracks)..shuffle();
                                  ref
                                      .read(playerControllerProvider.notifier)
                                      .selectTrack(
                                        shuffled.first,
                                        customQueue: shuffled,
                                      );
                                },
                          icon: const Icon(Icons.shuffle_rounded),
                          label: const Text('Acak'),
                        ),
                        OutlinedButton.icon(
                          onPressed: tracks.isEmpty
                              ? null
                              : () {
                                  for (final tr in tracks) {
                                    if (!libraryState
                                        .isDownloaded(tr.videoId)) {
                                      libraryCtrl.toggleOfflineDownload(tr);
                                    }
                                  }
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Mengunduh semua lagu playlist untuk offline...',
                                      ),
                                    ),
                                  );
                                },
                          icon:
                              const Icon(Icons.download_for_offline_outlined),
                          label: const Text('Unduh'),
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
        if (tracks.isEmpty)
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Text(
                'Playlist ini masih kosong.',
                style: theme.textTheme.bodyMedium,
              ),
            ),
          )
        else
          for (final tr in tracks) ...[
            Row(
              children: [
                Expanded(
                  child: TrackTile(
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
                  ),
                ),
                if (isUserPlaylist && userPlaylist != null)
                  IconButton(
                    tooltip: 'Hapus dari playlist',
                    onPressed: () {
                      libraryCtrl.removeTrackFromPlaylist(
                        userPlaylist.id,
                        tr.videoId,
                      );
                    },
                    icon: const Icon(Icons.remove_circle_outline_rounded),
                  ),
              ],
            ),
            const SizedBox(height: 10),
          ],
      ],
    );
  }
}
