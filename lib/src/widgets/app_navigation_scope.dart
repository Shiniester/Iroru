import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import 'player/player_vertical_gestures.dart';

const appImmersiveRouteSettings = RouteSettings(name: 'app-immersive');
const appAudioPlayerRouteSettings = RouteSettings(name: 'app-audio-player');
const appCoverPreviewRouteSettings = RouteSettings(name: 'app-cover-preview');
const appAudioTabIndex = 0;
const appVideoTabIndex = 2;
const appTabCount = 4;

typedef LibraryPageActions = ({
  VoidCallback toggleDrawer,
  bool drawerOpen,
  VoidCallback? search,
  String searchHint,
});

bool _isCoverPreviewRoute(Route<dynamic>? route) =>
    route?.settings.name == appCoverPreviewRouteSettings.name;

bool _isShellPopupRoute(Route<dynamic> route) =>
    route is PopupRoute<dynamic> ||
    (route is ModalRoute<dynamic> && _isCoverPreviewRoute(route));

ModalRoute<dynamic>? _shellPopupRoute(Route<dynamic>? route) {
  if (route is ModalRoute<dynamic> && _isShellPopupRoute(route)) return route;
  return null;
}

PageRoute<dynamic>? _lastNonPreviewPage(Iterable<Route<dynamic>> routes) =>
    routes
        .whereType<PageRoute<dynamic>>()
        .where((route) => !_isCoverPreviewRoute(route))
        .lastOrNull;

class AppNavigationController extends NavigatorObserver with ChangeNotifier {
  AppNavigationController()
    : _tabNavigatorKeys = List.generate(
        appTabCount,
        (_) => GlobalKey<NavigatorState>(),
      ),
      _tabHeroControllers = List.generate(appTabCount, (_) => HeroController()),
      _tabObservers = List.generate(
        appTabCount,
        (_) => _AppTabNavigatorObserver(),
      ) {
    for (final observer in _tabObservers) {
      observer.controller = this;
    }
  }

  final List<Route<dynamic>> _routes = [];
  final _libraryPages = <Route<dynamic>, LibraryPageActions>{};
  LibraryPageActions? _libraryActions;
  final Map<Route<dynamic>, int> _workDetailRoutes = {};
  final Map<
    PopupRoute<dynamic>,
    ({
      NavigatorState navigator,
      NavigatorState host,
      PageRoute<dynamic>? page,
      ValueListenable<bool> coveredByPage,
    })
  >
  _sheetRoutes = {};
  final Set<Route<dynamic>> _fullscreenRoutes = {};
  final Set<Route<dynamic>> _closingAudioPlayerRoutes = {};
  final Map<Route<dynamic>, Animation<double>> _fullscreenTransitions = {};
  final List<GlobalKey<NavigatorState>> _tabNavigatorKeys;
  final List<HeroController> _tabHeroControllers;
  final List<_AppTabNavigatorObserver> _tabObservers;
  int _selectedIndex = 0;
  bool _navigationVisible = true;
  bool _playerLaunchPreviewActive = false;
  final List<bool Function()> _playerLaunchBackHandlers = [];
  final _playerPreviewPopEntry = _PlayerPreviewPopEntry();
  ModalRoute<dynamic>? _playerPreviewPopRoute;
  Animation<double>? _fullscreenTransition;
  TransitionRoute<dynamic>? _audioPlayerNavigationRoute;
  EdgeInsets? _audioPlayerLandscapeInsets;
  ModalRoute<dynamic>? _popupRoute;
  PageRoute<dynamic>? _outgoing;

  int get selectedIndex => _selectedIndex;
  LibraryPageActions? get libraryActions => _libraryActions;
  bool get navigationVisible => _navigationVisible;
  bool get playerLaunchPreviewActive => _playerLaunchPreviewActive;
  Route<dynamic>? get audioPlayerRoute => _routes
      .where((route) => route.settings.name == appAudioPlayerRouteSettings.name)
      .lastOrNull;
  Animation<double>? get fullscreenTransition => _fullscreenTransition;
  Animation<double>? get audioPlayerNavigationTransition {
    final route = _audioPlayerNavigationRoute;
    if (route is PlayerInteractiveDismissRoute) {
      // ModalRoute reports completion while the entering route is offstage.
      return (route as PlayerInteractiveDismissRoute).visualAnimation;
    }
    return route?.animation;
  }

  EdgeInsets? get audioPlayerLandscapeInsets => _audioPlayerLandscapeInsets;

  void setLibraryActions(Route<dynamic> route, LibraryPageActions? actions) {
    if (_libraryPages[route] == actions) return;
    if (actions == null) {
      _libraryPages.remove(route);
    } else {
      _libraryPages[route] = actions;
    }
    // A library page registers while the shell is building its Navigator.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (hasListeners) _refresh();
    });
  }

  bool isBelowAudioPlayer(Route<dynamic> route) {
    final player = _audioPlayerNavigationRoute;
    if (player == null) return false;
    final routeIndex = _routes.indexOf(route);
    final playerIndex = _routes.indexOf(player);
    // A popped player still covers earlier routes until its exit finishes.
    return routeIndex >= 0 && (playerIndex < 0 || routeIndex < playerIndex);
  }

  void registerWorkDetailRoute(Route<dynamic> route, int workId) {
    _workDetailRoutes[route] = workId;
  }

  bool isAudioPlayerDirectlyAboveWork(int workId) {
    final player = _audioPlayerNavigationRoute;
    if (player == null ||
        !player.isCurrent ||
        !identical(audioPlayerRoute, player)) {
      return false;
    }
    final playerIndex = _routes.indexOf(player);
    if (playerIndex <= 0) return false;
    final rootPage = _routes
        .take(playerIndex)
        .whereType<PageRoute<dynamic>>()
        .where((route) => !_isCoverPreviewRoute(route))
        .lastOrNull;
    if (rootPage != null) {
      final rootWorkId = _workDetailRoutes[rootPage];
      if (rootWorkId != null) return rootWorkId == workId;
      if (!rootPage.isFirst) return false;
    }
    return _workDetailRoutes[_tabObservers[_selectedIndex].currentPage] ==
        workId;
  }

  void setAudioPlayerLandscapeInsets(EdgeInsets insets) {
    if (_audioPlayerNavigationRoute == null ||
        _audioPlayerLandscapeInsets == insets) {
      return;
    }
    _audioPlayerLandscapeInsets = insets;
    _refresh(forceNotify: true);
  }

  ModalRoute<dynamic>? get popupRoute => _popupRoute ?? sheetRoutes.lastOrNull;
  Iterable<ModalRoute<dynamic>> get popupRoutes => {
    ..._routes.whereType<ModalRoute<dynamic>>().where(_isShellPopupRoute),
    if (!rootRouteCoversTabs) ..._tabObservers[_selectedIndex].popupRoutes,
    ...sheetRoutes,
  };
  bool get rootRouteCoversTabs {
    final page = _outgoing ?? _lastNonPreviewPage(_routes);
    return page != null && !page.isFirst;
  }

  GlobalKey<NavigatorState> tabNavigatorKey(int index) =>
      _tabNavigatorKeys[index];

  HeroController tabHeroController(int index) => _tabHeroControllers[index];

  NavigatorState? tabNavigator(int index) =>
      _tabNavigatorKeys[index].currentState;

  bool isInactiveTabNavigator(NavigatorState navigator) =>
      !identical(navigator, tabNavigator(_selectedIndex)) &&
      _tabNavigatorKeys.any((key) => identical(navigator, key.currentState));

  NavigatorObserver tabObserver(int index) => _tabObservers[index];
  Iterable<PopupRoute<dynamic>> get sheetRoutes {
    final visible = <PopupRoute<dynamic>>[];
    for (final entry in _sheetRoutes.entries) {
      final navigator = entry.value.navigator;
      final host = entry.value.host;
      final rootNavigator = identical(host, this.navigator);
      if (!rootNavigator &&
          (rootRouteCoversTabs ||
              !identical(host, tabNavigator(_selectedIndex)))) {
        continue;
      }
      if (!identical(entry.value.page, _currentPageFor(host))) continue;
      if (entry.value.coveredByPage.value) {
        // A page also covers earlier sheets in the same Navigator.
        visible.removeWhere(
          (route) => identical(_sheetRoutes[route]?.navigator, navigator),
        );
      } else {
        visible.add(entry.key);
      }
    }
    return visible;
  }

  void registerSheet(
    PopupRoute<dynamic> route,
    NavigatorState navigator,
    ValueListenable<bool> coveredByPage,
  ) {
    final host = _sheetHostFor(navigator);
    _sheetRoutes[route] = (
      navigator: navigator,
      host: host,
      page: _currentPageFor(host),
      coveredByPage: coveredByPage,
    );
    coveredByPage.addListener(_sheetCoverageChanged);
    _refresh(forceNotify: true);
  }

  void unregisterSheet(PopupRoute<dynamic> route) {
    final sheet = _sheetRoutes.remove(route);
    if (sheet != null) {
      sheet.coveredByPage.removeListener(_sheetCoverageChanged);
      _refresh(forceNotify: true);
    }
  }

  void _sheetCoverageChanged() => _refresh(forceNotify: true);

  NavigatorState _sheetHostFor(NavigatorState navigator) {
    var host = navigator;
    while (!identical(host, this.navigator) &&
        !_tabNavigatorKeys.any((key) => identical(key.currentState, host))) {
      final parent = host.context.findAncestorStateOfType<NavigatorState>();
      if (parent == null) break;
      host = parent;
    }
    return host;
  }

  PageRoute<dynamic>? _currentPageFor(NavigatorState navigator) {
    if (identical(navigator, this.navigator)) {
      return _lastNonPreviewPage(_routes);
    }
    for (var index = 0; index < _tabNavigatorKeys.length; index++) {
      if (identical(navigator, tabNavigator(index))) {
        return _tabObservers[index].sheetPage;
      }
    }
    return null;
  }

  @override
  void dispose() {
    _releasePlayerPreviewPop();
    _playerPreviewPopEntry.dispose();
    for (final sheet in _sheetRoutes.values) {
      sheet.coveredByPage.removeListener(_sheetCoverageChanged);
    }
    _sheetRoutes.clear();
    for (final heroController in _tabHeroControllers) {
      heroController.dispose();
    }
    super.dispose();
  }

  void selectTab(int index) {
    if (index == _selectedIndex) return;
    _selectedIndex = index;
    _refresh(forceNotify: true);
  }

  void setFullscreen(
    Route<dynamic> route,
    bool fullscreen, {
    Animation<double>? transition,
  }) {
    if (fullscreen) {
      _fullscreenRoutes.add(route);
    } else {
      _fullscreenRoutes.remove(route);
    }
    if (transition == null) {
      _fullscreenTransitions.remove(route);
    } else {
      _fullscreenTransitions[route] = transition;
    }
    _refresh();
  }

  void setPlayerLaunchPreview(bool active) {
    if (_playerLaunchPreviewActive == active) return;
    if (active && _navigationVisible) _captureAudioPlayerLandscapeInsets();
    _playerLaunchPreviewActive = active;
    if (active) {
      _holdPlayerPreviewPop();
    } else {
      _releasePlayerPreviewPop();
    }
    if (!active &&
        audioPlayerRoute == null &&
        _closingAudioPlayerRoutes.isEmpty) {
      _audioPlayerLandscapeInsets = null;
    }
    _refresh(forceNotify: true);
  }

  void _holdPlayerPreviewPop() {
    if (_playerPreviewPopRoute != null) return;
    final route = _tabObservers[_selectedIndex].currentPage;
    if (route == null) return;
    _playerPreviewPopRoute = route;
    route.registerPopEntry(_playerPreviewPopEntry);
  }

  void _releasePlayerPreviewPop() {
    final route = _playerPreviewPopRoute;
    if (route == null) return;
    route.unregisterPopEntry(_playerPreviewPopEntry);
    _playerPreviewPopRoute = null;
  }

  void addPlayerLaunchBackHandler(bool Function() handler) {
    _playerLaunchBackHandlers.add(handler);
  }

  void removePlayerLaunchBackHandler(bool Function() handler) {
    _playerLaunchBackHandlers.remove(handler);
  }

  /// Returns true when an in-progress Mini Player launch consumed the back.
  bool handlePlayerLaunchBack() {
    for (final handler in _playerLaunchBackHandlers) {
      if (handler()) return true;
    }
    return false;
  }

  void _captureAudioPlayerLandscapeInsets() {
    final root = navigator;
    if (root == null) return;
    final media = MediaQuery.of(root.context);
    if (media.orientation != Orientation.landscape) return;
    final box = root.context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    _audioPlayerLandscapeInsets = EdgeInsets.fromLTRB(
      rect.left,
      rect.top,
      media.size.width - rect.right,
      media.padding.bottom,
    );
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute<dynamic> && !_isCoverPreviewRoute(route)) {
      _outgoing = null;
    }
    if (route is TransitionRoute<dynamic> &&
        route.settings.name == appAudioPlayerRouteSettings.name &&
        (_navigationVisible || _playerLaunchPreviewActive)) {
      if (!_playerLaunchPreviewActive) _captureAudioPlayerLandscapeInsets();
      _audioPlayerNavigationRoute = route;
    }
    _routes.add(route);
    _refresh(
      forceNotify: route is PageRoute<dynamic> && _sheetRoutes.isNotEmpty,
    );
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute<dynamic> && !_isCoverPreviewRoute(route)) {
      if (route.settings.name == appAudioPlayerRouteSettings.name) {
        _closingAudioPlayerRoutes.add(route);
      }
      _routes.remove(route);
      _outgoing ??= route;
    }
    // Popup barriers stay registered until their closing animation completes.
    if (route is TransitionRoute<dynamic>) {
      unawaited(route.completed.whenComplete(() => _remove(route)));
    } else {
      _remove(route);
    }
    _refresh(
      forceNotify: route is PageRoute<dynamic> && _sheetRoutes.isNotEmpty,
    );
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _remove(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _outgoing = null;
    final index = oldRoute == null ? -1 : _routes.indexOf(oldRoute);
    _routes.remove(oldRoute);
    if (oldRoute != null) _forgetRoute(oldRoute);
    if (newRoute != null) {
      if (index < 0) {
        _routes.add(newRoute);
      } else {
        _routes.insert(index, newRoute);
      }
    }
    _refresh(forceNotify: _sheetRoutes.isNotEmpty);
  }

  void _remove(Route<dynamic> route) {
    _routes.remove(route);
    _forgetRoute(route);
    if (identical(_outgoing, route)) _outgoing = null;
    _refresh(
      forceNotify: route is PageRoute<dynamic> && _sheetRoutes.isNotEmpty,
    );
  }

  void _forgetRoute(Route<dynamic> route) {
    _libraryPages.remove(route);
    _fullscreenRoutes.remove(route);
    _closingAudioPlayerRoutes.remove(route);
    _fullscreenTransitions.remove(route);
    _workDetailRoutes.remove(route);
    if (identical(_audioPlayerNavigationRoute, route)) {
      _audioPlayerNavigationRoute = null;
      _audioPlayerLandscapeInsets = null;
    }
  }

  void _refresh({bool forceNotify = false}) {
    final rootPage = _outgoing ?? _lastNonPreviewPage(_routes);
    final page = rootRouteCoversTabs
        ? rootPage
        : _tabObservers[_selectedIndex].currentPage ?? rootPage;
    final libraryActions = _libraryPages[page];
    final visible =
        !_playerLaunchPreviewActive &&
        _closingAudioPlayerRoutes.isEmpty &&
        audioPlayerRoute == null &&
        page?.settings.name != appImmersiveRouteSettings.name &&
        !_fullscreenRoutes.contains(page);
    final transition = page == null ? null : _fullscreenTransitions[page];
    final lastRoute = _routes.lastOrNull;
    final rootPopup = _shellPopupRoute(lastRoute);
    final popup =
        rootPopup ??
        (rootRouteCoversTabs ? null : _tabObservers[_selectedIndex].popupRoute);
    if (_navigationVisible == visible &&
        _libraryActions == libraryActions &&
        identical(_fullscreenTransition, transition) &&
        _popupRoute == popup &&
        !forceNotify) {
      return;
    }
    _navigationVisible = visible;
    _libraryActions = libraryActions;
    _fullscreenTransition = transition;
    _popupRoute = popup;
    if (hasListeners) notifyListeners();
  }
}

class _AppTabNavigatorObserver extends NavigatorObserver {
  late AppNavigationController controller;

  final List<Route<dynamic>> _routes = [];
  PageRoute<dynamic>? _outgoing;

  PageRoute<dynamic>? get currentPage =>
      _outgoing ?? _lastNonPreviewPage(_routes);

  PageRoute<dynamic>? get sheetPage => _lastNonPreviewPage(_routes);

  ModalRoute<dynamic>? get popupRoute => _shellPopupRoute(_routes.lastOrNull);

  Iterable<ModalRoute<dynamic>> get popupRoutes =>
      _routes.whereType<ModalRoute<dynamic>>().where(_isShellPopupRoute);

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute<dynamic> && !_isCoverPreviewRoute(route)) {
      _outgoing = null;
    }
    _routes.add(route);
    controller._refresh(
      forceNotify:
          route is PageRoute<dynamic> && controller._sheetRoutes.isNotEmpty,
    );
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute<dynamic> && !_isCoverPreviewRoute(route)) {
      _routes.remove(route);
      _outgoing ??= route;
    }
    if (route is TransitionRoute<dynamic>) {
      unawaited(route.completed.whenComplete(() => _remove(route)));
    } else {
      _remove(route);
    }
    controller._refresh(
      forceNotify:
          route is PageRoute<dynamic> && controller._sheetRoutes.isNotEmpty,
    );
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _remove(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _outgoing = null;
    final index = oldRoute == null ? -1 : _routes.indexOf(oldRoute);
    _routes.remove(oldRoute);
    if (oldRoute != null) controller._forgetRoute(oldRoute);
    if (newRoute != null) {
      if (index < 0) {
        _routes.add(newRoute);
      } else {
        _routes.insert(index, newRoute);
      }
    }
    controller._refresh(forceNotify: controller._sheetRoutes.isNotEmpty);
  }

  void _remove(Route<dynamic> route) {
    _routes.remove(route);
    controller._forgetRoute(route);
    if (identical(_outgoing, route)) _outgoing = null;
    controller._refresh(
      forceNotify:
          route is PageRoute<dynamic> && controller._sheetRoutes.isNotEmpty,
    );
  }
}

class _PlayerPreviewPopEntry implements PopEntry<Object?> {
  @override
  final ValueNotifier<bool> canPopNotifier = ValueNotifier<bool>(false);

  @override
  void onPopInvoked(bool didPop) {}

  @override
  void onPopInvokedWithResult(bool didPop, Object? result) {}

  void dispose() => canPopNotifier.dispose();
}

class AppNavigationScope extends InheritedNotifier<AppNavigationController> {
  const AppNavigationScope({
    super.key,
    required AppNavigationController controller,
    required this.mediaQuery,
    required this.navigationMotion,
    required super.child,
  }) : super(notifier: controller);

  final MediaQueryData mediaQuery;
  final Animation<double> navigationMotion;

  @override
  bool updateShouldNotify(AppNavigationScope oldWidget) =>
      super.updateShouldNotify(oldWidget) ||
      mediaQuery.padding != oldWidget.mediaQuery.padding ||
      mediaQuery.viewPadding != oldWidget.mediaQuery.viewPadding ||
      navigationMotion != oldWidget.navigationMotion;

  static AppNavigationController? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<AppNavigationScope>()
      ?.notifier;

  static AppNavigationController of(BuildContext context) => maybeOf(context)!;

  static Animation<double>? navigationMotionOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<AppNavigationScope>()
      ?.navigationMotion;

  static NavigatorState navigatorOf(BuildContext context) =>
      maybeOf(context)?.navigator ?? Navigator.of(context);
}
