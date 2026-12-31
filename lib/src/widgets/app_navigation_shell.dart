import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../providers/audio_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/update_provider.dart';
import 'app_bottom_dock.dart';
import 'app_navigation_scope.dart';
import 'mini_player.dart';
import 'responsive_dialog.dart';

class AppNavigationShell extends StatefulWidget {
  const AppNavigationShell({
    super.key,
    required this.controller,
    required this.child,
  });

  final AppNavigationController controller;
  final Widget child;

  @override
  State<AppNavigationShell> createState() => _AppNavigationShellState();
}

class _AppNavigationShellState extends State<AppNavigationShell>
    with SingleTickerProviderStateMixin {
  late final AnimationController _navigationMotion;
  late bool _navigationVisible;
  late bool _playerLaunchPreviewActive;
  bool _keepAudioRailStationary = false;
  bool _landscapeInsetsScheduled = false;
  double _audioMiniPlayerHeight = 0;
  EdgeInsets? _lastPlayerPadding;
  bool? _lastPlayerHasTrack;
  bool _animateNavigation = false;
  bool _reduceMotion = false;
  final _dockClipKey = GlobalKey();
  final _railKey = GlobalKey();
  final _miniPlayerKey = GlobalKey();

  AppNavigationController get controller => widget.controller;
  Widget get child => widget.child;

  @override
  void initState() {
    super.initState();
    _navigationVisible = controller.navigationVisible;
    _playerLaunchPreviewActive = controller.playerLaunchPreviewActive;
    _keepAudioRailStationary =
        _playerLaunchPreviewActive ||
        controller.audioPlayerNavigationTransition != null;
    _navigationMotion = AnimationController(
      vsync: this,
      value: _navigationVisible ? 0 : 1,
      duration: const Duration(milliseconds: 240),
    );
    controller.addListener(_syncNavigation);
  }

  @override
  void didUpdateWidget(covariant AppNavigationShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != controller) {
      oldWidget.controller.removeListener(_syncNavigation);
      controller.addListener(_syncNavigation);
      _playerLaunchPreviewActive = controller.playerLaunchPreviewActive;
      _syncNavigation();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion && !_reduceMotion) {
      _navigationMotion.value = controller.navigationVisible ? 0 : 1;
    }
    _reduceMotion = reduceMotion;
  }

  void _syncNavigation() {
    final visible = controller.navigationVisible;
    final previewActive = controller.playerLaunchPreviewActive;
    if (_navigationVisible &&
        !visible &&
        (previewActive || controller.audioPlayerNavigationTransition != null)) {
      final dock = _dockClipKey.currentContext?.findRenderObject();
      final miniPlayer = _miniPlayerKey.currentContext?.findRenderObject();
      final bottomInset = controller.audioPlayerLandscapeInsets?.bottom;
      _audioMiniPlayerHeight = miniPlayer is RenderBox && miniPlayer.hasSize
          ? miniPlayer.size.height
          : dock is RenderBox && dock.hasSize
          ? (dock.size.height -
                    (MediaQuery.orientationOf(context) == Orientation.landscape
                        ? MediaQuery.paddingOf(context).bottom
                        : AppBottomDock.layoutExtent(context)))
                .clamp(0.0, double.infinity)
          : ((bottomInset ?? MediaQuery.paddingOf(context).bottom) -
                    MediaQuery.paddingOf(context).bottom)
                .clamp(0.0, double.infinity);
    }
    if (!visible) {
      _keepAudioRailStationary =
          previewActive || controller.audioPlayerNavigationTransition != null;
    }
    final handoffCompleted =
        _playerLaunchPreviewActive &&
        !previewActive &&
        !visible &&
        controller.fullscreenTransition == null;
    _playerLaunchPreviewActive = previewActive;
    if (handoffCompleted) {
      _navigationVisible = visible;
      _animateNavigation = true;
      _navigationMotion.value = 1;
      return;
    }
    if (_navigationVisible == visible) return;
    _navigationVisible = visible;
    if (!visible) {
      _animateNavigation =
          previewActive || controller.fullscreenTransition == null;
    }
    final target = visible ? 0.0 : 1.0;
    if (_reduceMotion || !_animateNavigation) {
      _navigationMotion.value = target;
    } else {
      _navigationMotion.animateTo(target, curve: Curves.easeOutCubic);
    }
  }

  @override
  void dispose() {
    controller.removeListener(_syncNavigation);
    _navigationMotion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Overlay.wrap(
    child: AppNavigationScope(
      controller: controller,
      mediaQuery: MediaQuery.of(context),
      navigationMotion: _navigationMotion,
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) =>
            Consumer(builder: (context, ref, _) => _buildShell(context, ref)),
      ),
    ),
  );

  Widget _buildShell(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final visible = controller.navigationVisible;
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final showUpdateBadge = ref.watch(showUpdateRedDotProvider);
    final destinations = [
      NavigationDestination(
        icon: const Icon(Icons.library_music_outlined),
        selectedIcon: const Icon(Icons.library_music),
        label: s.navMy,
      ),
      NavigationDestination(
        icon: const Icon(Icons.menu_book_outlined),
        selectedIcon: const Icon(Icons.menu_book),
        label: s.navComics,
      ),
      NavigationDestination(
        icon: const Icon(Icons.video_library_outlined),
        selectedIcon: const Icon(Icons.video_library),
        label: s.navVideos,
      ),
      NavigationDestination(
        icon: Badge(
          isLabelVisible: showUpdateBadge,
          child: const Icon(Icons.settings_outlined),
        ),
        selectedIcon: Badge(
          isLabelVisible: showUpdateBadge,
          child: const Icon(Icons.settings),
        ),
        label: s.navSettings,
      ),
    ];
    final transition = controller.fullscreenTransition;
    final playerTransition = isLandscape
        ? controller.audioPlayerNavigationTransition
        : null;
    final miniPlayer = ref
        .watch(currentTrackProvider)
        .when<Widget?>(
          data: (track) => track == null ? null : const MiniPlayer(),
          loading: () => null,
          error: (_, __) => null,
        );
    if (playerTransition != null) {
      final padding = MediaQuery.paddingOf(context);
      if (controller.audioPlayerLandscapeInsets == null ||
          _lastPlayerPadding != padding ||
          _lastPlayerHasTrack != (miniPlayer != null)) {
        _lastPlayerPadding = padding;
        _lastPlayerHasTrack = miniPlayer != null;
        _scheduleAudioLandscapeInsets();
      }
    } else {
      _lastPlayerPadding = null;
      _lastPlayerHasTrack = null;
    }
    void selectTab(int index) {
      if (index == controller.selectedIndex) return;
      controller.selectTab(index);
      if (index == 3) {
        ref.read(settingsCacheRefreshTriggerProvider.notifier).state++;
      }
    }

    final explicitTransition = !_animateNavigation && transition != null;
    final dock = AppBottomDock(
      selectedIndex: controller.selectedIndex,
      onDestinationSelected: selectTab,
      destinations: destinations,
      miniPlayer: miniPlayer,
    );
    final sheets = controller.sheetRoutes
        .whereType<ResponsiveBottomSheetRoute<dynamic>>()
        .toList();
    final rail = isLandscape
        ? _protectNavigation(
            _buildNavigationRail(context, destinations, selectTab),
            enabled: visible,
          )
        : null;
    return AnimatedBuilder(
      animation: Listenable.merge([
        _navigationMotion,
        transition,
        playerTransition,
      ]),
      builder: (context, _) => _buildShellFrame(
        context,
        isLandscape: isLandscape,
        miniPlayer: miniPlayer,
        dock: dock,
        rail: rail,
        sheets: sheets,
        progress: explicitTransition
            ? transition.value
            : _navigationMotion.value,
        explicitTransition: explicitTransition,
        playerTransition: playerTransition,
        safePadding: MediaQuery.paddingOf(context),
      ),
    );
  }

  void _scheduleAudioLandscapeInsets() {
    if (_landscapeInsetsScheduled) return;
    _landscapeInsetsScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _landscapeInsetsScheduled = false;
      if (!mounted ||
          MediaQuery.orientationOf(context) != Orientation.landscape ||
          controller.audioPlayerNavigationTransition == null) {
        return;
      }
      final rail = _railKey.currentContext?.findRenderObject();
      if (rail is! RenderBox || !rail.hasSize) return;
      final miniPlayer = _miniPlayerKey.currentContext?.findRenderObject();
      _audioMiniPlayerHeight = miniPlayer is RenderBox && miniPlayer.hasSize
          ? miniPlayer.size.height
          : 0;
      final padding = MediaQuery.paddingOf(context);
      controller.setAudioPlayerLandscapeInsets(
        EdgeInsets.fromLTRB(
          rail.size.width + 1,
          0,
          padding.right,
          padding.bottom + _audioMiniPlayerHeight,
        ),
      );
    });
  }

  Widget _buildShellFrame(
    BuildContext context, {
    required bool isLandscape,
    required Widget? miniPlayer,
    required Widget dock,
    required Widget? rail,
    required List<ResponsiveBottomSheetRoute<dynamic>> sheets,
    required double progress,
    required bool explicitTransition,
    required Animation<double>? playerTransition,
    required EdgeInsets safePadding,
  }) {
    final visible = controller.navigationVisible;
    final layoutVisible =
        visible ||
        (isLandscape && controller.playerLaunchPreviewActive) ||
        (explicitTransition && progress < 1);
    final navigationOnstage =
        visible || progress < 1 || controller.playerLaunchPreviewActive;
    final railOnstage = navigationOnstage || playerTransition != null
        ? rail
        : null;
    final railWithDivider = railOnstage == null
        ? null
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              railOnstage,
              const VerticalDivider(thickness: 1, width: 1),
            ],
          );
    final keyboardVisible =
        isLandscape && MediaQuery.viewInsetsOf(context).bottom > 0;
    final measuredMiniPlayer = miniPlayer == null
        ? null
        : NotificationListener<SizeChangedLayoutNotification>(
            onNotification: (_) {
              if (playerTransition != null) _scheduleAudioLandscapeInsets();
              return false;
            },
            child: SizeChangedLayoutNotifier(
              key: _miniPlayerKey,
              child: miniPlayer,
            ),
          );
    final playback = measuredMiniPlayer == null
        ? null
        : _protectNavigation(
            ClipRect(
              child: explicitTransition
                  ? Align(
                      alignment: Alignment.bottomCenter,
                      heightFactor: 1 - progress,
                      child: measuredMiniPlayer,
                    )
                  : FractionalTranslation(
                      translation: Offset(0, progress),
                      child: measuredMiniPlayer,
                    ),
            ),
            enabled: visible,
          );
    final landscapePlayback = navigationOnstage
        ? playback
        : playerTransition != null && playback != null
        ? Offstage(child: playback)
        : null;
    final landscapeLayout = layoutVisible && isLandscape;
    final showRail = landscapeLayout && (!explicitTransition || progress < 1);
    final paddingFactor = explicitTransition ? 1 - progress : 1.0;
    // Keep the Navigator mounted in the same subtree when the window rotates.
    final content = Row(
      children: [
        if (showRail && railOnstage != null)
          ClipRect(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: explicitTransition ? 1 - progress : 1,
              child: FractionalTranslation(
                translation: Offset(
                  explicitTransition || _keepAudioRailStationary
                      ? 0
                      : -progress,
                  0,
                ),
                child: railOnstage,
              ),
            ),
          ),
        if (showRail)
          SizedBox(
            width: explicitTransition ? 1 - progress : 1,
            child: _protectNavigation(
              const VerticalDivider(thickness: 1, width: 1),
            ),
          ),
        Expanded(
          child: Builder(
            builder: (context) {
              final mediaQuery = MediaQuery.of(context);
              final viewportMediaQuery = landscapeLayout
                  ? mediaQuery.removePadding(
                      removeLeft: true,
                      removeRight: true,
                      removeBottom: true,
                    )
                  : layoutVisible
                  ? mediaQuery.copyWith(
                      viewPadding: mediaQuery.viewPadding.copyWith(
                        bottom: mediaQuery.padding.bottom,
                      ),
                    )
                  : mediaQuery;
              return MediaQuery(
                data: viewportMediaQuery,
                child: Padding(
                  padding: EdgeInsets.only(
                    right: landscapeLayout
                        ? safePadding.right * paddingFactor
                        : 0,
                  ),
                  child: Scaffold(
                    extendBody: true,
                    resizeToAvoidBottomInset: false,
                    body: child,
                    bottomNavigationBar:
                        !landscapeLayout ||
                            (landscapePlayback == null &&
                                safePadding.bottom == 0)
                        ? null
                        : ClipPath(
                            key: _dockClipKey,
                            clipBehavior: sheets.isEmpty
                                ? Clip.none
                                : Clip.hardEdge,
                            clipper: _DockSheetClipper(_dockClipKey, sheets),
                            child: Padding(
                              padding: EdgeInsets.only(
                                bottom: safePadding.bottom * paddingFactor,
                              ),
                              child: landscapePlayback == null
                                  ? const SizedBox.shrink()
                                  : keyboardVisible
                                  ? Offstage(
                                      child: OverflowBox(
                                        alignment: Alignment.bottomCenter,
                                        maxHeight: MediaQuery.sizeOf(
                                          context,
                                        ).height,
                                        child: landscapePlayback,
                                      ),
                                    )
                                  : landscapePlayback,
                            ),
                          ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
    return Scaffold(
      extendBody: true,
      resizeToAvoidBottomInset: visible,
      body: Stack(
        children: [
          content,
          if (!layoutVisible && railOnstage != null)
            Positioned.fill(
              child: Row(
                children: [
                  if (playerTransition != null)
                    Align(
                      alignment: Alignment.topLeft,
                      widthFactor: 1,
                      // The shell paints above the route, so clip at the player edge.
                      child: ClipRect(
                        child: Align(
                          alignment: Alignment.topLeft,
                          widthFactor: 1,
                          heightFactor: _reduceMotion
                              ? 0
                              : (1 - playerTransition.value).clamp(0.0, 1.0),
                          child: railWithDivider,
                        ),
                      ),
                    )
                  else
                    FractionalTranslation(
                      translation: Offset(
                        _keepAudioRailStationary ? 0 : -progress,
                        0,
                      ),
                      child: railWithDivider,
                    ),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        0,
                        0,
                        safePadding.right,
                        safePadding.bottom,
                      ),
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: navigationOnstage
                            ? playback
                            : playerTransition != null
                            ? Offstage(child: playback)
                            : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
      bottomNavigationBar: navigationOnstage && !isLandscape
          ? ClipPath(
              key: _dockClipKey,
              clipBehavior: sheets.isEmpty ? Clip.none : Clip.hardEdge,
              clipper: _DockSheetClipper(_dockClipKey, sheets),
              child: _protectNavigation(
                ClipRect(
                  child: explicitTransition
                      ? Align(
                          alignment: Alignment.bottomCenter,
                          heightFactor: 1 - progress,
                          child: dock,
                        )
                      : FractionalTranslation(
                          translation: Offset(0, progress),
                          child: dock,
                        ),
                ),
                enabled: visible,
              ),
            )
          : null,
    );
  }

  Widget _buildNavigationRail(
    BuildContext context,
    List<NavigationDestination> destinations,
    ValueChanged<int> selectTab,
  ) {
    final actions = controller.libraryActions;
    final labels = MaterialLocalizations.of(context);
    final drawerOpen = actions?.drawerOpen == true;
    final tabs = NavigationRail(
      selectedIndex: controller.selectedIndex,
      onDestinationSelected: selectTab,
      labelType: NavigationRailLabelType.selected,
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      destinations: [
        for (final destination in destinations)
          NavigationRailDestination(
            icon: destination.icon,
            selectedIcon: destination.selectedIcon,
            label: Text(destination.label),
          ),
      ],
    );
    return SafeArea(
      key: _railKey,
      right: false,
      child: Material(
        color:
            NavigationRailTheme.of(context).backgroundColor ??
            Theme.of(context).colorScheme.surface,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Keep one tab reachable even when the keyboard covers most of the rail.
            final buttonHeight = (constraints.maxHeight / 3).clamp(
              0.0,
              kMinInteractiveDimension,
            );
            final tabHeight = constraints.maxHeight - 2 * buttonHeight;
            return Column(
              children: [
                SizedBox(
                  height: buttonHeight,
                  child: IconButton(
                    key: const ValueKey('library-menu-button'),
                    tooltip: drawerOpen
                        ? labels.closeButtonTooltip
                        : labels.openAppDrawerTooltip,
                    icon: Icon(drawerOpen ? Icons.menu_open : Icons.menu),
                    onPressed: actions?.toggleDrawer,
                  ),
                ),
                SizedBox(
                  height: buttonHeight,
                  child: IconButton(
                    key: const ValueKey('library-page-search'),
                    tooltip: actions?.searchHint ?? S.of(context).search,
                    icon: const Icon(Icons.search),
                    onPressed: actions?.search,
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: tabHeight),
                      child: IntrinsicHeight(child: tabs),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _protectNavigation(Widget navigation, {bool enabled = true}) {
    final popup = controller.popupRoute;
    final excluded = popup != null || !enabled;
    final isCoverPreview =
        popup?.settings.name == appCoverPreviewRouteSettings.name;
    return Stack(
      children: [
        IgnorePointer(
          ignoring: !enabled,
          child: ExcludeFocus(
            excluding: excluded,
            child: ExcludeSemantics(excluding: excluded, child: navigation),
          ),
        ),
        if (popup != null && !isCoverPreview)
          Positioned.fill(
            child: AnimatedModalBarrier(
              color: popup.animation!.drive(
                ColorTween(
                  begin: Colors.transparent,
                  end: popup.barrierColor ?? Colors.transparent,
                ),
              ),
              dismissible: popup.barrierDismissible,
              onDismiss: () {
                if (popup.isCurrent) popup.navigator?.maybePop();
              },
              semanticsLabel: popup.barrierLabel,
            ),
          ),
      ],
    );
  }
}

class _DockSheetClipper extends CustomClipper<Path> {
  _DockSheetClipper(this.dockKey, this.sheets)
    : super(
        reclip: Listenable.merge([
          for (final sheet in sheets) sheet.animation,
          for (final sheet in sheets) sheet.panelSizeChanges,
        ]),
      );

  final GlobalKey dockKey;
  final List<ResponsiveBottomSheetRoute<dynamic>> sheets;

  @override
  Path getClip(Size size) {
    var visible = Path()..addRect(Offset.zero & size);
    final dock = dockKey.currentContext?.findRenderObject();
    if (dock is! RenderBox || !dock.attached || !dock.hasSize) return visible;
    final origin = dock.localToGlobal(Offset.zero);
    for (final sheet in sheets) {
      final panelPath = sheet.panelPath;
      if (panelPath == null) continue;
      // The Navigator paints before the Dock, so expose the sheet beneath it.
      visible = Path.combine(
        PathOperation.difference,
        visible,
        panelPath.shift(-origin),
      );
    }
    return visible;
  }

  @override
  bool shouldReclip(_DockSheetClipper oldClipper) => true;
}
