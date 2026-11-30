import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/track_model.dart';
import '../providers/app_providers.dart';
import '../providers/like_flow.dart';
import '../theme/omnix_theme.dart';
import 'album_detail_view.dart';
import 'artist_detail_view.dart';
import 'playlist_detail_view.dart';
import 'widgets/bubble_motion.dart';
import 'widgets/liquid_glass_box.dart';
import 'widgets/track_artwork.dart';

class ExploreView extends ConsumerWidget {
  final double bottomSafePadding;

  const ExploreView({
    super.key,
    required this.bottomSafePadding,
  });

  String _contextualGreeting(String? userName) {
    final hour = DateTime.now().hour;
    final String base;
    if (hour < 11) {
      base = 'Selamat Pagi';
    } else if (hour < 15) {
      base = 'Selamat Siang';
    } else if (hour < 19) {
      base = 'Selamat Sore';
    } else {
      base = 'Selamat Malam';
    }

    if (userName != null && userName.trim().isNotEmpty) {
      return '$base, ${userName.trim()}';
    }
    return base;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final exploreAsync = ref.watch(exploreFeedProvider);
    final libraryState = ref.watch(libraryProvider);
    final engineState = ref.watch(audioEngineProvider);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final width = MediaQuery.sizeOf(context).width;
    final isMobile = width < OmniXTokens.breakpointTablet;

    return exploreAsync.when(
      loading: () => _ExploreSkeletonView(
        isMobile: isMobile,
        bottomSafePadding: bottomSafePadding,
      ),
      error: (err, _) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: LiquidGlassBox(
              tier: GlassTier.glass2,
              borderRadius: OmniXTokens.radiusCard,
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.error_outline, color: scheme.error, size: 28),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Gagal Memuat Beranda',
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(err.toString(), style: theme.textTheme.bodyMedium),
                  const SizedBox(height: 20),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      FilledButton.icon(
                        onPressed: () =>
                            ref.read(exploreFeedProvider.notifier).refresh(),
                        icon: const Icon(Icons.refresh),
                        label: const Text('Muat Ulang Beranda'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          ref.read(activeTabProvider.notifier).state =
                              AppTab.cari;
                        },
                        icon: const Icon(Icons.search),
                        label: const Text('Buka Pencarian'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      data: (exploreData) {
        final allTracks = [
          for (final sec in exploreData.sections) ...sec.items,
        ];

        // Rak 1 "Trending Saat Ini": hingga 8 lagu unik untuk scroll horizontal.
        final trendingTracks = <TrackModel>[];
        final seenTrendingKeys = <String>{};
        for (final tr in allTracks) {
          final key = tr.videoId.isNotEmpty
              ? tr.videoId
              : (tr.spotifyId?.isNotEmpty == true ? tr.spotifyId! : tr.title);
          if (seenTrendingKeys.add(key)) {
            trendingTracks.add(tr);
            if (trendingTracks.length >= 8) break;
          }
        }

        // Rak 2 "Baru Diputar / Rekomendasi": 6 lagu teratas.
        final recommendedTracks = allTracks.take(6).toList();

        // Rak 2 "Album": album unik dari semua lagu (maks 6).
        final albumEntries = <({AlbumModel album, TrackModel track})>[];
        final seenAlbumNames = <String>{};
        for (final tr in allTracks) {
          final album = tr.album;
          if (album == null || album.name.trim().isEmpty) continue;
          if (seenAlbumNames.add(album.name)) {
            albumEntries.add((album: album, track: tr));
          }
          if (albumEntries.length >= 6) break;
        }

        // Rak 3 "Artis": 6 artis teratas dari feed.
        final topArtists = exploreData.topArtists.take(6).toList();

        // Rak 4 "Playlist": 6 playlist pertama milik pengguna.
        final userPlaylists = libraryState.playlists.take(6).toList();

        final playerState = ref.watch(playerControllerProvider);
        final libraryCtrl = ref.read(libraryProvider.notifier);

        return RefreshIndicator(
          onRefresh: () => ref.read(exploreFeedProvider.notifier).refresh(),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              isMobile ? 16 : 28,
              isMobile ? 12 : 24,
              isMobile ? 16 : 28,
              bottomSafePadding,
            ),
            children: [
            if (!isMobile) ...[
              _buildTopGreetingHeader(
                context,
                ref,
                theme,
                scheme,
                engineState,
              ),
              const SizedBox(height: 18),
            ],
            if (trendingTracks.isNotEmpty) ...[
              _RailHeader(
                title: 'Trending Saat Ini',
                onSeeAll: () {
                  ref.read(activeTabProvider.notifier).state = AppTab.cari;
                },
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 212,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: trendingTracks.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 14),
                  itemBuilder: (context, index) {
                    final tr = trendingTracks[index];
                    return _TrendingLargeCard(
                      rank: index + 1,
                      track: tr,
                      onPlay: () {
                        ref
                            .read(playerControllerProvider.notifier)
                            .selectTrack(tr, customQueue: trendingTracks);
                      },
                    );
                  },
                ),
              ),
              const SizedBox(height: 22),
            ],
            if (albumEntries.isNotEmpty) ...[
              _RailHeader(
                title: 'Album',
                onSeeAll: () {
                  ref.read(activeTabProvider.notifier).state = AppTab.cari;
                },
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 128,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: albumEntries.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (context, index) {
                    final entry = albumEntries[index];
                    return _AlbumSquareCard(
                      entry: entry,
                      onOpenAlbum: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => AlbumDetailView(
                              albumName: entry.album.name,
                              artistName: entry.track.artistLine,
                              coverTrack: entry.track,
                            ),
                          ),
                        );
                      },
                      onPlay: () {
                        ref
                            .read(playerControllerProvider.notifier)
                            .selectTrack(entry.track);
                      },
                    );
                  },
                ),
              ),
              const SizedBox(height: 22),
            ],
            if (recommendedTracks.isNotEmpty) ...[
              _RailHeader(
                title: 'Baru Diputar',
                onSeeAll: () {
                  ref
                      .read(playerControllerProvider.notifier)
                      .selectTrack(recommendedTracks.first);
                },
              ),
              const SizedBox(height: 8),
              for (final tr in recommendedTracks)
                _HomeRecentTrackRow(
                  track: tr,
                  isActive: playerState.currentTrack?.videoId == tr.videoId &&
                      tr.videoId.isNotEmpty,
                  isLiked: libraryState.isLiked(tr.videoId),
                  isDownloaded: libraryState.isDownloaded(tr.videoId),
                  onPlay: () {
                    ref
                        .read(playerControllerProvider.notifier)
                        .selectTrack(tr);
                  },
                  onPlayNext: () {
                    ref
                        .read(playerControllerProvider.notifier)
                        .playNextInQueue(tr);
                  },
                  onAddToQueue: () {
                    ref.read(playerControllerProvider.notifier).addToQueue(tr);
                  },
                  onToggleLike: () => LikeFlow.toggleLikeWithResult(
                    ref,
                    tr,
                    context: context,
                  ),
                  onToggleDownload: () =>
                      libraryCtrl.toggleOfflineDownload(tr),
                  onStartRadio: () => ref
                      .read(playerControllerProvider.notifier)
                      .startSongRadio(tr.videoId),
                ),
              const SizedBox(height: 22),
            ],
            if (topArtists.isNotEmpty) ...[
              _RailHeader(
                title: 'Artis',
                onSeeAll: () {
                  ref.read(activeTabProvider.notifier).state = AppTab.cari;
                },
              ),
              const SizedBox(height: 12),
              _HorizontalRail(
                itemCount: topArtists.length,
                itemBuilder: (context, index) {
                  final artist = topArtists[index];
                  return _RailCard(
                    circularArtwork: true,
                    artwork: _ArtistCircleArtwork(
                      name: artist.name,
                      imageUrl: artist.imageUrl,
                    ),
                    title: artist.name,
                    subtitle: 'Artis',
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => ArtistDetailView(
                            artistName: artist.name,
                            avatarUrl: artist.imageUrl,
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
              const SizedBox(height: 22),
            ],
            if (userPlaylists.isNotEmpty) ...[
              _RailHeader(
                title: 'Playlist',
                onSeeAll: () {
                  ref.read(activeTabProvider.notifier).state = AppTab.koleksi;
                },
              ),
              const SizedBox(height: 12),
              _HorizontalRail(
                itemCount: userPlaylists.length,
                itemBuilder: (context, index) {
                  final pl = userPlaylists[index];
                  final firstTrack =
                      pl.tracks.isNotEmpty ? pl.tracks.first : null;
                  return _RailCard(
                    artwork: firstTrack != null
                        ? TrackArtwork(
                            track: firstTrack,
                            size: 152,
                            borderRadius: OmniXTokens.radiusThumb,
                          )
                        : _PlaylistPlaceholderArtwork(),
                    title: pl.name,
                    subtitle: '${pl.tracks.length} lagu',
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              PlaylistDetailView.user(playlistId: pl.id),
                        ),
                      );
                    },
                  );
                },
              ),
              const SizedBox(height: 20),
            ],
          ],
          ),
        );
      },
    );
  }

  Widget _buildTopGreetingHeader(
    BuildContext context,
    WidgetRef ref,
    ThemeData theme,
    ColorScheme scheme,
    AudioEngineSettingsState engineState,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _contextualGreeting(engineState.userDisplayName),
          style: theme.textTheme.headlineMedium,
        ),
      ],
    );
  }
}

class _TrendingLargeCard extends StatelessWidget {
  final int rank;
  final TrackModel track;
  final VoidCallback onPlay;

  const _TrendingLargeCard({
    required this.rank,
    required this.track,
    required this.onPlay,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final coverUrl = track.bestThumbnailUrl;

    return SizedBox(
      width: 244,
      child: Material(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(OmniXTokens.radiusCard),
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          borderRadius: BorderRadius.circular(OmniXTokens.radiusCard),
          onTap: onPlay,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(OmniXTokens.radiusCard),
              border: Border.all(color: scheme.outline),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 136,
                  width: double.infinity,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (coverUrl.isNotEmpty)
                        Image.network(
                          coverUrl,
                          fit: BoxFit.cover,
                          semanticLabel: 'Sampul ${track.title}',
                          errorBuilder: (_, __, ___) => TrackArtwork(
                            track: track,
                            size: 244,
                            borderRadius: 0,
                          ),
                        )
                      else
                        TrackArtwork(
                          track: track,
                          size: 244,
                          borderRadius: 0,
                        ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.black.withValues(alpha: 0.35),
                              Colors.transparent,
                              Colors.black.withValues(alpha: 0.45),
                            ],
                          ),
                        ),
                      ),
                      Positioned(
                        top: 10,
                        left: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0F0F23)
                                .withValues(alpha: 0.78),
                            borderRadius: BorderRadius.circular(
                              OmniXTokens.radiusPill,
                            ),
                          ),
                          child: Text(
                            '#$rank Trending',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        right: 10,
                        bottom: 10,
                        child: SpringBubbleTap(
                          rippleColor: OmniXTokens.playGreen,
                          onTap: onPlay,
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: const BoxDecoration(
                              color: OmniXTokens.playGreen,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.play_arrow_rounded,
                              color: OmniXTokens.onPlay,
                              size: 24,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        track.artistLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AlbumSquareCard extends StatelessWidget {
  final ({AlbumModel album, TrackModel track}) entry;
  final VoidCallback onOpenAlbum;
  final VoidCallback onPlay;

  const _AlbumSquareCard({
    required this.entry,
    required this.onOpenAlbum,
    required this.onPlay,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 124,
      height: 124,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          borderRadius: BorderRadius.circular(18),
          onTap: onOpenAlbum,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Stack(
              children: [
                Positioned.fill(
                  child: TrackArtwork(
                    track: entry.track,
                    size: 124,
                    borderRadius: 18,
                  ),
                ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.20),
                      ),
                      borderRadius: BorderRadius.circular(18),
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.78),
                        ],
                        stops: const [0.32, 1.0],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 10,
                  right: 8,
                  bottom: 10,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              entry.album.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              entry.track.artistLine,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.78),
                                fontSize: 10.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                      SpringBubbleTap(
                        rippleColor: Colors.white,
                        onTap: onPlay,
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white,
                          ),
                          child: const Icon(
                            Icons.play_arrow_rounded,
                            size: 16,
                            color: Color(0xFF141418),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HomeRecentTrackRow extends StatelessWidget {
  final TrackModel track;
  final bool isActive;
  final bool isLiked;
  final bool isDownloaded;
  final VoidCallback onPlay;
  final VoidCallback onPlayNext;
  final VoidCallback onAddToQueue;
  final VoidCallback onToggleLike;
  final VoidCallback onToggleDownload;
  final VoidCallback onStartRadio;

  const _HomeRecentTrackRow({
    required this.track,
    required this.isActive,
    required this.isLiked,
    required this.isDownloaded,
    required this.onPlay,
    required this.onPlayNext,
    required this.onAddToQueue,
    required this.onToggleLike,
    required this.onToggleDownload,
    required this.onStartRadio,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final hairline = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.09);

    final rowBody = Row(
      children: [
        ClipOval(
          child: TrackArtwork(
            track: track,
            size: 44,
            borderRadius: 22,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurface,
                  fontSize: 13.5,
                  fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                track.artistLine,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
        ),
        PopupMenuButton<String>(
          tooltip: 'Opsi Lagu',
          icon: Icon(
            Icons.more_vert_rounded,
            size: 20,
            color: scheme.onSurfaceVariant,
          ),
          onSelected: (value) {
            if (value == 'next') {
              onPlayNext();
            } else if (value == 'queue') {
              onAddToQueue();
            } else if (value == 'like') {
              onToggleLike();
            } else if (value == 'download') {
              onToggleDownload();
            } else if (value == 'radio') {
              onStartRadio();
            }
          },
          itemBuilder: (_) => [
            const PopupMenuItem(
              value: 'next',
              child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.playlist_play_rounded),
                title: Text('Putar Berikutnya'),
              ),
            ),
            const PopupMenuItem(
              value: 'queue',
              child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.playlist_add_rounded),
                title: Text('Tambah ke Antrean'),
              ),
            ),
            PopupMenuItem(
              value: 'like',
              child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  isLiked
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  color: isLiked ? scheme.tertiary : null,
                ),
                title: Text(isLiked ? 'Batal Suka' : 'Suka Lagu'),
              ),
            ),
            PopupMenuItem(
              value: 'download',
              child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  isDownloaded
                      ? Icons.download_done_rounded
                      : Icons.download_for_offline_outlined,
                ),
                title: Text(isDownloaded ? 'Hapus Unduhan' : 'Unduh Offline'),
              ),
            ),
            const PopupMenuItem(
              value: 'radio',
              child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.radio_rounded),
                title: Text('Mulai Radio Lagu'),
              ),
            ),
          ],
        ),
      ],
    );

    if (isActive) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: SpringPillSettle(
          triggerKey: track.videoId,
          child: InkWell(
            mouseCursor: SystemMouseCursors.click,
            borderRadius: BorderRadius.circular(OmniXTokens.radiusPill),
            onTap: onPlay,
            child: LiquidGlassBox(
              tier: GlassTier.glass1,
              borderRadius: OmniXTokens.radiusPill,
              elevatedShadow: true,
              padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
              child: rowBody,
            ),
          ),
        ),
      );
    }

    return InkWell(
      mouseCursor: SystemMouseCursors.click,
      borderRadius: BorderRadius.circular(14),
      onTap: onPlay,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: hairline)),
        ),
        child: rowBody,
      ),
    );
  }
}

/// Judul rak + tombol "Lihat semua" seperti preview UI v2.
class _RailHeader extends StatelessWidget {
  final String title;
  final VoidCallback onSeeAll;

  const _RailHeader({
    required this.title,
    required this.onSeeAll,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(title, style: theme.textTheme.titleLarge),
        TextButton(
          onPressed: onSeeAll,
          child: const Text('Lihat semua'),
        ),
      ],
    );
  }
}

/// Deret horizontal yang bisa di-scroll ke samping (preview UI v2).
/// Tinggi 216px: artwork 152 + jarak 8 + judul 1 baris + subjudul 2 baris.
class _HorizontalRail extends StatelessWidget {
  final int itemCount;
  final Widget Function(BuildContext, int) itemBuilder;

  const _HorizontalRail({
    required this.itemCount,
    required this.itemBuilder,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 216,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: itemCount,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: itemBuilder,
      ),
    );
  }
}

/// Kartu rak 152px ala preview v2: artwork di atas, judul tebal 1 baris,
/// subjudul redup maks 2 baris. Kartu artis memakai artwork bundar.
class _RailCard extends StatelessWidget {
  final Widget artwork;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool circularArtwork;

  const _RailCard({
    required this.artwork,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.circularArtwork = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 152,
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        borderRadius: BorderRadius.circular(OmniXTokens.radiusThumb),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 152,
              height: 152,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(
                  circularArtwork
                      ? OmniXTokens.radiusPill
                      : OmniXTokens.radiusThumb,
                ),
                child: artwork,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(fontSize: 12.5),
            ),
          ],
        ),
      ),
    );
  }
}

/// Artwork bundar artis: foto resmi Spotify bila ada, fallback gradien + inisial.
class _ArtistCircleArtwork extends StatelessWidget {
  final String name;
  final String? imageUrl;

  const _ArtistCircleArtwork({required this.name, this.imageUrl});

  static const List<List<Color>> _palettes = [
    [Color(0xFF4338CA), Color(0xFF7C5CFF)],
    [Color(0xFF0EA5E9), Color(0xFF22C55E)],
    [Color(0xFFF59E0B), Color(0xFFEF4444)],
    [Color(0xFFEC4899), Color(0xFF8B5CF6)],
    [Color(0xFF22C55E), Color(0xFF0EA5E9)],
    [Color(0xFF4338CA), Color(0xFFEC4899)],
  ];

  Widget _fallbackInitial() {
    final trimmed = name.trim();
    final initial =
        trimmed.isNotEmpty ? trimmed[0].toUpperCase() : 'A';
    final hash = trimmed.codeUnits.fold<int>(0, (a, b) => a + b);
    final palette = _palettes[hash % _palettes.length];
    return Container(
      width: 152,
      height: 152,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: palette,
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: 52,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final url = imageUrl?.trim() ?? '';
    if (url.isNotEmpty) {
      return Image.network(
        url,
        width: 152,
        height: 152,
        fit: BoxFit.cover,
        semanticLabel: 'Foto artis $name',
        errorBuilder: (_, __, ___) => _fallbackInitial(),
      );
    }
    return _fallbackInitial();
  }
}

/// Placeholder playlist kosong: gradien + ikon not musik (preview v2).
class _PlaylistPlaceholderArtwork extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 152,
      height: 152,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF4338CA), Color(0xFF7C5CFF)],
        ),
      ),
      alignment: Alignment.center,
      child: const Icon(
        Icons.music_note_rounded,
        color: Colors.white,
        size: 40,
      ),
    );
  }
}

class _ExploreSkeletonView extends StatelessWidget {
  final bool isMobile;
  final double bottomSafePadding;

  const _ExploreSkeletonView({
    required this.isMobile,
    required this.bottomSafePadding,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final barColor = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.08);

    return ListView(
      padding: EdgeInsets.fromLTRB(
        isMobile ? 16 : 28,
        isMobile ? 12 : 24,
        isMobile ? 16 : 28,
        bottomSafePadding,
      ),
      children: [
        if (!isMobile) ...[
          Container(
            height: 28,
            width: 190,
            decoration: BoxDecoration(
              color: barColor,
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          const SizedBox(height: 18),
        ],
        LiquidGlassBox(
          tier: GlassTier.glass1,
          borderRadius: 22,
          padding: const EdgeInsets.all(16),
          child: SizedBox(
            height: 104,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  width: 92,
                  height: 20,
                  decoration: BoxDecoration(
                    color: barColor,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 180,
                      height: 16,
                      decoration: BoxDecoration(
                        color: barColor,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      width: 110,
                      height: 12,
                      decoration: BoxDecoration(
                        color: barColor,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 22),
        Container(
          width: 90,
          height: 18,
          decoration: BoxDecoration(
            color: barColor,
            borderRadius: BorderRadius.circular(6),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 124,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: 3,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (_, __) => const LiquidGlassBox(
              tier: GlassTier.glass2,
              borderRadius: 18,
              child: SizedBox(width: 124, height: 124),
            ),
          ),
        ),
        const SizedBox(height: 22),
        for (int i = 0; i < 4; i++) ...[
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: barColor,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 160,
                      height: 13,
                      decoration: BoxDecoration(
                        color: barColor,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      width: 96,
                      height: 10,
                      decoration: BoxDecoration(
                        color: barColor,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
        ],
      ],
    );
  }
}
