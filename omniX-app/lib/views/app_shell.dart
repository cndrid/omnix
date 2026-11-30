import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/app_providers.dart';
import '../theme/omnix_theme.dart';
import 'explore_view.dart';
import 'fullscreen_player_view.dart';
import 'library_view.dart';
import 'profile_view.dart';
import 'search_view.dart';
import 'widgets/bubble_motion.dart';
import 'widgets/liquid_glass_box.dart';
import 'widgets/sticky_mini_player.dart';

/// Aksi yang harus dilakukan saat tombol back sistem ditekan.
enum BackAction {
  /// Pemutar fullscreen sedang terbuka: tutup pemutar, tetap di tab yang sama.
  closePlayer,

  /// Pemutar tertutup dan tab aktif bukan Beranda: pindah ke Beranda.
  goHome,

  /// Sudah di Beranda dan pemutar tertutup: biarkan sistem keluar aplikasi.
  exitApp,
}

/// Keputusan back murni (tanpa efek samping) supaya bisa di-unit-test.
///
/// Urutan prioritas: pemutar fullscreen dulu, lalu tab Beranda.
BackAction resolveBackAction({
  required bool isPlayerOpen,
  required bool isHomeTab,
}) {
  if (isPlayerOpen) return BackAction.closePlayer;
  if (!isHomeTab) return BackAction.goHome;
  return BackAction.exitApp;
}

class OmniXAppShell extends ConsumerStatefulWidget {
  const OmniXAppShell({super.key});

  @override
  ConsumerState<OmniXAppShell> createState() => _OmniXAppShellState();
}

class _OmniXAppShellState extends ConsumerState<OmniXAppShell> {
  int _lastTabIndex = 0;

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
  Widget build(BuildContext context) {
    final activeTab = ref.watch(activeTabProvider);
    final railCollapsed = ref.watch(railCollapsedProvider);
    final themeMode = ref.watch(themeModeProvider);
    final playerState = ref.watch(playerControllerProvider);
    final engineState = ref.watch(audioEngineProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final searchQuery = ref.watch(searchQueryProvider);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    final isForward = activeTab.index >= _lastTabIndex;
    _lastTabIndex = activeTab.index;

    final width = MediaQuery.sizeOf(context).width;
    final isMobile = width < OmniXTokens.breakpointTablet;
    final isDesktop = width >= OmniXTokens.breakpointDesktop;
    final hasActiveTrack = playerState.currentTrack != null;
    final showMiniPlayer = hasActiveTrack &&
        !(activeTab == AppTab.cari && searchQuery.trim().isNotEmpty);

    // Pemutar fullscreen benar-benar tampil hanya kalau flag terbuka DAN
    // ada lagu aktif (kondisi yang sama dengan overlay di bawah).
    final isPlayerOpen = playerState.isFullscreenOpen && hasActiveTrack;
    final backAction = resolveBackAction(
      isPlayerOpen: isPlayerOpen,
      isHomeTab: activeTab == AppTab.beranda,
    );

    // Geometri overlay bawah (mobile), dihitung dari bawah layar:
    // nav pill: jarak bawah 16 + tinggi 64 (target sentuh 48 + padding
    // vertikal 8+8) -> tepi atas nav di 80 dari bawah.
    // Mini player: duduk DI ATAS nav dengan jarak 12 -> bawah 92.
    // Tinggi mini player ~67 (baris 48 + padding 8+8 + progres 2,5).
    // Padding konten = 92 + 67 + 9 (jarak konten) = 168.
    // (Dulu mini player di 88, jarak ke nav cuma 8 — di HP terbaca
    // numpuk/tertutup nav; komentar lama juga salah tulis tinggi
    // mini player "~56", padahal ~67.)
    const double navBottomMargin = 16.0;
    const double navHeight = OmniXTokens.minTouchTarget + 16.0;
    const double miniPlayerGap = 12.0;
    final double miniPlayerBottom =
        isMobile ? navBottomMargin + navHeight + miniPlayerGap : 16.0;

    final bottomSafePadding = hasActiveTrack
        ? (isMobile ? 168.0 : 116.0)
        : (isMobile ? 104.0 : 32.0);

    final pages = [
      ExploreView(bottomSafePadding: bottomSafePadding),
      SearchView(bottomSafePadding: bottomSafePadding),
      LibraryView(bottomSafePadding: bottomSafePadding),
      ProfileView(bottomSafePadding: bottomSafePadding),
    ];

    final scheme = Theme.of(context).colorScheme;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (playerState.isFullscreenOpen) {
            controller.closeFullscreen();
          }
        },
      },
      child: Focus(
        autofocus: true,
        child: PopScope(
          // Hanya di Beranda (dan pemutar tertutup) back boleh keluar aplikasi.
          canPop: backAction == BackAction.exitApp,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            switch (backAction) {
              case BackAction.closePlayer:
                controller.closeFullscreen();
              case BackAction.goHome:
                ref.read(activeTabProvider.notifier).state = AppTab.beranda;
              case BackAction.exitApp:
                break;
            }
          },
          child: Stack(
            children: [
            Scaffold(
              appBar: AppBar(
                backgroundColor: Colors.transparent,
                surfaceTintColor: Colors.transparent,
                elevation: 0,
                centerTitle: isMobile,
                titleSpacing: isMobile ? 12 : 16,
                leadingWidth: isMobile ? 56 : null,
                leading: !isMobile
                    ? IconButton(
                        tooltip: railCollapsed
                            ? 'Perluas panel navigasi samping'
                            : 'Ciutkan panel navigasi samping',
                        onPressed: () {
                          ref.read(railCollapsedProvider.notifier).state =
                              !railCollapsed;
                        },
                        icon: Icon(
                          railCollapsed ? Icons.menu_open : Icons.menu,
                        ),
                      )
                    : const Padding(
                        padding: EdgeInsets.only(left: 16),
                        child: Center(child: _OmniXLogoBadge(size: 36)),
                      ),
                title: isMobile
                    ? Text(
                        activeTab == AppTab.beranda
                            ? _contextualGreeting(engineState.userDisplayName)
                            : 'OmniX',
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const _OmniXLogoBadge(size: 34),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              'OmniX',
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                        ],
                      ),
                actions: [
                  SpringBubbleTap(
                    enableRipple: false,
                    child: IconButton(
                      tooltip: themeMode == ThemeMode.dark
                          ? 'Beralih ke Mode Terang'
                          : 'Beralih ke Mode Gelap',
                      onPressed: () {
                        ref.read(themeModeProvider.notifier).state =
                            themeMode == ThemeMode.dark
                                ? ThemeMode.light
                                : ThemeMode.dark;
                      },
                      icon: LiquidGlassBox(
                        tier: GlassTier.glass3,
                        borderRadius: 12,
                        padding: const EdgeInsets.all(8),
                        child: Icon(
                          themeMode == ThemeMode.dark
                              ? Icons.light_mode_outlined
                              : Icons.dark_mode_outlined,
                          size: 18,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                bottom: isMobile
                    ? null
                    : PreferredSize(
                        preferredSize: const Size.fromHeight(1),
                        child: Divider(
                          height: 1,
                          color: scheme.outline,
                        ),
                      ),
              ),
              body: Row(
                children: [
                  if (!isMobile) ...[
                    NavigationRail(
                      backgroundColor: Colors.transparent,
                      extended: isDesktop && !railCollapsed,
                      selectedIndex: activeTab.index,
                      onDestinationSelected: (idx) {
                        ref.read(activeTabProvider.notifier).state =
                            AppTab.values[idx];
                      },
                      labelType: (isDesktop && !railCollapsed)
                          ? NavigationRailLabelType.none
                          : NavigationRailLabelType.all,
                      indicatorColor: scheme.primary.withValues(alpha: 0.22),
                      destinations: const [
                        NavigationRailDestination(
                          icon: Icon(Icons.home_outlined),
                          selectedIcon: Icon(Icons.home_rounded),
                          label: Text('Beranda'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.search_outlined),
                          selectedIcon: Icon(Icons.search_rounded),
                          label: Text('Cari'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.library_music_outlined),
                          selectedIcon: Icon(Icons.library_music_rounded),
                          label: Text('Koleksi'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.person_outline_rounded),
                          selectedIcon: Icon(Icons.person_rounded),
                          label: Text('Profil'),
                        ),
                      ],
                    ),
                    VerticalDivider(
                      width: 1,
                      color: scheme.outline,
                    ),
                  ],
                  Expanded(
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: AnimatedSwitcher(
                            duration: reduceMotion
                                ? Duration.zero
                                : const Duration(milliseconds: 280),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            transitionBuilder: (child, animation) {
                              if (reduceMotion) return child;
                              final slide = Tween<Offset>(
                                begin: Offset(isForward ? 0.06 : -0.06, 0),
                                end: Offset.zero,
                              ).animate(animation);
                              return FadeTransition(
                                opacity: animation,
                                child: SlideTransition(
                                  position: slide,
                                  child: child,
                                ),
                              );
                            },
                            child: KeyedSubtree(
                              key: ValueKey('main_tab_${activeTab.name}'),
                              child: pages[activeTab.index],
                            ),
                          ),
                        ),
                        // Nav dulu, mini player sesudahnya: kalau keduanya
                        // bersentuhan (mis. skala font sistem besar), mini
                        // player yang tampil di atas dan tetap bisa diketuk.
                        if (isMobile)
                          Positioned(
                            left: 24,
                            right: 24,
                            bottom: navBottomMargin,
                            child: Center(
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 320),
                                child: _FloatingPillBottomNavbar(
                                  activeTab: activeTab,
                                  onSelectTab: (tab) {
                                    ref.read(activeTabProvider.notifier).state =
                                        tab;
                                  },
                                ),
                              ),
                            ),
                          ),
                        if (showMiniPlayer)
                          Positioned(
                            left: isMobile ? 12 : 24,
                            right: isMobile ? 12 : 24,
                            bottom: miniPlayerBottom,
                            child: Center(
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 760),
                                child: const StickyMiniPlayer(),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !(playerState.isFullscreenOpen && hasActiveTrack),
                child: AnimatedSlide(
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOutCubic,
                  offset: (playerState.isFullscreenOpen && hasActiveTrack)
                      ? Offset.zero
                      : const Offset(0, 1.0),
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 240),
                    opacity: (playerState.isFullscreenOpen && hasActiveTrack)
                        ? 1.0
                        : 0.0,
                    child: hasActiveTrack
                        ? const FullscreenPlayerView()
                        : const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OmniXLogoBadge extends StatelessWidget {
  final double size;

  const _OmniXLogoBadge({required this.size});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Image.asset(
        'assets/images/logo.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
        semanticLabel: 'Logo OmniX',
        errorBuilder: (_, __, ___) => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF4338CA), Color(0xFF06B6D4)],
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF4338CA).withValues(alpha: 0.35),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Icon(
            Icons.music_note_rounded,
            color: Colors.white,
            size: size * 0.56,
          ),
        ),
      ),
    );
  }
}

class _FloatingPillBottomNavbar extends StatelessWidget {
  final AppTab activeTab;
  final ValueChanged<AppTab> onSelectTab;

  const _FloatingPillBottomNavbar({
    required this.activeTab,
    required this.onSelectTab,
  });

  static const List<(AppTab, String, IconData, IconData)> _items = [
    (AppTab.beranda, 'Beranda', Icons.home_outlined, Icons.home_rounded),
    (AppTab.cari, 'Cari', Icons.search_outlined, Icons.search_rounded),
    (
      AppTab.koleksi,
      'Koleksi',
      Icons.library_music_outlined,
      Icons.library_music_rounded,
    ),
    (
      AppTab.profil,
      'Profil',
      Icons.person_outline_rounded,
      Icons.person_rounded,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final activeIdx = activeTab.index.clamp(0, _items.length - 1);

    return ElasticSlidingBubbleBar(
      itemCount: _items.length,
      selectedIndex: activeIdx,
      bubbleColor: scheme.primary,
      glassTier: GlassTier.glass1,
      elevatedShadow: true,
      height: OmniXTokens.minTouchTarget,
      onSelect: (idx) => onSelectTab(_items[idx].$1),
      itemBuilder: (context, idx, isSelected, hopAnimation) {
        final (tab, label, icon, selectedIcon) = _items[idx];
        return _PillNavDestination(
          label: label,
          icon: isSelected ? selectedIcon : icon,
          selected: isSelected,
          scheme: scheme,
          hopAnimation: hopAnimation,
          onTap: () => onSelectTab(tab),
        );
      },
    );
  }
}

class _PillNavDestination extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final ColorScheme scheme;
  final Animation<double> hopAnimation;
  final VoidCallback onTap;

  const _PillNavDestination({
    required this.label,
    required this.icon,
    required this.selected,
    required this.scheme,
    required this.hopAnimation,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: 'Tab $label',
      child: Tooltip(
        message: label,
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          borderRadius: BorderRadius.circular(OmniXTokens.radiusPill),
          onTap: onTap,
          child: SizedBox(
            height: OmniXTokens.minTouchTarget,
            child: Center(
              child: AnimatedBuilder(
                animation: hopAnimation,
                builder: (context, child) {
                  final hop = selected ? hopAnimation.value : 0.0;
                  final dy = -3.0 * hop;
                  final scale = selected
                      ? (1.06 + 0.08 * hop.clamp(0.0, 1.0))
                      : 1.0;
                  return Transform.translate(
                    offset: Offset(0, dy),
                    child: Transform.scale(scale: scale, child: child),
                  );
                },
                child: Icon(
                  icon,
                  size: 22,
                  color: selected ? scheme.onPrimary : scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
