import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../models/track_model.dart';
import '../providers/app_providers.dart';
import '../providers/like_flow.dart';
import '../services/api_service.dart';
import '../theme/omnix_theme.dart';
import 'album_detail_view.dart';
import 'artist_detail_view.dart';
import 'widgets/bubble_motion.dart';
import 'widgets/like_plus_button.dart';
import 'widgets/liquid_glass_box.dart';
import 'widgets/omnix_ambient_backdrop.dart';
import 'widgets/queue_sheet.dart';
import 'widgets/sleep_timer_sheet.dart';
import 'widgets/track_artwork.dart';

class FullscreenPlayerView extends ConsumerStatefulWidget {
  const FullscreenPlayerView({super.key});

  @override
  ConsumerState<FullscreenPlayerView> createState() =>
      _FullscreenPlayerViewState();
}

class _FullscreenPlayerViewState extends ConsumerState<FullscreenPlayerView>
    with SingleTickerProviderStateMixin {
  bool _lyricsExpanded = false;
  final ScrollController _lyricsScrollController = ScrollController();
  late final AnimationController _vinylController;
  int _lastScrolledLyricIdx = -1;
  String? _lastLyricsVideoId;
  String? _lastArtistFetched;
  Future<SpotifyArtist?>? _artistProfileFuture;

  @override
  void initState() {
    super.initState();
    _vinylController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 18),
    );
  }

  @override
  void dispose() {
    _vinylController.dispose();
    _lyricsScrollController.dispose();
    super.dispose();
  }

  void _syncArtistProfile(TrackModel track) {
    final primaryArtist = track.artists.isNotEmpty
        ? track.artists.first.name.trim()
        : track.artistLine.trim();
    if (primaryArtist.isEmpty || primaryArtist == 'Artis Tidak Diketahui') {
      return;
    }
    if (_lastArtistFetched == primaryArtist) return;
    _lastArtistFetched = primaryArtist;
    _artistProfileFuture =
        ref.read(apiServiceProvider).getArtistProfile(primaryArtist);
  }

  void _syncVinylSpin({required bool isPlaying, required bool reduceMotion}) {
    final shouldSpin = isPlaying && !reduceMotion;
    if (shouldSpin && !_vinylController.isAnimating) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && shouldSpin && !_vinylController.isAnimating) {
          _vinylController.repeat();
        }
      });
    } else if (!shouldSpin && _vinylController.isAnimating) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !shouldSpin && _vinylController.isAnimating) {
          _vinylController.stop(canceled: false);
        }
      });
    }
  }

  void _scrollLyricsToIndex(int activeIdx, int totalLines, String videoId) {
    if (_lastLyricsVideoId != videoId) {
      _lastLyricsVideoId = videoId;
      _lastScrolledLyricIdx = -1;
    }
    if (activeIdx == _lastScrolledLyricIdx) return;
    _lastScrolledLyricIdx = activeIdx;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_lyricsScrollController.hasClients) return;
      final maxExtent = _lyricsScrollController.position.maxScrollExtent;
      if (maxExtent <= 0 || totalLines <= 1) return;
      final target = ((activeIdx / (totalLines - 1)) * maxExtent)
          .clamp(0.0, maxExtent);
      _lyricsScrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    });
  }

  String _formatDuration(Duration d) {
    final totalSeconds = d.inSeconds;
    final minutes = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final playerState = ref.watch(playerControllerProvider);
    final track = playerState.currentTrack;
    if (track == null) {
      return const SizedBox.shrink();
    }

    _syncArtistProfile(track);

    final controller = ref.read(playerControllerProvider.notifier);
    final libraryState = ref.watch(libraryProvider);
    final engineState = ref.watch(audioEngineProvider);
    final isLiked = libraryState.isLiked(track.videoId);
    final isDownloaded = libraryState.isDownloaded(track.videoId);
    final detail = playerState.songDetail;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final isDesktop =
        MediaQuery.sizeOf(context).width >= OmniXTokens.breakpointDesktop;

    _syncVinylSpin(
      isPlaying: playerState.isPlaying,
      reduceMotion: reduceMotion,
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: OmniXAmbientBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              _buildTopBar(
                context,
                track,
                playerState,
                engineState,
                isDownloaded,
                scheme,
                controller,
              ),
              if (playerState.aiDjBanner != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
                  child: LiquidGlassBox(
                    tier: GlassTier.glass3,
                    borderRadius: OmniXTokens.radiusInput,
                    tintColor: scheme.primary,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.record_voice_over_rounded,
                          size: 18,
                          color: scheme.secondary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            playerState.aiDjBanner!,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurface,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Expanded(
                child: isDesktop
                    ? _buildDesktopLayout(
                        context,
                        track,
                        detail,
                        playerState,
                        engineState,
                        isLiked,
                        isDark,
                        reduceMotion,
                        scheme,
                        controller,
                      )
                    : _buildMobileLayout(
                        context,
                        track,
                        detail,
                        playerState,
                        engineState,
                        isLiked,
                        isDark,
                        reduceMotion,
                        scheme,
                        controller,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(
    BuildContext context,
    TrackModel track,
    PlayerViewState playerState,
    AudioEngineSettingsState engineState,
    bool isDownloaded,
    ColorScheme scheme,
    PlayerController controller,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          SpringBubbleTap(
            enableRipple: false,
            child: IconButton(
              tooltip: 'Minimalkan layar Sedang Diputar (Escape)',
              onPressed: controller.closeFullscreen,
              icon: const Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 30,
              ),
            ),
          ),
          Text(
            'Sedang Diputar',
            style: TextStyle(
              color: scheme.onSurfaceVariant,
              fontSize: 13,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (playerState.isSleepTimerActive)
                Container(
                  margin: const EdgeInsets.only(right: 4),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.secondary.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(
                      OmniXTokens.radiusPill,
                    ),
                    border: Border.all(color: scheme.secondary),
                  ),
                  child: Text(
                    playerState.formattedSleepTimer ?? '',
                    style: TextStyle(
                      color: scheme.secondary,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              PopupMenuButton<String>(
                tooltip: 'Menu Opsi Pemutaran (Titik 3)',
                icon: const Icon(Icons.more_horiz_rounded),
                onSelected: (action) {
                  if (action == 'sleep_timer') {
                    showSleepTimerDialog(context, ref);
                  } else if (action == 'queue') {
                    showQueueManagerSheet(context, ref);
                  } else if (action == 'radio') {
                    controller.startSongRadio(track.videoId);
                  } else if (action == 'download') {
                    ref
                        .read(libraryProvider.notifier)
                        .toggleOfflineDownload(track);
                  } else if (action == 'output') {
                    _showOutputSelectorSheet(context);
                  } else if (action == 'share') {
                    _showShareCodeDialog(context, track);
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'sleep_timer',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.bedtime_outlined,
                        color: playerState.isSleepTimerActive
                            ? scheme.secondary
                            : scheme.onSurface,
                      ),
                      title: Text(
                        playerState.isSleepTimerActive
                            ? 'Sleep Timer (Aktif: ${playerState.formattedSleepTimer})'
                            : 'Sleep Timer (Pengatur Waktu Tidur)',
                      ),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'queue',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.queue_music_rounded),
                      title: Text(
                        'Kelola Antrean (${playerState.queue.length} Lagu)',
                      ),
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'radio',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.radio_rounded),
                      title: Text('Mulai Stasiun Radio Lagu'),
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
                        color: isDownloaded ? scheme.secondary : null,
                      ),
                      title: Text(
                        isDownloaded ? 'Hapus Unduhan Offline' : 'Unduh Offline',
                      ),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'output',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.speaker_group_rounded),
                      title: Text('Output: ${engineState.activeDeviceName}'),
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'share',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.qr_code_2_rounded),
                      title: Text('Bagikan & Kode QR OmniX'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopLayout(
    BuildContext context,
    TrackModel track,
    SongDetailModel? detail,
    PlayerViewState playerState,
    AudioEngineSettingsState engineState,
    bool isLiked,
    bool isDark,
    bool reduceMotion,
    ColorScheme scheme,
    PlayerController controller,
  ) {
    return Row(
      children: [
        Expanded(
          flex: 6,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final ringSize = math
                  .min(
                    (constraints.maxWidth - 72).clamp(200.0, 420.0) * 0.62,
                    constraints.maxHeight * 0.40,
                  )
                  .clamp(196.0, 280.0);
              final sectionGap =
                  (constraints.maxHeight * 0.028).clamp(14.0, 24.0);
              final minScrollHeight =
                  (constraints.maxHeight - 32).clamp(0.0, double.infinity);

              return SingleChildScrollView(
                padding:
                    const EdgeInsets.symmetric(horizontal: 36, vertical: 16),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: minScrollHeight),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildTrackTitleAndLikeRow(
                        context,
                        track,
                        isLiked,
                        isDark,
                        controller,
                      ),
                      SizedBox(height: sectionGap),
                      _buildVinylRadialRing(
                        track: track,
                        playerState: playerState,
                        ringSize: ringSize,
                        isDark: isDark,
                        reduceMotion: reduceMotion,
                      ),
                      SizedBox(height: sectionGap),
                      if (playerState.errorMessage != null) ...[
                        _buildErrorBanner(
                          context,
                          track,
                          playerState,
                          controller,
                        ),
                        const SizedBox(height: 12),
                      ],
                      _buildScrubber(context, playerState, controller),
                      const SizedBox(height: 12),
                      _buildTransportRow(context, playerState, controller),
                      const SizedBox(height: 14),
                      Text(
                        'Output: ${engineState.activeDeviceName} · ${detail?.streamFormatLabel ?? 'Audio'}',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        VerticalDivider(color: scheme.outline, width: 1),
        Expanded(
          flex: 5,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildLyricsCard(
                  context,
                  detail,
                  playerState,
                  controller,
                  isDark,
                  reduceMotion,
                ),
                const SizedBox(height: 16),
                _buildAboutArtistCard(context, track, detail, controller),
                const SizedBox(height: 16),
                _buildUpNextCard(context, playerState, controller),
                const SizedBox(height: 16),
                _buildCreditsCard(
                  context,
                  track,
                  detail,
                  engineState,
                  controller,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMobileLayout(
    BuildContext context,
    TrackModel track,
    SongDetailModel? detail,
    PlayerViewState playerState,
    AudioEngineSettingsState engineState,
    bool isLiked,
    bool isDark,
    bool reduceMotion,
    ColorScheme scheme,
    PlayerController controller,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontalPadding =
            (constraints.maxWidth * 0.055).clamp(16.0, 28.0);
        const contentMaxWidth = 540.0;
        final effectiveWidth = math.min(
          (constraints.maxWidth - horizontalPadding * 2)
              .clamp(240.0, contentMaxWidth),
          contentMaxWidth,
        );
        final ringSize = math
            .min(effectiveWidth * 0.76, constraints.maxHeight * 0.39)
            .clamp(184.0, 296.0);
        final topGap = (constraints.maxHeight * 0.028).clamp(8.0, 26.0);
        final artworkToControlsGap =
            (constraints.maxHeight * 0.045).clamp(20.0, 44.0);
        final titleToScrubberGap =
            (constraints.maxHeight * 0.02).clamp(12.0, 20.0);
        final scrubberToTransportGap =
            (constraints.maxHeight * 0.016).clamp(8.0, 16.0);
        final heroToLyricsGap =
            (constraints.maxHeight * 0.045).clamp(24.0, 44.0);

        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            4,
            horizontalPadding,
            28,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: contentMaxWidth),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(height: topGap),
                  Center(
                    child: KeyedSubtree(
                      key: const ValueKey('fullscreen_vinyl_ring'),
                      child: _buildVinylRadialRing(
                        track: track,
                        playerState: playerState,
                        ringSize: ringSize,
                        isDark: isDark,
                        reduceMotion: reduceMotion,
                      ),
                    ),
                  ),
                  SizedBox(height: artworkToControlsGap),
                  KeyedSubtree(
                    key: const ValueKey('fullscreen_track_header'),
                    child: _buildTrackTitleAndLikeRow(
                      context,
                      track,
                      isLiked,
                      isDark,
                      controller,
                    ),
                  ),
                  SizedBox(height: titleToScrubberGap),
                  if (playerState.errorMessage != null) ...[
                    _buildErrorBanner(
                      context,
                      track,
                      playerState,
                      controller,
                    ),
                    const SizedBox(height: 10),
                  ],
                  _buildScrubber(context, playerState, controller),
                  SizedBox(height: scrubberToTransportGap),
                  _buildTransportRow(context, playerState, controller),
                  SizedBox(height: heroToLyricsGap),
                  _buildLyricsCard(
                    context,
                    detail,
                    playerState,
                    controller,
                    isDark,
                    reduceMotion,
                  ),
                  const SizedBox(height: 16),
                  _buildAboutArtistCard(context, track, detail, controller),
                  const SizedBox(height: 16),
                  _buildUpNextCard(context, playerState, controller),
                  const SizedBox(height: 16),
                  _buildCreditsCard(
                    context,
                    track,
                    detail,
                    engineState,
                    controller,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTrackTitleAndLikeRow(
    BuildContext context,
    TrackModel track,
    bool isLiked,
    bool isDark,
    PlayerController controller,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final artistColor =
        isDark ? const Color(0xFFA5B4FC) : const Color(0xFF5B3DF5);
    const pillAccent = Color(0xFF7C5CFF);

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (track.isExplicit) ...[
                    const SizedBox(width: 6),
                    const ExplicitBadge(),
                  ],
                ],
              ),
              const SizedBox(height: 3),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () {
                      controller.closeFullscreen();
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => ArtistDetailView(
                            artistName: track.artistLine,
                            avatarUrl: track.artists.isNotEmpty
                                ? track.artists.first.imageUrl
                                : null,
                          ),
                        ),
                      );
                    },
                    child: Text(
                      track.artistLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: artistColor,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (track.album != null && track.album!.name.isNotEmpty) ...[
                    Text(
                      '·',
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                    InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () {
                        controller.closeFullscreen();
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => AlbumDetailView(
                              albumName: track.album!.name,
                              artistName: track.artistLine,
                              coverTrack: track,
                            ),
                          ),
                        );
                      },
                      child: Text(
                        track.album!.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: scheme.onSurfaceVariant,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        SpringBubbleTap(
          rippleColor: pillAccent,
          onTap: () => LikeFlow.toggleLikeWithResult(
            ref,
            track,
            context: context,
          ),
          child: Semantics(
            button: true,
            selected: isLiked,
            label: isLiked
                ? 'Batal suka, ${track.title}'
                : 'Suka, ${track.title}',
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isLiked
                    ? pillAccent
                    : scheme.surfaceContainerHighest,
                border: Border.all(color: scheme.outline),
              ),
              child: Icon(
                isLiked
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                size: 19,
                color: isLiked ? Colors.white : scheme.onSurface,
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Vinyl bundar + busur progres radial, terpisah bersih dari baris kontrol
  /// Play/Pause di bawah sehingga tidak pernah bertabrakan di layar HP.
  Widget _buildVinylRadialRing({
    required TrackModel track,
    required PlayerViewState playerState,
    required double ringSize,
    required bool isDark,
    required bool reduceMotion,
  }) {
    final totalSec = playerState.duration.inSeconds;
    final posSec = playerState.position.inSeconds;
    final progress =
        totalSec > 0 ? (posSec / totalSec).clamp(0.02, 1.0) : 0.05;
    final vinylSize = ringSize * 0.78;

    return SizedBox(
      width: ringSize,
      height: ringSize,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _RadialProgressArcPainter(
                progress: progress,
                isDark: isDark,
              ),
            ),
          ),
          AnimatedBuilder(
            animation: _vinylController,
            builder: (context, child) {
              return Transform.rotate(
                angle: reduceMotion
                    ? 0
                    : _vinylController.value * 2 * math.pi,
                child: child,
              );
            },
            child: Container(
              width: vinylSize,
              height: vinylSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.24),
                  width: 3.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.40),
                    blurRadius: 26,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  ClipOval(
                    child: TrackArtwork(
                      track: track,
                      size: vinylSize - 7,
                      borderRadius: vinylSize,
                    ),
                  ),
                  Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFF0F0F18).withValues(alpha: 0.72),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.45),
                        width: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildScrubber(
    BuildContext context,
    PlayerViewState playerState,
    PlayerController controller,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    const pillAccent = Color(0xFF7C5CFF);
    final maxSec = playerState.duration.inSeconds > 0
        ? playerState.duration.inSeconds.toDouble()
        : 1.0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          slider: true,
          label: 'Posisi pemutaran lagu',
          value: _formatDuration(playerState.position),
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3.5,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
              activeTrackColor: pillAccent,
              inactiveTrackColor: scheme.onSurface.withValues(alpha: 0.16),
              thumbColor: pillAccent,
              overlayColor: pillAccent.withValues(alpha: 0.20),
            ),
            child: Slider(
              value: playerState.position.inSeconds
                  .toDouble()
                  .clamp(0.0, maxSec),
              max: maxSec,
              onChanged: (seconds) {
                controller.seekTo(Duration(seconds: seconds.round()));
              },
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _formatDuration(playerState.position),
                style: theme.textTheme.bodyMedium?.copyWith(fontSize: 12),
              ),
              PopupMenuButton<double>(
                tooltip: 'Kecepatan Pemutaran',
                initialValue: playerState.playbackSpeed,
                onSelected: controller.setPlaybackSpeed,
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 0.8, child: Text('0.8x')),
                  PopupMenuItem(value: 1.0, child: Text('1.0x (Normal)')),
                  PopupMenuItem(value: 1.25, child: Text('1.25x')),
                  PopupMenuItem(value: 1.5, child: Text('1.5x')),
                  PopupMenuItem(value: 2.0, child: Text('2.0x')),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  child: Text(
                    '${playerState.playbackSpeed}x',
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              Text(
                _formatDuration(playerState.duration),
                style: theme.textTheme.bodyMedium?.copyWith(fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTransportRow(
    BuildContext context,
    PlayerViewState playerState,
    PlayerController controller,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const pillAccent = Color(0xFF7C5CFF);
    final activeColor =
        isDark ? const Color(0xFFA5B4FC) : const Color(0xFF5B3DF5);

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        SpringBubbleTap(
          enableRipple: false,
          child: IconButton(
            tooltip: switch (playerState.shuffleMode) {
              ShuffleMode.off => 'Aktifkan Shuffle',
              ShuffleMode.normal => 'Aktifkan Smart Shuffle',
              ShuffleMode.smart => 'Matikan Smart Shuffle',
            },
            onPressed: controller.cycleShuffleMode,
            icon: Icon(
              playerState.shuffleMode == ShuffleMode.smart
                  ? Icons.auto_awesome_motion_rounded
                  : Icons.shuffle_rounded,
              size: 21,
              color: playerState.shuffleMode != ShuffleMode.off
                  ? activeColor
                  : scheme.onSurfaceVariant,
            ),
          ),
        ),
        SpringBubbleTap(
          enableRipple: false,
          child: IconButton(
            tooltip: 'Lagu sebelumnya',
            onPressed: controller.skipPrevious,
            icon: Icon(
              Icons.skip_previous_rounded,
              size: 30,
              color: scheme.onSurface,
            ),
          ),
        ),
        SpringBubbleTap(
          rippleColor: pillAccent,
          child: Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: pillAccent.withValues(alpha: 0.40),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: FilledButton(
              style: FilledButton.styleFrom(
                shape: CircleBorder(
                  side: BorderSide(
                    color: Colors.white.withValues(alpha: 0.28),
                    width: 2.5,
                  ),
                ),
                padding: EdgeInsets.zero,
                backgroundColor: pillAccent,
                foregroundColor: Colors.white,
              ),
              onPressed: playerState.showPlaySpinner
                  ? null
                  : controller.togglePlayPause,
              child: playerState.showPlaySpinner
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: Colors.white,
                      ),
                    )
                  : Icon(
                      playerState.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      size: 30,
                      semanticLabel: playerState.isPlaying ? 'Jeda' : 'Putar',
                    ),
            ),
          ),
        ),
        SpringBubbleTap(
          enableRipple: false,
          child: IconButton(
            tooltip: 'Lagu berikutnya',
            onPressed: controller.skipNext,
            icon: Icon(
              Icons.skip_next_rounded,
              size: 30,
              color: scheme.onSurface,
            ),
          ),
        ),
        SpringBubbleTap(
          enableRipple: false,
          child: IconButton(
            tooltip: 'Mode ulangi (${playerState.loopMode.name})',
            onPressed: controller.cycleLoopMode,
            icon: Icon(
              playerState.loopMode == LoopMode.one
                  ? Icons.repeat_one_rounded
                  : Icons.repeat_rounded,
              size: 21,
              color: playerState.loopMode != LoopMode.off
                  ? activeColor
                  : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildErrorBanner(
    BuildContext context,
    TrackModel track,
    PlayerViewState playerState,
    PlayerController controller,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(OmniXTokens.radiusInput),
        border: Border.all(color: scheme.outline),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_off_rounded, size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Koneksi bermasalah. ${playerState.errorMessage!}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurface,
                fontSize: 12,
              ),
            ),
          ),
          TextButton(
            onPressed: () => controller.selectTrack(
              track,
              customQueue: playerState.queue,
            ),
            child: const Text('Coba Lagi'),
          ),
        ],
      ),
    );
  }

  Widget _buildLyricsCard(
    BuildContext context,
    SongDetailModel? detail,
    PlayerViewState playerState,
    PlayerController controller,
    bool isDark,
    bool reduceMotion,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accentColor =
        isDark ? const Color(0xFFA5B4FC) : const Color(0xFF5B3DF5);

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 14),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(OmniXTokens.radiusCard),
        border: Border.all(color: scheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Lyrics',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              SpringBubbleTap(
                enableRipple: false,
                child: IconButton(
                  tooltip:
                      _lyricsExpanded ? 'Kecilkan lirik' : 'Perbesar lirik',
                  onPressed: () =>
                      setState(() => _lyricsExpanded = !_lyricsExpanded),
                  style: IconButton.styleFrom(
                    backgroundColor: scheme.surfaceContainerHighest,
                    foregroundColor: accentColor,
                    minimumSize: const Size(36, 36),
                    padding: EdgeInsets.zero,
                  ),
                  icon: Icon(
                    _lyricsExpanded
                        ? Icons.close_fullscreen_rounded
                        : Icons.open_in_full_rounded,
                    size: 18,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          AnimatedSize(
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _lyricsExpanded
                ? SizedBox(
                    height: 320,
                    child: _buildSyncedLyricsView(
                      theme,
                      scheme,
                      detail,
                      playerState,
                      controller,
                    ),
                  )
                : InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => setState(() => _lyricsExpanded = true),
                    child: _buildMinimizedLyricsPreview(
                      theme,
                      scheme,
                      detail,
                      playerState,
                      accentColor,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildMinimizedLyricsPreview(
    ThemeData theme,
    ColorScheme scheme,
    SongDetailModel? detail,
    PlayerViewState playerState,
    Color accentColor,
  ) {
    if (playerState.isLoadingTrack) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(
          'Memuat lirik...',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      );
    }

    final synced = detail?.syncedLyrics ?? const [];
    if (synced.isNotEmpty) {
      final currentSec = playerState.position.inSeconds;
      var activeIdx = 0;
      for (var i = 0; i < synced.length; i++) {
        if (currentSec >= synced[i].timeSeconds) {
          activeIdx = i;
        }
      }
      final nextLine =
          activeIdx + 1 < synced.length ? synced[activeIdx + 1].text : null;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            synced[activeIdx].text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: accentColor,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (nextLine != null && nextLine.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              nextLine,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      );
    }

    final plain = detail?.lyrics?.trim() ?? '';
    if (plain.isNotEmpty) {
      final lines = plain
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .take(2)
          .toList();
      if (lines.isNotEmpty) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              lines.first,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: scheme.onSurface,
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (lines.length > 1) ...[
              const SizedBox(height: 4),
              Text(
                lines[1],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        );
      }
    }

    return Text(
      'Lirik belum tersedia untuk lagu ini.',
      style: theme.textTheme.bodyMedium?.copyWith(
        color: scheme.onSurfaceVariant,
      ),
    );
  }

  Widget _buildSyncedLyricsView(
    ThemeData theme,
    ColorScheme scheme,
    SongDetailModel? detail,
    PlayerViewState playerState,
    PlayerController controller,
  ) {
    if (playerState.isLoadingTrack) {
      return Center(child: CircularProgressIndicator(color: scheme.primary));
    }

    final synced = detail?.syncedLyrics ?? const [];
    final plainLyrics = detail?.lyrics?.trim() ?? '';
    if (synced.isEmpty) {
      if (plainLyrics.isNotEmpty) {
        return SingleChildScrollView(
          padding: const EdgeInsets.all(6),
          child: Text(
            plainLyrics,
            style: theme.textTheme.bodyLarge?.copyWith(
              height: 1.65,
              color: scheme.onSurface,
            ),
          ),
        );
      }
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.lyrics_outlined,
              size: 36,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(height: 8),
            Text(
              'Lirik belum tersedia untuk lagu ini.',
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }

    final currentSec = playerState.position.inSeconds;
    int activeLineIdx = 0;
    for (int i = 0; i < synced.length; i++) {
      if (currentSec >= synced[i].timeSeconds) {
        activeLineIdx = i;
      }
    }
    _scrollLyricsToIndex(
      activeLineIdx,
      synced.length,
      playerState.currentTrack?.videoId ?? '',
    );

    return ListView.separated(
      controller: _lyricsScrollController,
      itemCount: synced.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, idx) {
        final line = synced[idx];
        final isCurrent = idx == activeLineIdx;
        return InkWell(
          mouseCursor: SystemMouseCursors.click,
          borderRadius: BorderRadius.circular(OmniXTokens.radiusInput),
          onTap: () => controller.seekTo(Duration(seconds: line.timeSeconds)),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
            decoration: BoxDecoration(
              color: isCurrent
                  ? const Color(0xFF7C5CFF).withValues(alpha: 0.16)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(OmniXTokens.radiusInput),
            ),
            child: Text(
              line.text,
              style: TextStyle(
                color: isCurrent
                    ? scheme.onSurface
                    : scheme.onSurfaceVariant.withValues(alpha: 0.78),
                fontSize: isCurrent ? 16.5 : 14,
                fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w400,
                height: 1.4,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildAboutArtistCard(
    BuildContext context,
    TrackModel track,
    SongDetailModel? detail,
    PlayerController controller,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final primaryArtist = track.artists.isNotEmpty
        ? track.artists.first.name
        : track.artistLine;
    final modelAvatar =
        track.artists.isNotEmpty ? (track.artists.first.imageUrl ?? '') : '';

    return FutureBuilder<SpotifyArtist?>(
      future: _artistProfileFuture,
      builder: (context, snap) {
        final sp = snap.data;
        final artistImageUrl = (sp != null && sp.imageUrl.isNotEmpty)
            ? sp.imageUrl
            : (modelAvatar.isNotEmpty ? modelAvatar : track.bestThumbnailUrl);
        final genreLabel = (sp != null && sp.genres.isNotEmpty)
            ? sp.genres.take(2).join(' · ')
            : 'Artis';
        final bio = detail?.credits.artistBio?.trim().isNotEmpty == true
            ? detail!.credits.artistBio!
            : 'Jelajahi rilisan resmi, album, dan lagu terpopuler dari $primaryArtist.';

        return Container(
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(OmniXTokens.radiusCard),
            border: Border.all(color: scheme.outline),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 132,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (artistImageUrl.isNotEmpty)
                      Image.network(
                        artistImageUrl,
                        fit: BoxFit.cover,
                        semanticLabel: 'Foto artis $primaryArtist',
                        errorBuilder: (_, __, ___) => Container(
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFF4338CA), Color(0xFF1E1B4B)],
                            ),
                          ),
                        ),
                      )
                    else
                      Container(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFF4338CA), Color(0xFF1E1B4B)],
                          ),
                        ),
                      ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.35),
                            Colors.black.withValues(alpha: 0.78),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      top: 12,
                      left: 14,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          borderRadius:
                              BorderRadius.circular(OmniXTokens.radiusPill),
                        ),
                        child: const Text(
                          'About the artist',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 14,
                      right: 14,
                      bottom: 12,
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 22,
                            backgroundColor: const Color(0xFF7C5CFF),
                            backgroundImage: artistImageUrl.isNotEmpty
                                ? NetworkImage(artistImageUrl)
                                : null,
                            onBackgroundImageError: artistImageUrl.isNotEmpty
                                ? (_, __) {}
                                : null,
                            child: artistImageUrl.isEmpty
                                ? Text(
                                    primaryArtist.isNotEmpty
                                        ? primaryArtist[0].toUpperCase()
                                        : 'A',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  )
                                : null,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  primaryArtist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  genreLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color:
                                        Colors.white.withValues(alpha: 0.82),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      bio,
                      style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () {
                        controller.closeFullscreen();
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => ArtistDetailView(
                              artistName: primaryArtist,
                              avatarUrl: artistImageUrl.isEmpty
                                  ? null
                                  : artistImageUrl,
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.person_search_rounded, size: 18),
                      label: const Text('Buka Profil Artis'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildUpNextCard(
    BuildContext context,
    PlayerViewState playerState,
    PlayerController controller,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final upcomingStart = playerState.currentIndex + 1;
    final upcoming = upcomingStart < playerState.queue.length
        ? playerState.queue.sublist(upcomingStart).take(5).toList()
        : const <TrackModel>[];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(OmniXTokens.radiusCard),
        border: Border.all(color: scheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Up Next',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => showQueueManagerSheet(context, ref),
                child: const Text('Kelola Antrean'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (upcoming.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Tidak ada lagu berikutnya di antrean.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            )
          else
            for (var i = 0; i < upcoming.length; i++)
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => controller.selectTrack(
                  upcoming[i],
                  preserveCurrentQueue: true,
                  targetQueueIndex: upcomingStart + i,
                  djCommentary: playerState.aiDjBanner,
                ),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      TrackArtwork(
                        track: upcoming[i],
                        size: 44,
                        borderRadius: OmniXTokens.radiusThumb,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              upcoming[i].title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              upcoming[i].artistLine,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (upcoming[i].duration != null &&
                          upcoming[i].duration!.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Text(
                          upcoming[i].duration!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }

  Widget _buildCreditsCard(
    BuildContext context,
    TrackModel track,
    SongDetailModel? detail,
    AudioEngineSettingsState engineState,
    PlayerController controller,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final chapters = detail?.chapters ?? const [];
    final credits = detail?.credits ?? const SongCreditsModel();

    Widget creditRow(String label, String value) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 4,
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 6,
              child: Text(
                value,
                textAlign: TextAlign.right,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(OmniXTokens.radiusCard),
        border: Border.all(color: scheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Credits',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          creditRow('Artis Utama', track.artistLine),
          if (track.album != null && track.album!.name.isNotEmpty)
            creditRow('Album', track.album!.name),
          if (credits.writers.isNotEmpty)
            creditRow('Penulis', credits.writers.join(', ')),
          if (credits.producers.isNotEmpty)
            creditRow('Produser', credits.producers.join(', ')),
          creditRow(
            'Label',
            '${credits.label}${credits.releaseYear != null ? ' (${credits.releaseYear})' : ''}',
          ),
          creditRow(
            'Kualitas Audio',
            detail?.streamFormatLabel.isNotEmpty == true
                ? detail!.streamFormatLabel
                : 'Audio Stream',
          ),
          creditRow('Output Aktif', engineState.activeDeviceName),
          if (chapters.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('Bab & Penanda Episode', style: theme.textTheme.titleSmall),
            const SizedBox(height: 6),
            for (final ch in chapters)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  Icons.bookmark_border_rounded,
                  color: scheme.primary,
                ),
                title: Text(ch.title, style: theme.textTheme.bodyMedium),
                subtitle: Text(
                  'Mulai pada ${_formatDuration(Duration(seconds: ch.startSeconds))}',
                  style: theme.textTheme.bodySmall,
                ),
                trailing: OutlinedButton(
                  onPressed: () =>
                      controller.seekTo(Duration(seconds: ch.startSeconds)),
                  child: const Text('Lompat'),
                ),
              ),
          ],
          const SizedBox(height: 12),
          SpringBubbleTap(
            rippleColor: const Color(0xFF7C5CFF),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(44),
                shape: const StadiumBorder(),
                backgroundColor: const Color(0xFF7C5CFF),
                foregroundColor: Colors.white,
              ),
              onPressed: () => controller.startSongRadio(track.videoId),
              icon: const Icon(Icons.radio_rounded, size: 18),
              label: const Text('Mulai Radio Lagu Terkait'),
            ),
          ),
        ],
      ),
    );
  }

  void _showShareCodeDialog(BuildContext context, TrackModel track) {
    showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('Bagikan Lagu & Kode OmniX'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Judul: ${track.title}'),
              Text('Artis: ${track.artistLine}'),
              const SizedBox(height: 12),
              SelectableText(
                'Tautan: https://omnix.audio/track/${track.videoId}\nKode OmniX: OMNIX:${track.videoId}',
              ),
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Selesai'),
            ),
          ],
        );
      },
    );
  }

  void _showOutputSelectorSheet(BuildContext context) {
    final engine = ref.read(audioEngineProvider);
    final engineCtrl = ref.read(audioEngineProvider.notifier);
    const devices = ['Perangkat ini'];

    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Output Audio',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              for (final dev in devices)
                ListTile(
                  leading: Icon(
                    Icons.speaker_group_rounded,
                    color: engine.activeDeviceName == dev
                        ? Theme.of(context).colorScheme.secondary
                        : null,
                  ),
                  title: Text(dev),
                  onTap: () {
                    engineCtrl.selectDevice(dev);
                    Navigator.of(ctx).pop();
                  },
                ),
            ],
          ),
        );
      },
    );
  }
}

class _RadialProgressArcPainter extends CustomPainter {
  final double progress;
  final bool isDark;

  const _RadialProgressArcPainter({
    required this.progress,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerRadius = size.width * 0.48;
    final arcRadius = size.width * 0.445;

    final subtleRingPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..color = isDark
          ? Colors.white.withValues(alpha: 0.12)
          : Colors.black.withValues(alpha: 0.10);
    canvas.drawCircle(center, outerRadius, subtleRingPaint);

    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round
      ..color = isDark
          ? Colors.white.withValues(alpha: 0.16)
          : Colors.black.withValues(alpha: 0.14);

    final arcRect = Rect.fromCircle(center: center, radius: arcRadius);
    const startAngle = math.pi * 0.75;
    const maxSweep = math.pi * 1.5;

    canvas.drawArc(arcRect, startAngle, maxSweep, false, trackPaint);

    final activePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.5
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF7C5CFF);

    canvas.drawArc(
      arcRect,
      startAngle,
      maxSweep * progress.clamp(0.02, 1.0),
      false,
      activePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _RadialProgressArcPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.isDark != isDark;
  }
}
