import 'package:flutter/widgets.dart';

enum PlayerRightPane { details, controls, lyrics, queue }

class PlayerPageState {
  PlayerPageState({required bool directQueueEntry})
    : _directQueueEntry = directQueueEntry,
      _pane = directQueueEntry
          ? PlayerRightPane.queue
          : PlayerRightPane.controls;

  final bool _directQueueEntry;
  PlayerRightPane _pane;
  PlayerRightPane? _queueReturnPane;
  final Map<PageController, int> _requestedPages = {};
  final Map<PageController, int> _dragOrigins = {};
  bool _verticalPageDragActive = false;

  PlayerRightPane get pane => _pane;
  bool get isQueueOpen => _pane == PlayerRightPane.queue;
  PlayerRightPane get _contentPane =>
      isQueueOpen ? _queueReturnPane ?? PlayerRightPane.controls : _pane;
  int get contentPage => _pageForPane(_contentPane);
  int get verticalPage => _directQueueEntry
      ? 0
      : isQueueOpen
      ? 1
      : 0;
  bool get hasRequestedPages => _requestedPages.isNotEmpty;
  bool get isVerticalPageDragActive => _verticalPageDragActive;
  Iterable<MapEntry<PageController, int>> get requestedPages =>
      _requestedPages.entries;

  bool selectContentPage(int page) {
    if (isQueueOpen) return false;
    final nextPane = _paneForPage(page);
    if (nextPane == _pane) return false;
    _pane = nextPane;
    return true;
  }

  void showLyrics() {
    _pane = PlayerRightPane.lyrics;
  }

  void captureQueueOrigin() {
    if (!isQueueOpen) _queueReturnPane = _pane;
  }

  bool openQueue() {
    if (_directQueueEntry || isQueueOpen) return false;
    captureQueueOrigin();
    _pane = PlayerRightPane.queue;
    return true;
  }

  bool restoreQueue() {
    if (_directQueueEntry || !isQueueOpen) return false;
    _pane = _queueReturnPane ?? PlayerRightPane.controls;
    _queueReturnPane = null;
    return true;
  }

  bool hasDragOrigin(PageController controller) =>
      _dragOrigins.containsKey(controller);

  bool isQueueReturningToLyrics(PageController verticalController) =>
      _dragOrigins[verticalController] == 0 &&
      (_queueReturnPane ?? _pane) == PlayerRightPane.lyrics;

  void requestPage(PageController controller, int page) {
    _requestedPages[controller] = page;
  }

  void clearRequestedPage(PageController controller, int page) {
    if (_requestedPages[controller] == page) {
      _requestedPages.remove(controller);
    }
  }

  void clearRequestedPages() {
    _requestedPages.clear();
  }

  void beginPageDrag(
    PageController controller, {
    required bool vertical,
    double? previousPage,
  }) {
    _dragOrigins[controller] = _nearestPage(
      previousPage ?? _renderedPage(controller),
      vertical ? verticalPage : contentPage,
    );
    _requestedPages.remove(controller);
    if (vertical) _verticalPageDragActive = true;
  }

  void endPageDrag(PageController controller, {required bool vertical}) {
    _dragOrigins.remove(controller);
    if (!vertical) return;
    _verticalPageDragActive = false;
    if (!_directQueueEntry &&
        !isQueueOpen &&
        (controller.page ?? 0) < 0.5 &&
        _requestedPages[controller] != 1) {
      _queueReturnPane = null;
    }
  }

  void prepareResize({
    required PageController contentController,
    required PageController verticalController,
  }) {
    if (_directQueueEntry) {
      _pane = PlayerRightPane.queue;
    } else {
      final queueSelected =
          _pageAfterResize(verticalController, verticalPage) == 1;
      selectContentPage(_pageAfterResize(contentController, contentPage));
      if (queueSelected) {
        openQueue();
      } else {
        restoreQueue();
      }
    }

    _dragOrigins.clear();
    _requestedPages.clear();
    _verticalPageDragActive = false;
  }

  int _pageAfterResize(PageController controller, int fallback) {
    if (_requestedPages[controller] case final requested?) return requested;
    final page = _renderedPage(controller);
    if (page == null) return fallback;
    return _nearestPage(page, _dragOrigins[controller] ?? fallback);
  }

  int _nearestPage(double? page, int fallback) {
    if (page == null) return fallback;
    final floorPage = page.floor();
    final fraction = page - floorPage;
    if ((fraction - 0.5).abs() <= 0.0001) return fallback;
    return fraction < 0.5 ? floorPage : floorPage + 1;
  }

  double? _renderedPage(PageController controller) {
    if (!controller.hasClients || controller.positions.length != 1) return null;
    return controller.page;
  }

  int _pageForPane(PlayerRightPane pane) => switch (pane) {
    PlayerRightPane.details => 0,
    PlayerRightPane.controls => 1,
    PlayerRightPane.lyrics => 2,
    PlayerRightPane.queue => 1,
  };

  PlayerRightPane _paneForPage(int page) => switch (page) {
    0 => PlayerRightPane.details,
    2 => PlayerRightPane.lyrics,
    _ => PlayerRightPane.controls,
  };
}
