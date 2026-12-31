import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior, kTouchSlop;
import 'package:flutter/material.dart';

import '../utils/system_ui_style.dart';
import 'app_navigation_scope.dart';
import 'settings_section.dart';

class LibraryPageScaffold extends StatefulWidget {
  const LibraryPageScaffold({
    super.key,
    required this.title,
    required this.searchHint,
    required this.onSearch,
    required this.body,
    required this.drawerChildren,
    this.deferDrawerActions = false,
    this.drawerFooter,
    this.floatingActionButton,
    this.topNotice,
    this.bottomNavigationBar,
  });

  final String title;
  final String searchHint;
  final VoidCallback? onSearch;
  final Widget body;
  final List<Widget> drawerChildren;
  final bool deferDrawerActions;
  final Widget? drawerFooter;
  final Widget? floatingActionButton;
  final Widget? topNotice;
  final Widget? bottomNavigationBar;

  @override
  State<LibraryPageScaffold> createState() => _LibraryPageScaffoldState();
}

class _LibraryPageScaffoldState extends State<LibraryPageScaffold> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final GlobalKey<_LibraryDrawerLifecycleState> _drawerLifecycleKey =
      GlobalKey<_LibraryDrawerLifecycleState>();
  AppNavigationController? _rail;
  ModalRoute<dynamic>? _route;
  VoidCallback? _pendingDrawerAction;
  double _drawerDragDistance = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final rail = MediaQuery.orientationOf(context) == Orientation.landscape
        ? AppNavigationScope.maybeOf(context)
        : null;
    final route = ModalRoute.of(context);
    if (rail != _rail || route != _route) {
      _rail?.setLibraryActions(_route!, null);
      _rail = rail;
      _route = route;
    }
  }

  @override
  void dispose() {
    _rail?.setLibraryActions(_route!, null);
    super.dispose();
  }

  @override
  void didUpdateWidget(LibraryPageScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.deferDrawerActions && !widget.deferDrawerActions) {
      _pendingDrawerAction = null;
    }
  }

  void _toggleDrawer() {
    final scaffold = _scaffoldKey.currentState!;
    if (scaffold.isDrawerOpen) {
      scaffold.closeDrawer();
    } else {
      scaffold.openDrawer();
    }
  }

  void _searchFromRail() {
    if (_rail?.libraryActions?.toggleDrawer != _toggleDrawer) return;
    if (_drawerLifecycleKey.currentState != null) {
      _pendingDrawerAction = _searchFromRail;
      _scaffoldKey.currentState!.closeDrawer();
      return;
    }
    widget.onSearch?.call();
  }

  void _onDrawerChanged(bool isOpened) {
    if (isOpened) _pendingDrawerAction = null;
    if (_rail != null) setState(() {});
  }

  void _deferDrawerAction(BuildContext context, VoidCallback action) {
    _pendingDrawerAction = action;
    Scaffold.of(context).closeDrawer();
  }

  void _onDrawerChildDisposed() {
    // Material unmounts Drawer.child when the close animation is dismissed.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _drawerLifecycleKey.currentState != null) return;
      final action = _pendingDrawerAction;
      _pendingDrawerAction = null;
      if (action == null || _route?.isCurrent != true) return;
      action();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final width = MediaQuery.sizeOf(context).width;
    _rail?.setLibraryActions(_route!, (
      toggleDrawer: _toggleDrawer,
      drawerOpen: _scaffoldKey.currentState?.isDrawerOpen ?? false,
      search: widget.onSearch == null ? null : _searchFromRail,
      searchHint: widget.searchHint,
    ));
    return AnnotatedRegion(
      value: transparentSystemBarsForBrightness(theme.brightness),
      child: Scaffold(
        key: _scaffoldKey,
        onDrawerChanged: _onDrawerChanged,
        drawer: Drawer(
          key: const ValueKey('library-drawer'),
          backgroundColor: theme.scaffoldBackgroundColor,
          width: math.min(200, width - 48),
          child: _LibraryDrawerLifecycle(
            key: _drawerLifecycleKey,
            onDisposed: _onDrawerChildDisposed,
            child: _drawerContent(),
          ),
        ),
        floatingActionButton: widget.floatingActionButton,
        bottomNavigationBar: widget.bottomNavigationBar,
        body: Column(
          children: [
            if (_rail != null)
              SizedBox(height: MediaQuery.paddingOf(context).top)
            else
              SafeArea(
                bottom: false,
                child: Padding(
                  key: const ValueKey('library-page-header'),
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                  child: Row(
                    children: [
                      Builder(
                        builder: (context) => Tooltip(
                          message: MaterialLocalizations.of(
                            context,
                          ).openAppDrawerTooltip,
                          child: FilledButton.icon(
                            key: const ValueKey('library-menu-button'),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 48),
                              padding: const EdgeInsets.all(12),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              textStyle: theme.textTheme.titleSmall,
                              foregroundColor: theme.colorScheme.onSurface,
                              backgroundColor:
                                  theme.colorScheme.surfaceContainerHighest,
                              side: BorderSide.none,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(28),
                              ),
                            ),
                            icon: const Icon(Icons.menu, size: 20),
                            label: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: math.min(110, width * .25),
                              ),
                              child: Text(
                                widget.title,
                                key: const ValueKey('library-page-title'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            onPressed: () => Scaffold.of(context).openDrawer(),
                          ),
                        ),
                      ),
                      if (widget.onSearch != null) const SizedBox(width: 8),
                      if (widget.onSearch != null)
                        Expanded(
                          child: Semantics(
                            button: true,
                            child: Material(
                              color: theme.colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(28),
                              child: InkWell(
                                key: const ValueKey('library-page-search'),
                                onTap: widget.onSearch,
                                borderRadius: BorderRadius.circular(28),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 14,
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.search, size: 20),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          widget.searchHint,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodyMedium
                                              ?.copyWith(
                                                color: theme
                                                    .colorScheme
                                                    .onSurfaceVariant,
                                              ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            if (widget.topNotice != null) widget.topNotice!,
            Expanded(
              child: Builder(
                builder: (context) => GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  dragStartBehavior: DragStartBehavior.down,
                  onHorizontalDragStart: (_) => _drawerDragDistance = 0,
                  onHorizontalDragUpdate: (details) =>
                      _drawerDragDistance += details.primaryDelta ?? 0,
                  onHorizontalDragEnd: (_) {
                    if (_drawerDragDistance > kTouchSlop) {
                      Scaffold.of(context).openDrawer();
                    }
                  },
                  child: MediaQuery.removePadding(
                    context: context,
                    removeTop: true,
                    child: widget.body,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _drawerContent() => SafeArea(
    child: ListView(
      key: const PageStorageKey('library-drawer-scroll'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      children: [
        ...widget.drawerChildren,
        if (widget.drawerFooter != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: widget.drawerFooter!,
          ),
      ],
    ),
  );
}

class _LibraryDrawerLifecycle extends StatefulWidget {
  const _LibraryDrawerLifecycle({
    super.key,
    required this.onDisposed,
    required this.child,
  });

  final VoidCallback onDisposed;
  final Widget child;

  @override
  State<_LibraryDrawerLifecycle> createState() =>
      _LibraryDrawerLifecycleState();
}

class _LibraryDrawerLifecycleState extends State<_LibraryDrawerLifecycle> {
  @override
  void dispose() {
    widget.onDisposed();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class LibraryDrawerSection extends StatelessWidget {
  const LibraryDrawerSection({
    super.key,
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: SettingsSectionCard(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              title,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontSize: 12,
                height: 16 / 12,
                fontWeight: FontWeight.normal,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SettingsDivider(indent: 12, endIndent: 12),
          ...children,
        ],
      ),
    ),
  );
}

class LibraryDrawerTile extends StatelessWidget {
  const LibraryDrawerTile({
    super.key,
    required this.icon,
    required this.title,
    this.selected = false,
    this.subtitle,
    this.trailing,
    this.closeOnTap = true,
    this.onTap,
    this.children = const [],
  });

  final IconData icon;
  final String title;
  final bool selected;
  final Widget? subtitle;
  final Widget? trailing;
  final bool closeOnTap;
  final VoidCallback? onTap;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final tile = ListTile(
      dense: true,
      minTileHeight: 48,
      minLeadingWidth: 20,
      horizontalTitleGap: 12,
      minVerticalPadding: 4,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      leading: Icon(icon, size: 20),
      title: Text(
        title,
        style: TextStyle(
          fontSize: 16,
          fontWeight: selected ? FontWeight.bold : null,
        ),
      ),
      subtitle: subtitle,
      leadingAndTrailingTextStyle: Theme.of(context).textTheme.bodyMedium,
      selected: selected,
      selectedColor: Theme.of(context).colorScheme.primary,
      selectedTileColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      trailing: trailing,
      onTap: onTap == null
          ? null
          : () {
              final scaffold = context
                  .findAncestorStateOfType<_LibraryPageScaffoldState>();
              if (closeOnTap &&
                  scaffold != null &&
                  scaffold.widget.deferDrawerActions) {
                scaffold._deferDrawerAction(context, onTap!);
              } else {
                if (closeOnTap) Navigator.of(context).pop();
                onTap!();
              }
            },
    );
    if (children.isEmpty) return tile;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        tile,
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ],
    );
  }
}
