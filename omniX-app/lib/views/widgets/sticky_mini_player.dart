import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../providers/app_providers.dart';
import '../../theme/omnix_theme.dart';
import 'bubble_motion.dart';
import 'liquid_glass_box.dart';
import 'queue_sheet.dart';
import 'sleep_timer_sheet.dart';
import 'track_artwork.dart';

class StickyMiniPlayer extends ConsumerStatefulWidget {
  const StickyMiniPlayer({super.key});

  @override
  ConsumerState<StickyMiniPlayer> createState() => _StickyMiniPlayerState();
}

class _StickyMiniPlayerState extends ConsumerState<StickyMiniPlayer> {
  bool _isFocused = false;

  @override
  Widget build(BuildContext context) {
    final playerState = ref.watch(playerControllerProvider);
    final track = playerState.currentTrack;
    if (track == null) {
      return const SizedBox.shrink();
    }

    final controller = ref.read(playerControllerProvider.notifier);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    const pillAccent = Color(0xFF7C5CFF);

    return Semantics(
      container: true,
      label:
          'Pemutar mini melayang: ${track.title} oleh ${track.artistLine}. Ketuk untuk membuka layar Sedang Diputar.',
      child: GestureDetector(
        onTap: controller.openFullscreen,
        onVerticalDragEnd: (details) {
          if ((details.primaryVelocity ?? 0) < -180) {
            controller.openFullscreen();
          }
        },
        child: FocusableActionDetector(
          mouseCursor: SystemMouseCursors.click,
          onShowFocusHighlight: (f) => setState(() => _isFocused = f),
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                controller.openFullscreen();
                return null;
              },
            ),
          },
          child: SpringPillSettle(
            triggerKey: track.videoId,
            child: LiquidGlassBox(
              tier: GlassTier.glass1,
              borderRadius: OmniXTokens.radiusPill,
              elevatedShadow: true,
              child: Container(
                decoration: _isFocused
                    ? BoxDecoration(
                        border: Border.all(color: scheme.tertiary, width: 2),
                        borderRadius: BorderRadius.circular(
                          OmniXTokens.radiusPill,
                        ),
                      )
                    : null,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                child: Row(
                  children: [
                    ClipOval(
                      child: TrackArtwork(
                        track: track,
                        size: 42,
                        borderRadius: 21,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            playerState.isLoadingTrack
                                ? 'Memuat audio...'
                                : track.artistLine,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SpringBubbleTap(
                      enableRipple: false,
                      child: IconButton(
                        tooltip: 'Lagu sebelumnya',
                        constraints: const BoxConstraints(
                          minWidth: 36,
                          minHeight: 40,
                        ),
                        padding: EdgeInsets.zero,
                        onPressed: controller.skipPrevious,
                        icon: Icon(
                          Icons.skip_previous_rounded,
                          color: scheme.onSurface,
                          size: 22,
                        ),
                      ),
                    ),
                    SpringBubbleTap(
                      rippleColor: pillAccent,
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            shape: const CircleBorder(),
                            padding: EdgeInsets.zero,
                            backgroundColor: pillAccent,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: playerState.showPlaySpinner
                              ? null
                              : controller.togglePlayPause,
                          child: playerState.showPlaySpinner
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Icon(
                                  playerState.isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  size: 22,
                                  semanticLabel:
                                      playerState.isPlaying ? 'Jeda' : 'Putar',
                                ),
                        ),
                      ),
                    ),
                    SpringBubbleTap(
                      enableRipple: false,
                      child: IconButton(
                        tooltip: 'Lagu berikutnya',
                        constraints: const BoxConstraints(
                          minWidth: 36,
                          minHeight: 40,
                        ),
                        padding: EdgeInsets.zero,
                        onPressed: controller.skipNext,
                        icon: Icon(
                          Icons.skip_next_rounded,
                          color: scheme.onSurface,
                          size: 22,
                        ),
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'Opsi Pemutaran (Titik 3)',
                      constraints: const BoxConstraints(
                        minWidth: 34,
                        minHeight: 40,
                      ),
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        Icons.more_vert_rounded,
                        color: playerState.isSleepTimerActive
                            ? scheme.secondary
                            : scheme.onSurfaceVariant,
                        size: 20,
                      ),
                      onSelected: (action) {
                        if (action == 'sleep_timer') {
                          showSleepTimerDialog(context, ref);
                        } else if (action == 'queue') {
                          showQueueManagerSheet(context, ref);
                        } else if (action == 'radio') {
                          controller.startSongRadio(track.videoId);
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
                                  : null,
                            ),
                            title: Text(
                              playerState.isSleepTimerActive
                                  ? 'Sleep Timer (${playerState.formattedSleepTimer})'
                                  : 'Sleep Timer',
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
                              'Antrean (${playerState.queue.length})',
                            ),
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
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
