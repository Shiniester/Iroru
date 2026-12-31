import 'package:iroru/src/comics/comic_downloads.dart';
import 'package:iroru/src/utils/theme.dart';
import 'package:iroru/src/comics/ui/comic_widgets.dart';
import 'package:iroru/src/widgets/app_bottom_dock.dart';
import 'package:iroru/src/widgets/app_navigation_scope.dart';
import 'package:iroru/src/widgets/app_navigation_shell.dart';
import 'package:iroru/src/widgets/library_content_transition.dart';
import 'package:iroru/src/widgets/library_page_scaffold.dart';
import 'package:iroru/src/widgets/metadata_search_chip.dart';
import 'package:iroru/src/widgets/media_source_menu.dart';
import 'package:iroru/src/widgets/sliver_tab_page_view.dart';
import 'package:iroru/src/widgets/search_condition_chip.dart';
import 'package:iroru/src/widgets/search_history_section.dart';
import 'package:iroru/src/widgets/work_detail/work_cover_frame.dart';
import 'package:iroru/src/widgets/work_detail/work_detail_responsive_layout.dart';
import 'package:iroru/src/widgets/work_detail/work_title_header.dart';
import 'package:iroru/src/services/log_service.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:image/image.dart' as img;
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:iroru/src/models/audio_track.dart';
import 'package:iroru/src/services/audio_player_service.dart';
import 'package:iroru/src/providers/lyric_provider.dart';
import 'package:iroru/src/screens/audio_player_screen.dart';
import 'package:iroru/src/widgets/mini_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iroru/l10n/app_localizations.dart';
import 'package:iroru/src/services/storage_service.dart';
import 'package:iroru/src/providers/audio_provider.dart';
import 'package:iroru/src/providers/settings_provider.dart'
    show pageSizeProvider, privacyModeSettingsProvider;
import 'package:iroru/src/providers/works_provider.dart'
    show LayoutType, WorksNotifier, worksProvider;
import 'package:iroru/src/screens/main_screen.dart';
import 'package:iroru/src/services/kikoeru_api_service.dart';
import 'package:iroru/src/providers/download_provider.dart';
import 'package:iroru/src/models/download_task_change.dart';
import 'package:iroru/src/comics/comic_models.dart';
import 'package:iroru/src/comics/comic_source.dart';
import 'package:iroru/src/comics/comic_http.dart';
import 'package:iroru/src/comics/sources/pica_source.dart';
import 'package:iroru/src/comics/comic_library.dart';
import 'package:iroru/src/comics/comic_providers.dart';
import 'package:iroru/src/providers/unified_search_history_provider.dart';
import 'package:iroru/src/comics/eh_tag_translations.dart';
import 'package:iroru/src/comics/ui/comic_screen.dart';
import 'package:iroru/src/comics/ui/comic_settings_screen.dart';
import 'package:iroru/src/comics/ui/comic_download_screen.dart';
import 'package:iroru/src/comics/ui/comic_detail_screen.dart';
import 'package:iroru/src/comics/ui/comic_reader_screen.dart';
import 'package:iroru/src/comics/ui/comic_page_preview.dart';
import 'package:iroru/src/comics/ui/comic_chapter_thumbnails.dart';
import 'package:iroru/src/comics/ui/comic_search_screen.dart';
import 'package:iroru/src/widgets/pagination_bar.dart';
import 'package:iroru/src/widgets/local_history_card.dart';
import 'package:iroru/src/widgets/settings_option_dialog.dart';
import 'package:iroru/src/widgets/work_image_reader.dart';
import 'package:iroru/src/widgets/cover_preview_dialog.dart';
import 'package:iroru/src/utils/local_file_url.dart';
import 'package:iroru/src/utils/chinese_script_converter.dart';

Finder comicSourceFavoriteButton() => find.byWidgetPredicate(
  (widget) =>
      widget is Tooltip &&
      (widget.message == 'Online favorites' ||
          widget.message == 'Add to online favorites' ||
          widget.message == 'Remove from online favorites'),
);

Finder readerPageValue(String value) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.value == value,
);

Finder comicAdvancedFilterButton(WidgetTester tester) => find.byTooltip(
  S.of(tester.element(find.byType(ComicSearchScreen))).advancedFilter,
);

const _comic = Comic(
  source: 'fixture',
  id: 'book',
  title: 'Fixture book',
  cover: 'fixture-cover',
  tags: ['Fixture tag'],
  chapters: [
    ComicChapter('one', 'Chapter 1'),
    ComicChapter('two', 'Chapter 2'),
  ],
);

Comic _withComicAuthors(Comic comic, List<String> authors) => Comic.fromJson({
  ...comic.toJson(),
  'extra': {...comic.extra, 'authors': authors},
});

class _Source extends ComicSource {
  _Source([this.sourceKey = 'fixture']) : super(ComicHttp(sourceKey));
  final String sourceKey;
  bool loggedIn = false, favoriteFails = false, remoteFavorites = true;
  bool favoritesFail = false;
  bool commentsEnabled = false;
  int commentReads = 0;
  Object? commentsError;
  Completer<List<ComicComment>>? commentGate;
  List<ComicComment> commentsResult = const [
    ComicComment('Reader', 'Existing comment'),
  ];
  final pageRequests = <String>[];
  final searchQueries = <String>[];
  final favoriteValues = <bool>[];
  final favoriteComics = <Comic>[];
  int searches = 0, favoriteWrites = 0, favoriteReads = 0;
  int detailRequests = 0, chapterRequests = 0;
  final searchGates = <int, Completer<ComicResult>>{};
  Completer<Comic>? detailGate;
  Completer<List<ComicChapter>>? chapterGate;
  Comic? detailResult;
  List<Comic>? searchResult;
  Object? searchError;
  List<Comic>? favoritesResponse;
  Completer<void>? favoriteGate;
  bool detailFails = false, chaptersFail = false;
  @override
  bool get isLoggedIn => loggedIn;
  @override
  bool get hasRemoteFavorites => remoteFavorites;
  @override
  bool get hasComments => commentsEnabled;
  @override
  Future<List<ComicComment>> comments(Comic comic) async {
    commentReads++;
    if (commentsError != null) throw commentsError!;
    if (commentGate != null) return commentGate!.future;
    return commentsResult;
  }

  @override
  Future<void> setFavorite(Comic comic, bool value) async {
    favoriteWrites++;
    favoriteValues.add(value);
    favoriteComics.add(comic);
    final gate = favoriteGate;
    if (gate != null) await gate.future;
    if (favoriteFails) throw const ComicSourceException('favorite rejected');
  }

  bool fail = false;
  String? failedChapter;
  @override
  String get key => sourceKey;
  @override
  String get name => sourceKey == 'fixture' ? 'Fixture' : 'Other';
  @override
  String get website => 'https://fixture.invalid';
  @override
  Future<ComicResult> search(
    String query, {
    String? cursor,
    String? sort,
  }) async {
    searches++;
    searchQueries.add(query);
    if (searchError != null) throw searchError!;
    if (fail) throw const ComicSourceException('fixture error');
    final gate = searchGates.remove(searches);
    if (gate != null) return gate.future;
    return ComicResult(
      searchResult ??
          [
            key == 'fixture'
                ? _comic
                : Comic(source: key, id: 'book', title: 'Other book'),
          ],
    );
  }

  @override
  Future<List<ComicCategory>> categories() async => const [
    ComicCategory('fixture-category', 'Fixture category'),
  ];
  @override
  Future<ComicResult> favorites({String? cursor}) async {
    favoriteReads++;
    if (favoritesFail) {
      throw const ComicSourceException('favorites unavailable');
    }
    if (!hasRemoteFavorites) return super.favorites(cursor: cursor);
    return ComicResult(
      favoritesResponse ??
          [Comic(source: key, id: 'favorite', title: 'Online favorite')],
    );
  }

  @override
  Future<Comic> details(String id) async {
    detailRequests++;
    if (detailFails) throw const ComicSourceException('detail unavailable');
    return detailGate?.future ?? detailResult ?? _comic;
  }

  @override
  Future<List<ComicChapter>> chapters(Comic comic) async {
    chapterRequests++;
    if (chaptersFail) throw const ComicSourceException('chapters unavailable');
    return chapterGate?.future ?? comic.chapters;
  }

  @override
  Future<List<ComicPage>> pages(Comic comic, ComicChapter chapter) async {
    pageRequests.add(chapter.id);
    if (chapter.id == failedChapter) {
      throw const ComicSourceException('Chapter unavailable');
    }
    return List.generate(8, (i) => ComicPage('page-$i'));
  }
}

class _SortedSource extends _Source {
  _SortedSource([super.sourceKey]);

  final sortRequests = <String?>[];

  @override
  List<String> get searchSorts => const ['dd', 'da'];

  @override
  Future<ComicResult> search(String query, {String? cursor, String? sort}) {
    sortRequests.add(sort);
    return super.search(query, cursor: cursor, sort: sort);
  }
}

class _NamedSource extends _Source {
  _NamedSource(super.sourceKey, this.sourceName);

  final String sourceName;

  @override
  String get name => sourceName;
}

class _DistinctChapterPageSource extends _Source {
  final pageGates = <String, Completer<List<ComicPage>>>{};

  @override
  Future<List<ComicPage>> pages(Comic comic, ComicChapter chapter) async {
    pageRequests.add(chapter.id);
    return pageGates[chapter.id]?.future ??
        List.generate(8, (i) => ComicPage('${chapter.id}/page-$i'));
  }
}

class _ThreePageChapterSource extends _Source {
  @override
  Future<List<ComicPage>> pages(Comic comic, ComicChapter chapter) async {
    if (chapter.id == 'one') {
      return List.generate(3, (i) => ComicPage('page-$i'));
    }
    return super.pages(comic, chapter);
  }
}

class _PaginatedSource extends _Source {
  _PaginatedSource(this.firstPage, this.secondPage);

  final List<Comic> firstPage;
  final List<Comic> secondPage;
  final cursors = <String?>[];
  Completer<ComicResult>? secondPageGate;

  @override
  Future<ComicResult> explore({String? cursor}) async {
    cursors.add(cursor);
    if (cursor == null) return ComicResult(firstPage, next: 'second-page');
    return secondPageGate?.future ?? ComicResult(secondPage);
  }
}

class _IdleWorks extends WorksNotifier {
  _IdleWorks(Ref ref) : super(KikoeruApiService(), ref);

  @override
  Future<void> loadWorks({
    bool refresh = false,
    int? targetPage,
    bool append = false,
    bool supersede = false,
  }) async {}
}

class _PaginatedSearchSource extends _Source {
  _PaginatedSearchSource(this.firstPage, this.secondPage);

  final List<Comic> firstPage;
  final List<Comic> secondPage;
  final cursors = <String?>[];
  Completer<ComicResult>? secondPageGate;

  @override
  Future<ComicResult> search(
    String query, {
    String? cursor,
    String? sort,
  }) async {
    searches++;
    cursors.add(cursor);
    if (cursor != null && secondPageGate != null) return secondPageGate!.future;
    return cursor == null
        ? ComicResult(firstPage, next: 'search-next')
        : ComicResult(secondPage);
  }
}

class _BatchSource extends _Source {
  @override
  Future<ComicResult> search(
    String query, {
    String? cursor,
    String? sort,
  }) async {
    searches++;
    return ComicResult(
      List.generate(
        12,
        (index) => Comic(
          source: key,
          id: 'batch-$index',
          title: 'Batch $index',
          cover: 'batch-cover-$index',
        ),
      ),
    );
  }
}

class _Library extends ComicLibrary {
  final List<Map<String, dynamic>> savedTasks = [];
  Comic? lastFavorite;
  final favoriteKeys = <String>{};
  List<Comic> favoritesResult = const [];
  @override
  Future<void> saveTask(String id, Map<String, dynamic> task) async {}
  @override
  Future<void> deleteTask(String id) async {}

  ComicProgress? last;
  List<ComicProgress>? historyResult;
  Completer<ComicProgress?>? progressGate;
  int favoriteWrites = 0;
  bool favoriteFails = false;
  Completer<bool>? favoriteReadGate;
  int favoriteReads = 0, historyReads = 0;
  VoidCallback? onHistoryRead;
  @override
  Future<void> favorite(
    Comic comic,
    bool value, {
    Iterable<Comic> sources = const [],
  }) async {
    favoriteWrites++;
    if (favoriteFails) throw StateError('local favorite unavailable');
    lastFavorite = comic;
    if (value) {
      favoriteKeys.add(comic.key);
    } else {
      favoriteKeys.remove(comic.key);
    }
  }

  @override
  Future<bool> isFavorite(Comic comic) async =>
      favoriteReadGate?.future ?? favoriteKeys.contains(comic.key);

  @override
  Future<bool> rememberFavoriteSource(Comic favorite, Comic match) =>
      isFavorite(favorite);

  @override
  Future<List<Map<String, dynamic>>> loadTasks() async => savedTasks;
  @override
  Future<List<Comic>> favorites() async {
    favoriteReads++;
    return favoritesResult;
  }

  @override
  Future<List<ComicProgress>> history() async {
    historyReads++;
    onHistoryRead?.call();
    return historyResult ?? (last == null ? [] : [last!]);
  }

  @override
  Future<ComicProgress?> progress(Comic comic) async =>
      progressGate == null ? last : progressGate!.future;
  @override
  Future<void> saveProgress(
    Comic comic,
    String chapter,
    int page, {
    int? pageCount,
    DateTime? readAt,
  }) async {
    last = ComicProgress(
      comic,
      chapter,
      page,
      readAt ?? DateTime.now(),
      pageCount: pageCount,
    );
  }
}

class _QueuedHistoryLibrary extends _Library {
  final historyResponses = <Future<List<ComicProgress>>>[];

  @override
  Future<List<ComicProgress>> history() {
    historyReads++;
    if (historyResponses.isNotEmpty) return historyResponses.removeAt(0);
    return Future.value(historyResult ?? (last == null ? const [] : [last!]));
  }

  void refresh() => notifyListeners();
}

class _NotifyingLibrary extends _Library {
  @override
  Future<void> saveProgress(
    Comic comic,
    String chapter,
    int page, {
    int? pageCount,
    DateTime? readAt,
  }) async {
    await super.saveProgress(
      comic,
      chapter,
      page,
      pageCount: pageCount,
      readAt: readAt,
    );
    notifyListeners();
  }

  @override
  Future<void> removeHistory(Comic comic) async {
    last = null;
    notifyListeners();
  }
}

class _FavoriteNotifyingLibrary extends _Library {
  @override
  Future<void> favorite(
    Comic comic,
    bool value, {
    Iterable<Comic> sources = const [],
  }) async {
    await super.favorite(comic, value, sources: sources);
    notifyListeners();
  }
}

class _TitleFavoriteLibrary extends _FavoriteNotifyingLibrary {
  final favoriteTitles = <String>{};
  final knownSources = <String, Comic>{};
  final progressByKey = <String, ComicProgress>{};
  final _titleByKey = <String, String>{};
  List<Comic> lastFavoriteSources = const [];
  int rememberedSources = 0;

  String _favoriteIdentity(Comic comic) => comic.favoriteAuthorKey == null
      ? comic.favoriteTitle ?? comic.key
      : comic.localFavoriteId;

  bool _acceptsAuthors(Comic comic, String identity) => knownSources.values
      .where(
        (known) =>
            known.favoriteAuthorKey != null &&
            (_titleByKey[known.key] ?? _favoriteIdentity(known)) == identity,
      )
      .every(comic.hasCompatibleAuthors);

  String _identity(Comic comic) {
    final known = knownSources[comic.key];
    if (known != null && !comic.hasCompatibleAuthors(known)) {
      return _favoriteIdentity(comic);
    }
    final identity =
        _titleByKey[comic.key] ?? _favoriteIdentity(known ?? comic);
    return _acceptsAuthors(comic, identity)
        ? identity
        : _favoriteIdentity(comic);
  }

  String _savedIdentity(Comic comic) {
    final exact = _identity(comic);
    if (favoriteTitles.contains(exact)) return exact;
    final known = knownSources.values
        .where(
          (known) =>
              comic.matchesFavorite(known) &&
              _acceptsAuthors(comic, _identity(known)) &&
              favoriteTitles.contains(_identity(known)),
        )
        .firstOrNull;
    return known == null ? exact : _identity(known);
  }

  @override
  Future<bool> isFavorite(Comic comic) async =>
      favoriteTitles.contains(_savedIdentity(comic));

  @override
  Future<Comic> withFavoriteAuthors(Comic comic) async {
    final identity = _savedIdentity(comic);
    return comic.withSourceAuthors(
      knownSources.values.where((page) => _identity(page) == identity),
    );
  }

  @override
  Future<void> favorite(
    Comic comic,
    bool value, {
    Iterable<Comic> sources = const [],
  }) async {
    favoriteWrites++;
    lastFavorite = comic;
    lastFavoriteSources = sources.toList();
    final lookup = comic.withSourceAuthors(sources);
    final identity = _savedIdentity(lookup);
    if (value) {
      favoriteTitles.add(identity);
      for (final page in [
        ...sources.where(lookup.hasCompatibleAuthors),
        comic,
      ]) {
        knownSources[page.key] = page;
        _titleByKey[page.key] = identity;
      }
    } else {
      favoriteTitles.remove(identity);
      knownSources.removeWhere((key, page) => _identity(page) == identity);
      _titleByKey.removeWhere((_, title) => title == identity);
    }
    notifyListeners();
  }

  @override
  Future<Comic?> favoriteSource(Comic comic, String sourceKey) async {
    return knownSources.values
        .where(
          (known) =>
              known.source == sourceKey &&
              known.hasCompatibleAuthors(comic) &&
              _identity(known) == _savedIdentity(comic),
        )
        .firstOrNull;
  }

  @override
  Future<bool> rememberFavoriteSource(Comic favorite, Comic match) async {
    rememberedSources++;
    if (!favorite.hasCompatibleAuthors(match)) return false;
    if (!await isFavorite(favorite)) return false;
    final identity = _savedIdentity(favorite);
    knownSources[match.key] = match;
    _titleByKey[match.key] = identity;
    return true;
  }

  @override
  Future<ComicProgress?> progress(Comic comic) async =>
      progressByKey[comic.key];
}

class _RecordingComicDownloads extends ComicDownloads {
  _RecordingComicDownloads(_Library library, _Source source)
    : super(library, (_) => source);
  final enqueued = <List<ComicChapter>>[];
  bool fail = false;

  @override
  Future<void> enqueue(Comic comic, List<ComicChapter> chapters) async {
    if (fail) throw StateError('queue unavailable');
    enqueued.add(chapters);
  }
}

class _PreviewDownloads extends ComicDownloads {
  _PreviewDownloads(_Library library, _Source source, this.pages)
    : super(library, (_) => source);
  final List<ComicPage> pages;

  @override
  Future<List<ComicPage>?> offlinePages(
    Comic comic,
    ComicChapter chapter,
  ) async => pages;
}

final _png = Uint8List.fromList(
  img.encodePng(img.Image(width: 100, height: 160)),
);
final _widePng = Uint8List.fromList(
  img.encodePng(img.Image(width: 180, height: 100)),
);
final _tallPng = Uint8List.fromList(
  img.encodePng(img.Image(width: 100, height: 220)),
);
final _highResolutionPng = Uint8List.fromList(
  img.encodePng(img.Image(width: 1800, height: 1000)),
);

void expectVisibleComicCoverRatio(WidgetTester tester, double ratio) {
  final images = find.descendant(
    of: find.byType(ComicImage),
    matching: find.byType(Image),
  );
  expect(images, findsWidgets);
  for (var i = 0; i < images.evaluate().length; i++) {
    final rect = tester.getRect(images.at(i));
    expect(rect.width / rect.height, closeTo(ratio, 0.001));
  }
}

Future<void> pumpFrames(WidgetTester tester, {int frames = 20}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void expectComicCardHidden(WidgetTester tester) {
  final visibility = find.ancestor(
    of: find.byType(Card, skipOffstage: false),
    matching: find.byType(Visibility, skipOffstage: false),
    matchRoot: true,
  );
  expect(visibility, findsOneWidget);
  expect(tester.widget<Visibility>(visibility).visible, isFalse);
}

Finder comicCardForTitle(String title, {bool skipOffstage = true}) =>
    find.ancestor(
      of: find.text(title, skipOffstage: skipOffstage),
      matching: find.byType(Card, skipOffstage: skipOffstage),
    );

void expectComicTitleHidden(WidgetTester tester, String title) {
  final card = comicCardForTitle(title, skipOffstage: false);
  expect(card, findsOneWidget);
  final visibility = find.ancestor(
    of: card,
    matching: find.byType(Visibility, skipOffstage: false),
  );
  expect(tester.widget<Visibility>(visibility).visible, isFalse);
}

void expectComicCardReady(WidgetTester tester, String title) {
  final card = comicCardForTitle(title);
  expect(card, findsOneWidget);
  final visibility = find.ancestor(of: card, matching: find.byType(Visibility));
  expect(
    tester.widget<Visibility>(visibility).visible,
    isTrue,
    reason: '$title remains hidden after its image was prepared.',
  );
  expect(find.text(title).hitTestable(), findsOneWidget);
  final rawImages = find.descendant(of: card, matching: find.byType(RawImage));
  expect(rawImages, findsOneWidget);
  expect(tester.widget<RawImage>(rawImages).image, isNotNull);
}

void expectComicCardDecodedWhileOffstage(WidgetTester tester, String title) {
  final card = comicCardForTitle(title, skipOffstage: false);
  expect(card, findsOneWidget);
  final visibility = find.ancestor(
    of: card,
    matching: find.byType(Visibility, skipOffstage: false),
  );
  expect(tester.widget<Visibility>(visibility).visible, isTrue);
  final rawImages = find.descendant(
    of: card,
    matching: find.byType(RawImage, skipOffstage: false),
  );
  expect(rawImages, findsOneWidget);
  expect(tester.widget<RawImage>(rawImages).image, isNotNull);
}

Finder memoryImageForBytes(Uint8List bytes, {bool skipOffstage = true}) =>
    find.byWidgetPredicate((widget) {
      bool usesBytes(ImageProvider provider) {
        if (provider is MemoryImage) return identical(provider.bytes, bytes);
        if (provider is ResizeImage) return usesBytes(provider.imageProvider);
        return false;
      }

      return widget is Image && usesBytes(widget.image);
    }, skipOffstage: skipOffstage);

Future<void> waitForCoverBytes(WidgetTester tester, Uint8List bytes) async {
  final image = memoryImageForBytes(bytes, skipOffstage: false);
  for (var frame = 0; frame < 24 && image.evaluate().isEmpty; frame++) {
    await tester.pump(const Duration(milliseconds: 16));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  expect(image, findsOneWidget);
  await waitForDecodedImage(tester, image);
  await pumpFrames(tester, frames: 3);
}

Future<void> waitForComicCardImage(WidgetTester tester, String title) async {
  final image = find.descendant(
    of: comicCardForTitle(title),
    matching: find.byType(Image),
  );
  for (var frame = 0; frame < 24 && image.evaluate().isEmpty; frame++) {
    await tester.pump(const Duration(milliseconds: 16));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  expect(image, findsOneWidget);
  await waitForDecodedImage(tester, image);
  await pumpFrames(tester, frames: 3);
}

Future<void> waitForFinder(WidgetTester tester, Finder finder) async {
  for (var frame = 0; frame < 80 && finder.evaluate().isEmpty; frame++) {
    await tester.pump(const Duration(milliseconds: 16));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  expect(finder, findsOneWidget);
}

void expectComicCoversAttached() {
  expect(find.byType(WorkCoverClip), findsWidgets);
  expect(
    find.byKey(const ValueKey('player-cover-preview-flight-frame')),
    findsNothing,
  );
}

Future<Size> waitForDecodedImage(WidgetTester tester, Finder finder) async {
  final size = await tester.runAsync(() async {
    final imageWidget = tester.widget<Image>(finder);
    final stream = imageWidget.image.resolve(
      createLocalImageConfiguration(tester.element(finder)),
    );
    final decoded = Completer<Size>();
    final listener = ImageStreamListener((imageInfo, _) {
      if (!decoded.isCompleted) {
        decoded.complete(
          Size(
            imageInfo.image.width.toDouble(),
            imageInfo.image.height.toDouble(),
          ),
        );
      }
    });
    stream.addListener(listener);
    try {
      return await decoded.future.timeout(const Duration(seconds: 5));
    } finally {
      stream.removeListener(listener);
    }
  });
  await tester.pump();
  return size!;
}

Future<void> expectComicCoverDecodeMatchesDisplay(
  WidgetTester tester,
  Finder cover,
  int sourceWidth,
) async {
  final imageFinder = find.descendant(of: cover, matching: find.byType(Image));
  expect(imageFinder, findsOneWidget);
  final provider = tester.widget<Image>(imageFinder).image;
  expect(provider, isA<ResizeImage>());
  final resized = provider as ResizeImage;
  final targetWidth = math.min(
    (tester.getSize(cover).width * tester.view.devicePixelRatio).ceil(),
    sourceWidth,
  );
  expect(resized.width, targetWidth);

  final decodedSize = await waitForDecodedImage(tester, imageFinder);
  expect(decodedSize.width, targetWidth.toDouble());
  expect(
    decodedSize.width,
    lessThanOrEqualTo(
      (tester.getSize(cover).width * tester.view.devicePixelRatio)
          .ceil()
          .toDouble(),
    ),
  );
  expect(decodedSize.width, lessThanOrEqualTo(sourceWidth.toDouble()));

  final cacheKey = await provider.obtainKey(ImageConfiguration.empty);
  expect(
    PaintingBinding.instance.imageCache.statusForKey(cacheKey).keepAlive,
    isTrue,
    reason:
        'The resize provider key must identify the decoded cover cache entry.',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    // Keep the cached dictionary future outside widget tests' fake clocks.
    await convertChineseScript('', toTraditional: true);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'comic_grid': false,
      'comic_selected_source': 'fixture',
      'comic_chapter_thumbnails': false,
    });
    await StorageService.initCritical(
      preferences: await SharedPreferences.getInstance(),
    );
  });
  Future<ProviderContainer> pump(
    WidgetTester tester,
    Widget child,
    _Library library,
    _Source source, {
    _Source? other,
    AudioTrack? track,
    Future<Uint8List> Function(ComicPage)? loadImage,
    bool settle = true,
    bool reduceMotion = false,
    ValueNotifier<bool>? reduceMotionNotifier,
    double textScale = 1,
    Locale locale = const Locale('en'),
    ThemeData? theme,
    ComicDownloads? downloads,
    bool appNavigation = false,
    Map<String, String>? ehTagTranslations,
    Stream<Map<String, String>> Function()? ehTagTranslationStream,
  }) async {
    final navigation = appNavigation ? AppNavigationController() : null;
    if (navigation != null) addTearDown(navigation.dispose);
    final container = ProviderContainer(
      overrides: [
        comicSourcesProvider.overrideWithValue([
          source,
          if (other != null) other,
        ]),
        if (ehTagTranslations != null || ehTagTranslationStream != null)
          ehTagTranslationsProvider.overrideWith(
            (ref) =>
                ehTagTranslationStream?.call() ??
                Stream.value(ehTagTranslations!),
          ),
        comicLibraryProvider.overrideWith((ref) => library),
        if (downloads != null)
          comicDownloadsProvider.overrideWith((ref) => downloads),
        currentTrackProvider.overrideWith((ref) => Stream.value(track)),
        isTrackLoadingProvider.overrideWith((ref) => Stream.value(false)),
        positionProvider.overrideWith((ref) => Stream.value(Duration.zero)),
        durationProvider.overrideWith(
          (ref) => Stream.value(const Duration(minutes: 4)),
        ),
        playerStateProvider.overrideWith(
          (ref) => Stream.value(PlayerState(false, ProcessingState.ready)),
        ),
        queueProvider.overrideWith(
          (ref) => Stream.value([if (track != null) track]),
        ),
        manualSkipAvailabilityProvider.overrideWith(
          (ref) => Stream.value(ManualSkipAvailability.unavailable),
        ),
        lyricAutoLoaderProvider.overrideWith((ref) {}),
        comicImageLoaderProvider.overrideWithValue(
          (source, page) => loadImage?.call(page) ?? Future.value(_png),
        ),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(source.http.dispose);
    if (other != null) addTearDown(other.http.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: theme,
          navigatorObservers: [if (navigation != null) navigation],
          builder: (context, child) {
            Widget mediaContent(bool disableAnimations) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: disableAnimations,
                textScaler: TextScaler.linear(textScale),
              ),
              child: RepaintBoundary(
                key: const ValueKey('app-paint'),
                child: navigation == null
                    ? child!
                    : AppNavigationShell(controller: navigation, child: child!),
              ),
            );

            final notifier = reduceMotionNotifier;
            return notifier == null
                ? mediaContent(reduceMotion)
                : ValueListenableBuilder<bool>(
                    valueListenable: notifier,
                    builder: (context, disableAnimations, _) =>
                        mediaContent(disableAnimations),
                  );
          },
          locale: locale,
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: child,
        ),
      ),
    );
    if (settle) {
      for (
        var frame = 0;
        frame < 120 && tester.binding.hasScheduledFrame;
        frame++
      ) {
        await tester.pump(const Duration(milliseconds: 16));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      await tester.pumpAndSettle();
    } else {
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }
    return container;
  }

  Future<void> openComicDrawer(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 300));
    final menu = find.byKey(const ValueKey('library-menu-button'));
    if (Scaffold.maybeOf(tester.element(menu))?.isDrawerOpen ?? false) return;
    await tester.tap(menu);
    await tester.pumpAndSettle();
  }

  Future<void> tapComicDrawerItem(WidgetTester tester, String title) async {
    final drawer = find.byKey(const ValueKey('library-drawer'));
    final item = find.descendant(of: drawer, matching: find.text(title));
    final scrollable = find
        .descendant(of: drawer, matching: find.byType(Scrollable))
        .first;
    tester.state<ScrollableState>(scrollable).position.jumpTo(0);
    await tester.pump();
    await tester.scrollUntilVisible(item, 250, scrollable: scrollable);
    await tester.pumpAndSettle();
    await tester.ensureVisible(item);
    await tester.pumpAndSettle();
    await tester.tap(item);
  }

  Future<void> selectComicPage(WidgetTester tester, int page) async {
    final title = find.byKey(const ValueKey('library-page-title'));
    final s = S.of(tester.element(title));
    final labels = [
      s.navHome,
      s.comicLocalFavorites,
      s.libraryHistory,
      s.libraryDownloads,
    ];
    await openComicDrawer(tester);
    await tapComicDrawerItem(tester, labels[page]);
  }

  Future<void> selectComicSource(WidgetTester tester, String source) async {
    await openComicDrawer(tester);
    await tapComicDrawerItem(tester, source);
  }

  Future<VoidCallback> comicDrawerAction(
    WidgetTester tester,
    String title,
  ) async {
    await openComicDrawer(tester);
    final drawer = find.byKey(const ValueKey('library-drawer'));
    final item = find.descendant(of: drawer, matching: find.text(title));
    await tester.scrollUntilVisible(
      item,
      250,
      scrollable: find
          .descendant(of: drawer, matching: find.byType(Scrollable))
          .first,
    );
    final tile = find.ancestor(
      of: item,
      matching: find.byType(LibraryDrawerTile),
    );
    final action = tester.widget<LibraryDrawerTile>(tile).onTap!;
    Navigator.of(tester.element(drawer)).pop();
    await tester.pumpAndSettle();
    return action;
  }

  ScrollableState comicPageScrollable(WidgetTester tester) =>
      tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byKey(const ValueKey('comic-tab-pages')),
              matching: find.byType(Scrollable),
            )
            .first,
      );

  double comicPageValue(WidgetTester tester) {
    final position = comicPageScrollable(tester).position;
    return position.pixels / position.viewportDimension;
  }

  Future<void> doubleTapAt(WidgetTester tester, Offset position) async {
    await tester.tapAt(position);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(position);
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> waitForPreviewContent(
    WidgetTester tester,
    Finder content,
  ) async {
    for (var i = 0; i < 50 && content.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(content, findsOneWidget);
  }

  Future<void> startAutoPageTurn(
    WidgetTester tester, {
    ComicReadingMode mode = ComicReadingMode.leftToRight,
    int? interval,
    Comic comic = _comic,
    ComicChapter chapter = const ComicChapter('one', 'Chapter 1'),
    int initialPage = 0,
    _Source? source,
    Future<Uint8List> Function(ComicPage)? loadImage,
    bool reduceMotion = false,
  }) async {
    await StorageService.setString('comic_reading_mode', mode.name);
    if (interval != null) {
      await StorageService.setInt('comic_auto_page_interval', interval);
    }
    await pump(
      tester,
      ComicReaderScreen(
        comic: comic,
        chapter: chapter,
        initialPage: initialPage,
      ),
      _Library(),
      source ?? _Source(),
      loadImage: loadImage,
      reduceMotion: reduceMotion,
    );
    await waitForDecodedImage(tester, find.byType(Image).first);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('comic-auto-page-turn')));
    await tester.pump();
  }

  for (final mode in [ComicReadingMode.leftToRight, ComicReadingMode.spread]) {
    testWidgets(
      'reader turns back to the preceding final image in ${mode.name}',
      (tester) async {
        await StorageService.setString('comic_reading_mode', mode.name);
        final library = _Library();
        await pump(
          tester,
          const ComicReaderScreen(
            comic: _comic,
            chapter: ComicChapter('two', 'Chapter 2'),
          ),
          library,
          _Source(),
        );

        await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 200));
        expect(readerPageValue('8/8'), findsOneWidget);
        expect(library.last?.chapterId, 'one');
        expect(library.last?.page, 7);

        await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
        await tester.pumpAndSettle();
        expect(find.textContaining('Chapter 2'), findsOneWidget);
        expect(readerPageValue('1/8'), findsOneWidget);

        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Choose chapters'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ListTile, 'Chapter 1'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Chapter 1'), findsOneWidget);
        expect(readerPageValue('1/8'), findsOneWidget);
      },
    );
  }

  for (final zoomed in [false, true]) {
    testWidgets(
      'reader continuous auto turn covers the landscape viewport; zoomed $zoomed',
      (tester) async {
        tester.view.physicalSize = const Size(844, 390);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await startAutoPageTurn(
          tester,
          mode: ComicReadingMode.continuous,
          interval: 1,
          loadImage: (_) async => _tallPng,
          reduceMotion: true,
        );
        final view = find.byKey(const ValueKey('comic-continuous-zoom'));
        if (zoomed) {
          final auto = find.byKey(const ValueKey('comic-auto-page-turn'));
          await tester.tap(auto);
          await tester.pump();
          await doubleTapAt(tester, tester.getCenter(view));
          await tester.pumpAndSettle();
          final canvas = find.byKey(
            const ValueKey('comic-reader-canvas-transform'),
          );
          expect(
            tester.widget<Transform>(canvas).transform.getMaxScaleOnAxis(),
            greaterThan(1),
          );
          await tester.tap(auto);
          await tester.pump();
        }
        final firstPage = find.byKey(const ValueKey('comic-page-size-0'));
        final before = tester.getTopLeft(firstPage).dy;
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        final distance = before - tester.getTopLeft(firstPage).dy;
        expect(distance, greaterThan(0));
        expect(distance, lessThanOrEqualTo(tester.getSize(view).height + .01));
      },
    );
  }

  testWidgets(
    'reader keeps the last page time across backgrounding and closing',
    (tester) async {
      final library = _Library();
      await pump(
        tester,
        const ComicReaderScreen(
          comic: _comic,
          chapter: ComicChapter('one', 'Chapter 1'),
        ),
        library,
        _Source(),
      );
      await tester.pump(const Duration(milliseconds: 200));
      final openedAt = library.last!.updatedAt;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(library.last!.updatedAt, openedAt);

      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 200));
      expect(library.last!.page, 1);
      final turnedAt = library.last!.updatedAt;
      expect(turnedAt.isAfter(openedAt), isTrue);
      await tester.pumpWidget(const SizedBox());
      expect(library.last!.updatedAt, turnedAt);
    },
  );

  testWidgets(
    'reader saves its first progress when closed before the debounce',
    (tester) async {
      final library = _Library();
      await pump(
        tester,
        const ComicReaderScreen(
          comic: _comic,
          chapter: ComicChapter('two', 'Chapter 2'),
          initialPage: 3,
        ),
        library,
        _Source(),
        settle: false,
      );
      expect(readerPageValue('4/8'), findsOneWidget);
      expect(library.last, isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(library.last?.chapterId, 'two');
      expect(library.last?.page, 3);
    },
  );

  for (final mode in ComicReadingMode.values.where(
    (mode) => mode != ComicReadingMode.continuous,
  )) {
    for (final reduceMotion in [false, true]) {
      testWidgets(
        'reader edge taps animate in ${mode.name}; reduced motion $reduceMotion',
        (tester) async {
          await StorageService.setString('comic_reading_mode', mode.name);
          await StorageService.setBool('comic_double_tap_zoom', false);
          await pump(
            tester,
            const ComicReaderScreen(
              comic: _comic,
              chapter: ComicChapter('one', 'Chapter 1'),
            ),
            _Library(),
            _Source(),
            reduceMotion: reduceMotion,
          );
          final view = find.byType(PageView);
          final controller = tester.widget<PageView>(view).controller!;
          final bounds = tester.getRect(view);
          final reverse = tester.widget<PageView>(view).reverse;
          final forward = Offset(
            reverse ? bounds.left + 20 : bounds.right - 20,
            bounds.center.dy,
          );
          final backward = Offset(
            reverse ? bounds.right - 20 : bounds.left + 20,
            bounds.center.dy,
          );

          await tester.tapAt(forward);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          if (reduceMotion) {
            expect(controller.page, 1);
          } else {
            expect(controller.page, inExclusiveRange(0, 1));
          }
          await tester.pumpAndSettle();
          expect(controller.page, 1);
          expect(
            readerPageValue(isComicSpread(mode) ? '3/8' : '2/8'),
            findsOneWidget,
          );

          await tester.tapAt(backward);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          if (reduceMotion) {
            expect(controller.page, 0);
          } else {
            expect(controller.page, inExclusiveRange(0, 1));
          }
          await tester.pumpAndSettle();
          expect(controller.page, 0);
          expect(readerPageValue('1/8'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  for (final deltas in const [
    [1, 1],
    [1, -1],
    [1, -1, 1, 1],
  ]) {
    testWidgets('reader rapid edge taps $deltas keep the pending target', (
      tester,
    ) async {
      await StorageService.setString('comic_reading_mode', 'leftToRight');
      await StorageService.setBool('comic_double_tap_zoom', false);
      final source = _Source();
      await pump(
        tester,
        const ComicReaderScreen(
          comic: _comic,
          chapter: ComicChapter('two', 'Chapter 2'),
        ),
        _Library(),
        source,
      );
      final view = find.byType(PageView);
      final controller = tester.widget<PageView>(view).controller!;
      final bounds = tester.getRect(view);
      for (final delta in deltas) {
        await tester.tapAt(
          Offset(
            delta > 0 ? bounds.right - 20 : bounds.left + 20,
            bounds.center.dy,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.pumpAndSettle();
      final target = deltas.reduce((a, b) => a + b);
      expect(source.pageRequests, ['two']);
      expect(controller.page, target.toDouble());
      expect(readerPageValue('${target + 1}/8'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final interruption in ['drag', 'controls']) {
    testWidgets('reader $interruption clears an interrupted edge turn', (
      tester,
    ) async {
      await StorageService.setString('comic_reading_mode', 'leftToRight');
      await StorageService.setBool('comic_double_tap_zoom', false);
      await pump(
        tester,
        const ComicReaderScreen(
          comic: _comic,
          chapter: ComicChapter('two', 'Chapter 2'),
        ),
        _Library(),
        _Source(),
      );
      final view = find.byType(PageView);
      final controller = tester.widget<PageView>(view).controller!;
      final bounds = tester.getRect(view);
      final forward = Offset(bounds.right - 20, bounds.center.dy);
      await tester.tapAt(forward);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      if (interruption == 'drag') {
        await tester.drag(view, const Offset(600, 0));
      } else {
        await tester.tapAt(bounds.center);
      }
      await tester.pumpAndSettle();
      expect(controller.page, 0);
      await tester.tapAt(forward);
      await tester.pumpAndSettle();
      expect(controller.page, 1);
      expect(readerPageValue('2/8'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('reader bottom controls keep eight icons in one row', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await StorageService.setString('comic_reading_mode', 'leftToRight');
    await StorageService.setInt('comic_auto_page_interval', 1);
    const comic = Comic(
      source: 'fixture',
      id: 'book',
      title: 'Fixture book',
      chapters: [
        ComicChapter('one', 'Chapter 1'),
        ComicChapter('two', 'Chapter 2'),
        ComicChapter('three', 'Chapter 3'),
      ],
    );
    final library = _Library();
    await pump(
      tester,
      const ComicReaderScreen(
        comic: comic,
        chapter: ComicChapter('one', 'Chapter 1'),
      ),
      library,
      _Source(),
    );
    await waitForDecodedImage(tester, find.byType(Image).first);
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(find.byType(PageView)));
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    final bottom = find.byKey(const ValueKey('comic-reader-bottom-controls'));
    final auto = find.byKey(const ValueKey('comic-auto-page-turn'));
    final chooser = find.descendant(
      of: bottom,
      matching: find.byTooltip('Choose chapters'),
    );
    expect(auto, findsOneWidget);
    expect(chooser, findsOneWidget);
    expect(
      find.descendant(of: auto, matching: find.text('Auto page turn')),
      findsNothing,
    );
    expect(find.byType(Slider), findsNothing);
    expect(find.text('1/8'), findsNothing);
    final actions = [
      find.byKey(const ValueKey('comic-page-preview')),
      chooser,
      auto,
      find.byTooltip('Reading mode'),
      find.byTooltip('Screen orientation'),
      find.byTooltip('Favorites'),
      find.byTooltip('Download'),
      find.byTooltip('Save Image'),
    ];
    for (final width in [320.0, 1000.0]) {
      tester.view.physicalSize = Size(width, 640);
      await tester.pumpAndSettle();
      final centers = actions.map(tester.getCenter).toList();
      for (var i = 0; i < centers.length; i++) {
        expect(centers[i].dy, centers.first.dy);
        if (i > 0) expect(centers[i].dx, greaterThan(centers[i - 1].dx));
      }
      expect(tester.takeException(), isNull);
    }
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('comic-reader-top-controls')),
        matching: find.byType(PopupMenuButton<ComicReadingMode>),
      ),
      findsNothing,
    );
    expect(find.byIcon(Icons.more_vert), findsOneWidget);
    expect(find.byTooltip('Previous chapter'), findsNothing);
    expect(find.byTooltip('Next chapter'), findsNothing);
    expect(tester.widget<IconButton>(auto).isSelected, isFalse);
    expect(tester.getRect(auto).bottom, lessThanOrEqualTo(640));
    expect(tester.getRect(chooser).bottom, lessThanOrEqualTo(640));

    await tester.tap(auto);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(auto).isSelected, isTrue);
    expect(readerPageValue('2/8'), findsOneWidget);
    await tester.tap(auto);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.widget<IconButton>(auto).isSelected, isFalse);
    expect(readerPageValue('2/8'), findsOneWidget);

    await tester.tap(chooser);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ListTile>(find.widgetWithText(ListTile, 'Chapter 1'))
          .selected,
      isTrue,
    );
    await tester.tap(find.widgetWithText(ListTile, 'Chapter 3'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Chapter 3'), findsOneWidget);
    expect(readerPageValue('1/8'), findsOneWidget);
    expect(library.last?.chapterId, 'three');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(readerPageValue('2/8'), findsOneWidget);
    await tester.tap(chooser);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ListTile>(find.widgetWithText(ListTile, 'Chapter 3'))
          .selected,
      isTrue,
    );
    await tester.tap(find.widgetWithText(ListTile, 'Chapter 3'));
    await tester.pumpAndSettle();
    expect(readerPageValue('2/8'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'page preview reuses the current image and retries failed loads',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await StorageService.setString('comic_reading_mode', 'leftToRight');
      await StorageService.setInt('comic_preload', 0);
      final attempts = <String, int>{};
      await pump(
        tester,
        const ComicReaderScreen(
          comic: _comic,
          chapter: ComicChapter('one', 'Chapter 1'),
          initialPage: 3,
        ),
        _Library(),
        _Source(),
        loadImage: (page) async {
          final count = attempts.update(
            page.url,
            (value) => value + 1,
            ifAbsent: () => 1,
          );
          if (page.url == 'page-4' && count == 1) {
            throw StateError('image unavailable');
          }
          return _png;
        },
      );
      await waitForDecodedImage(tester, find.byType(Image).first);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('comic-page-preview')));
      await tester.pump();
      final tile = find.byKey(const ValueKey('comic-page-preview-4'));
      await waitForPreviewContent(
        tester,
        find.descendant(
          of: tile,
          matching: find.byIcon(Icons.broken_image_outlined),
        ),
      );
      expect(attempts['page-3'], 1);
      expect(attempts['page-4'], 1);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(tile);
      final thumbnail = find.descendant(
        of: tile,
        matching: find.byType(RawImage),
      );
      await waitForPreviewContent(tester, thumbnail);
      expect(attempts['page-4'], 2);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(readerPageValue('5/8'), findsOneWidget);
      expect(find.byType(ComicPagePreview), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('page preview closing avoids reader prewarming late images', (
    tester,
  ) async {
    await StorageService.setString('comic_reading_mode', 'leftToRight');
    await StorageService.setInt('comic_preload', 2);
    final pending = <String, Completer<Uint8List>>{};
    await pump(
      tester,
      const ComicReaderScreen(
        comic: _comic,
        chapter: ComicChapter('one', 'Chapter 1'),
      ),
      _Library(),
      _Source(),
      loadImage: (page) {
        final index = int.parse(page.url.split('-').last);
        return index < 3
            ? Future.value(_png)
            : (pending[page.url] = Completer<Uint8List>()).future;
      },
    );
    await waitForDecodedImage(tester, find.byType(Image).first);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('comic-page-preview')));
    for (var frame = 0; frame < 60 && pending.isEmpty; frame++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await pumpFrames(tester, frames: 1);
    }
    expect(pending, isNotEmpty);
    await tester.tap(find.byKey(const ValueKey('comic-page-preview-close')));
    await tester.pump();
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    final previousOnCreate = ui.Image.onCreate;
    var created = 0;
    ui.Image.onCreate = (image) {
      created++;
      previousOnCreate?.call(image);
    };
    addTearDown(() => ui.Image.onCreate = previousOnCreate);
    for (final request in pending.values) {
      request.complete(_png);
    }
    for (var frame = 0; frame < 30; frame++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await pumpFrames(tester, frames: 1);
    }
    expect(created, 0);
    expect(readerPageValue('1/8'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reader mode menu stays compact with a Mini Player', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await StorageService.setString('comic_reading_mode', 'leftToRight');
    await pump(
      tester,
      const ComicReaderScreen(
        comic: _comic,
        chapter: ComicChapter('one', 'Chapter 1'),
        initialPage: 3,
      ),
      _Library(),
      _Source(),
      track: const AudioTrack(
        id: 'reader-track',
        title: 'Audio',
        url: 'https://example.invalid/audio.mp3',
      ),
    );
    await waitForDecodedImage(tester, find.byType(Image).first);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    final modeButtonTop = tester.getRect(find.byTooltip('Reading mode')).top;
    await tester.tap(find.byTooltip('Reading mode'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    final items = find.byType(MenuItemButton);
    final panel = find
        .ancestor(of: items.first, matching: find.byType(Material))
        .first;
    expect(tester.getRect(panel).bottom, lessThanOrEqualTo(modeButtonTop));
    await tester.pumpAndSettle();
    expect(items, findsNWidgets(ComicReadingMode.values.length));
    final readerButtons = tester.widgetList<MenuItemButton>(items).toList();
    final selectedReaderButton = readerButtons.singleWhere(
      (button) => button.autofocus,
    );
    final unselectedReaderButton = readerButtons.firstWhere(
      (button) => !button.autofocus,
    );
    final colors = Theme.of(tester.element(items.first)).colorScheme;
    expect(
      selectedReaderButton.style?.foregroundColor?.resolve({}),
      colors.onPrimaryContainer,
    );
    expect(
      selectedReaderButton.style?.backgroundColor?.resolve({}),
      colors.primaryContainer,
    );
    expect(unselectedReaderButton.style?.foregroundColor?.resolve({}), isNull);
    expect(unselectedReaderButton.style?.backgroundColor?.resolve({}), isNull);
    expect(
      find.descendant(of: items, matching: find.byIcon(Icons.check)),
      findsNothing,
    );
    expect(readerButtons.every((button) => button.leadingIcon == null), isTrue);
    expect(tester.getSize(items.first).width, lessThanOrEqualTo(360));
    for (final text
        in find.descendant(of: items, matching: find.byType(Text)).evaluate()) {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.byWidget(text.widget),
      );
      final label = text.widget as Text;
      expect(
        tester.getRect(find.byWidget(text.widget)).right,
        lessThanOrEqualTo(tester.getRect(panel).right),
        reason: label.data,
      );
      expect(
        paragraph.getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: label.data!.length),
        ),
        hasLength(1),
      );
    }
    final menu = find
        .ancestor(of: items.first, matching: find.byType(SingleChildScrollView))
        .first;
    expect(tester.getRect(menu).bottom, lessThanOrEqualTo(modeButtonTop));
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(readerPageValue('4/8'), findsOneWidget);
    await tester.tap(find.widgetWithText(MenuItemButton, 'Vertical pages'));
    await tester.pumpAndSettle();
    expect(StorageService.getString('comic_reading_mode'), 'vertical');
    expect(
      tester.widget<PageView>(find.byType(PageView)).scrollDirection,
      Axis.vertical,
    );
    expect(readerPageValue('4/8'), findsOneWidget);
    expect(find.byType(MiniPlayer), findsOneWidget);
    tester.view.physicalSize = const Size(844, 390);
    await tester.pumpAndSettle();
    final landscapeButtonTop = tester
        .getRect(find.byTooltip('Reading mode'))
        .top;
    await tester.tap(find.byTooltip('Reading mode'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(tester.getRect(panel).bottom, lessThanOrEqualTo(landscapeButtonTop));
    await tester.pumpAndSettle();
    expect(tester.getRect(menu).bottom, lessThanOrEqualTo(landscapeButtonTop));
    await tester.ensureVisible(items.last);
    await tester.pumpAndSettle();
    expect(
      tester.getRect(items.last).bottom,
      lessThanOrEqualTo(landscapeButtonTop),
    );
    await tester.tap(items.last);
    await tester.pumpAndSettle();
    expect(StorageService.getString('comic_reading_mode'), 'reverseSpread');
    await tester.tap(find.byTooltip('Reading mode'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(items, findsNothing);
    await tester.tap(find.byTooltip('Reading mode'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 100));
    await tester.pumpAndSettle();
    expect(items, findsNothing);
    expect(find.byTooltip('Reading mode'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Chinese reader menus fit labels without reserved icon space', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(
      tester,
      const ComicReaderScreen(
        comic: _comic,
        chapter: ComicChapter('one', 'Chapter 1'),
      ),
      _Library(),
      _Source(),
      locale: const Locale('zh'),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    for (final tooltip in ['阅读模式', '屏幕方向']) {
      await tester.tap(find.byTooltip(tooltip));
      await tester.pumpAndSettle();
      final items = find.byType(MenuItemButton);
      final panel = find
          .ancestor(of: items.first, matching: find.byType(Material))
          .first;
      final panelRect = tester.getRect(panel);
      final texts = find.descendant(of: items, matching: find.byType(Text));
      var longestLabelWidth = 0.0;
      for (final text in texts.evaluate()) {
        final paragraph = tester.renderObject<RenderParagraph>(
          find.byWidget(text.widget),
        );
        longestLabelWidth = math.max(
          longestLabelWidth,
          paragraph.getMaxIntrinsicWidth(double.infinity),
        );
        expect(paragraph.didExceedMaxLines, isFalse);
      }
      final inset = tester.getRect(texts.first).left - panelRect.left;
      expect(panelRect.width, closeTo(longestLabelWidth + inset * 2, 0.5));
      expect(panelRect.width, lessThanOrEqualTo(360));
      expect(
        tester
            .widgetList<MenuItemButton>(items)
            .every(
              (item) => item.leadingIcon == null && item.trailingIcon == null,
            ),
        isTrue,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('reader menus pause auto turns and close before route back', (
    tester,
  ) async {
    await pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const ComicReaderScreen(
                comic: _comic,
                chapter: ComicChapter('one', 'Chapter 1'),
              ),
            ),
          ),
          child: const Text('Read'),
        ),
      ),
      _Library(),
      _Source(),
    );
    await tester.tap(find.text('Read'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('comic-auto-page-turn')));
    await tester.pump();
    expect(find.byTooltip('Pause'), findsOneWidget);
    await tester.tap(find.byTooltip('Reading mode'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Auto page turn'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(MenuItemButton), findsNothing);
    expect(find.byType(ComicReaderScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ComicReaderScreen), findsNothing);
    expect(find.text('Read'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'reader orientation persists, shares settings and restores on exit',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final calls = <List<String>>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'SystemChrome.setPreferredOrientations') {
            calls.add(List<String>.from(call.arguments as List));
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await StorageService.setString('comic_reading_mode', 'leftToRight');
      await StorageService.setString('comic_screen_orientation', 'portrait');
      final container = await pump(
        tester,
        const ComicReaderScreen(
          comic: _comic,
          chapter: ComicChapter('one', 'Chapter 1'),
          initialPage: 3,
        ),
        _Library(),
        _Source(),
      );
      await waitForDecodedImage(tester, find.byType(Image).first);
      await tester.pumpAndSettle();
      expect(calls.last, [
        'DeviceOrientation.portraitUp',
        'DeviceOrientation.portraitDown',
      ]);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      final orientationButtonTop = tester
          .getRect(find.byTooltip('Screen orientation'))
          .top;
      await tester.tap(find.byTooltip('Reading mode'));
      await tester.pumpAndSettle();
      final readingMenuWidth = tester
          .getSize(find.byType(MenuItemButton).first)
          .width;
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Screen orientation'));
      await tester.pumpAndSettle();
      final orientationItems = find.byType(MenuItemButton);
      final orientationWidth = tester.getSize(orientationItems.first).width;
      expect(orientationWidth, lessThan(280));
      expect(orientationWidth, lessThan(readingMenuWidth));
      expect(orientationWidth, lessThanOrEqualTo(360));
      final selectedOrientation = tester
          .widgetList<MenuItemButton>(orientationItems)
          .singleWhere((button) => button.autofocus);
      expect(
        selectedOrientation.style?.backgroundColor?.resolve({}),
        Theme.of(
          tester.element(orientationItems.first),
        ).colorScheme.primaryContainer,
      );
      expect(
        tester
            .getRect(
              find
                  .ancestor(
                    of: find.byType(MenuItemButton).first,
                    matching: find.byType(Material),
                  )
                  .first,
            )
            .bottom,
        lessThanOrEqualTo(orientationButtonTop),
      );
      await tester.tap(find.widgetWithText(MenuItemButton, 'Landscape'));
      await tester.pumpAndSettle();
      expect(calls.last, [
        'DeviceOrientation.landscapeLeft',
        'DeviceOrientation.landscapeRight',
      ]);
      expect(StorageService.getString('comic_screen_orientation'), 'landscape');
      expect(
        container.read(comicScreenOrientationProvider),
        ComicScreenOrientation.landscape,
      );
      tester.view.physicalSize = const Size(844, 390);
      await tester.pumpAndSettle();
      expect(readerPageValue('4/8'), findsOneWidget);
      await tester.tap(find.byTooltip('Reader settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Screen orientation'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Portrait'));
      await tester.pumpAndSettle();
      expect(StorageService.getString('comic_screen_orientation'), 'portrait');
      expect(
        container.read(comicScreenOrientationProvider),
        ComicScreenOrientation.portrait,
      );
      expect(calls.last, [
        'DeviceOrientation.portraitUp',
        'DeviceOrientation.portraitDown',
      ]);
      tester.view.physicalSize = const Size(390, 844);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(readerPageValue('4/8'), findsOneWidget);
      expect(find.byIcon(Icons.screen_lock_portrait), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(
        calls.last,
        unorderedEquals(
          DeviceOrientation.values.map((value) => value.toString()),
        ),
      );
      calls.clear();
      await pump(
        tester,
        const ComicReaderSettingsScreen(),
        _Library(),
        _Source(),
      );
      await tester.tap(find.text('Screen orientation'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Follow system'));
      await tester.pumpAndSettle();
      expect(StorageService.getString('comic_screen_orientation'), 'system');
      expect(calls, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'reader separates local and source favorites and retries source failure',
    (tester) async {
      final library = _Library();
      final source = _Source()
        ..loggedIn = true
        ..favoriteFails = true;
      final container = await pump(
        tester,
        const ComicReaderScreen(
          comic: _comic,
          chapter: ComicChapter('one', 'Chapter 1'),
        ),
        library,
        source,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Favorites'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('comic-source-favorite-action')),
      );
      await tester.pumpAndSettle();
      expect(source.favoriteWrites, 1);
      expect(library.favoriteWrites, 0);
      expect(container.read(comicRemoteFavoritesRevisionProvider), 0);
      source.favoriteFails = false;
      await tester.tap(find.byTooltip('Favorites'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('comic-source-favorite-action')),
      );
      await tester.pumpAndSettle();
      expect(source.favoriteWrites, 2);
      expect(library.favoriteWrites, 0);
      expect(container.read(comicRemoteFavoritesRevisionProvider), 1);
      source.loggedIn = false;
      await tester.tap(find.byTooltip('Favorites'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to local favorites'));
      await tester.pumpAndSettle();
      expect(source.favoriteWrites, 2);
      expect(library.favoriteWrites, 1);
      expect(library.favoriteKeys, contains(_comic.key));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'reader download defaults to current chapter and supports selection',
    (tester) async {
      final library = _Library();
      final source = _Source();
      final downloads = _RecordingComicDownloads(library, source);
      await pump(
        tester,
        const ComicReaderScreen(
          comic: _comic,
          chapter: ComicChapter('two', 'Chapter 2'),
          initialPage: 3,
        ),
        library,
        source,
        downloads: downloads,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Download'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<CheckboxListTile>(
              find.widgetWithText(CheckboxListTile, 'Chapter 1'),
            )
            .value,
        false,
      );
      expect(
        tester
            .widget<CheckboxListTile>(
              find.widgetWithText(CheckboxListTile, 'Chapter 2'),
            )
            .value,
        true,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(downloads.enqueued, isEmpty);
      await tester.tap(find.byTooltip('Download'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Chapter 1'));
      await tester.tap(find.text('Download selected chapters'));
      await tester.pumpAndSettle();
      expect(downloads.enqueued.single.map((chapter) => chapter.id), [
        'one',
        'two',
      ]);
      expect(readerPageValue('4/8'), findsOneWidget);
      downloads.fail = true;
      await tester.tap(find.byTooltip('Download'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download selected chapters'));
      await tester.pumpAndSettle();
      expect(find.textContaining('queue unavailable'), findsOneWidget);
      expect(downloads.enqueued, hasLength(1));
      expect(
        tester
            .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.download))
            .onPressed,
        isNotNull,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('reader saves the current image bytes and reports failures', (
    tester,
  ) async {
    final library = _Library();
    final source = _Source();
    final saved = <({Uint8List bytes, String name})>[];
    var failSave = false;
    await pump(
      tester,
      ComicReaderScreen(
        comic: _comic,
        chapter: const ComicChapter('two', 'Chapter 2'),
        initialPage: 3,
        saveImage: (_, bytes, name) async {
          if (failSave) throw StateError('disk full');
          saved.add((bytes: bytes, name: name));
        },
      ),
      library,
      source,
    );
    await waitForDecodedImage(tester, find.byType(Image).first);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Save Image'));
    await tester.pumpAndSettle();
    expect(saved, hasLength(1));
    expect(saved.single.bytes, same(_png));
    expect(saved.single.name, 'image_4');
    expect(source.pageRequests, ['two']);

    failSave = true;
    await tester.tap(find.byTooltip('Save Image'));
    await tester.pumpAndSettle();
    expect(find.textContaining('disk full'), findsOneWidget);
    expect(find.textContaining('Image saved'), findsNothing);
    expect(saved, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  for (final mode in ComicReadingMode.values) {
    testWidgets('image reader shares comic interactions in ${mode.name}', (
      tester,
    ) async {
      await StorageService.setString('comic_reading_mode', mode.name);
      await StorageService.setInt('comic_auto_page_interval', 20);
      final library = _Library();
      final source = _Source();
      final images = [_png, _widePng, _tallPng];
      final saved = <({Uint8List bytes, String name})>[];
      await pump(
        tester,
        ComicReaderScreen.images(
          title: 'Work title',
          imageTitles: const ['First image', 'Second image', 'Last image'],
          initialPage: 1,
          loadImage: (index) async => images[index],
          saveImage: (_, bytes, name) async {
            saved.add((bytes: bytes, name: name));
          },
        ),
        library,
        source,
        track: const AudioTrack(
          id: 'audio',
          title: 'Audio',
          url: 'https://example.invalid/audio.mp3',
        ),
        reduceMotion: mode.index.isEven,
      );
      await waitForDecodedImage(tester, find.byType(Image).first);

      final zoom = find.byKey(
        ValueKey(
          mode == ComicReadingMode.continuous
              ? 'comic-continuous-zoom'
              : isComicSpread(mode)
              ? 'comic-spread-zoom-0'
              : 'comic-page-zoom-1',
        ),
      );
      await doubleTapAt(tester, tester.getCenter(zoom));
      await tester.pumpAndSettle();
      if (mode == ComicReadingMode.continuous) {
        expect(
          tester
              .widget<Transform>(
                find.byKey(const ValueKey('comic-reader-canvas-transform')),
              )
              .transform
              .getMaxScaleOnAxis(),
          greaterThan(1),
        );
      } else {
        final viewer = tester.widget<InteractiveViewer>(
          find.descendant(of: zoom, matching: find.byType(InteractiveViewer)),
        );
        expect(
          viewer.transformationController!.value.getMaxScaleOnAxis(),
          greaterThan(1),
        );
      }

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(find.text('Work title'), findsOneWidget);
      expect(find.byTooltip('Choose chapters'), findsNothing);
      expect(find.byTooltip('Favorites'), findsNothing);
      expect(find.byTooltip('Reading mode'), findsOneWidget);
      expect(find.byTooltip('Screen orientation'), findsOneWidget);
      expect(find.byType(MiniPlayer), findsOneWidget);

      final auto = find.byKey(const ValueKey('comic-auto-page-turn'));
      await tester.tap(auto);
      await tester.pump();
      expect(tester.widget<IconButton>(auto).isSelected, isTrue);
      await tester.tap(find.byTooltip('Save Image'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.widget<IconButton>(auto).isSelected, isFalse);

      if (isComicSpread(mode)) {
        final firstTitle = find.text('First image');
        final secondTitle = find.text('Second image');
        expect(firstTitle, findsOneWidget);
        expect(secondTitle, findsOneWidget);
        expect(
          tester
              .getTopLeft(
                mode == ComicReadingMode.reverseSpread
                    ? secondTitle
                    : firstTitle,
              )
              .dy,
          lessThan(
            tester
                .getTopLeft(
                  mode == ComicReadingMode.reverseSpread
                      ? firstTitle
                      : secondTitle,
                )
                .dy,
          ),
        );
        expect(find.byType(AlertDialog), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(saved, isEmpty);
        expect(find.textContaining('Image saved'), findsNothing);

        await tester.tap(find.byTooltip('Save Image'));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(AlertDialog), findsOneWidget);
        await tester.tap(secondTitle);
        await tester.pumpAndSettle();
      } else {
        expect(find.byType(AlertDialog), findsNothing);
      }

      expect(saved.single.bytes, same(_widePng));
      expect(saved.single.name, 'Second image');
      expect(library.historyReads, 0);
      expect(library.last, isNull);
      expect(source.pageRequests, isEmpty);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      expect(library.last, isNull);
    });
  }

  testWidgets('image reader retries a failed image load', (tester) async {
    var loads = 0;
    await pump(
      tester,
      ComicReaderScreen.images(
        title: 'Work title',
        imageTitles: const ['Image'],
        loadImage: (_) async {
          loads++;
          if (loads == 1) throw StateError('temporary read failure');
          return _png;
        },
      ),
      _Library(),
      _Source(),
    );
    expect(find.byTooltip('Retry'), findsOneWidget);
    await tester.tap(find.byTooltip('Retry'));
    await tester.pumpAndSettle();
    expect(loads, 2);
    expect(find.byType(Image), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'single covers and an unpaired final spread image save directly',
    (tester) async {
      await StorageService.setString('comic_reading_mode', 'spread');
      for (final scenario in [
        (titles: ['Cover'], initialPage: 0, bytes: _png),
        (
          titles: ['First image', 'Second image', 'Last image'],
          initialPage: 2,
          bytes: _tallPng,
        ),
      ]) {
        final saved = <Uint8List>[];
        await pump(
          tester,
          ComicReaderScreen.images(
            title: 'Work title',
            imageTitles: scenario.titles,
            initialPage: scenario.initialPage,
            loadImage: (_) async => scenario.bytes,
            saveImage: (_, bytes, _) async => saved.add(bytes),
          ),
          _Library(),
          _Source(),
        );
        await waitForDecodedImage(tester, find.byType(Image).first);
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Save Image'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(saved.single, same(scenario.bytes));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets('image reader ignores repeated save taps while saving', (
    tester,
  ) async {
    final saveGate = Completer<void>();
    var saveCalls = 0;
    await pump(
      tester,
      ComicReaderScreen.images(
        title: 'Work title',
        imageTitles: const ['Image'],
        loadImage: (_) async => _png,
        saveImage: (_, _, _) {
          saveCalls++;
          return saveGate.future;
        },
      ),
      _Library(),
      _Source(),
    );
    await waitForDecodedImage(tester, find.byType(Image).first);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    final saveButton = find.byTooltip('Save Image');
    final savePosition = tester.getCenter(saveButton);
    await tester.tap(saveButton);
    await tester.pump();
    await tester.pump();
    expect(saveCalls, 1);
    expect(find.byTooltip('Save Image'), findsNothing);
    await tester.tapAt(savePosition);
    await tester.pump();
    expect(saveCalls, 1);
    saveGate.complete();
    await tester.pumpAndSettle();
    expect(saveCalls, 1);
    expect(tester.takeException(), isNull);
  });

  for (final withTrack in [false, true]) {
    testWidgets(
      'last comic chapter scrolls above the shared Dock (track=$withTrack)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final comic = _comic.withChapters([
          for (var i = 1; i <= 20; i++)
            ComicChapter('chapter-$i', 'Chapter $i'),
        ]);
        final source = _Source()..detailResult = comic;
        await pump(
          tester,
          ComicDetailScreen(comic: comic),
          _Library(),
          source,
          appNavigation: true,
          track: withTrack
              ? const AudioTrack(
                  id: 'comic-detail-dock-track',
                  title: 'Audio',
                  url: 'https://example.invalid/audio.mp3',
                )
              : null,
        );

        final chapter = find.text('Chapter 20');
        await tester.scrollUntilVisible(
          chapter,
          500,
          scrollable: find
              .descendant(
                of: find.byType(CustomScrollView),
                matching: find.byType(Scrollable),
              )
              .first,
          maxScrolls: 30,
        );
        await tester.pumpAndSettle();

        expect(chapter.hitTestable(), findsOneWidget);
        expect(
          tester.getBottomLeft(chapter).dy,
          lessThanOrEqualTo(tester.getTopLeft(find.byType(AppBottomDock)).dy),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final size in [const Size(390, 844), const Size(900, 500)]) {
    testWidgets(
      'comic reader hides shared navigation and restores it at $size',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);
        await pump(
          tester,
          const ComicDetailScreen(comic: _comic),
          _Library(),
          _Source(),
          appNavigation: true,
        );
        final navigation = size.width > size.height
            ? find.byType(NavigationRail)
            : find.byType(NavigationBar);
        expect(navigation.hitTestable(), findsOneWidget);
        await tester.tap(
          find.ancestor(
            of: find.byIcon(Icons.menu_book),
            matching: find.byType(FilledButton),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(ComicReaderScreen), findsOneWidget);
        expect(find.byType(NavigationBar), findsNothing);
        expect(find.byType(NavigationRail), findsNothing);
        Navigator.of(tester.element(find.byType(ComicReaderScreen))).pop();
        await tester.pumpAndSettle();
        expect(find.byType(ComicReaderScreen), findsNothing);
        expect(navigation.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('WorkImageReader loads cached local bytes and initial index', (
    tester,
  ) async {
    await StorageService.setString('comic_reading_mode', 'leftToRight');
    final directory = Directory.systemTemp.createTempSync('work-image-reader');
    addTearDown(() => directory.deleteSync(recursive: true));
    final files = <String>[];
    for (var index = 0; index < 3; index++) {
      final file = File('${directory.path}/image-$index.png');
      file.writeAsBytesSync([_png, _widePng, _tallPng][index]);
      files.add(file.path);
    }
    final source = _Source();
    await pump(
      tester,
      WorkImageReader(
        title: 'Work title',
        images: [
          for (var index = 0; index < files.length; index++)
            {
              'title': 'Image $index',
              'url': LocalFileUrl.fromPath(files[index]),
            },
        ],
        initialIndex: 1,
      ),
      _Library(),
      source,
      settle: false,
    );
    for (
      var attempt = 0;
      attempt < 24 && find.byType(Image).evaluate().isEmpty;
      attempt++
    ) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    await waitForDecodedImage(tester, find.byType(Image).first);
    await tester.pumpAndSettle();
    expect(find.byType(ComicReaderScreen), findsOneWidget);
    expect(readerPageValue('2/3'), findsOneWidget);
    expect(source.pageRequests, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  for (final mode in ComicReadingMode.values) {
    testWidgets('page preview jumps and resets zoom in ${mode.name}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await StorageService.setString('comic_reading_mode', mode.name);
      final library = _Library();
      await pump(
        tester,
        const ComicReaderScreen(
          comic: _comic,
          chapter: ComicChapter('one', 'Chapter 1'),
          initialPage: 2,
        ),
        library,
        _Source(),
      );
      await waitForDecodedImage(tester, find.byType(Image).first);
      await tester.pumpAndSettle();
      final view = find.byKey(
        ValueKey(
          mode == ComicReadingMode.continuous
              ? 'comic-continuous-zoom'
              : isComicSpread(mode)
              ? 'comic-spread-zoom-1'
              : 'comic-page-zoom-2',
        ),
      );
      await doubleTapAt(tester, tester.getCenter(view));
      await tester.pumpAndSettle();
      if (mode == ComicReadingMode.continuous) {
        expect(
          tester
              .widget<Transform>(
                find.byKey(const ValueKey('comic-reader-canvas-transform')),
              )
              .transform
              .getMaxScaleOnAxis(),
          greaterThan(1),
        );
      } else {
        expect(
          tester
              .widget<InteractiveViewer>(
                find.descendant(
                  of: view,
                  matching: find.byType(InteractiveViewer),
                ),
              )
              .transformationController!
              .value
              .getMaxScaleOnAxis(),
          greaterThan(1),
        );
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('comic-page-preview')));
      await tester.pump();
      final tile = find.byKey(const ValueKey('comic-page-preview-5'));
      final thumbnail = find.descendant(
        of: tile,
        matching: find.byType(RawImage),
      );
      await waitForPreviewContent(tester, thumbnail);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.byType(ComicPagePreview), findsNothing);
      expect(readerPageValue('6/8'), findsOneWidget);
      expect(library.last?.page, 5);
      expect(
        tester
            .widget<AnimatedSlide>(
              find.byKey(const ValueKey('comic-reader-bottom-controls')),
            )
            .offset,
        Offset.zero,
      );
      if (mode == ComicReadingMode.continuous) {
        expect(
          tester
              .widget<Transform>(
                find.byKey(const ValueKey('comic-reader-canvas-transform')),
              )
              .transform
              .getMaxScaleOnAxis(),
          1,
        );
      } else {
        expect(
          tester.widget<PageView>(find.byType(PageView)).controller!.page,
          comicViewIndex(5, mode),
        );
        final selectedView = find.byKey(
          ValueKey(
            isComicSpread(mode) ? 'comic-spread-zoom-2' : 'comic-page-zoom-5',
          ),
        );
        expect(
          tester
              .widget<InteractiveViewer>(
                find.descendant(
                  of: selectedView,
                  matching: find.byType(InteractiveViewer),
                ),
              )
              .transformationController!
              .value
              .getMaxScaleOnAxis(),
          1,
        );
      }
      expect(tester.takeException(), isNull);
    });

    for (final reduceMotion in [false, true]) {
      testWidgets(
        'auto page turn animates in ${mode.name}; reduced motion $reduceMotion',
        (tester) async {
          tester.view.physicalSize = const Size(390, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await startAutoPageTurn(
            tester,
            mode: mode,
            interval: 1,
            reduceMotion: reduceMotion,
          );

          await tester.pump(const Duration(seconds: 1));
          await tester.pump(const Duration(milliseconds: 100));
          if (mode == ComicReadingMode.continuous) {
            final view = find.byKey(const ValueKey('comic-continuous-zoom'));
            final list = find.descendant(
              of: view,
              matching: find.byType(ScrollablePositionedList),
            );
            final scrollable = find.descendant(
              of: list,
              matching: find.byType(Scrollable),
            );
            final position = tester
                .state<ScrollableState>(scrollable.first)
                .position;
            if (reduceMotion) {
              expect(position.pixels, closeTo(600, .1));
            } else {
              expect(position.pixels, inExclusiveRange(0, 600));
            }
            expect(position.pixels, lessThan(position.maxScrollExtent));
            await tester.pumpAndSettle();
            expect(position.pixels, closeTo(600, .1));
          } else {
            final controller = tester
                .widget<PageView>(find.byType(PageView))
                .controller!;
            const targetView = 1;
            if (reduceMotion) {
              expect(controller.page, targetView.toDouble());
            } else {
              expect(controller.page, inExclusiveRange(0, targetView));
            }
            await tester.pumpAndSettle();
            expect(controller.page, targetView.toDouble());
            expect(
              readerPageValue(isComicSpread(mode) ? '3/8' : '2/8'),
              findsOneWidget,
            );
          }
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('reader preloads a decoded image before it is turned to', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await StorageService.setString('comic_reading_mode', 'leftToRight');
    await StorageService.setInt('comic_preload', 2);
    final nextPageBytes = Uint8List.fromList(
      img.encodePng(img.Image(width: 153, height: 277)),
    );
    final nextPageLoadStarted = Completer<void>();
    await pump(
      tester,
      const ComicReaderScreen(
        comic: _comic,
        chapter: ComicChapter('one', 'Chapter 1'),
      ),
      _Library(),
      _Source(),
      loadImage: (page) async {
        if (page.url == 'page-2' && !nextPageLoadStarted.isCompleted) {
          nextPageLoadStarted.complete();
        }
        return page.url == 'page-2' ? nextPageBytes : _png;
      },
    );
    await tester.runAsync(() async {
      await nextPageLoadStarted.future;
    });
    final cacheKey = await MemoryImage(
      nextPageBytes,
    ).obtainKey(ImageConfiguration.empty);
    for (var frame = 0; frame < 50; frame++) {
      if (PaintingBinding.instance.imageCache
          .statusForKey(cacheKey)
          .keepAlive) {
        break;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(
      PaintingBinding.instance.imageCache.statusForKey(cacheKey).keepAlive,
      isTrue,
      reason: 'Preloading must decode the image before its page is visible.',
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(
      tester
          .widgetList<RawImage>(find.byType(RawImage))
          .any(
            (image) => image.image?.width == 153 && image.image?.height == 277,
          ),
      isTrue,
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final mode in [
    ComicReadingMode.spread,
    ComicReadingMode.reverseSpread,
  ]) {
    testWidgets('auto page turn advances from an odd image in ${mode.name}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await startAutoPageTurn(
        tester,
        mode: mode,
        interval: 1,
        initialPage: 1,
        source: _ThreePageChapterSource(),
      );

      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.textContaining('Chapter 1'), findsOneWidget);
      expect(readerPageValue('3/3'), findsOneWidget);

      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.textContaining('Chapter 2'), findsOneWidget);
      expect(readerPageValue('1/8'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final zoomed in [false, true]) {
    for (final hasNextChapter in [true, false]) {
      for (final reduceMotion in zoomed ? [false, true] : [false]) {
        testWidgets(
          'continuous auto page turn reaches the final image; zoomed $zoomed, next chapter $hasNextChapter, reduced motion $reduceMotion',
          (tester) async {
            tester.view.physicalSize = const Size(390, 844);
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.reset);
            final comic = Comic(
              source: 'fixture',
              id: 'book',
              title: 'Fixture book',
              cover: 'fixture-cover',
              chapters: [
                const ComicChapter('one', 'Chapter 1'),
                if (hasNextChapter) const ComicChapter('two', 'Chapter 2'),
              ],
            );
            await startAutoPageTurn(
              tester,
              mode: ComicReadingMode.continuous,
              interval: 1,
              comic: comic,
              initialPage: 7,
              loadImage: (_) async => _tallPng,
              reduceMotion: reduceMotion,
            );

            final auto = find.byKey(const ValueKey('comic-auto-page-turn'));
            final view = find.byKey(const ValueKey('comic-continuous-zoom'));
            final transformFinder = find.byKey(
              const ValueKey('comic-reader-canvas-transform'),
            );
            double? beforePanScale;
            double? beforePanY;
            var panned = false;
            if (zoomed) {
              await tester.tap(auto);
              await tester.pump();
              await doubleTapAt(tester, tester.getCenter(view));
              await tester.pumpAndSettle();
              final beforePan = tester
                  .widget<Transform>(transformFinder)
                  .transform
                  .clone();
              beforePanScale = beforePan.getMaxScaleOnAxis();
              beforePanY = beforePan.getTranslation().y;
              expect(beforePanScale, greaterThan(1));
              expect(
                tester
                    .getRect(find.byKey(const ValueKey('comic-page-size-7')))
                    .bottom,
                greaterThan(tester.getRect(view).bottom + 1),
              );

              await tester.tap(auto);
              await tester.pump();
            }
            for (var i = 0; zoomed && i < 12 && !panned; i++) {
              await tester.pump(const Duration(seconds: 1));
              await tester.pump(const Duration(milliseconds: 100));
              final duringPanY = tester
                  .widget<Transform>(transformFinder)
                  .transform
                  .getTranslation()
                  .y;
              await tester.pumpAndSettle();
              final afterPanY = tester
                  .widget<Transform>(transformFinder)
                  .transform
                  .getTranslation()
                  .y;
              panned = afterPanY < beforePanY! - 1;
              if (panned) {
                if (reduceMotion) {
                  expect(duringPanY, closeTo(afterPanY, .1));
                } else {
                  expect(duringPanY, lessThan(beforePanY - 1));
                  expect(duringPanY, greaterThan(afterPanY + 1));
                }
              }
            }
            if (!zoomed) {
              await tester.pump(const Duration(seconds: 1));
              await tester.pumpAndSettle();
            }
            expect(find.textContaining('Chapter 1'), findsOneWidget);
            expect(readerPageValue('8/8'), findsOneWidget);
            if (zoomed) {
              expect(panned, isTrue);
              final afterPan = tester
                  .widget<Transform>(transformFinder)
                  .transform;
              expect(
                afterPan.getMaxScaleOnAxis(),
                closeTo(beforePanScale!, .01),
              );
              expect(
                tester
                    .getRect(find.byKey(const ValueKey('comic-page-size-7')))
                    .bottom,
                lessThanOrEqualTo(tester.getRect(view).bottom + 1),
              );
            }
            final list = find.descendant(
              of: view,
              matching: find.byType(ScrollablePositionedList),
            );
            final scrollable = find.descendant(
              of: list,
              matching: find.byType(Scrollable),
            );
            final position = tester
                .state<ScrollableState>(scrollable.first)
                .position;
            expect(position.pixels, closeTo(position.maxScrollExtent, .1));

            await tester.pump(const Duration(seconds: 1));
            await tester.pump();
            if (hasNextChapter) {
              expect(find.textContaining('Chapter 2'), findsOneWidget);
              expect(find.byTooltip('Pause'), findsOneWidget);
            } else {
              expect(find.textContaining('Chapter 1'), findsOneWidget);
              expect(find.byTooltip('Auto page turn'), findsOneWidget);
            }
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }

  testWidgets('auto page turn uses its saved interval and stops at the end', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await startAutoPageTurn(tester);

    await tester.pump(const Duration(seconds: 4, milliseconds: 999));
    expect(readerPageValue('1/8'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
    expect(readerPageValue('2/8'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('comic-auto-page-turn')));
    await tester.pump();
    await StorageService.setInt('comic_auto_page_interval', 2);
    await tester.tap(find.byKey(const ValueKey('comic-auto-page-turn')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1, milliseconds: 999));
    expect(readerPageValue('2/8'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
    expect(readerPageValue('3/8'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('comic-auto-page-turn')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(readerPageValue('3/8'), findsOneWidget);
    expect(find.byTooltip('Auto page turn'), findsOneWidget);
  });

  testWidgets(
    'auto page turn stops at the final page without another chapter',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const oneChapterComic = Comic(
        source: 'fixture',
        id: 'book',
        title: 'Fixture book',
        cover: 'fixture-cover',
        chapters: [ComicChapter('one', 'Chapter 1')],
      );
      await startAutoPageTurn(
        tester,
        comic: oneChapterComic,
        initialPage: 7,
        interval: 1,
      );

      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(readerPageValue('8/8'), findsOneWidget);
      expect(find.byTooltip('Auto page turn'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'auto page turn stops on reader failure and can restart manually',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final source = _Source()..failedChapter = 'two';
      await startAutoPageTurn(
        tester,
        initialPage: 7,
        interval: 1,
        source: source,
      );

      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsOneWidget);

      source.failedChapter = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Chapter 2'), findsOneWidget);
      expect(find.byTooltip('Auto page turn'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('auto page turn saves interval changes only on Save', (
    tester,
  ) async {
    await StorageService.setInt('comic_auto_page_interval', 4);
    await pump(
      tester,
      const ComicReaderSettingsScreen(),
      _Library(),
      _Source(),
    );

    await tester.tap(find.text('Auto page turn interval'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('4 seconds'),
      ),
      findsOneWidget,
    );
    await tester.drag(find.byType(Slider), const Offset(120, 0));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Slider>(find.byType(Slider)).value.round(),
      greaterThan(4),
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(StorageService.getInt('comic_auto_page_interval'), 4);

    await tester.tap(find.text('Auto page turn interval'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Slider), const Offset(120, 0));
    await tester.pumpAndSettle();
    final selected = tester.widget<Slider>(find.byType(Slider)).value.round();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(StorageService.getInt('comic_auto_page_interval'), selected);
  });

  testWidgets('auto page turn stops when reader is covered or backgrounded', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await startAutoPageTurn(tester, interval: 1);

    await tester.tap(find.byTooltip('Reader settings'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(readerPageValue('1/8'), findsOneWidget);
    expect(find.byTooltip('Auto page turn'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('comic-auto-page-turn')));
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(readerPageValue('1/8'), findsOneWidget);
    expect(find.byTooltip('Auto page turn'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('comic-auto-page-turn')));
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  for (final reduceMotion in [false, true]) {
    testWidgets(
      'reader route slides and restores details; reduced motion $reduceMotion',
      (tester) async {
        final library = _Library()
          ..last = ComicProgress(_comic, 'one', 3, DateTime.now());
        await pump(
          tester,
          const ComicDetailScreen(comic: _comic),
          library,
          _Source(),
          theme: AppTheme.lightTheme(null),
          reduceMotion: reduceMotion,
        );
        await tester.tap(find.text('Continue reading'));
        await tester.pump();
        await tester.pump();
        final reader = find.byType(ComicReaderScreen);
        final route = ModalRoute.of(tester.element(reader))!;
        expect(route.transitionDuration, const Duration(milliseconds: 300));
        await tester.pump(route.transitionDuration ~/ 2);
        expect(tester.widget<ComicReaderScreen>(reader).initialPage, 3);
        expect(
          tester.getTopLeft(reader).dx,
          reduceMotion ? 0 : closeTo(800 * (1 - Curves.ease.transform(.5)), .1),
        );
        await tester.pumpAndSettle();
        Navigator.of(tester.element(reader)).pop();
        await tester.pumpAndSettle();
        expect(find.byType(ComicReaderScreen), findsNothing);
        expect(find.byType(ComicDetailScreen), findsOneWidget);
        expect(library.last?.chapterId, 'one');
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('reader controls do not resize comic pages', (tester) async {
    await StorageService.setString('comic_reading_mode', 'vertical');
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
          tester.view.physicalSize = call.arguments == 'SystemUiMode.edgeToEdge'
              ? const Size(390, 796)
              : const Size(390, 844);
          tester.view.padding = call.arguments == 'SystemUiMode.edgeToEdge'
              ? const FakeViewPadding(top: 24, bottom: 24)
              : const FakeViewPadding();
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pump(
      tester,
      const ComicReaderScreen(
        comic: _comic,
        chapter: ComicChapter('one', 'Chapter 1'),
      ),
      _Library(),
      _Source(),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
    final before = tester.getRect(find.byType(FutureBuilder<Uint8List>).first);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsNothing);
    expect(find.byKey(const ValueKey('comic-page-preview')), findsOneWidget);
    expect(tester.getRect(find.byType(FutureBuilder<Uint8List>).first), before);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    );
  });

  testWidgets('spread zoom follows its focal point and interrupts smoothly', (
    tester,
  ) async {
    await StorageService.setString('comic_reading_mode', 'spread');
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(
      tester,
      const ComicReaderScreen(
        comic: _comic,
        chapter: ComicChapter('one', 'Chapter 1'),
      ),
      _Library(),
      _Source(),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();

    final view = find.byKey(const ValueKey('comic-spread-zoom-0'));
    expect(
      find.descendant(
        of: view,
        matching: find.byType(FutureBuilder<Uint8List>),
      ),
      findsNWidgets(2),
    );
    final rect = tester.getRect(view);
    final focal = Offset(
      rect.left + rect.width * .75,
      rect.top + rect.height * .35,
    );
    await doubleTapAt(tester, focal);
    await tester.pump(const Duration(milliseconds: 50));
    final transform = tester
        .widget<InteractiveViewer>(
          find.descendant(of: view, matching: find.byType(InteractiveViewer)),
        )
        .transformationController!;
    final firstScale = transform.value.getMaxScaleOnAxis();
    expect(firstScale, greaterThan(1));
    expect(firstScale, lessThan(1.75));
    expect(transform.value.getTranslation().x, lessThan(0));

    final touch = await tester.startGesture(rect.center);
    await tester.pump(const Duration(milliseconds: 100));
    final interruptedScale = transform.value.getMaxScaleOnAxis();
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      transform.value.getMaxScaleOnAxis(),
      closeTo(interruptedScale, .001),
    );
    await touch.up();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 400));

    await doubleTapAt(tester, rect.center);
    final resetStart = transform.value.getMaxScaleOnAxis();
    expect(resetStart, lessThan(interruptedScale));
    await tester.pumpAndSettle();
    expect(transform.value.getMaxScaleOnAxis(), closeTo(1, .001));
    expect(transform.value.getTranslation().x, closeTo(0, .01));
    expect(transform.value.getTranslation().y, closeTo(0, .01));
  });

  testWidgets('continuous zoom covers the strip and preserves list gestures', (
    tester,
  ) async {
    await StorageService.setString('comic_reading_mode', 'continuous');
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(
      tester,
      const ComicReaderScreen(
        comic: _comic,
        chapter: ComicChapter('one', 'Chapter 1'),
      ),
      _Library(),
      _Source(),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();

    final view = find.byKey(const ValueKey('comic-continuous-zoom'));
    final list = find.descendant(
      of: view,
      matching: find.byType(ScrollablePositionedList),
    );
    expect(list, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(readerPageValue('1/8'), findsOneWidget);
    await tester.drag(list, const Offset(0, -524));
    await tester.pumpAndSettle();
    expect(readerPageValue('1/8'), findsOneWidget);

    await doubleTapAt(tester, tester.getCenter(view));
    await tester.pumpAndSettle();
    final canvas = find.byKey(const ValueKey('comic-reader-canvas-transform'));
    var transform = tester.widget<Transform>(canvas).transform;
    expect(transform.getMaxScaleOnAxis(), closeTo(1.75, .01));
    expect(readerPageValue('2/8'), findsOneWidget);

    final beforePan = transform.getTranslation().x;
    await tester.drag(list, const Offset(-40, 0));
    await tester.pumpAndSettle();
    transform = tester.widget<Transform>(canvas).transform;
    expect(transform.getTranslation().x, lessThan(beforePan));

    expect(
      tester.widget<ScrollablePositionedList>(list).physics,
      isA<BouncingScrollPhysics>(),
    );
    await tester.drag(list, const Offset(0, -650));
    await tester.pumpAndSettle();
    await tester.drag(list, const Offset(0, -650));
    await tester.pumpAndSettle();
    expect(readerPageValue('3/8'), findsOneWidget);

    final beforePinch = transform.getMaxScaleOnAxis();
    final center = tester.getCenter(view);
    final first = await tester.startGesture(
      Offset(center.dx - 20, center.dy),
      pointer: 1,
    );
    final second = await tester.startGesture(
      Offset(center.dx + 20, center.dy),
      pointer: 2,
    );
    await tester.pump();
    expect(
      tester.widget<ScrollablePositionedList>(list).physics,
      isA<NeverScrollableScrollPhysics>(),
    );
    await first.moveBy(const Offset(-20, 0));
    await second.moveBy(const Offset(20, 0));
    await tester.pump();
    transform = tester.widget<Transform>(canvas).transform;
    expect(transform.getMaxScaleOnAxis(), greaterThan(beforePinch));
    await first.up();
    await second.up();
    await tester.pumpAndSettle();
    expect(
      tester.widget<ScrollablePositionedList>(list).physics,
      isA<BouncingScrollPhysics>(),
    );
    await doubleTapAt(tester, tester.getCenter(view));
    await tester.pumpAndSettle();
    transform = tester.widget<Transform>(canvas).transform;
    expect(transform.getMaxScaleOnAxis(), closeTo(1, .01));

    await doubleTapAt(tester, tester.getCenter(view));
    await tester.pump(const Duration(milliseconds: 16));
    expect(
      tester.widget<Transform>(canvas).transform.getMaxScaleOnAxis(),
      greaterThan(1),
    );
    await tester.tap(find.byTooltip('Choose chapters'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Chapter 2'));
    await tester.pumpAndSettle();
    expect(readerPageValue('1/8'), findsOneWidget);
    expect(
      tester.widget<Transform>(canvas).transform.getMaxScaleOnAxis(),
      closeTo(1, .01),
    );
  });

  testWidgets('single-page zoom cycles PhotoView scales around the center', (
    tester,
  ) async {
    await StorageService.setString('comic_reading_mode', 'vertical');
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(
      tester,
      const ComicReaderScreen(
        comic: _comic,
        chapter: ComicChapter('one', 'Chapter 1'),
      ),
      _Library(),
      _Source(),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();

    final view = find.byKey(const ValueKey('comic-page-zoom-0'));
    final rect = tester.getRect(view);
    final center = rect.center;
    await doubleTapAt(tester, center);
    final interactiveViewer = tester.widget<InteractiveViewer>(
      find.descendant(of: view, matching: find.byType(InteractiveViewer)),
    );
    final transform = interactiveViewer.transformationController!;
    await tester.pumpAndSettle();
    final contained = math.min(rect.width / 100, rect.height / 160);
    final covering = math.max(rect.width / 100, rect.height / 160);
    expect(
      transform.value.getMaxScaleOnAxis(),
      closeTo(covering / contained, .01),
    );
    expect(
      transform.value.getTranslation().x,
      closeTo(rect.width / 2 * (1 - covering / contained), .1),
    );

    await tester.drag(view, const Offset(600, 0));
    await tester.pumpAndSettle();
    final coverTranslation = transform.value.getTranslation().x;
    expect(coverTranslation, lessThanOrEqualTo(.01));
    expect(
      coverTranslation,
      greaterThanOrEqualTo(
        rect.width * (1 - transform.value.getMaxScaleOnAxis()) - .1,
      ),
    );
    await tester.fling(view, const Offset(600, 0), 2000);
    await tester.pumpAndSettle();
    final flingTranslation = transform.value.getTranslation().x;
    expect(flingTranslation, lessThanOrEqualTo(.01));
    expect(
      flingTranslation,
      greaterThanOrEqualTo(
        rect.width * (1 - transform.value.getMaxScaleOnAxis()) - .1,
      ),
    );

    await doubleTapAt(tester, center);
    await tester.pumpAndSettle();
    expect(transform.value.getMaxScaleOnAxis(), closeTo(1 / contained, .01));

    final first = await tester.startGesture(
      Offset(center.dx - 25, center.dy),
      pointer: 1,
    );
    final second = await tester.startGesture(
      Offset(center.dx + 25, center.dy),
      pointer: 2,
    );
    await first.moveBy(const Offset(-20, 0));
    await tester.pump();
    await second.moveBy(const Offset(20, 0));
    await tester.pump();
    await first.moveBy(const Offset(-4, 0));
    await second.moveBy(const Offset(4, 0));
    await tester.pump();
    expect(transform.value.getMaxScaleOnAxis(), greaterThan(1 / contained));
    expect(transform.value.getMaxScaleOnAxis(), lessThan(1));
    await first.up();
    await second.up();
    await tester.pumpAndSettle();
    await doubleTapAt(tester, center);
    await tester.pumpAndSettle();
    expect(transform.value.getMaxScaleOnAxis(), closeTo(1, .01));
  });

  testWidgets('single-page covering zoom supports a target above five', (
    tester,
  ) async {
    await StorageService.setString('comic_reading_mode', 'leftToRight');
    final tallImage = Uint8List.fromList(
      img.encodePng(img.Image(width: 100, height: 1800)),
    );
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(
      tester,
      const ComicReaderScreen(
        comic: _comic,
        chapter: ComicChapter('one', 'Chapter 1'),
      ),
      _Library(),
      _Source(),
      loadImage: (_) async => tallImage,
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();

    final view = find.byKey(const ValueKey('comic-page-zoom-0'));
    final rect = tester.getRect(view);
    await doubleTapAt(tester, rect.center);
    final transform = tester
        .widget<InteractiveViewer>(
          find.descendant(of: view, matching: find.byType(InteractiveViewer)),
        )
        .transformationController!;
    await tester.pumpAndSettle();
    expect(transform.value.getMaxScaleOnAxis(), greaterThan(5));
  });

  testWidgets(
    'single-page reduced motion and double-tap preference are honored',
    (tester) async {
      await StorageService.setString('comic_reading_mode', 'leftToRight');
      await StorageService.setBool('comic_double_tap_zoom', false);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pump(
        tester,
        const ComicReaderScreen(
          comic: _comic,
          chapter: ComicChapter('one', 'Chapter 1'),
        ),
        _Library(),
        _Source(),
        reduceMotion: true,
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pumpAndSettle();
      final disabledView = find.byKey(const ValueKey('comic-page-zoom-0'));
      await doubleTapAt(tester, tester.getCenter(disabledView));
      var transform = tester
          .widget<InteractiveViewer>(
            find.descendant(
              of: disabledView,
              matching: find.byType(InteractiveViewer),
            ),
          )
          .transformationController!;
      expect(transform.value.getMaxScaleOnAxis(), closeTo(1, .001));

      await StorageService.setBool('comic_double_tap_zoom', true);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      await pump(
        tester,
        const ComicReaderScreen(
          comic: _comic,
          chapter: ComicChapter('one', 'Chapter 1'),
        ),
        _Library(),
        _Source(),
        reduceMotion: true,
      );
      final reducedView = find.byKey(const ValueKey('comic-page-zoom-0'));
      await doubleTapAt(tester, tester.getCenter(reducedView));
      transform = tester
          .widget<InteractiveViewer>(
            find.descendant(
              of: reducedView,
              matching: find.byType(InteractiveViewer),
            ),
          )
          .transformationController!;
      expect(transform.value.getMaxScaleOnAxis(), greaterThan(1));
      expect(tester.takeException(), isNull);
    },
  );

  for (final landscapeLongCover in [false, true]) {
    for (final resizeWindow in landscapeLongCover ? [false] : [false, true]) {
      for (final reduceMotion in landscapeLongCover ? [false] : [false, true]) {
        for (final withAudio in landscapeLongCover ? [true] : [false, true]) {
          testWidgets(
            'reader keeps detail stable across system bars (landscape long cover: $landscapeLongCover, resize: $resizeWindow, reduced: $reduceMotion, audio: $withAudio)',
            (tester) async {
              final detailComic = landscapeLongCover
                  ? const Comic(
                      source: 'fixture',
                      id: 'long-cover-book',
                      title: 'Fixture book',
                      cover: 'long-cover',
                      chapters: [ComicChapter('one', 'Chapter 1')],
                    )
                  : _comic;
              final source = _Source()..detailResult = detailComic;
              tester.view.physicalSize = landscapeLongCover
                  ? const Size(844, 390)
                  : const Size(390, 796);
              tester.view.devicePixelRatio = 1;
              tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
              tester.view.viewPadding = const FakeViewPadding(
                top: 24,
                bottom: 24,
              );
              addTearDown(tester.view.reset);
              tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
                SystemChannels.platform,
                (call) async {
                  if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
                    final immersive =
                        call.arguments == 'SystemUiMode.immersiveSticky';
                    void deliverInsets(int remainingFrames) {
                      tester.binding.addPostFrameCallback((_) {
                        if (remainingFrames > 0) {
                          deliverInsets(remainingFrames - 1);
                          tester.binding.scheduleFrame();
                          return;
                        }
                        final insets = immersive
                            ? const FakeViewPadding()
                            : const FakeViewPadding(top: 24, bottom: 24);
                        tester.view.padding = insets;
                        tester.view.viewPadding = insets;
                        if (resizeWindow) {
                          tester.view.physicalSize = immersive
                              ? const Size(390, 844)
                              : const Size(390, 796);
                        }
                      });
                    }

                    deliverInsets(immersive ? 0 : 3);
                  }
                  return null;
                },
              );
              addTearDown(
                () => tester.binding.defaultBinaryMessenger
                    .setMockMethodCallHandler(SystemChannels.platform, null),
              );
              await pump(
                tester,
                Scaffold(body: ComicGrid(comics: [detailComic])),
                _Library(),
                source,
                reduceMotion: reduceMotion,
                track: withAudio
                    ? const AudioTrack(
                        id: 'return-track',
                        title: 'Audio',
                        url: 'https://example.invalid/audio.mp3',
                      )
                    : null,
                settle: false,
                appNavigation: landscapeLongCover,
                loadImage: landscapeLongCover ? (_) async => _tallPng : null,
              );
              await waitForComicCardImage(tester, 'Fixture book');
              await tester.tap(find.text('Fixture book'));
              await tester.pumpAndSettle();

              final detail = find.byType(
                ComicDetailScreen,
                skipOffstage: false,
              );
              final detailScaffold = find.descendant(
                of: detail,
                matching: find.byType(Scaffold, skipOffstage: false),
              );
              final detailSize = MediaQuery.sizeOf(
                tester.element(detailScaffold.first),
              );
              final detailPadding = MediaQuery.paddingOf(
                tester.element(detailScaffold.first),
              );
              final detailScaffoldSize = tester.getSize(detailScaffold.first);
              Rect rectInDetailScaffold(Finder target) {
                final scaffold =
                    tester.renderObject(detailScaffold.first) as RenderBox;
                final cover = tester.renderObject(target) as RenderBox;
                return cover.localToGlobal(Offset.zero, ancestor: scaffold) &
                    cover.size;
              }

              Rect coverInDetailScaffold() => rectInDetailScaffold(
                find.byKey(const ValueKey('comic-detail-cover')),
              );
              final title = find.descendant(
                of: detail,
                matching: find.byType(WorkTitleHeader),
              );
              final miniPlayer = landscapeLongCover
                  ? find.byType(MiniPlayer)
                  : find.descendant(
                      of: detail,
                      matching: find.byType(MiniPlayer),
                    );
              await tester.scrollUntilVisible(
                find.text('Start reading'),
                200,
                scrollable: find
                    .descendant(of: detail, matching: find.byType(Scrollable))
                    .first,
              );
              await tester.pumpAndSettle();

              final scaffoldCoverRect = coverInDetailScaffold();
              final globalCoverTop = tester
                  .getTopLeft(find.byKey(const ValueKey('comic-detail-cover')))
                  .dy;
              final titleRect = rectInDetailScaffold(title);
              final miniPlayerRect = withAudio && !landscapeLongCover
                  ? rectInDetailScaffold(miniPlayer)
                  : null;
              await tester.tap(find.text('Start reading'));
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 60));
              await tester.pump();

              final reader = find.byType(ComicReaderScreen);
              expect(reader, findsOneWidget);
              final route = ModalRoute.of(tester.element(reader))!;
              if (!reduceMotion) expect(route.animation!.value, lessThan(1));
              if (!reduceMotion) {
                expect(
                  MediaQuery.sizeOf(tester.element(detailScaffold.first)),
                  detailSize,
                );
                expect(coverInDetailScaffold(), scaffoldCoverRect);
                expect(
                  MediaQuery.paddingOf(tester.element(detailScaffold.first)),
                  detailPadding,
                );
              }
              await tester.pumpAndSettle();
              expect(
                MediaQuery.paddingOf(tester.element(detailScaffold.first)),
                detailPadding,
              );
              final readerImage = find
                  .descendant(of: reader, matching: find.byType(Image))
                  .first;
              final readerScaffold = find
                  .descendant(of: reader, matching: find.byType(Scaffold))
                  .first;
              Rect readerImageRect() {
                final image = tester.renderObject<RenderBox>(readerImage);
                final scaffold = tester.renderObject<RenderBox>(readerScaffold);
                return image.localToGlobal(Offset.zero, ancestor: scaffold) &
                    image.size;
              }

              final readingRect = readerImageRect();
              Navigator.of(tester.element(reader)).pop();
              for (var frame = 0; frame < 40; frame++) {
                await tester.pump(const Duration(milliseconds: 16));
                if (reader.evaluate().isNotEmpty) {
                  expect(
                    readerImageRect(),
                    readingRect,
                    reason:
                        'reading image moved within its scaffold during exit frame $frame',
                  );
                }
                expect(
                  coverInDetailScaffold(),
                  scaffoldCoverRect,
                  reason: 'detail cover moved on return frame $frame',
                );
                expect(
                  tester
                      .getTopLeft(
                        find.byKey(const ValueKey('comic-detail-cover')),
                      )
                      .dy,
                  closeTo(globalCoverTop, 0.01),
                  reason:
                      'detail cover shifted on screen at return frame $frame',
                );
                if (reader.evaluate().isNotEmpty) {
                  expect(rectInDetailScaffold(title), titleRect);
                }
                if (withAudio && !landscapeLongCover) {
                  expect(rectInDetailScaffold(miniPlayer), miniPlayerRect);
                }
              }
              await tester.pumpAndSettle();
              expect(
                MediaQuery.paddingOf(tester.element(detailScaffold.first)),
                detailPadding,
              );
              expect(coverInDetailScaffold(), scaffoldCoverRect);
              final resizedWindowSize = landscapeLongCover
                  ? const Size(844, 414)
                  : const Size(390, 820);
              tester.view.padding = const FakeViewPadding(top: 30, bottom: 20);
              tester.view.viewPadding = const FakeViewPadding(
                top: 30,
                bottom: 20,
              );
              tester.view.physicalSize = resizedWindowSize;
              await tester.pump();
              expect(
                tester.getSize(detailScaffold.first),
                landscapeLongCover
                    ? Size(detailScaffoldSize.width, resizedWindowSize.height)
                    : resizedWindowSize,
              );
              expect(
                MediaQuery.paddingOf(tester.element(detailScaffold.first)),
                landscapeLongCover
                    ? const EdgeInsets.only(top: 30, bottom: 92)
                    : const EdgeInsets.only(top: 30, bottom: 20),
              );
              expect(tester.takeException(), isNull);
            },
          );
        }
      }
    }
  }

  for (final systemGesture in [false, true]) {
    testWidgets(
      'reader return keeps painted pages and cover at their original height (gesture: $systemGesture)',
      (tester) async {
        final modes = <Object?>[];
        final prematureRestores = <double>[];
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
        tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
        addTearDown(tester.view.reset);
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method != 'SystemChrome.setEnabledSystemUIMode') {
              return null;
            }
            modes.add(call.arguments);
            final immersive = call.arguments == 'SystemUiMode.immersiveSticky';
            if (!immersive) {
              final reader = find.byType(ComicReaderScreen);
              if (reader.evaluate().isNotEmpty) {
                final progress = ModalRoute.of(
                  tester.element(reader),
                )!.animation!.value;
                if (progress > 0) prematureRestores.add(progress);
              }
            }
            void deliverInsets(int step) {
              tester.binding.addPostFrameCallback((_) {
                final padding = immersive ? 0.0 : step * 4.0;
                tester.view.padding = FakeViewPadding(
                  top: padding,
                  bottom: padding,
                );
                tester.view.viewPadding = FakeViewPadding(
                  top: padding,
                  bottom: padding,
                );
                tester.view.physicalSize = Size(390, 892 - padding * 2);
                if (!immersive && step < 6) deliverInsets(step + 1);
                tester.binding.scheduleFrame();
              });
            }

            deliverInsets(0);
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        final marker = img.Image(width: 100, height: 160);
        img.fill(marker, color: img.ColorRgb8(255, 0, 255));
        final bytes = Uint8List.fromList(img.encodePng(marker));
        final pageMarker = img.Image(width: 100, height: 160);
        img.fill(pageMarker, color: img.ColorRgb8(0, 255, 0));
        final pageBytes = Uint8List.fromList(img.encodePng(pageMarker));
        await pump(
          tester,
          const Scaffold(body: ComicGrid(comics: [_comic])),
          _Library(),
          _Source(),
          loadImage: (page) async =>
              page.url == 'fixture-cover' ? bytes : pageBytes,
          theme: AppTheme.lightTheme(null),
        );
        await waitForComicCardImage(tester, 'Fixture book');
        await tester.tap(find.text('Fixture book'));
        await tester.pumpAndSettle();
        await waitForDecodedImage(
          tester,
          find.descendant(
            of: find.byKey(const ValueKey('comic-detail-cover')),
            matching: find.byType(Image),
          ),
        );

        Future<int?> paintedCoverTop({bool reader = false}) async {
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(const ValueKey('app-paint')),
          );
          return tester.runAsync<int?>(() async {
            final image = await boundary.toImage();
            final data = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            final width = image.width;
            final height = image.height;
            image.dispose();
            for (var y = 0; y < height; y++) {
              var matching = 0;
              for (var x = 0; x < width; x++) {
                final offset = (y * width + x) * 4;
                final r = data.getUint8(offset);
                final g = data.getUint8(offset + 1);
                final b = data.getUint8(offset + 2);
                if (reader
                    ? g > 80 && g > r * 2 && g > b * 2
                    : r > 80 && b > 80 && r > g * 2 && b > g * 2) {
                  matching++;
                }
              }
              if (matching > 20) return y;
            }
            return null;
          });
        }

        await Scrollable.ensureVisible(
          tester.element(find.text('Start reading')),
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
        await tester.pumpAndSettle();
        final top = await paintedCoverTop();
        expect(top, isNotNull);
        await tester.tap(find.text('Start reading'));
        await tester.pumpAndSettle();
        await waitForDecodedImage(
          tester,
          find
              .descendant(
                of: find.byType(ComicReaderScreen),
                matching: find.byType(Image),
              )
              .first,
        );
        final readerTop = await paintedCoverTop(reader: true);
        expect(readerTop, isNotNull);
        if (systemGesture) {
          Future<void> backEvent(
            String method, [
            Map<String, Object>? arguments,
          ]) => tester.binding.defaultBinaryMessenger.handlePlatformMessage(
            'flutter/backgesture',
            const StandardMethodCodec().encodeMethodCall(
              MethodCall(method, arguments),
            ),
            (_) {},
          );
          await backEvent('startBackGesture', {
            'touchOffset': [5.0, 300.0],
            'progress': 0.0,
            'swipeEdge': 0,
          });
          await tester.pump();
          expect(find.byType(ComicReaderScreen), findsOneWidget);
          await backEvent('updateBackGestureProgress', {
            'touchOffset': [100.0, 340.0],
            'progress': 0.35,
            'swipeEdge': 0,
          });
          await tester.pumpAndSettle();
          await backEvent('cancelBackGesture');
          await tester.pumpAndSettle();
          expect(find.byType(ComicReaderScreen), findsOneWidget);
          expect(modes.last, 'SystemUiMode.immersiveSticky');
          await backEvent('startBackGesture', {
            'touchOffset': [5.0, 300.0],
            'progress': 0.0,
            'swipeEdge': 0,
          });
          await tester.pump();
          await backEvent('commitBackGesture');
        } else {
          Navigator.of(tester.element(find.byType(ComicReaderScreen))).pop();
        }
        var visibleFrames = 0;
        for (var frame = 0; frame < 40; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          if (frame == 0) {
            expect(find.byType(ComicReaderScreen), findsOneWidget);
          }
          final actual = await paintedCoverTop();
          final actualReader = await paintedCoverTop(reader: true);
          if (actualReader != null) {
            expect(
              actualReader,
              closeTo(readerTop!, 1),
              reason:
                  'painted reader shifted vertically at return frame $frame',
            );
          }
          if (actual != null) {
            visibleFrames++;
            expect(
              actual,
              closeTo(top!, 1),
              reason: 'painted return frame $frame',
            );
          }
        }
        expect(visibleFrames, greaterThan(10));
        expect(
          prematureRestores,
          isEmpty,
          reason:
              'native window mode must stay unchanged while the reader is visible',
        );
        expect(
          modes.where((mode) => mode == 'SystemUiMode.edgeToEdge'),
          hasLength(1),
        );
      },
    );
  }

  testWidgets('reader applies system bars with reduced route motion', (
    tester,
  ) async {
    final modes = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
          modes.add(call.arguments);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pump(
      tester,
      const ComicDetailScreen(comic: _comic),
      _Library(),
      _Source(),
      reduceMotion: true,
    );
    await Scrollable.ensureVisible(
      tester.element(find.text('Start reading')),
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start reading'));
    await tester.pumpAndSettle();

    final reader = find.byType(ComicReaderScreen);
    expect(reader, findsOneWidget);
    expect(
      ModalRoute.of(tester.element(reader))!.animation!.status,
      AnimationStatus.completed,
    );
    expect(modes, contains('SystemUiMode.immersiveSticky'));
    Navigator.of(tester.element(reader)).pop();
    await tester.pumpAndSettle();
    expect(modes, contains('SystemUiMode.edgeToEdge'));
  });

  testWidgets('cancelled reader return restores immersive reading', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 796);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
    tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
    addTearDown(tester.view.reset);
    final modes = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
          modes.add(call.arguments);
          final immersive = call.arguments == 'SystemUiMode.immersiveSticky';
          tester.binding.addPostFrameCallback((_) {
            tester.view.physicalSize = Size(390, immersive ? 844 : 796);
            tester.view.padding = immersive
                ? const FakeViewPadding()
                : const FakeViewPadding(top: 24, bottom: 24);
            tester.view.viewPadding = tester.view.padding;
          });
          tester.binding.scheduleFrame();
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pump(
      tester,
      const ComicDetailScreen(comic: _comic),
      _Library(),
      _Source(),
    );
    await Scrollable.ensureVisible(
      tester.element(find.text('Start reading')),
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start reading'));
    await tester.pumpAndSettle();
    final reader = find.byType(ComicReaderScreen);
    final route = ModalRoute.of(tester.element(reader))! as PageRoute<void>;
    route.handleStartBackGesture(progress: 1);
    route.handleUpdateBackGestureProgress(progress: 0);
    await tester.pump();
    route.handleCancelBackGesture();
    await tester.pumpAndSettle();
    expect(reader, findsOneWidget);
    expect(route.animation!.status, AnimationStatus.completed);
    expect(modes.last, 'SystemUiMode.immersiveSticky');
    expect(modes, isNot(contains('SystemUiMode.edgeToEdge')));
    tester.view.physicalSize = const Size(390, 900);
    await tester.pump();
    expect(
      tester.getSize(
        find.descendant(of: reader, matching: find.byType(Scaffold)),
      ),
      const Size(390, 900),
    );
    Navigator.of(tester.element(reader)).pop();
    await tester.pump();
    expect(modes.last, 'SystemUiMode.immersiveSticky');
    await tester.pumpAndSettle();
    expect(modes.last, 'SystemUiMode.edgeToEdge');
  });

  testWidgets(
    'returning to earlier pages preserves their height while reloading',
    (tester) async {
      await StorageService.setString('comic_reading_mode', 'continuous');
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final reload = Completer<Uint8List>();
      final requests = <String, int>{};
      await pump(
        tester,
        const ComicReaderScreen(
          comic: _comic,
          chapter: ComicChapter('one', 'Chapter 1'),
        ),
        _Library(),
        _Source(),
        loadImage: (page) {
          final count = requests.update(
            page.url,
            (v) => v + 1,
            ifAbsent: () => 1,
          );
          return page.url == 'page-0' && count > 1
              ? reload.future
              : Future.value(_png);
        },
      );
      final firstHeight = tester.getSize(find.byType(Image).first).height;
      final controller = tester
          .widget<ScrollablePositionedList>(
            find.byType(ScrollablePositionedList),
          )
          .itemScrollController!;
      controller.jumpTo(index: 6);
      await tester.pumpAndSettle();
      controller.jumpTo(index: 0);
      await tester.pump();
      await tester.pump();
      expect(
        tester.getSize(find.byType(FutureBuilder<Uint8List>).first).height,
        closeTo(firstHeight, .1),
      );
      reload.complete(_png);
      await tester.pumpAndSettle();
    },
  );

  testWidgets('resuming mid-chapter does not abruptly resize an earlier page', (
    tester,
  ) async {
    await StorageService.setString('comic_reading_mode', 'continuous');
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final earlierPage = Completer<Uint8List>();
    var earlierRequested = false;
    await pump(
      tester,
      const ComicReaderScreen(
        comic: _comic,
        chapter: ComicChapter('one', 'Chapter 1'),
        initialPage: 5,
      ),
      _Library(),
      _Source(),
      settle: false,
      loadImage: (page) {
        if (page.url == 'page-4') {
          earlierRequested = true;
          return earlierPage.future;
        }
        return Future.value(_png);
      },
    );
    expect(earlierRequested, isTrue);
    final controller = tester
        .widget<ScrollablePositionedList>(find.byType(ScrollablePositionedList))
        .itemScrollController!;
    controller.jumpTo(index: 4);
    await tester.pump();
    final pageFinder = find.byKey(const ValueKey('comic-page-size-4'));
    final pendingHeight = tester.getSize(pageFinder).height;
    earlierPage.complete(
      Uint8List.fromList(img.encodePng(img.Image(width: 100, height: 300))),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final firstFrameHeight = tester.getSize(pageFinder).height;
    expect(firstFrameHeight, lessThan(pendingHeight + 150));
    await tester.pumpAndSettle();
    expect(tester.getSize(pageFinder).height, closeTo(1170, 1));
  });

  testWidgets('comic download entry disappears when the last task is removed', (
    tester,
  ) async {
    final library = _Library();
    final task = ComicDownloadTask(
      comic: _comic,
      chapter: _comic.chapters.first,
      directory: '',
      status: ComicDownloadStatus.paused,
    );
    library.savedTasks.add(task.toJson());
    final container = await pump(
      tester,
      const ComicScreen(),
      library,
      _Source(),
    );
    expect(find.byTooltip('Download Tasks'), findsOneWidget);
    final downloads = container.read(comicDownloadsProvider);
    await downloads.remove(downloads.tasks.single);
    await tester.pumpAndSettle();
    expect(find.byType(FloatingActionButton), findsNothing);
  });

  testWidgets('comic layout drawer option cycles and persists all layouts', (
    tester,
  ) async {
    await StorageService.setBool('comic_grid', true);
    final container = await pump(
      tester,
      const ComicScreen(),
      _Library(),
      _Source(),
    );
    final pageTitle = find.byKey(const ValueKey('library-page-title'));
    final s = S.of(tester.element(pageTitle));
    expect(container.read(comicLayoutProvider), LayoutType.bigGrid);

    await openComicDrawer(tester);
    final drawer = find.byKey(const ValueKey('library-drawer'));
    final drawerScrollable = find
        .descendant(of: drawer, matching: find.byType(Scrollable))
        .first;
    final layoutTile = find.widgetWithText(ListTile, s.layout);
    await tester.scrollUntilVisible(
      layoutTile,
      250,
      scrollable: drawerScrollable,
    );
    void expectLayoutIcon(IconData icon) {
      final tile = tester.widget<ListTile>(layoutTile);
      expect((tile.leading as Icon).icon, icon);
      expect(tile.trailing, isNull);
      expect(
        Scaffold.of(
          tester.element(find.widgetWithText(ListTile, s.layout)),
        ).isDrawerOpen,
        isTrue,
      );
      for (final label in [s.layoutBigGrid, s.layoutSmallGrid, s.layoutList]) {
        expect(find.text(label), findsNothing);
      }
    }

    expectLayoutIcon(Icons.grid_view);
    final settingsTile = find.widgetWithText(ListTile, s.comicSettings);
    expect(settingsTile, findsOneWidget);
    expect(
      find.descendant(
        of: drawerScrollable,
        matching: find.text(s.comicSettings),
      ),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(settingsTile).dy,
      greaterThan(
        tester.getBottomLeft(find.widgetWithText(ListTile, s.layout)).dy,
      ),
    );
    await tapComicDrawerItem(tester, s.layout);
    await tester.pumpAndSettle();
    expect(container.read(comicLayoutProvider), LayoutType.smallGrid);
    expectLayoutIcon(Icons.grid_on);

    await tapComicDrawerItem(tester, s.layout);
    await tester.pumpAndSettle();
    expect(container.read(comicLayoutProvider), LayoutType.list);
    expectLayoutIcon(Icons.view_list);

    await tapComicDrawerItem(tester, s.layout);
    await tester.pumpAndSettle();
    expect(container.read(comicLayoutProvider), LayoutType.bigGrid);
    expectLayoutIcon(Icons.grid_view);
    await tester.pump();
    expect(StorageService.getString('comic_layout_type'), 'bigGrid');
  });

  testWidgets('comic categories follow Home and open from every library page', (
    tester,
  ) async {
    await pump(tester, const ComicScreen(), _Library(), _Source());
    final pageTitle = find.byKey(const ValueKey('library-page-title'));
    final s = S.of(tester.element(pageTitle));
    for (final page in [0, 1, 2, 3]) {
      if (page != 0) {
        await selectComicPage(tester, page);
        await tester.pumpAndSettle();
      }
      final scaffold = tester.widget<LibraryPageScaffold>(
        find.descendant(
          of: find.byType(ComicScreen),
          matching: find.byType(LibraryPageScaffold),
        ),
      );
      final sections = scaffold.drawerChildren
          .whereType<LibraryDrawerSection>();
      final pages = sections.firstWhere(
        (section) => section.title == s.libraryContent,
      );
      expect(
        pages.children
            .whereType<LibraryDrawerTile>()
            .map((tile) => tile.title)
            .take(2),
        [s.navHome, s.comicCategories],
      );
      final options = sections.firstWhere(
        (section) => section.title == s.libraryBrowseOptions,
      );
      expect(
        options.children.whereType<LibraryDrawerTile>().any(
          (tile) => tile.title == s.comicCategories,
        ),
        isFalse,
      );
      await openComicDrawer(tester);
      await tapComicDrawerItem(tester, s.comicCategories);
      await tester.pumpAndSettle();
      expect(find.byType(ComicCategoryScreen), findsOneWidget);
      expect(find.text('Fixture category'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<PageView>(find.byKey(const ValueKey('comic-tab-pages')))
            .controller!
            .page,
        page,
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('comic settings groups library, downloads and storage', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(tester, const ComicSettingsScreen(), _Library(), _Source());

    final s = S.of(tester.element(find.byType(ComicSettingsScreen)));
    expect(find.text(s.comicReadingAndInterface), findsOneWidget);
    expect(find.text(s.downloadsAndStorage), findsOneWidget);
    expect(find.text(s.downloadTasks), findsOneWidget);

    await tester.tap(find.text(s.downloadTasks));
    await tester.pumpAndSettle();
    expect(find.byType(ComicDownloadScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('comic reader settings restore defaults from the app bar', (
    tester,
  ) async {
    await StorageService.setString('comic_reading_mode', 'continuous');
    await StorageService.setString('comic_screen_orientation', 'landscape');
    await StorageService.setBool('comic_tap_to_turn', false);
    await StorageService.setBool('comic_double_tap_zoom', false);
    await StorageService.setBool('comic_keep_awake', false);
    await StorageService.setInt('comic_auto_page_interval', 12);
    await StorageService.setInt('comic_preload', 10);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = await pump(
      tester,
      const ComicReaderSettingsScreen(),
      _Library(),
      _Source(),
    );

    await tester.tap(find.byTooltip('Restore Default Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();

    expect(StorageService.getString('comic_reading_mode'), 'rightToLeft');
    expect(StorageService.getString('comic_screen_orientation'), 'system');
    expect(StorageService.getBool('comic_tap_to_turn'), isTrue);
    expect(StorageService.getBool('comic_double_tap_zoom'), isTrue);
    expect(StorageService.getBool('comic_keep_awake'), isTrue);
    expect(StorageService.getInt('comic_auto_page_interval'), 5);
    expect(StorageService.getInt('comic_preload'), 3);
    expect(
      container.read(comicReadingModeProvider),
      ComicReadingMode.rightToLeft,
    );
    expect(
      container.read(comicScreenOrientationProvider),
      ComicScreenOrientation.system,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('comic settings opens and persists reader settings', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = await pump(
      tester,
      const ComicSettingsScreen(),
      _Library(),
      _Source(),
    );

    await tester.tap(find.text('Reader settings'));
    await tester.pumpAndSettle();
    expect(find.byType(ComicReaderSettingsScreen), findsOneWidget);
    await tester.tap(find.text('Reading mode'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Left to right'));
    await tester.pumpAndSettle();
    expect(
      container.read(comicReadingModeProvider),
      ComicReadingMode.leftToRight,
    );
    expect(StorageService.getString('comic_reading_mode'), 'leftToRight');

    for (final (title, key) in [
      ('Tap edges to turn pages', 'comic_tap_to_turn'),
      ('Double-tap to zoom', 'comic_double_tap_zoom'),
      ('Keep awake while reading', 'comic_keep_awake'),
    ]) {
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(StorageService.getBool(key), isFalse);
    }
    await tester.tap(find.text('Preload pages'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('5'));
    await tester.pumpAndSettle();
    expect(StorageService.getInt('comic_preload'), 5);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reader settings'));
    await tester.pumpAndSettle();
    expect(find.text('Left to right'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    expect(
      tester
          .widgetList<SwitchListTile>(find.byType(SwitchListTile))
          .every((tile) => !tile.value),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('reader settings mark and save the selected options', (
    tester,
  ) async {
    await StorageService.setString('comic_reading_mode', 'continuous');
    await StorageService.setString('comic_screen_orientation', 'landscape');
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = await pump(
      tester,
      const ComicReaderSettingsScreen(),
      _Library(),
      _Source(),
    );

    Future<void> checkOptions<T>(
      String title,
      List<T> options,
      T initial,
      T next, {
      bool dismissOutside = false,
    }) async {
      final setting = find.text(title);
      await tester.ensureVisible(setting);
      await tester.tap(setting);
      await tester.pumpAndSettle();

      final tiles = find.byType(RadioListTile<T>);
      expect(
        tester.widgetList<RadioListTile<T>>(tiles).map((tile) => tile.value),
        options,
      );
      expect(
        tester
            .widgetList<RadioListTile<T>>(tiles)
            .singleWhere((tile) => tile.selected)
            .value,
        initial,
      );
      await tester.tap(
        find.byWidgetPredicate(
          (widget) => widget is RadioListTile<T> && widget.value == next,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CommonOptionDialog<T>), findsNothing);

      await tester.tap(setting);
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<RadioListTile<T>>(tiles)
            .singleWhere((tile) => tile.selected)
            .value,
        next,
      );
      if (dismissOutside) {
        await tester.tapAt(const Offset(4, 4));
      } else {
        await tester.tap(find.byTooltip('Close'));
      }
      await tester.pumpAndSettle();
      expect(find.byType(CommonOptionDialog<T>), findsNothing);
    }

    await checkOptions<ComicReadingMode>(
      'Reading mode',
      ComicReadingMode.values,
      ComicReadingMode.continuous,
      ComicReadingMode.leftToRight,
    );
    await checkOptions<ComicScreenOrientation>(
      'Screen orientation',
      ComicScreenOrientation.values,
      ComicScreenOrientation.landscape,
      ComicScreenOrientation.portrait,
      dismissOutside: true,
    );
    await checkOptions<int>('Preload pages', [0, 1, 3, 5, 10], 3, 5);

    expect(
      container.read(comicReadingModeProvider),
      ComicReadingMode.leftToRight,
    );
    expect(
      container.read(comicScreenOrientationProvider),
      ComicScreenOrientation.portrait,
    );
    expect(StorageService.getString('comic_reading_mode'), 'leftToRight');
    expect(StorageService.getString('comic_screen_orientation'), 'portrait');
    expect(StorageService.getInt('comic_preload'), 5);
  });

  testWidgets('reader settings apply gestures without losing the page', (
    tester,
  ) async {
    await StorageService.setString('comic_reading_mode', 'leftToRight');
    await StorageService.setBool('comic_double_tap_zoom', false);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(
      tester,
      const ComicReaderScreen(
        comic: _comic,
        chapter: ComicChapter('one', 'Chapter 1'),
        initialPage: 3,
      ),
      _Library(),
      _Source(),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(readerPageValue('4/8'), findsOneWidget);

    await tester.tap(find.byTooltip('Reader settings'));
    await tester.pumpAndSettle();
    expect(find.byType(ComicReaderSettingsScreen), findsOneWidget);
    expect(
      tester
          .widget<SwitchListTile>(
            find.widgetWithText(SwitchListTile, 'Double-tap to zoom'),
          )
          .value,
      isFalse,
    );
    await tester.tap(find.text('Double-tap to zoom'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tap edges to turn pages'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(readerPageValue('4/8'), findsOneWidget);

    final view = find.byKey(const ValueKey('comic-page-zoom-3'));
    final transform = tester
        .widget<InteractiveViewer>(
          find.descendant(of: view, matching: find.byType(InteractiveViewer)),
        )
        .transformationController!;
    await doubleTapAt(tester, tester.getCenter(view));
    await tester.pumpAndSettle();
    expect(transform.value.getMaxScaleOnAxis(), greaterThan(1));
    expect(StorageService.getBool('comic_double_tap_zoom'), isTrue);

    await tester.tapAt(const Offset(25, 420));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(readerPageValue('4/8'), findsOneWidget);
    expect(
      tester
          .widget<AnimatedSlide>(
            find.byKey(const ValueKey('comic-reader-top-controls')),
          )
          .offset,
      const Offset(0, -1),
    );
    expect(StorageService.getBool('comic_tap_to_turn'), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('comic settings selects the shared small-grid preference', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = await pump(
      tester,
      const ComicSettingsScreen(),
      _Library(),
      _Source(),
    );

    await tester.tap(find.text('Layout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Small grid'));
    await tester.pumpAndSettle();

    expect(container.read(comicLayoutProvider), LayoutType.smallGrid);
    expect(StorageService.getString('comic_layout_type'), 'smallGrid');
    expect(find.text('Small grid'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('comic source login form opens in debug mode', (tester) async {
    final source = PicaSource(ComicHttp('picacg'));
    addTearDown(source.http.dispose);
    await pump(
      tester,
      ComicSourceSettingsScreen(source: source),
      _Library(),
      _Source(),
    );

    expect(find.byType(TextField), findsNWidgets(4));
    expect(tester.takeException(), isNull);
  });

  test('comic layout preference restores and migrates legacy values', () async {
    final legacyList = ProviderContainer();
    addTearDown(legacyList.dispose);
    expect(legacyList.read(comicLayoutProvider), LayoutType.list);

    await StorageService.setBool('comic_grid', true);
    final legacyGrid = ProviderContainer();
    addTearDown(legacyGrid.dispose);
    expect(legacyGrid.read(comicLayoutProvider), LayoutType.bigGrid);

    await StorageService.setString(
      'comic_layout_type',
      LayoutType.smallGrid.name,
    );
    final restored = ProviderContainer();
    addTearDown(restored.dispose);
    expect(restored.read(comicLayoutProvider), LayoutType.smallGrid);
  });

  test(
    'comic page size defaults to 40 and persists independently of audio',
    () async {
      final audio = ProviderContainer();
      addTearDown(audio.dispose);
      await audio.read(pageSizeProvider.notifier).updatePageSize(20);
      final initial = ProviderContainer();
      addTearDown(initial.dispose);
      expect(initial.read(comicPageSizeProvider), 40);
      initial.read(comicPageSizeProvider.notifier).setPageSize(60);
      await Future<void>.delayed(Duration.zero);

      final restored = ProviderContainer();
      addTearDown(restored.dispose);
      expect(restored.read(comicPageSizeProvider), 60);

      expect(audio.read(pageSizeProvider), 20);
    },
  );

  testWidgets('comic settings change the collection page size', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = await pump(
      tester,
      const ComicSettingsScreen(),
      _Library(),
      _Source(),
    );
    final pageSize = find.text('Items Per Page');
    await tester.ensureVisible(pageSize);
    await tester.tap(pageSize);
    await tester.pumpAndSettle();
    expect(find.byType(CommonOptionDialog<int>), findsOneWidget);
    expect(find.text('40'), findsOneWidget);
    expect(find.text('20'), findsOneWidget);
    expect(find.text('60'), findsOneWidget);
    expect(find.text('100'), findsOneWidget);
    final selectedOption = tester.widget<RadioListTile<int>>(
      find.ancestor(
        of: find.text('40'),
        matching: find.byType(RadioListTile<int>),
      ),
    );
    expect(selectedOption.selected, isTrue);
    await tester.tap(find.text('60').last);
    await tester.pumpAndSettle();

    expect(container.read(comicPageSizeProvider), 60);
    expect(find.text('60 items per page'), findsOneWidget);
  });

  testWidgets('unknown comic total keeps paging without a jump action', (
    tester,
  ) async {
    var previousCalls = 0;
    await pump(
      tester,
      Scaffold(
        body: PaginationBar(
          currentPage: 2,
          pageSize: 40,
          totalCount: null,
          hasMore: true,
          isLoading: false,
          onPreviousPage: () => previousCalls++,
          onNextPage: () {},
        ),
      ),
      _Library(),
      _Source(),
    );

    expect(find.text('2'), findsOneWidget);
    expect(find.byIcon(Icons.edit_location_alt), findsNothing);
    await tester.tap(find.text('Previous'));
    expect(previousCalls, 1);
  });

  testWidgets('unknown comic total jumps only within visited pages', (
    tester,
  ) async {
    final jumpedPages = <int>[];
    await pump(
      tester,
      Scaffold(
        body: PaginationBar(
          currentPage: 2,
          pageSize: 40,
          totalCount: null,
          jumpMaxPage: 5,
          hasMore: true,
          isLoading: false,
          onPreviousPage: () {},
          onNextPage: () {},
          onGoToPage: jumpedPages.add,
        ),
      ),
      _Library(),
      _Source(),
    );

    await tester.tap(find.byIcon(Icons.edit_location_alt));
    await tester.pumpAndSettle();
    expect(find.text('Page (1-5)'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '6');
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Jump'),
      ),
    );
    expect(jumpedPages, isEmpty);
    await tester.enterText(find.byType(TextField), '5');
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Jump'),
      ),
    );

    expect(jumpedPages, [5]);
  });

  for (final search in [false, true]) {
    final entry = search ? 'paged search' : 'home';
    testWidgets('comic first-page states on $entry', (tester) async {
      final firstRequest = Completer<ComicResult>();
      final retryRequest = Completer<ComicResult>();
      final source = _Source()
        ..searchGates[1] = firstRequest
        ..searchGates[2] = retryRequest;
      final screen = search
          ? const ComicSearchScreen(
              initialSource: 'fixture',
              initialQuery: 'book',
            )
          : const ComicScreen();
      await pump(tester, screen, _Library(), source, settle: false);
      final s = S.of(tester.element(find.byWidget(screen)));
      final empty = find.text(s.comicNoResults);
      final retry = find.text(s.retry);

      void expectLoading() {
        expect(
          find.byType(LinearProgressIndicator),
          search ? findsOneWidget : findsNothing,
        );
        expect(
          find.byType(CircularProgressIndicator),
          search ? findsNothing : findsOneWidget,
        );
        expect(empty, findsNothing);
        expect(find.text(s.comicLoginRequired), findsNothing);
        expect(retry, findsNothing);
      }

      expectLoading();
      firstRequest.completeError(
        const ComicSourceException('', loginRequired: true),
      );
      await tester.pumpAndSettle();
      expect(find.text(s.comicLoginRequired), findsOneWidget);
      expect(find.widgetWithText(TextButton, s.comicSettings), findsOneWidget);
      expect(empty, findsNothing);

      await tester.tap(retry);
      await tester.pump();
      expectLoading();

      retryRequest.complete(const ComicResult([]));
      await tester.pumpAndSettle();
      expect(empty, findsOneWidget);
      expect(retry, findsNothing);
    });
  }

  for (final layout in [LayoutType.bigGrid, LayoutType.smallGrid]) {
    for (final search in [false, true]) {
      testWidgets(
        'comic long paging error scrolls without jumping ($layout, search=$search)',
        (tester) async {
          await StorageService.setString('comic_layout_type', layout.name);
          tester.view.physicalSize = const Size(390, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final comics = List.generate(
            40,
            (i) => Comic(
              source: 'fixture',
              id: 'error-$i',
              title: 'Book $i',
              cover: 'error-cover-$i',
            ),
          );
          final gate = Completer<ComicResult>();
          final _Source source;
          if (search) {
            source = _PaginatedSearchSource(comics, [])..secondPageGate = gate;
          } else {
            source = _PaginatedSource(comics, [])..secondPageGate = gate;
          }
          await pump(
            tester,
            search
                ? const ComicSearchScreen(
                    initialSource: 'fixture',
                    initialQuery: 'book',
                  )
                : const ComicScreen(),
            _Library(),
            source,
            textScale: 1.5,
          );
          final scrollable = find.descendant(
            of: find.byType(ComicGrid),
            matching: find.byType(Scrollable),
          );
          final position = tester.state<ScrollableState>(scrollable).position;
          await tester.scrollUntilVisible(
            find.text('Next').hitTestable(),
            500,
            scrollable: scrollable,
          );
          await tester.tap(find.text('Next'));
          await tester.pump();
          gate.completeError(
            ComicSourceException(
              List.generate(
                160,
                (i) => 'Paging failure $i: source unavailable',
              ).join('\n'),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byType(MaterialBanner), findsOneWidget);
          for (var step = 0; step < 15; step++) {
            final before = position.pixels;
            await tester.drag(scrollable, const Offset(0, -240));
            await tester.pumpAndSettle();
            expect(position.pixels, greaterThanOrEqualTo(before));
          }
          tester.view.physicalSize = const Size(844, 390);
          await tester.pumpAndSettle();
          final before = position.pixels;
          await tester.drag(scrollable, const Offset(0, -240));
          await tester.pumpAndSettle();
          expect(position.pixels, greaterThanOrEqualTo(before));
          expect(
            tester.widget<ComicGrid>(find.byType(ComicGrid)).comics.first.id,
            'error-0',
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
    testWidgets(
      'ComicScreen keeps covers stable during fast down and reverse scroll in $layout',
      (tester) async {
        await StorageService.setString('comic_layout_type', layout.name);
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final firstPage = List.generate(
          48,
          (i) => Comic(
            source: 'fixture',
            id: 'first-$i',
            title: 'First $i',
            cover: 'first-cover-$i',
          ),
        );
        final secondPage = List.generate(
          24,
          (i) => Comic(
            source: 'fixture',
            id: 'second-$i',
            title: 'Second $i',
            cover: 'second-cover-$i',
          ),
        );
        final source = _PaginatedSource(firstPage, secondPage);
        final firstCoverReload = Completer<Uint8List>();
        final firstCoverReloadStarted = Completer<void>();
        var firstCoverRequests = 0;
        await pump(
          tester,
          const ComicScreen(),
          _Library(),
          source,
          loadImage: (page) {
            if (page.url == 'first-cover-0') {
              firstCoverRequests++;
              if (firstCoverRequests > 1) {
                if (!firstCoverReloadStarted.isCompleted) {
                  firstCoverReloadStarted.complete();
                }
                return firstCoverReload.future;
              }
            }
            return Future.value(_png);
          },
          settle: false,
        );
        await tester.pumpAndSettle();
        final firstCard = find
            .ancestor(of: find.text('First 0'), matching: find.byType(Card))
            .first;
        final firstCardRect = tester.getRect(firstCard);
        final firstCardContentTop = firstCardRect.top;
        final firstCardLeft = firstCardRect.left;
        final anchorTitle = layout == LayoutType.smallGrid
            ? 'First 3'
            : 'First 2';
        final anchor = find
            .ancestor(of: find.text(anchorTitle), matching: find.byType(Card))
            .first;
        final anchorRect = tester.getRect(anchor);
        final anchorContentTop = anchorRect.top;
        final anchorLeft = anchorRect.left;

        final grid = find.byType(ComicGrid);
        final scrollable = find.descendant(
          of: grid,
          matching: find.byType(Scrollable),
        );
        expect(scrollable, findsOneWidget);
        final position = tester.state<ScrollableState>(scrollable).position;
        await tester.fling(scrollable, const Offset(0, -1800), 12000);
        await tester.pumpAndSettle();
        expect(position.pixels, greaterThan(1000));
        expect(source.cursors, [null]);

        final reverseGesture = await tester.startGesture(
          tester.getCenter(scrollable),
        );
        final offsets = <double>[position.pixels];
        final anchorContentTops = <double>[];
        final anchorLefts = <double>[];
        var reloadFrames = 0;
        var anchorWasObserved = false;
        void recordAnchor() {
          final currentAnchor = find.ancestor(
            of: find.text(anchorTitle),
            matching: find.byType(Card),
          );
          if (currentAnchor.evaluate().isEmpty) return;
          anchorWasObserved = true;
          final rect = tester.getRect(currentAnchor.first);
          anchorContentTops.add(rect.top + position.pixels);
          anchorLefts.add(rect.left);
        }

        for (var frame = 0; frame < 180; frame++) {
          if (position.pixels > 0) {
            await reverseGesture.moveBy(const Offset(0, 64));
          }
          await tester.pump(const Duration(milliseconds: 16));
          offsets.add(position.pixels);
          recordAnchor();
          if (firstCoverReloadStarted.isCompleted &&
              !firstCoverReload.isCompleted) {
            reloadFrames++;
            if (reloadFrames == 6) firstCoverReload.complete(_png);
          }
        }
        await reverseGesture.up();
        while (firstCoverReloadStarted.isCompleted &&
            !firstCoverReload.isCompleted &&
            reloadFrames < 6) {
          await tester.pump(const Duration(milliseconds: 16));
          offsets.add(position.pixels);
          recordAnchor();
          reloadFrames++;
        }
        if (!firstCoverReload.isCompleted) firstCoverReload.complete(_png);
        await tester.pump();
        recordAnchor();
        await tester.pumpAndSettle();

        expect(firstCoverReloadStarted.isCompleted, isFalse);
        expect(firstCoverRequests, 1);
        expect(anchorWasObserved, isTrue);
        expect(offsets, isNotEmpty);
        for (var i = 1; i < offsets.length; i++) {
          expect(offsets[i], lessThanOrEqualTo(offsets[i - 1] + 0.5));
        }
        expect(anchorContentTops, isNotEmpty);
        for (final top in anchorContentTops) {
          expect(top, closeTo(anchorContentTop, 3));
        }
        for (final left in anchorLefts) {
          expect(left, closeTo(anchorLeft, 1));
        }
        final restoredCard = tester.getRect(firstCard);
        expect(restoredCard.top, closeTo(firstCardContentTop, 3));
        expect(restoredCard.left, closeTo(firstCardLeft, 1));
        final next = find.text('Next');
        expect(next.hitTestable(), findsNothing);
        await tester.scrollUntilVisible(
          next.hitTestable(),
          400,
          scrollable: scrollable,
        );
        expect(next.hitTestable(), findsOneWidget);
        await tester.tap(next);
        await pumpFrames(tester);
        expect(tester.widget<ComicGrid>(grid).comics.first.id, 'first-40');
        expect(source.cursors, [null, 'second-page']);
        final previous = find.text('Previous');
        expect(previous.hitTestable(), findsNothing);
        await tester.scrollUntilVisible(
          previous.hitTestable(),
          400,
          scrollable: scrollable,
        );
        expect(
          tester.widget<PaginationBar>(find.byType(PaginationBar)).isLoading,
          isFalse,
        );
        await tester.tap(previous);
        await pumpFrames(tester);
        expect(tester.widget<ComicGrid>(grid).comics.first.id, 'first-0');
        expect(source.cursors, [null, 'second-page']);
        expect(find.text('First 0'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('changing comic page size returns the collection to page one', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final source = _PaginatedSource(
      List.generate(
        48,
        (i) => Comic(
          source: 'fixture',
          id: 'size-first-$i',
          title: 'Size first $i',
          cover: 'size-first-cover-$i',
        ),
      ),
      List.generate(
        24,
        (i) => Comic(
          source: 'fixture',
          id: 'size-second-$i',
          title: 'Size second $i',
          cover: 'size-second-cover-$i',
        ),
      ),
    );
    final container = await pump(
      tester,
      const ComicScreen(),
      _Library(),
      source,
    );

    final pagination = find.byType(PaginationBar);
    final next = find.text('Next');
    final grid = find.byType(ComicGrid);
    final scrollable = find.descendant(
      of: grid,
      matching: find.byType(Scrollable),
    );
    expect(next.hitTestable(), findsNothing);
    await tester.scrollUntilVisible(
      next.hitTestable(),
      400,
      scrollable: scrollable,
    );
    expect(next.hitTestable(), findsOneWidget);
    await tester.tap(next);
    await pumpFrames(tester);
    expect(tester.widget<ComicGrid>(grid).comics.first.id, 'size-first-40');
    expect(find.text('Previous').hitTestable(), findsNothing);
    final position = tester.state<ScrollableState>(scrollable).position;
    expect(position.pixels, closeTo(0, 0.1));

    final pageTwo = find.descendant(of: pagination, matching: find.text('2'));
    await tester.scrollUntilVisible(
      pageTwo.hitTestable(),
      400,
      scrollable: scrollable,
    );
    expect(tester.widget<PaginationBar>(pagination).isLoading, isFalse);
    expect(
      find.descendant(of: pagination, matching: find.text('2')),
      findsOneWidget,
    );
    expect(source.cursors, [null, 'second-page']);

    position.jumpTo(position.pixels.clamp(1, 300));
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(0));

    container.read(comicPageSizeProvider.notifier).setPageSize(20);
    await tester.pumpAndSettle();

    final resetPosition = tester.state<ScrollableState>(scrollable).position;
    expect(resetPosition.pixels, closeTo(0, 0.1));
    expect(find.text('Size first 0'), findsOneWidget);
    final pageOne = find.descendant(of: pagination, matching: find.text('1'));
    await tester.scrollUntilVisible(
      pageOne.hitTestable(),
      400,
      scrollable: scrollable,
    );
    expect(pageOne, findsOneWidget);
    expect(find.byIcon(Icons.edit_location_alt), findsNothing);
    expect(source.cursors, [null, 'second-page', null]);
  });

  testWidgets('comic jump returns to a page that was already displayed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final source = _PaginatedSource(
      List.generate(
        48,
        (i) => Comic(
          source: 'fixture',
          id: 'jump-first-$i',
          title: 'Jump first $i',
          cover: 'jump-first-cover-$i',
        ),
      ),
      List.generate(
        24,
        (i) => Comic(
          source: 'fixture',
          id: 'jump-second-$i',
          title: 'Jump second $i',
          cover: 'jump-second-cover-$i',
        ),
      ),
    );
    await pump(tester, const ComicScreen(), _Library(), source);

    final grid = find.byType(ComicGrid);
    final scrollable = find.descendant(
      of: grid,
      matching: find.byType(Scrollable),
    );
    expect(find.byIcon(Icons.edit_location_alt), findsNothing);
    final next = find.text('Next');
    await tester.scrollUntilVisible(
      next.hitTestable(),
      400,
      scrollable: scrollable,
    );
    expect(find.byIcon(Icons.edit_location_alt), findsNothing);
    await tester.tap(next);
    await pumpFrames(tester);
    expect(tester.widget<ComicGrid>(grid).comics.first.id, 'jump-first-40');

    final previous = find.text('Previous');
    await tester.scrollUntilVisible(
      previous.hitTestable(),
      400,
      scrollable: scrollable,
    );
    expect(find.byIcon(Icons.edit_location_alt).hitTestable(), findsOneWidget);
    await tester.tap(previous);
    await pumpFrames(tester);
    expect(tester.widget<ComicGrid>(grid).comics.first.id, 'jump-first-0');

    final jump = find.byIcon(Icons.edit_location_alt);
    await tester.scrollUntilVisible(
      jump.hitTestable(),
      400,
      scrollable: scrollable,
    );
    await tester.tap(jump);
    await tester.pumpAndSettle();
    expect(find.text('Page (1-2)'), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '2',
    );
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Jump'),
      ),
    );
    await pumpFrames(tester);

    expect(tester.widget<ComicGrid>(grid).comics.first.id, 'jump-first-40');
    expect(source.cursors, [null, 'second-page']);
    await tester.scrollUntilVisible(
      previous.hitTestable(),
      400,
      scrollable: scrollable,
    );
    expect(
      tester.widget<PaginationBar>(find.byType(PaginationBar)).isLoading,
      isFalse,
    );
  });

  testWidgets('ComicScreen does not show a new page at the old scroll offset', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final source = _PaginatedSource(
      List.generate(
        40,
        (i) => Comic(
          source: 'fixture',
          id: 'transition-first-$i',
          title: 'Transition first $i',
          cover: 'transition-first-cover-$i',
        ),
      ),
      List.generate(
        40,
        (i) => Comic(
          source: 'fixture',
          id: 'transition-second-$i',
          title: 'Transition second $i',
          cover: i >= 35
              ? 'transition-first-cover-${35 + (i - 35) % 5}'
              : 'transition-second-cover-$i',
        ),
      ),
    );
    final slowFirstCover = Completer<Uint8List>();
    await pump(
      tester,
      const ComicScreen(),
      _Library(),
      source,
      loadImage: (page) => page.url == 'transition-second-cover-0'
          ? slowFirstCover.future
          : Future.value(Uint8List.fromList(_png)),
    );

    final grid = find.byType(ComicGrid);
    final scrollable = find.descendant(
      of: grid,
      matching: find.byType(Scrollable),
    );
    final next = find.text('Next');
    await tester.scrollUntilVisible(
      next.hitTestable(),
      400,
      scrollable: scrollable,
    );
    final position = tester.state<ScrollableState>(scrollable).position;
    final previousOffset = position.pixels;
    expect(previousOffset, greaterThan(0));

    final gesture = await tester.startGesture(tester.getCenter(next));
    await gesture.up();
    await tester.pump(Duration.zero);

    final pageTwoTitles = find.byWidgetPredicate(
      (widget) =>
          widget is Text &&
          widget.data?.startsWith('Transition second ') == true,
    );
    final displacedFrames = <String>[];
    void recordDisplacedPage() {
      final titles = pageTwoTitles.hitTestable().evaluate().toList();
      final gridItems = tester.widget<ComicGrid>(grid).comics;
      final isPageTwo = gridItems.first.id.startsWith('transition-second-');
      if (isPageTwo && position.pixels > 1) {
        displacedFrames.add(
          'offset=${position.pixels.toStringAsFixed(1)}, '
          'page=${gridItems.first.id}, '
          'visible=${titles.map((element) => (element.widget as Text).data).toList()}',
        );
      }
    }

    recordDisplacedPage();
    for (var frame = 0; frame < 20 && position.pixels > 1; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      recordDisplacedPage();
    }

    expect(source.cursors, [null, 'second-page']);
    expect(
      displacedFrames,
      isEmpty,
      reason:
          'New-page rows must not replace the old page until the existing '
          'scroll offset $previousOffset has reached the top. Observed: '
          '$displacedFrames',
    );
    expect(position.pixels, closeTo(0, 1));
    if (!slowFirstCover.isCompleted) slowFirstCover.complete(_png);
    await tester.pump();
    await waitForComicCardImage(tester, 'Transition second 0');
    expectComicCardReady(tester, 'Transition second 0');
    await tester.scrollUntilVisible(
      next.hitTestable(),
      400,
      scrollable: scrollable,
    );
    expect(
      tester.widget<PaginationBar>(find.byType(PaginationBar)).isLoading,
      isFalse,
    );
    expect(
      tester.widget<ComicGrid>(grid).comics.first.id,
      'transition-second-0',
    );
  });

  testWidgets('comic search actions are separate and sort updates live', (
    tester,
  ) async {
    final source = _SortedSource();
    await pump(
      tester,
      const ComicSearchScreen(initialSource: 'fixture', initialQuery: 'book'),
      _Library(),
      source,
    );

    final s = S.of(tester.element(find.byType(ComicSearchScreen)));
    final sortButton = find.byKey(const ValueKey('comic-search-sort-button'));
    final layoutButton = find.byKey(
      const ValueKey('comic-search-layout-toggle'),
    );
    expect(layoutButton, findsOneWidget);
    expect(sortButton, findsOneWidget);
    expect(comicAdvancedFilterButton(tester), findsOneWidget);
    expect(source.sortRequests, [null]);
    final appBarFinder = find.byType(AppBar);
    final appBar = tester.widget<AppBar>(appBarFinder);
    final buttons = tester
        .widgetList<IconButton>(
          find.descendant(of: appBarFinder, matching: find.byType(IconButton)),
        )
        .toList();
    expect(appBar.centerTitle, isFalse);
    expect(appBar.leadingWidth, 48);
    expect(
      tester
          .getCenter(
            find.descendant(of: appBarFinder, matching: find.text(s.search)),
          )
          .dx,
      lessThan(tester.getRect(appBarFinder).center.dx),
    );
    expect(buttons.map((button) => (button.icon as Icon).icon), [
      Icons.view_list,
      Icons.sort,
      Icons.tune,
      Icons.history,
    ]);
    expect(
      buttons.every(
        (button) => button.visualDensity == const VisualDensity(horizontal: -2),
      ),
      isTrue,
    );

    for (final icon in [Icons.grid_view, Icons.grid_on, Icons.view_list]) {
      await tester.tap(layoutButton);
      await tester.pumpAndSettle();
      expect((tester.widget<IconButton>(layoutButton).icon as Icon).icon, icon);
    }

    await tester.tap(sortButton);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ChoiceChip, 'Newest'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Oldest'), findsOneWidget);
    final dialogRect = tester.getRect(find.byType(Dialog));
    final physicalSize = tester.view.physicalSize;
    final pixelRatio = tester.view.devicePixelRatio;
    expect(
      dialogRect.center.dx,
      closeTo(physicalSize.width / pixelRatio / 2, 1),
    );
    expect(
      dialogRect.center.dy,
      closeTo(physicalSize.height / pixelRatio / 2, 1),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ChoiceChip, 'Oldest'), findsNothing);

    await tester.tap(sortButton);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Oldest'));
    await tester.pumpAndSettle();
    expect(source.sortRequests.last, 'da');
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Oldest'))
          .selected,
      isTrue,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ChoiceChip, 'Oldest'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('comic category search history toggles without searching again', (
    tester,
  ) async {
    final source = _Source();
    await pump(
      tester,
      const ComicSearchScreen(
        initialSource: 'fixture',
        category: ComicCategory('fixture-category', 'Fixture category'),
      ),
      _Library(),
      source,
    );
    await waitForFinder(tester, find.text(_comic.title));

    final s = S.of(tester.element(find.byType(ComicSearchScreen)));
    final history = find.byKey(const ValueKey('comic-search-history-toggle'));
    final searches = source.searches;
    expect(history.hitTestable(), findsOneWidget);
    expect(tester.widget<IconButton>(history).tooltip, s.searchHistory);
    expect(find.byType(SearchHistorySection), findsNothing);

    await tester.tap(history);
    await tester.pumpAndSettle();
    expect(find.byType(SearchHistorySection), findsOneWidget);
    expect(find.text(_comic.title), findsNothing);
    expect(tester.widget<IconButton>(history).tooltip, s.close);

    await tester.tap(history);
    await tester.pumpAndSettle();
    expect(find.byType(SearchHistorySection), findsNothing);
    expect(find.text(_comic.title), findsOneWidget);
    expect(tester.widget<IconButton>(history).tooltip, s.searchHistory);
    expect(source.searches, searches);
    expect(tester.takeException(), isNull);
  });

  testWidgets('comic search history toggles without clearing the result', (
    tester,
  ) async {
    final source = _Source();
    await pump(
      tester,
      const ComicSearchScreen(initialSource: 'fixture', initialQuery: 'book'),
      _Library(),
      source,
    );
    await waitForFinder(tester, find.text(_comic.title));

    final s = S.of(tester.element(find.byType(ComicSearchScreen)));
    final input = find.byKey(const ValueKey('comic-search-input'));
    final historyToggle = find.byKey(
      const ValueKey('comic-search-history-toggle'),
    );
    expect(tester.widget<TextField>(input).controller!.text, 'book');
    expect(find.byType(ComicGrid), findsOneWidget);

    await tester.tap(historyToggle);
    await tester.pumpAndSettle();
    expect(find.byType(SearchHistorySection), findsOneWidget);
    expect(tester.widget<IconButton>(historyToggle).tooltip, s.close);

    await tester.tap(historyToggle);
    await tester.pumpAndSettle();
    expect(find.byType(SearchHistorySection), findsNothing);
    expect(tester.widget<IconButton>(historyToggle).tooltip, s.searchHistory);
    expect(find.byType(ComicGrid), findsOneWidget);
    expect(find.text(_comic.title), findsOneWidget);
    expect(tester.widget<TextField>(input).controller!.text, 'book');
    expect(source.searches, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('comic filters search a typed query immediately', (tester) async {
    final source = _Source();
    final other = _Source('other');
    await pump(
      tester,
      const ComicSearchScreen(initialSource: 'fixture'),
      _Library(),
      source,
      other: other,
    );
    final input = find.byKey(const ValueKey('comic-search-input'));
    await tester.enterText(input, 'multi query');
    await tester.tap(comicAdvancedFilterButton(tester));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Grouped results'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await waitForFinder(tester, find.text('Other book'));

    expect(source.searchQueries, ['multi query']);
    expect(other.searchQueries, ['multi query']);
    expect(find.byType(SearchHistorySection), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('comic grouped search applies selected source targets', (
    tester,
  ) async {
    final source = _Source();
    final other = _Source('other');
    await pump(
      tester,
      const ComicSearchScreen(initialSource: 'fixture', initialQuery: 'book'),
      _Library(),
      source,
      other: other,
    );
    await waitForFinder(tester, find.text(_comic.title));

    await tester.tap(comicAdvancedFilterButton(tester));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Grouped results'));
    await waitForFinder(tester, find.text('Other book'));
    expect(other.searchQueries, ['book']);

    final otherTarget = find.widgetWithText(CheckboxListTile, 'Other');
    expect(tester.widget<CheckboxListTile>(otherTarget).value, isTrue);
    await tester.tap(otherTarget);
    await tester.pumpAndSettle();

    expect(tester.widget<CheckboxListTile>(otherTarget).value, isFalse);
    expect(source.searchQueries, ['book', 'book', 'book']);
    expect(other.searchQueries, ['book']);
    expect(find.text('Fixture book'), findsOneWidget);
    expect(find.text('Other book'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('comic search header scrolls above the landscape keyboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(
      tester,
      const ComicSearchScreen(initialSource: 'fixture', initialQuery: 'book'),
      _Library(),
      _Source(),
    );
    await waitForFinder(tester, find.text(_comic.title));

    final input = find.byKey(const ValueKey('comic-search-input'));
    await tester.tap(input);
    tester.view.viewInsets = const FakeViewPadding(bottom: 180);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(ComicGrid)).height, greaterThan(0));
    final selected = find.byKey(
      const ValueKey('comic-search-selected-conditions'),
    );
    await tester.ensureVisible(selected);
    await tester.pumpAndSettle();
    expect(selected.hitTestable(), findsOneWidget);
    await tester.ensureVisible(input);
    await tester.pumpAndSettle();
    expect(input.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('comic search preserves card layout while loading and resizing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await StorageService.setString(
      ComicLayoutNotifier.preferenceKey,
      LayoutType.smallGrid.name,
    );
    final source = _Source();
    final gate = Completer<ComicResult>();
    source.searchGates[2] = gate;
    final container = await pump(
      tester,
      const ComicSearchScreen(initialSource: 'fixture', initialQuery: 'book'),
      _Library(),
      source,
    );
    await waitForFinder(tester, find.text(_comic.title));
    expect(container.read(comicLayoutProvider), LayoutType.smallGrid);

    final input = find.byKey(const ValueKey('comic-search-input'));
    await tester.enterText(input, 'next query');
    await tester.tap(find.byKey(const ValueKey('comic-search-submit')));
    await pumpFrames(tester, frames: 3);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(
      tester.widget<ComicGrid>(find.byType(ComicGrid)).comics.single.id,
      'book',
    );

    tester.view.physicalSize = const Size(840, 800);
    await tester.pump();
    await pumpFrames(tester, frames: 3);
    expect(find.byType(ComicGrid), findsOneWidget);
    expect(container.read(comicLayoutProvider), LayoutType.smallGrid);
    expect(tester.widget<TextField>(input).controller!.text, 'next query');
    expect(tester.takeException(), isNull);

    gate.complete(
      const ComicResult([
        Comic(source: 'fixture', id: 'next-query', title: 'Next query'),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.text('Next query'), findsOneWidget);
    expect(container.read(comicLayoutProvider), LayoutType.smallGrid);
  });

  testWidgets('comic search keeps previous results after failure and retries', (
    tester,
  ) async {
    final source = _Source();
    final gate = Completer<ComicResult>();
    source.searchGates[2] = gate;
    await pump(
      tester,
      const ComicSearchScreen(initialSource: 'fixture', initialQuery: 'book'),
      _Library(),
      source,
    );
    final s = S.of(tester.element(find.byType(ComicSearchScreen)));
    final grid = find.byType(ComicGrid);
    expect(tester.widget<ComicGrid>(grid).comics.single.id, 'book');

    await tester.enterText(
      find.byKey(const ValueKey('comic-search-input')),
      'new query',
    );
    await tester.tap(find.byKey(const ValueKey('comic-search-submit')));
    await pumpFrames(tester, frames: 2);
    expect(find.text(s.searchUpdating), findsOneWidget);
    expect(tester.widget<ComicGrid>(grid).comics.single.id, 'book');

    gate.completeError(const ComicSourceException('temporary failure'));
    await tester.pumpAndSettle();
    expect(find.text(s.searchUpdateFailedShowingPrevious), findsOneWidget);
    expect(tester.widget<ComicGrid>(grid).comics.single.id, 'book');

    final retry = find.descendant(
      of: find.byType(MaterialBanner),
      matching: find.text(s.retry),
    );
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(source.searchQueries, ['book', 'new query', 'new query']);
    expect(find.text(s.searchUpdateFailedShowingPrevious), findsNothing);
    expect(tester.widget<ComicGrid>(grid).comics.single.id, 'book');
  });

  testWidgets('comic search success with no results replaces old results', (
    tester,
  ) async {
    final source = _Source();
    final gate = Completer<ComicResult>();
    source.searchGates[2] = gate;
    await pump(
      tester,
      const ComicSearchScreen(initialSource: 'fixture', initialQuery: 'book'),
      _Library(),
      source,
    );
    final grid = find.byType(ComicGrid);
    expect(tester.widget<ComicGrid>(grid).comics.single.id, 'book');

    await tester.enterText(
      find.byKey(const ValueKey('comic-search-input')),
      'no matches',
    );
    await tester.tap(find.byKey(const ValueKey('comic-search-submit')));
    await pumpFrames(tester, frames: 2);
    expect(tester.widget<ComicGrid>(grid).comics.single.id, 'book');

    gate.complete(const ComicResult([]));
    await tester.pumpAndSettle();
    expect(tester.widget<ComicGrid>(grid).comics, isEmpty);
    expect(
      find.text(
        S.of(tester.element(find.byType(ComicSearchScreen))).comicNoResults,
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'comic filters skip empty queries and retry partial source results',
    (tester) async {
      final source = _Source();
      final other = _Source('other')..fail = true;
      final library = _Library();
      await pump(
        tester,
        const ComicSearchScreen(initialSource: 'fixture'),
        library,
        source,
        other: other,
      );

      await tester.tap(comicAdvancedFilterButton(tester));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Grouped results'));
      await tester.pumpAndSettle();
      expect(source.searches, 0);
      expect(other.searches, 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('comic-search-input')),
        'multi query',
      );
      expect(source.searches, 0);
      expect(other.searches, 0);
      await tester.tap(find.byKey(const ValueKey('comic-search-submit')));
      await tester.pumpAndSettle();
      expect(comicAdvancedFilterButton(tester), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'Fixture'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'Other'), findsOneWidget);
      expect(find.text('fixture error'), findsOneWidget);
      expect(find.text(_comic.title), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('comic-search-input')),
        'edited but not submitted',
      );
      other.fail = false;
      final otherCard = find.ancestor(
        of: find.text('fixture error'),
        matching: find.byType(Card),
      );
      final retryButton = find.descendant(
        of: otherCard,
        matching: find.text('Retry'),
      );
      await tester.ensureVisible(retryButton);
      await tester.pumpAndSettle();
      await tester.tap(retryButton);
      await tester.pumpAndSettle();
      expect(other.searchQueries, ['multi query', 'multi query']);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('comic-search-input')))
            .controller!
            .text,
        'edited but not submitted',
      );
      expect(find.text('Other book'), findsOneWidget);
    },
  );

  testWidgets(
    'comic mode switch keeps old source results until grouped results arrive',
    (tester) async {
      final source = _Source();
      final other = _Source('other');
      final gate = Completer<ComicResult>();
      other.searchGates[1] = gate;
      await pump(
        tester,
        const ComicSearchScreen(initialSource: 'fixture', initialQuery: 'book'),
        _Library(),
        source,
        other: other,
      );
      final s = S.of(tester.element(find.byType(ComicSearchScreen)));
      final grid = find.byType(ComicGrid);
      expect(tester.widget<ComicGrid>(grid).comics.single.source, 'fixture');

      await tester.tap(comicAdvancedFilterButton(tester));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Grouped results'));
      await pumpFrames(tester, frames: 2);
      expect(
        tester
            .widget<ChoiceChip>(
              find.widgetWithText(ChoiceChip, 'Grouped results'),
            )
            .selected,
        isTrue,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await pumpFrames(tester, frames: 20);

      expect(find.text(s.searchUpdating), findsOneWidget);
      expect(find.byType(ComicGrid), findsOneWidget);
      expect(find.text('Fixture book'), findsOneWidget);

      gate.complete(
        const ComicResult([
          Comic(source: 'other', id: 'other-book', title: 'Other book'),
        ]),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ComicGrid), findsNothing);
      expect(find.text('Fixture book'), findsOneWidget);
      expect(find.text('Other book'), findsOneWidget);
      expect(
        tester
            .widgetList<ComicCover>(find.byType(ComicCover))
            .map((cover) => cover.source),
        unorderedEquals(['fixture', 'other']),
      );
    },
  );

  testWidgets('comic clear resets filters and ignores the in-flight result', (
    tester,
  ) async {
    final source = _SortedSource();
    final other = _SortedSource('other');
    final gate = Completer<ComicResult>();
    other.searchGates[3] = gate;
    await pump(
      tester,
      const ComicSearchScreen(initialSource: 'fixture', initialQuery: 'book'),
      _Library(),
      source,
      other: other,
    );
    final s = S.of(tester.element(find.byType(ComicSearchScreen)));
    final input = find.byKey(const ValueKey('comic-search-input'));

    await tester.tap(find.widgetWithText(ChoiceChip, 'Other'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('comic-search-sort-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Oldest'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.tap(comicAdvancedFilterButton(tester));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Grouped results'));
    await pumpFrames(tester, frames: 2);
    expect(find.text(s.searchUpdating), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await pumpFrames(tester, frames: 20);

    await tester.enterText(input, 'unsent query');
    await tester.tap(find.byTooltip(s.clear));
    await tester.pumpAndSettle();
    await tester.tap(comicAdvancedFilterButton(tester));
    await tester.pumpAndSettle();

    expect(tester.widget<TextField>(input).controller!.text, isEmpty);
    expect(find.text(s.searchHistory), findsOneWidget);
    expect(find.byType(ComicGrid), findsNothing);
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Single source'))
          .selected,
      isTrue,
    );
    expect(
      tester
          .widget<ChoiceChip>(
            find.widgetWithText(ChoiceChip, 'Grouped results'),
          )
          .selected,
      isFalse,
    );
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Other'))
          .selected,
      isTrue,
    );
    expect(find.widgetWithText(SearchConditionChip, 'Oldest'), findsNothing);

    gate.complete(
      const ComicResult([
        Comic(source: 'other', id: 'stale', title: 'Stale result'),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.text('Stale result'), findsNothing);
    expect(find.text(s.searchHistory), findsOneWidget);
  });

  testWidgets('comic grouped source label truncates on a narrow screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.reset);
    final first = _NamedSource(
      'first',
      'First source with a very long display name that needs truncation',
    );
    final second = _NamedSource(
      'second',
      'Second source with another long display name for narrow phones',
    );
    await pump(
      tester,
      const ComicSearchScreen(initialSource: 'first', initialQuery: 'book'),
      _Library(),
      first,
      other: second,
      textScale: 1.4,
    );

    await tester.tap(comicAdvancedFilterButton(tester));
    await tester.pumpAndSettle();
    final groupedMode = find.widgetWithText(ChoiceChip, 'Grouped results');
    await tester.ensureVisible(groupedMode);
    await tester.pumpAndSettle();
    await tester.tap(groupedMode);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    final label = '${first.name}, ${second.name}';
    final labelFinder = find.text(label);
    final selectedConditionsRow = find.byKey(
      const ValueKey('comic-search-selected-conditions'),
    );
    expect(selectedConditionsRow, findsOneWidget);
    for (
      var attempt = 0;
      attempt < 3 && labelFinder.hitTestable().evaluate().isEmpty;
      attempt++
    ) {
      final rowBounds = tester.getRect(selectedConditionsRow);
      await tester.dragFrom(
        Offset(rowBounds.right - 8, rowBounds.center.dy),
        Offset(-rowBounds.width * .75, 0),
      );
      await tester.pumpAndSettle();
    }
    expect(labelFinder.hitTestable(), findsOneWidget);
    final chipLabel = tester.widget<Text>(labelFinder);
    expect(chipLabel.maxLines, 1);
    expect(chipLabel.overflow, TextOverflow.ellipsis);
    expect(tester.takeException(), isNull);
  });

  testWidgets('comic old pagination cannot cancel grouped search', (
    tester,
  ) async {
    final source = _PaginatedSearchSource(
      List.generate(
        48,
        (index) => Comic(
          source: 'fixture',
          id: 'grouping-page-$index',
          title: 'Grouping page $index',
        ),
      ),
      const [],
    );
    final other = _Source('other');
    final gate = Completer<ComicResult>();
    other.searchGates[1] = gate;
    await pump(
      tester,
      const ComicSearchScreen(initialSource: 'fixture', initialQuery: 'book'),
      _Library(),
      source,
      other: other,
    );
    expect(source.cursors, [null]);

    await tester.tap(comicAdvancedFilterButton(tester));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Grouped results'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await pumpFrames(tester, frames: 20);
    await pumpFrames(tester, frames: 2);

    final grid = find.byType(ComicGrid);
    final scrollable = find.descendant(
      of: grid,
      matching: find.byType(Scrollable),
    );
    final paginationFinder = find.byType(PaginationBar);
    await tester.scrollUntilVisible(
      paginationFinder,
      400,
      scrollable: scrollable,
    );
    final pagination = tester.widget<PaginationBar>(paginationFinder);
    expect(pagination.isLoading, isTrue);
    expect(pagination.onNextPage, isNotNull);
    pagination.onNextPage!();
    await tester.pump();
    expect(source.cursors, [null, null]);

    gate.complete(
      const ComicResult([
        Comic(source: 'other', id: 'grouped-other', title: 'Other book'),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.text('Other book'), findsOneWidget);
    expect(
      find.text(
        S.of(tester.element(find.byType(ComicSearchScreen))).searchUpdating,
      ),
      findsNothing,
    );
  });

  testWidgets(
    'comic search suggestions open on first focus and fill only the keyword',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final source = _SortedSource();
      final other = _Source('other');
      final container = await pump(
        tester,
        const ComicSearchScreen(initialSource: 'fixture'),
        _Library(),
        source,
        other: other,
        textScale: 1.4,
      );
      final history = container.read(unifiedSearchHistoryProvider.notifier);
      const fixtureContext = UnifiedSearchHistoryContext(
        contentType: 'comic',
        entryScope: 'source-directory',
        source: 'fixture',
      );
      const otherContext = UnifiedSearchHistoryContext(
        contentType: 'comic',
        entryScope: 'source-directory',
        source: 'other',
      );
      const libraryHistoryContext = UnifiedSearchHistoryContext(
        contentType: 'comic',
        entryScope: 'history',
        source: 'local',
      );
      await history.addOrReplace(fixtureContext, {
        'keyword': 'same query',
        'mode': 'single',
        'source': 'fixture',
        'sources': ['fixture'],
        'sort': 'dd',
      });
      await history.addOrReplace(fixtureContext, {
        'keyword': 'same query',
        'mode': 'single',
        'source': 'fixture',
        'sources': ['fixture'],
        'sort': 'da',
      });
      await history.addOrReplace(fixtureContext, {
        'keyword': 'Contains Phrase',
        'mode': 'single',
        'source': 'fixture',
        'sources': ['fixture'],
        'sort': 'dd',
      });
      await history.addOrReplace(otherContext, {
        'keyword': 'same query other',
        'mode': 'single',
        'source': 'other',
        'sources': ['other'],
      });
      await history.addOrReplace(libraryHistoryContext, {
        'keyword': 'other scope only',
        'mode': 'single',
        'source': 'local',
        'sources': ['local'],
      });
      await tester.pumpAndSettle();

      final input = find.byKey(const ValueKey('comic-search-input'));
      await tester.tap(input);
      await tester.pumpAndSettle();
      final menu = find.byKey(
        const ValueKey('comic-search-history-suggestions'),
      );
      expect(menu, findsOneWidget);
      expect(
        find.descendant(of: menu, matching: find.text('same query')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: menu, matching: find.text('same query other')),
        findsNothing,
      );
      expect(
        find.descendant(of: menu, matching: find.text('other scope only')),
        findsNothing,
      );
      expect(source.searches, 0);

      await tester.enterText(input, 'pHrAsE');
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: menu, matching: find.text('Contains Phrase')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: menu, matching: find.text('same query')),
        findsNothing,
      );
      await tester.enterText(input, 'no matching phrase');
      await tester.pumpAndSettle();
      final localizations = S.of(
        tester.element(find.byType(ComicSearchScreen)),
      );
      final noResults = localizations.noResults;
      expect(
        find.descendant(of: menu, matching: find.text(noResults)),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: menu,
          matching: find.text(localizations.noSearchHistory),
        ),
        findsNothing,
      );
      await tester.enterText(input, '');
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(of: menu, matching: find.text('same query')),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(input).controller!.text, 'same query');
      expect(source.searches, 0);
      expect(source.sortRequests, isEmpty);
      expect(history.itemsFor(fixtureContext), hasLength(3));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(menu, findsNothing);

      final otherSource = find.widgetWithText(ChoiceChip, 'Other');
      await tester.ensureVisible(otherSource);
      await tester.tap(otherSource);
      await tester.pumpAndSettle();
      await tester.tap(input);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(input).controller!.text, 'same query');
      expect(
        find.descendant(of: menu, matching: find.text('same query other')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: menu, matching: find.text('same query')),
        findsOneWidget,
      );
      expect(history.itemsFor(otherContext), hasLength(2));
      expect(other.searchQueries, ['same query']);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(menu, findsNothing);
      await tester.tap(input);
      await tester.pumpAndSettle();
      expect(menu, findsOneWidget);
      expect(
        find.descendant(of: menu, matching: find.text('same query other')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('comic search submits typed text before a matching suggestion', (
    tester,
  ) async {
    final source = _SortedSource();
    final container = await pump(
      tester,
      const ComicSearchScreen(initialSource: 'fixture'),
      _Library(),
      source,
    );
    const context = UnifiedSearchHistoryContext(
      contentType: 'comic',
      entryScope: 'source-directory',
      source: 'fixture',
    );
    await container.read(unifiedSearchHistoryProvider.notifier).addOrReplace(
      context,
      {
        'keyword': 'same query',
        'mode': 'single',
        'source': 'fixture',
        'sources': ['fixture'],
      },
    );
    await tester.pumpAndSettle();

    final input = find.byKey(const ValueKey('comic-search-input'));
    await tester.enterText(input, 'same');
    await tester.pumpAndSettle();
    final menu = find.byKey(const ValueKey('comic-search-history-suggestions'));
    expect(
      find.descendant(of: menu, matching: find.text('same query')),
      findsOneWidget,
    );

    await tester.testTextInput.receiveAction(TextInputAction.search);
    await waitForFinder(tester, find.text(_comic.title));
    expect(source.searchQueries, ['same']);
    expect(source.searches, 1);
    expect(tester.widget<TextField>(input).controller!.text, 'same');
    expect(tester.takeException(), isNull);
  });

  testWidgets('comic search selects a suggestion after keyboard navigation', (
    tester,
  ) async {
    final source = _Source();
    final container = await pump(
      tester,
      const ComicSearchScreen(initialSource: 'fixture'),
      _Library(),
      source,
    );
    const context = UnifiedSearchHistoryContext(
      contentType: 'comic',
      entryScope: 'source-directory',
      source: 'fixture',
    );
    await container.read(unifiedSearchHistoryProvider.notifier).addOrReplace(
      context,
      {
        'keyword': 'same query',
        'mode': 'single',
        'source': 'fixture',
        'sources': ['fixture'],
      },
    );
    await tester.pumpAndSettle();

    final input = find.byKey(const ValueKey('comic-search-input'));
    await tester.enterText(input, 'same');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(tester.widget<TextField>(input).controller!.text, 'same query');
    expect(source.searches, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'comic keyboard keeps a long history suggestion visible and only fills its keyword',
    (tester) async {
      final source = _Source();
      final container = await pump(
        tester,
        const ComicSearchScreen(initialSource: 'fixture'),
        _Library(),
        source,
        textScale: 1.4,
      );
      const historyContext = UnifiedSearchHistoryContext(
        contentType: 'comic',
        entryScope: 'source-directory',
        source: 'fixture',
      );
      final history = container.read(unifiedSearchHistoryProvider.notifier);
      for (var index = 11; index >= 0; index--) {
        await history.addOrReplace(historyContext, {
          'keyword': 'Comic history $index',
          'mode': 'single',
          'source': 'fixture',
          'sources': ['fixture'],
        });
      }
      final expectedKeyword = history
          .itemsFor(historyContext)
          .map((entry) => entry.payload['keyword'] as String)
          .elementAt(7);
      await tester.pumpAndSettle();

      final input = find.byKey(const ValueKey('comic-search-input'));
      await tester.tap(input);
      await tester.pumpAndSettle();
      final menu = find.byKey(
        const ValueKey('comic-search-history-suggestions'),
      );
      final semantics = tester.ensureSemantics();
      for (var index = 0; index < 7; index++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
      }
      await tester.pump();

      final highlightedSuggestion = find.descendant(
        of: menu,
        matching: find.text(expectedKeyword),
      );
      final highlightedTile = find
          .ancestor(of: highlightedSuggestion, matching: find.byType(ListTile))
          .first;
      expect(highlightedTile.hitTestable(), findsOneWidget);
      expect(tester.widget<ListTile>(highlightedTile).selected, isTrue);
      expect(
        tester.getSemantics(highlightedTile).flagsCollection.isSelected,
        ui.Tristate.isTrue,
      );
      semantics.dispose();

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(menu, findsNothing);
      await tester.tap(input);
      await tester.pumpAndSettle();
      expect(highlightedTile.hitTestable(), findsOneWidget);
      expect(tester.widget<ListTile>(highlightedTile).selected, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();

      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(input).controller!.text, expectedKeyword);
      expect(source.searches, 0);
      expect(menu, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'comic search resumes keyboard navigation after selecting a suggestion',
    (tester) async {
      final source = _Source();
      final container = await pump(
        tester,
        const ComicSearchScreen(initialSource: 'fixture'),
        _Library(),
        source,
      );
      const context = UnifiedSearchHistoryContext(
        contentType: 'comic',
        entryScope: 'source-directory',
        source: 'fixture',
      );
      final history = container.read(unifiedSearchHistoryProvider.notifier);
      await history.addOrReplace(context, {
        'keyword': 'same',
        'mode': 'single',
        'source': 'fixture',
        'sources': ['fixture'],
      });
      await history.addOrReplace(context, {
        'keyword': 'same query',
        'mode': 'single',
        'source': 'fixture',
        'sources': ['fixture'],
      });
      await tester.pumpAndSettle();

      final input = find.byKey(const ValueKey('comic-search-input'));
      await tester.tap(input);
      await tester.pumpAndSettle();
      final menu = find.byKey(
        const ValueKey('comic-search-history-suggestions'),
      );
      await tester.tap(find.descendant(of: menu, matching: find.text('same')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(input).controller!.text, 'same');
      expect(tester.widget<TextField>(input).focusNode!.hasFocus, isTrue);
      expect(menu, findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(menu, findsOneWidget);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(tester.widget<TextField>(input).controller!.text, 'same query');
      expect(source.searches, 0);
      expect(source.searchQueries, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('comic search preserves composing text while updating history', (
    tester,
  ) async {
    final container = await pump(
      tester,
      const ComicSearchScreen(initialSource: 'fixture'),
      _Library(),
      _Source(),
    );
    const context = UnifiedSearchHistoryContext(
      contentType: 'comic',
      entryScope: 'source-directory',
      source: 'fixture',
    );
    await container.read(unifiedSearchHistoryProvider.notifier).addOrReplace(
      context,
      {
        'keyword': 'same query',
        'mode': 'single',
        'source': 'fixture',
        'sources': ['fixture'],
      },
    );
    await tester.pumpAndSettle();

    final input = find.byKey(const ValueKey('comic-search-input'));
    await tester.tap(input);
    await tester.pumpAndSettle();
    final controller = tester.widget<TextField>(input).controller!;
    controller.value = const TextEditingValue(
      text: 'same',
      selection: TextSelection.collapsed(offset: 4),
      composing: TextRange(start: 0, end: 4),
    );
    await tester.pumpAndSettle();
    expect(controller.value.text, 'same');
    expect(controller.value.composing, const TextRange(start: 0, end: 4));
    expect(
      find.byKey(const ValueKey('comic-search-history-suggestions')),
      findsNothing,
    );

    controller.value = controller.value.copyWith(composing: TextRange.empty);
    await tester.pumpAndSettle();
    expect(controller.value.text, 'same');
    expect(controller.value.composing, TextRange.empty);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('comic-search-history-suggestions')),
        matching: find.text('same query'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('comic search suggestions use the current scope empty state', (
    tester,
  ) async {
    final container = await pump(
      tester,
      const ComicSearchScreen(initialSource: 'fixture', libraryTab: 2),
      _Library(),
      _Source(),
    );
    expect(find.byKey(const ValueKey('comic-search-input')), findsOneWidget);
    const directoryContext = UnifiedSearchHistoryContext(
      contentType: 'comic',
      entryScope: 'source-directory',
      source: 'fixture',
    );
    await container.read(unifiedSearchHistoryProvider.notifier).addOrReplace(
      directoryContext,
      {
        'keyword': 'directory only',
        'mode': 'single',
        'source': 'fixture',
        'sources': ['fixture'],
      },
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('comic-search-input')));
    await tester.pumpAndSettle();
    final menu = find.byKey(const ValueKey('comic-search-history-suggestions'));
    final noHistory = S
        .of(tester.element(find.byType(ComicSearchScreen)))
        .noSearchHistory;
    expect(
      find.descendant(of: menu, matching: find.text(noHistory)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: menu, matching: find.text('directory only')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('comic history restores a query and preserves its old entry', (
    tester,
  ) async {
    final source = _SortedSource();
    final other = _Source('other');
    final container = await pump(
      tester,
      const ComicSearchScreen(initialSource: 'fixture'),
      _Library(),
      source,
      other: other,
    );
    final input = find.byKey(const ValueKey('comic-search-input'));
    expect(source.searches, 0);

    await tester.enterText(input, 'restore me');
    await tester.tap(find.byKey(const ValueKey('comic-search-submit')));
    await waitForFinder(tester, find.text(_comic.title));
    await tester.tap(find.byKey(const ValueKey('comic-search-sort-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Oldest'));
    await tester.pumpAndSettle();
    expect(source.sortRequests.last, 'da');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('comic-search-history-toggle')));
    await tester.pumpAndSettle();
    final historyRow = find.descendant(
      of: find.byType(SearchHistorySection),
      matching: find.textContaining('restore me'),
    );
    expect(historyRow, findsOneWidget);
    await tester.tap(historyRow);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).controller!.text, 'restore me');
    expect(source.searchQueries.last, 'restore me');
    expect(source.sortRequests.last, 'da');

    await tester.tap(find.widgetWithText(ChoiceChip, 'Other'));
    await tester.pumpAndSettle();
    expect(other.searchQueries.last, 'restore me');

    await tester.tap(find.byKey(const ValueKey('comic-search-history-toggle')));
    await waitForFinder(
      tester,
      find.descendant(
        of: find.byType(SearchHistorySection),
        matching: find.textContaining('restore me'),
      ),
    );
    final history = container.read(unifiedSearchHistoryProvider.notifier);
    const fixtureContext = UnifiedSearchHistoryContext(
      contentType: 'comic',
      entryScope: 'source-directory',
      source: 'fixture',
    );
    const otherContext = UnifiedSearchHistoryContext(
      contentType: 'comic',
      entryScope: 'source-directory',
      source: 'other',
    );
    expect(history.itemsFor(fixtureContext), hasLength(1));
    expect(history.itemsFor(fixtureContext).single.payload['sort'], 'da');
    expect(history.itemsFor(otherContext), hasLength(1));
  });

  for (final (libraryTab, entryScope) in [
    (1, 'local-favorites'),
    (2, 'history'),
    (3, 'downloads'),
  ]) {
    testWidgets('empty automatic $entryScope search is not recorded', (
      tester,
    ) async {
      final library = _Library();
      final source = _Source();
      final downloads = libraryTab == 3
          ? ComicDownloads(library, (_) => source)
          : null;
      final container = await pump(
        tester,
        ComicSearchScreen(initialSource: 'fixture', libraryTab: libraryTab),
        library,
        source,
        downloads: downloads,
      );
      final history = container.read(unifiedSearchHistoryProvider.notifier);
      await history.load();

      expect(
        history.itemsFor(
          UnifiedSearchHistoryContext(
            contentType: 'comic',
            entryScope: entryScope,
            source: 'local',
          ),
        ),
        isEmpty,
      );
    });
  }

  testWidgets('automatic online favorites load is not recorded as a search', (
    tester,
  ) async {
    final source = _Source()..loggedIn = true;
    final container = await pump(
      tester,
      const ComicSearchScreen(
        initialSource: 'fixture',
        libraryTab: 1,
        onlineFavorites: true,
      ),
      _Library(),
      source,
    );
    final history = container.read(unifiedSearchHistoryProvider.notifier);
    await history.load();

    expect(source.favoriteReads, 1);
    expect(source.searches, 0);
    expect(
      history.itemsFor(
        const UnifiedSearchHistoryContext(
          contentType: 'comic',
          entryScope: 'online-favorites',
          source: 'fixture',
        ),
      ),
      isEmpty,
    );
  });

  testWidgets('full comic search places list pagination at the scroll end', (
    tester,
  ) async {
    await StorageService.setString(
      ComicLayoutNotifier.preferenceKey,
      LayoutType.list.name,
    );
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final source = _PaginatedSearchSource(
      List.generate(
        48,
        (i) => Comic(
          source: 'fixture',
          id: 'search-first-$i',
          title: 'Search first $i',
          cover: 'search-first-cover-$i',
        ),
      ),
      List.generate(
        8,
        (i) => Comic(
          source: 'fixture',
          id: 'search-second-$i',
          title: 'Search second $i',
          cover: 'search-second-cover-$i',
        ),
      ),
    );
    await pump(
      tester,
      const ComicSearchScreen(initialSource: 'fixture', initialQuery: 'book'),
      _Library(),
      source,
    );

    final next = find.text('Next');
    final grid = find.byType(ComicGrid);
    final scrollable = find.descendant(
      of: grid,
      matching: find.byType(Scrollable),
    );
    expect(next.hitTestable(), findsNothing);
    await tester.scrollUntilVisible(
      next.hitTestable(),
      400,
      scrollable: scrollable,
    );
    expect(next.hitTestable(), findsOneWidget);
    await tester.tap(next);
    await pumpFrames(tester);
    expect(tester.widget<ComicGrid>(grid).comics.first.id, 'search-first-40');

    expect(source.cursors, [null, 'search-next']);
    expect(find.text('Previous').hitTestable(), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Previous').hitTestable(),
      400,
      scrollable: scrollable,
    );
    expect(
      tester.widget<PaginationBar>(find.byType(PaginationBar)).isLoading,
      isFalse,
    );
  });

  testWidgets('full comic search commits a new page only at the top', (
    tester,
  ) async {
    await StorageService.setString(
      ComicLayoutNotifier.preferenceKey,
      LayoutType.list.name,
    );
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final source = _PaginatedSearchSource(
      List.generate(
        40,
        (i) => Comic(
          source: 'fixture',
          id: 'search-transition-first-$i',
          title: 'Search transition first $i',
          cover: 'search-transition-cover-$i',
        ),
      ),
      List.generate(
        40,
        (i) => Comic(
          source: 'fixture',
          id: 'search-transition-second-$i',
          title: 'Search transition second $i',
          cover: 'search-transition-cover-$i',
        ),
      ),
    );
    await pump(
      tester,
      const ComicSearchScreen(initialSource: 'fixture', initialQuery: 'book'),
      _Library(),
      source,
    );

    final grid = find.byType(ComicGrid);
    final scrollable = find.descendant(
      of: grid,
      matching: find.byType(Scrollable),
    );
    final next = find.text('Next');
    await tester.scrollUntilVisible(
      next.hitTestable(),
      400,
      scrollable: scrollable,
    );
    final position = tester.state<ScrollableState>(scrollable).position;
    expect(position.pixels, greaterThan(0));
    final gesture = await tester.startGesture(tester.getCenter(next));
    await gesture.up();
    await tester.pump(Duration.zero);

    final displacedPages = <String>[];
    void recordPageAtOffset() {
      final comics = tester.widget<ComicGrid>(grid).comics;
      if (comics.first.id.startsWith('search-transition-second-') &&
          position.pixels > 1) {
        final visibleTitles = find
            .byWidgetPredicate(
              (widget) =>
                  widget is Text &&
                  widget.data?.startsWith('Search transition second ') == true,
            )
            .hitTestable()
            .evaluate()
            .map((element) => (element.widget as Text).data)
            .toList();
        displacedPages.add(
          'offset=${position.pixels.toStringAsFixed(1)}, '
          'visible=$visibleTitles',
        );
      }
    }

    recordPageAtOffset();
    for (var frame = 0; frame < 20 && position.pixels > 1; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      recordPageAtOffset();
    }

    expect(source.cursors, [null, 'search-next']);
    expect(
      displacedPages,
      isEmpty,
      reason:
          'The complete search should keep its old page during the top scroll. '
          'Observed: $displacedPages',
    );
    expect(position.pixels, closeTo(0, 1));
  });

  testWidgets('leaving a comic route cancels its pending page turn', (
    tester,
  ) async {
    await StorageService.setString(
      ComicLayoutNotifier.preferenceKey,
      LayoutType.list.name,
    );
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final source = _PaginatedSource(
      List.generate(
        48,
        (i) => Comic(
          source: 'fixture',
          id: 'route-first-$i',
          title: 'Route first $i',
          cover: 'route-first-cover-$i',
        ),
      ),
      List.generate(
        24,
        (i) => Comic(
          source: 'fixture',
          id: 'route-second-$i',
          title: 'Route second $i',
          cover: 'route-second-cover-$i',
        ),
      ),
    )..secondPageGate = Completer<ComicResult>();
    await pump(tester, const ComicScreen(), _Library(), source);

    final grid = find.byType(ComicGrid);
    final scrollable = find.descendant(
      of: grid,
      matching: find.byType(Scrollable),
    );
    final next = find.text('Next');
    await tester.scrollUntilVisible(
      next.hitTestable(),
      400,
      scrollable: scrollable,
    );
    await tester.tap(next);
    await tester.pump();
    expect(source.cursors, [null, 'second-page']);

    final position = tester.state<ScrollableState>(scrollable).position;
    position.jumpTo(0);
    await tester.pump();
    await waitForComicCardImage(tester, 'Route first 0');
    expect(find.text('Route first 0').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Route first 0'));
    await pumpFrames(tester);
    expect(find.byType(ComicDetailScreen), findsOneWidget);

    source.secondPageGate!.complete(ComicResult(source.secondPage));
    await tester.pump();
    await pumpFrames(tester, frames: 3);
    expect(find.byType(ComicDetailScreen), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await pumpFrames(tester);
    expect(tester.widget<ComicGrid>(grid).comics.first.id, 'route-first-0');
    expect(tester.takeException(), isNull);
  });

  testWidgets('main navigation cancels a pending comic page turn', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final source = _PaginatedSource(
      List.generate(
        40,
        (i) => Comic(
          source: 'fixture',
          id: 'main-first-$i',
          title: 'Main first $i',
          cover: 'main-first-$i',
        ),
      ),
      List.generate(
        40,
        (i) => Comic(
          source: 'fixture',
          id: 'main-second-$i',
          title: 'Main second $i',
          cover: 'main-second-$i',
        ),
      ),
    )..secondPageGate = Completer<ComicResult>();
    await pump(
      tester,
      ProviderScope(
        overrides: [
          worksProvider.overrideWith((ref) => _IdleWorks(ref)),
          downloadSummaryProvider.overrideWith(
            (ref) => Stream.value(const DownloadTaskSummary.empty()),
          ),
          downloadTaskIdsProvider.overrideWith(
            (ref) => Stream.value(<String>[]),
          ),
        ],
        child: const MainScreen(),
      ),
      _Library(),
      source,
      appNavigation: true,
    );
    final navigation = find.byType(NavigationBar);
    Future<void> select(String label) async {
      await tester.tap(
        find.descendant(of: navigation, matching: find.text(label)),
      );
      await tester.pump();
    }

    await select('Comics');
    await pumpFrames(tester, frames: 20);
    await waitForComicCardImage(tester, 'Main first 0');
    final grid = find
        .descendant(
          of: find.byType(ComicScreen),
          matching: find.byType(ComicGrid),
        )
        .first;
    final scrollable = find.descendant(
      of: grid,
      matching: find.byType(Scrollable),
    );
    final next = find.descendant(of: grid, matching: find.text('Next'));
    await tester.scrollUntilVisible(
      next.hitTestable(),
      400,
      scrollable: scrollable,
    );
    await tester.tap(next);
    await tester.pump();
    expect(source.cursors, [null, 'second-page']);
    final position = tester.state<ScrollableState>(scrollable).position;
    final oldOffset = position.pixels;
    await select('Audio');
    await select('Comics');
    source.secondPageGate!.complete(ComicResult(source.secondPage));
    await pumpFrames(tester, frames: 25);
    expect(tester.widget<ComicGrid>(grid).comics.first.id, 'main-first-0');
    expect(position.pixels, closeTo(oldOffset, 1));
    var bar = tester.widget<PaginationBar>(
      find.descendant(of: grid, matching: find.byType(PaginationBar)),
    );
    expect(bar.currentPage, 1);
    expect(bar.jumpMaxPage, 1);
    expect(bar.isLoading, isFalse);
    await tester.tap(next);
    await pumpFrames(tester, frames: 25);
    expect(tester.widget<ComicGrid>(grid).comics.first.id, 'main-second-0');
    expect(source.cursors, [null, 'second-page']);
    position.jumpTo(position.maxScrollExtent);
    await pumpFrames(tester);
    bar = tester.widget<PaginationBar>(
      find.descendant(of: grid, matching: find.byType(PaginationBar)),
    );
    expect(bar.currentPage, 2);
    expect(bar.jumpMaxPage, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('selecting the current source returns to comic home', (
    tester,
  ) async {
    final source = _Source();
    await pump(tester, const ComicScreen(), _Library(), source);

    final pageTitle = find.byKey(const ValueKey('library-page-title'));
    final s = S.of(tester.element(pageTitle));
    await selectComicPage(tester, 1);
    await tester.pump();
    expect(tester.widget<Text>(pageTitle).data, s.comicLocalFavorites);

    await selectComicSource(tester, 'Fixture');
    await tester.pump();

    expect(tester.widget<Text>(pageTitle).data, s.navHome);
  });

  testWidgets(
    'comic source changes slide the captured content in both directions',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final source = _Source();
      final other = _Source('other');
      final container = await pump(
        tester,
        const ComicScreen(),
        _Library(),
        source,
        other: other,
      );
      final pages = tester
          .widget<PageView>(find.byKey(const ValueKey('comic-tab-pages')))
          .controller!;

      Future<void> expectTransitionDirection({required bool reverse}) async {
        final transition = find.byType(LibraryContentTransition);
        final bounds = tester.getRect(transition);
        final outgoing = find.descendant(
          of: transition,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is RawImage &&
                widget.image?.width == bounds.width.round() &&
                widget.image?.height == bounds.height.round(),
          ),
        );
        expect(outgoing, findsOneWidget);
        final outgoingRect = tester.getRect(outgoing);
        final incomingRect = tester.getRect(
          find.byKey(const ValueKey('comic-tab-pages')),
        );
        if (reverse) {
          expect(outgoingRect.left, greaterThan(bounds.left));
          expect(incomingRect.left, lessThan(bounds.left));
        } else {
          expect(outgoingRect.left, lessThan(bounds.left));
          expect(incomingRect.left, greaterThan(bounds.left));
        }
        expect(pages.page, 0);
      }

      final toOther = await comicDrawerAction(tester, 'Other');
      toOther();
      expect(container.read(comicSelectedSourceProvider), 'other');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      await expectTransitionDirection(reverse: false);
      await tester.pumpAndSettle();
      expect(find.text('Other book'), findsOneWidget);

      final toFixture = await comicDrawerAction(tester, 'Fixture');
      toFixture();
      expect(container.read(comicSelectedSourceProvider), 'fixture');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      await expectTransitionDirection(reverse: true);
      await tester.pumpAndSettle();
      expect(find.text('Fixture book'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('rapid comic page requests honor a new reduced-motion setting', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final reduceMotion = ValueNotifier(false);
    addTearDown(reduceMotion.dispose);
    final library = _Library();
    await pump(
      tester,
      const ComicScreen(),
      library,
      _Source(),
      reduceMotionNotifier: reduceMotion,
    );
    final pages = tester
        .widget<PageView>(find.byKey(const ValueKey('comic-tab-pages')))
        .controller!;
    final pageTitle = find.byKey(const ValueKey('library-page-title'));
    final s = S.of(tester.element(pageTitle));

    await openComicDrawer(tester);
    final drawer = find.byKey(const ValueKey('library-drawer'));
    Future<VoidCallback> actionFor(String title) async {
      final item = find.descendant(of: drawer, matching: find.text(title));
      await tester.scrollUntilVisible(
        item,
        250,
        scrollable: find
            .descendant(of: drawer, matching: find.byType(Scrollable))
            .first,
      );
      final tile = find.ancestor(
        of: item,
        matching: find.byType(LibraryDrawerTile),
      );
      return tester.widget<LibraryDrawerTile>(tile).onTap!;
    }

    final selectFavorites = await actionFor(s.comicLocalFavorites);
    final selectDownloads = await actionFor(s.libraryDownloads);
    Navigator.of(tester.element(drawer)).pop();
    await tester.pumpAndSettle();

    selectFavorites();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final firstPosition = comicPageValue(tester);
    expect(firstPosition, greaterThan(0));
    expect(firstPosition, lessThan(1));

    selectDownloads();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(comicPageValue(tester), greaterThan(firstPosition));
    expect(comicPageValue(tester), lessThan(3));
    expect(library.favoriteReads, 1);
    expect(library.historyReads, 0);

    reduceMotion.value = true;
    await tester.pump();
    await tester.pump();
    expect(pages.page, 3);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(pageTitle).data, s.libraryDownloads);
    expect(library.favoriteReads, 1);
    expect(library.historyReads, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('comic favorites search keeps its semantic scope after reorder', (
    tester,
  ) async {
    final source = _Source();
    const localFavorite = Comic(
      source: 'fixture',
      id: 'local-favorite',
      title: 'Local scope marker',
    );
    final library = _Library()..favoritesResult = [localFavorite];
    final container = await pump(tester, const ComicScreen(), library, source);

    final pageTitle = find.byKey(const ValueKey('library-page-title'));
    final s = S.of(tester.element(pageTitle));
    await selectComicPage(tester, 1);
    await pumpFrames(tester, frames: 2);

    container.read(comicCollectionPageOrderProvider.notifier).updateOrder([
      3,
      1,
      2,
    ]);
    await tester.pump();

    expect(tester.widget<Text>(pageTitle).data, s.comicLocalFavorites);
    final searchCountBeforeOpen = source.searches;
    Navigator.of(
      tester.element(find.byKey(const ValueKey('library-drawer'))),
    ).pop();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('library-page-search')));
    await pumpFrames(tester, frames: 25);

    final searchScreen = tester.widget<ComicSearchScreen>(
      find.byType(ComicSearchScreen),
    );
    expect(searchScreen.initialSource, 'fixture');
    expect(searchScreen.initialQuery, '');
    expect(searchScreen.libraryTab, 1);
    expect(searchScreen.onlineFavorites, isFalse);
    final searchField = find.descendant(
      of: find.byType(ComicSearchScreen),
      matching: find.byType(EditableText),
    );
    expect(searchField, findsOneWidget);
    expect(
      tester.widget<EditableText>(searchField).focusNode.hasFocus,
      isFalse,
    );
    expect(
      find.descendant(
        of: find.byType(ComicSearchScreen),
        matching: find.text(localFavorite.title),
      ),
      findsOneWidget,
    );
    expect(library.favoriteReads, greaterThanOrEqualTo(2));
    expect(source.searches, searchCountBeforeOpen);
  });

  testWidgets('comic favorites drawer switches between local and online', (
    tester,
  ) async {
    final source = _Source()..loggedIn = true;
    const localFavorite = Comic(
      source: 'fixture',
      id: 'local-favorite',
      title: 'Local favorite',
    );
    final library = _Library()..favoritesResult = [localFavorite];
    await pump(tester, const ComicScreen(), library, source);

    final pageTitle = find.byKey(const ValueKey('library-page-title'));
    final s = S.of(tester.element(pageTitle));
    await selectComicPage(tester, 1);
    await pumpFrames(tester, frames: 2);
    expect(library.favoriteReads, 1);

    await openComicDrawer(tester);
    final sections = tester
        .widget<LibraryPageScaffold>(find.byType(LibraryPageScaffold))
        .drawerChildren
        .whereType<LibraryDrawerSection>();
    final accountSection = sections.singleWhere(
      (section) => section.title == s.libraryAccount,
    );
    final localSection = sections.singleWhere(
      (section) => section.title == s.libraryLocal,
    );
    expect(
      accountSection.children.whereType<LibraryDrawerTile>().map(
        (tile) => tile.title,
      ),
      contains(s.comicOnlineFavorites),
    );
    expect(
      localSection.children.whereType<LibraryDrawerTile>().map(
        (tile) => tile.title,
      ),
      contains(s.comicLocalFavorites),
    );
    final browseOptionTitles = sections
        .singleWhere((section) => section.title == s.libraryBrowseOptions)
        .children
        .whereType<LibraryDrawerTile>()
        .map((tile) => tile.title);
    expect(browseOptionTitles, contains(s.layout));
    expect(browseOptionTitles, isNot(contains(s.comicLocalFavorites)));
    expect(browseOptionTitles, isNot(contains(s.comicOnlineFavorites)));
    await tapComicDrawerItem(tester, s.comicOnlineFavorites);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await pumpFrames(tester, frames: 25);
    expect(
      Scaffold.of(
        tester.element(find.byKey(const ValueKey('library-menu-button'))),
      ).isDrawerOpen,
      isTrue,
    );
    expect(source.favoriteReads, 1);
    expect(
      find.descendant(
        of: find.byType(ComicScreen),
        matching: find.text('Online favorite'),
      ),
      findsOneWidget,
    );
    final onlineReadsBeforeSearch = source.favoriteReads;

    Navigator.of(
      tester.element(find.byKey(const ValueKey('library-drawer'))),
    ).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('library-page-search')));
    await pumpFrames(tester, frames: 25);
    final searchScreen = tester.widget<ComicSearchScreen>(
      find.byType(ComicSearchScreen),
    );
    expect(searchScreen.libraryTab, 1);
    expect(searchScreen.onlineFavorites, isTrue);
    expect(source.favoriteReads, greaterThan(onlineReadsBeforeSearch));
    final onlineReadsAfterSearch = source.favoriteReads;

    await tester.tap(find.byTooltip('Back'));
    await pumpFrames(tester, frames: 25);
    await openComicDrawer(tester);

    await tapComicDrawerItem(tester, s.comicLocalFavorites);
    await pumpFrames(tester, frames: 2);
    expect(
      Scaffold.of(
        tester.element(find.byKey(const ValueKey('library-menu-button'))),
      ).isDrawerOpen,
      isTrue,
    );
    expect(source.favoriteReads, onlineReadsAfterSearch);
    expect(
      find.descendant(
        of: find.byType(ComicScreen),
        matching: find.text(localFavorite.title),
      ),
      findsOneWidget,
    );

    await tapComicDrawerItem(tester, s.navHome);
    await pumpFrames(tester, frames: 25);
    expect(
      Scaffold.of(
        tester.element(find.byKey(const ValueKey('library-menu-button'))),
      ).isDrawerOpen,
      isFalse,
    );
    await openComicDrawer(tester);
    final homeSections = tester
        .widget<LibraryPageScaffold>(find.byType(LibraryPageScaffold))
        .drawerChildren
        .whereType<LibraryDrawerSection>();
    final homeOnlineFavorites = homeSections
        .singleWhere((section) => section.title == s.libraryAccount)
        .children
        .whereType<LibraryDrawerTile>()
        .singleWhere((tile) => tile.title == s.comicOnlineFavorites);
    final homeLocalFavorites = homeSections
        .singleWhere((section) => section.title == s.libraryLocal)
        .children
        .whereType<LibraryDrawerTile>()
        .singleWhere((tile) => tile.title == s.comicLocalFavorites);
    final homeBrowseOptionTitles = homeSections
        .singleWhere((section) => section.title == s.libraryBrowseOptions)
        .children
        .whereType<LibraryDrawerTile>()
        .map((tile) => tile.title);
    expect(homeOnlineFavorites.selected, isFalse);
    expect(homeLocalFavorites.selected, isFalse);
    expect(homeBrowseOptionTitles, contains(s.layout));
  });

  testWidgets(
    'comic pages animate, keep state, and cancel pending page turns',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final source = _PaginatedSource(
        List.generate(
          48,
          (i) => Comic(
            source: 'fixture',
            id: 'tab-first-$i',
            title: 'Tab first $i',
            cover: 'tab-first-cover-$i',
          ),
        ),
        List.generate(
          24,
          (i) => Comic(
            source: 'fixture',
            id: 'tab-second-$i',
            title: 'Tab second $i',
            cover: 'tab-second-cover-$i',
          ),
        ),
      )..secondPageGate = Completer<ComicResult>();
      final library = _Library();
      await pump(tester, const ComicScreen(), library, source);

      final homePage = find.byKey(
        const ValueKey('comic-tab-0'),
        skipOffstage: false,
      );
      final grid = find.descendant(
        of: homePage,
        matching: find.byType(ComicGrid, skipOffstage: false),
        skipOffstage: false,
      );
      final scrollable = find.descendant(
        of: grid,
        matching: find.byType(Scrollable, skipOffstage: false),
        skipOffstage: false,
      );
      final next = find.text('Next');
      await tester.scrollUntilVisible(
        next.hitTestable(),
        400,
        scrollable: scrollable,
      );
      await tester.tap(next);
      await tester.pump();
      expect(source.cursors, [null, 'second-page']);

      final position = tester.state<ScrollableState>(scrollable).position;
      final tabView = find.byKey(const ValueKey('comic-tab-pages'));
      final pageView = tester.widget<PageView>(tabView);
      expect(pageView.physics, isA<NeverScrollableScrollPhysics>());
      final pageTitle = find.byKey(const ValueKey('library-page-title'));
      final s = S.of(tester.element(pageTitle));
      // Unvisited collections must not load until the page is selected.
      expect(library.favoriteReads, 0);
      expect(library.historyReads, 0);

      await selectComicPage(tester, 1);
      await tester.pump();
      expect(tester.widget<Text>(pageTitle).data, s.comicLocalFavorites);
      await tester.pump(const Duration(milliseconds: 100));
      expect(comicPageValue(tester), greaterThan(0));
      expect(comicPageValue(tester), lessThan(1));
      await pumpFrames(tester, frames: 2);
      expect(library.favoriteReads, 1);
      expect(library.historyReads, 0);
      source.secondPageGate!.complete(ComicResult(source.secondPage));
      await tester.pump();
      await pumpFrames(tester, frames: 3);

      expect(tester.widget<ComicGrid>(grid).comics.first.id, 'tab-first-0');
      await selectComicPage(tester, 0);
      await tester.pump();
      expect(tester.widget<Text>(pageTitle).data, s.navHome);
      await selectComicPage(tester, 1);
      await pumpFrames(tester, frames: 2);
      expect(tester.widget<Text>(pageTitle).data, s.comicLocalFavorites);
      expect(library.favoriteReads, 1);
      expect(library.historyReads, 0);
      await selectComicPage(tester, 0);
      await tester.pumpAndSettle();
      position.jumpTo(position.maxScrollExtent);
      await pumpFrames(tester, frames: 3);
      expect(
        tester
            .widget<PaginationBar>(
              find.descendant(of: grid, matching: find.byType(PaginationBar)),
            )
            .isLoading,
        isFalse,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('dragging during page scroll cancels the page commit', (
    tester,
  ) async {
    await StorageService.setString(
      ComicLayoutNotifier.preferenceKey,
      LayoutType.list.name,
    );
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final source = _PaginatedSource(
      List.generate(
        48,
        (i) => Comic(
          source: 'fixture',
          id: 'drag-first-$i',
          title: 'Drag first $i',
          cover: 'drag-first-cover-$i',
        ),
      ),
      List.generate(
        24,
        (i) => Comic(
          source: 'fixture',
          id: 'drag-second-$i',
          title: 'Drag second $i',
          cover: 'drag-second-cover-$i',
        ),
      ),
    );
    await pump(tester, const ComicScreen(), _Library(), source);

    final grid = find.byType(ComicGrid);
    final scrollable = find.descendant(
      of: grid,
      matching: find.byType(Scrollable),
    );
    final next = find.text('Next');
    await tester.scrollUntilVisible(
      next.hitTestable(),
      400,
      scrollable: scrollable,
    );
    final tapNext = await tester.startGesture(tester.getCenter(next));
    await tapNext.up();
    await tester.pump(Duration.zero);
    await tester.pump(const Duration(milliseconds: 16));
    expect(source.cursors, [null, 'second-page']);

    final drag = await tester.startGesture(tester.getCenter(scrollable));
    await drag.moveBy(const Offset(0, 32));
    await tester.pump(const Duration(milliseconds: 16));
    await drag.up();
    await pumpFrames(tester);

    expect(tester.widget<ComicGrid>(grid).comics.first.id, 'drag-first-0');
    final position = tester.state<ScrollableState>(scrollable).position;
    expect(position.pixels, greaterThan(0));
    await tester.scrollUntilVisible(
      next.hitTestable(),
      400,
      scrollable: scrollable,
    );
    expect(find.byIcon(Icons.edit_location_alt), findsNothing);
    expect(
      tester.widget<PaginationBar>(find.byType(PaginationBar)).isLoading,
      isFalse,
    );
    expect(tester.takeException(), isNull);
  });

  for (final layout in LayoutType.values) {
    testWidgets(
      'seen covers survive fast reverse scrolling under cache pressure ($layout)',
      (tester) async {
        await StorageService.setString('comic_layout_type', layout.name);
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final cache = PaintingBinding.instance.imageCache;
        final oldLimit = cache.maximumSizeBytes;
        cache.maximumSizeBytes = 100000;
        addTearDown(() => cache.maximumSizeBytes = oldLimit);
        final source = _PaginatedSource(
          List.generate(
            40,
            (i) => Comic(
              source: 'fixture',
              id: 'pressure-$i',
              title: 'Pressure $i',
              cover: 'pressure-$i',
            ),
          ),
          const [
            Comic(
              source: 'fixture',
              id: 'pressure-next',
              title: 'Pressure next',
              cover: 'pressure-next',
            ),
          ],
        );
        final loads = <String, int>{};
        await pump(
          tester,
          const ComicScreen(),
          _Library(),
          source,
          loadImage: (page) {
            loads.update(page.url, (value) => value + 1, ifAbsent: () => 1);
            final bytes = page.url == 'pressure-0' ? _highResolutionPng : _png;
            return Future.value(Uint8List.fromList(bytes));
          },
        );
        await waitForComicCardImage(tester, 'Pressure 0');
        final firstCard = comicCardForTitle('Pressure 0');
        final original = tester
            .widget<RawImage>(
              find.descendant(of: firstCard, matching: find.byType(RawImage)),
            )
            .image;
        expect(original, isNotNull);
        final firstProvider = tester
            .widget<Image>(
              find.descendant(of: firstCard, matching: find.byType(Image)),
            )
            .image;
        expect(firstProvider, isA<ResizeImage>());
        final firstResize = firstProvider as ResizeImage;
        final firstCoverWidth = tester
            .getSize(
              find.descendant(of: firstCard, matching: find.byType(ComicImage)),
            )
            .width;
        expect(
          firstResize.width,
          math.min(
            (firstCoverWidth * tester.view.devicePixelRatio).ceil(),
            1800,
          ),
        );
        final firstCacheKey = await firstProvider.obtainKey(
          ImageConfiguration.empty,
        );
        expect(cache.statusForKey(firstCacheKey).keepAlive, isTrue);
        final grid = find.byType(ComicGrid);
        final scrollable = find.descendant(
          of: grid,
          matching: find.byType(Scrollable),
        );
        final position = tester.state<ScrollableState>(scrollable).position;
        await tester.scrollUntilVisible(
          find.text('Next').hitTestable(),
          500,
          scrollable: scrollable,
        );
        await waitForComicCardImage(tester, 'Pressure 39');
        expect(
          cache
              .statusForKey(
                await firstProvider.obtainKey(ImageConfiguration.empty),
              )
              .keepAlive,
          isFalse,
        );
        position.jumpTo(0);
        await tester.pump();
        expect(
          find.text('Pressure 0').hitTestable(),
          findsOneWidget,
          reason:
              'An already displayed cover must paint on the first reverse-scroll frame, even after eviction from the shared decoded cache.',
        );
        expect(
          tester
              .widget<RawImage>(
                find.descendant(of: firstCard, matching: find.byType(RawImage)),
              )
              .image,
          same(original),
        );
        expect(loads['pressure-0'], 1);
        await tester.scrollUntilVisible(
          find.text('Next').hitTestable(),
          500,
          scrollable: scrollable,
        );
        await tester.tap(find.text('Next'));
        await pumpFrames(tester);
        await waitForComicCardImage(tester, 'Pressure next');
        expect(find.text('Pressure 0', skipOffstage: false), findsNothing);
        expect(original!.debugDisposed, isTrue);
      },
    );
  }

  for (final layout in LayoutType.values) {
    for (final evictDecoded in [false, true]) {
      testWidgets(
        'ComicScreen revisits covers without blank frames ($layout, evicted=$evictDecoded)',
        (tester) async {
          await StorageService.setString('comic_layout_type', layout.name);
          tester.view.physicalSize = const Size(390, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          const cachedComic = Comic(
            source: 'fixture',
            id: 'cached-cover-book',
            title: 'Cached cover book',
            cover: 'cached-cover-image',
          );
          final source = _PaginatedSource(
            [
              cachedComic,
              ...List.generate(
                39,
                (i) => Comic(
                  source: 'fixture',
                  id: 'cached-first-$i',
                  title: 'Cached first $i',
                  cover: 'cached-first-cover-$i',
                ),
              ),
            ],
            List.generate(
              40,
              (i) => Comic(
                source: 'fixture',
                id: 'cached-second-$i',
                title: 'Cached second $i',
                cover: 'cached-second-cover-$i',
              ),
            ),
          );
          var cachedCoverLoads = 0;
          await pump(
            tester,
            const ComicScreen(),
            _Library(),
            source,
            loadImage: (page) {
              if (page.url == 'cached-cover-image') {
                cachedCoverLoads++;
              }
              return Future.value(Uint8List.fromList(_widePng));
            },
          );
          final title = find.text('Cached cover book');
          Finder currentComicImage() {
            final card = find
                .ancestor(of: title, matching: find.byType(Card))
                .first;
            return find.descendant(of: card, matching: find.byType(ComicImage));
          }

          Finder currentRawImages() => find.descendant(
            of: currentComicImage(),
            matching: find.byType(RawImage),
          );

          Finder currentMemoryImage() => find.descendant(
            of: currentComicImage(),
            matching: find.byType(Image),
          );

          var memoryImage = currentMemoryImage();
          for (
            var frame = 0;
            frame < 24 && memoryImage.evaluate().isEmpty;
            frame++
          ) {
            await tester.pump(const Duration(milliseconds: 16));
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            memoryImage = currentMemoryImage();
          }
          expect(memoryImage, findsOneWidget);
          await waitForDecodedImage(tester, memoryImage);
          expect(
            tester
                .widgetList<RawImage>(currentRawImages())
                .any((image) => image.image != null),
            isTrue,
          );

          final grid = find.byType(ComicGrid);
          final next = find.text('Next');
          final scrollable = find.descendant(
            of: grid,
            matching: find.byType(Scrollable),
          );
          await waitForFinder(tester, scrollable);
          await tester.scrollUntilVisible(
            next.hitTestable(),
            400,
            scrollable: scrollable,
          );
          final position = tester.state<ScrollableState>(scrollable).position;
          await tester.tap(next);
          for (var frame = 0; frame < 20 && position.pixels > 1; frame++) {
            await tester.pump(const Duration(milliseconds: 16));
          }
          await tester.pump();
          await waitForComicCardImage(tester, 'Cached second 0');
          await waitForFinder(tester, scrollable);
          final previous = find.text('Previous');
          await tester.scrollUntilVisible(
            previous.hitTestable(),
            400,
            scrollable: scrollable,
          );
          if (evictDecoded) {
            PaintingBinding.instance.imageCache.clear();
            PaintingBinding.instance.imageCache.clearLiveImages();
          }
          await tester.tap(previous);
          var returned = false;
          for (var frame = 0; frame < 24; frame++) {
            await tester.pump(const Duration(milliseconds: 16));
            if (tester.widget<ComicGrid>(grid).comics.first.id ==
                cachedComic.id) {
              returned = true;
              if (!evictDecoded) {
                expect(
                  title.hitTestable(),
                  findsOneWidget,
                  reason:
                      'The first returning frame must already show the cached cover.',
                );
                expect(
                  tester
                      .widgetList<RawImage>(currentRawImages())
                      .any((image) => image.image != null),
                  isTrue,
                );
              }
              break;
            }
          }
          expect(returned, isTrue);
          expect(cachedCoverLoads, 1);
          final prematureFrames = <String>[];
          var sawNullRawImage = false;
          void recordVisibleCoverState(String frame) {
            if (title.hitTestable().evaluate().isEmpty) return;
            final rawImage = currentRawImages();
            final images = tester.widgetList<RawImage>(rawImage).toList();
            if (images.isEmpty) {
              prematureFrames.add(
                '$frame: title visible before RawImage exists',
              );
              return;
            }
            final decoded = images.any((image) => image.image != null);
            if (!decoded) {
              sawNullRawImage = true;
              prematureFrames.add(
                '$frame: title visible with RawImage.image == null',
              );
            }
          }

          recordVisibleCoverState('revisit pending');
          var reloadedDecoded = false;
          for (var frame = 0; frame < 24; frame++) {
            await tester.pump(const Duration(milliseconds: 16));
            recordVisibleCoverState('frame $frame');
            final memoryImage = currentMemoryImage();
            if (memoryImage.evaluate().isNotEmpty) {
              await waitForDecodedImage(tester, memoryImage.first);
              for (
                var revealFrame = 0;
                revealFrame < 5 && title.hitTestable().evaluate().isEmpty;
                revealFrame++
              ) {
                await tester.pump(const Duration(milliseconds: 16));
                recordVisibleCoverState('reveal frame $revealFrame');
              }
              reloadedDecoded = tester
                  .widgetList<RawImage>(currentRawImages())
                  .any((image) => image.image != null);
              break;
            }
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
          }

          expect(reloadedDecoded, isTrue);
          expect(title.hitTestable(), findsOneWidget);
          expect(
            prematureFrames,
            isEmpty,
            reason:
                'A remounted comic title became visible before its decoded cover '
                'frame. Saw null RawImage: $sawNullRawImage; states: '
                '$prematureFrames',
          );
        },
      );
    }
  }

  testWidgets('comic page keeps its opened gate after cover metadata changes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const originalA = Comic(
      source: 'fixture',
      id: 'visited-a',
      title: 'Visited A',
      cover: 'visited-a-original',
    );
    const updatedA = Comic(
      source: 'fixture',
      id: 'visited-a',
      title: 'Visited A',
      cover: 'visited-a-updated',
    );
    const companion = Comic(
      source: 'fixture',
      id: 'visited-companion',
      title: 'Visited companion',
      cover: 'visited-companion-cover',
    );
    const pageB = Comic(
      source: 'fixture',
      id: 'visited-b',
      title: 'Unvisited B',
      cover: 'visited-b-cover',
    );
    final pageBGate = Completer<Uint8List>();
    var page = 0;
    var useUpdatedA = false;
    var pageBLoads = 0;
    late StateSetter updatePage;

    await pump(
      tester,
      StatefulBuilder(
        builder: (context, setState) {
          updatePage = setState;
          return Scaffold(
            body: ComicGrid(
              comics: page == 0
                  ? [useUpdatedA ? updatedA : originalA, companion]
                  : [pageB],
            ),
          );
        },
      ),
      _Library(),
      _Source(),
      loadImage: (cover) {
        if (cover.url == pageB.cover) {
          pageBLoads++;
          return pageBGate.future;
        }
        return Future.value(_widePng);
      },
      settle: false,
    );

    final grid = find.byType(ComicGrid);
    final scrollable = find.descendant(
      of: grid,
      matching: find.byType(Scrollable),
    );
    await waitForComicCardImage(tester, 'Visited A');
    await waitForComicCardImage(tester, 'Visited companion');
    await waitForFinder(tester, scrollable);

    updatePage(() => useUpdatedA = true);
    await tester.pump();
    await waitForComicCardImage(tester, 'Visited A');
    expect(scrollable, findsOneWidget);
    expect(find.text('Visited companion').hitTestable(), findsOneWidget);

    updatePage(() => page = 1);
    await tester.pump();
    for (var frame = 0; frame < 24 && pageBLoads == 0; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    expect(pageBLoads, 1);
    expect(scrollable, findsNothing);
    expect(find.text('Unvisited B', skipOffstage: false), findsOneWidget);
    expect(find.text('Unvisited B').hitTestable(), findsNothing);

    pageBGate.complete(_widePng);
    await waitForComicCardImage(tester, 'Unvisited B');
    await waitForFinder(tester, scrollable);

    updatePage(() => page = 0);
    await tester.pump();
    expect(scrollable, findsOneWidget);
    expect(find.text('Visited companion').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final layout in [
    LayoutType.list,
    LayoutType.smallGrid,
    LayoutType.bigGrid,
  ]) {
    testWidgets(
      '$layout keeps comic card space while cover frames resolve in reverse order',
      (tester) async {
        await StorageService.setString('comic_layout_type', layout.name);
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final stablePng = Uint8List.fromList(
          img.encodePng(img.Image(width: 100, height: 150)),
        );
        final imageBytes = List.generate(
          12,
          (_) => Uint8List.fromList(stablePng),
        );
        final gates = {
          for (var i = 0; i < 12; i++)
            'reverse-cover-$i': Completer<Uint8List>(),
        };
        final comics = List.generate(
          12,
          (i) => Comic(
            source: 'fixture',
            id: 'reverse-$i',
            title: 'Reverse $i',
            cover: 'reverse-cover-$i',
          ),
        );
        await pump(
          tester,
          Scaffold(body: ComicGrid(comics: comics)),
          _Library(),
          _Source(),
          loadImage: (page) => gates[page.url]!.future,
          settle: false,
        );

        final grid = find.byType(ComicGrid);
        final scrollable = find.descendant(
          of: grid,
          matching: find.byType(Scrollable, skipOffstage: false),
          skipOffstage: false,
        );
        final position = tester.state<ScrollableState>(scrollable).position;
        final anchor = comicCardForTitle('Reverse 3', skipOffstage: false);
        expect(anchor, findsOneWidget);
        final anchorContentTop = tester.getRect(anchor).top + position.pixels;
        for (var i = 0; i < 3; i++) {
          expectComicTitleHidden(tester, 'Reverse $i');
        }

        for (final i in [1, 0, 2]) {
          gates['reverse-cover-$i']!.complete(imageBytes[i]);
          await tester.pump();
          await waitForCoverBytes(tester, imageBytes[i]);
          expectComicCardDecodedWhileOffstage(tester, 'Reverse $i');
          expect(
            tester.getRect(anchor).top + position.pixels,
            closeTo(anchorContentTop, 1),
          );
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'comic grid cards hug covers and grow with existing title content',
    (tester) async {
      await StorageService.setBool('comic_grid', true);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const longTitle = Comic(
        source: 'fixture',
        id: 'long',
        title: 'A deliberately long comic title that wraps over several lines',
        cover: 'second-cover',
      );
      await pump(
        tester,
        const Scaffold(body: ComicGrid(comics: [_comic, longTitle])),
        _Library(),
        _Source(),
      );
      final cards = find.byType(Card);
      expect(cards, findsNWidgets(2));
      final first = tester.getRect(cards.at(0));
      final second = tester.getRect(cards.at(1));
      expect(first.width, second.width);
      expect(second.height, greaterThan(first.height));
      final cover = tester.getRect(find.byType(ComicImage).first);
      expect((cover.top - first.top).abs(), lessThan(1));
      expect((cover.left - first.left).abs(), lessThan(1));
      expect(
        tester.widget<ComicImage>(find.byType(ComicImage).first).fit,
        BoxFit.contain,
      );
      expect(cover.width / cover.height, closeTo(100 / 160, 0.001));
      expect(find.text('Fixture tag'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('comic list card keeps its rounded cover inside the card', (
    tester,
  ) async {
    await StorageService.setBool('comic_grid', false);
    await pump(
      tester,
      const Scaffold(body: ComicGrid(comics: [_comic])),
      _Library(),
      _Source(),
    );
    final card = tester.getRect(find.byType(Card));
    final cover = tester.getRect(find.byType(ComicImage));
    expect(cover.width, 112);
    expect(cover.height, closeTo(112 * 1.6, 0.1));
    expect(
      tester.widget<ComicImage>(find.byType(ComicImage)).fit,
      BoxFit.contain,
    );
    expect(card.contains(cover.topLeft), isTrue);
    expect(card.contains(cover.bottomRight), isTrue);
    final clip = tester.widget<ClipRRect>(
      find
          .ancestor(
            of: find.byType(ComicImage),
            matching: find.byType(ClipRRect),
          )
          .first,
    );
    expect(clip.borderRadius, BorderRadius.circular(workCoverCompactRadius));
    final title = tester.getRect(find.text('Fixture book'));
    final tag = tester.getRect(find.text('Fixture tag'));
    expect(tag.top, greaterThanOrEqualTo(title.bottom + 6));
    final chip = tester.widget<MetadataSearchChip>(
      find.ancestor(
        of: find.text('Fixture tag'),
        matching: find.byType(MetadataSearchChip),
      ),
    );
    expect(chip.fontSize, 13);
    expect(chip.borderRadius, 6);
    expect(
      chip.padding,
      const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('comic collection titles stop at four lines in every layout', (
    tester,
  ) async {
    final titleText = List.filled(100, 'Long comic title').join(' ');
    final comic = Comic(
      source: 'fixture',
      id: 'long-title',
      title: titleText,
      cover: 'long-title-cover',
    );
    final container = await pump(
      tester,
      Scaffold(body: ComicGrid(comics: [comic])),
      _Library(),
      _Source(),
      loadImage: (_) async => _png,
      textScale: 1.3,
    );

    for (final layout in LayoutType.values) {
      container.read(comicLayoutProvider.notifier).set(layout);
      await tester.pumpAndSettle();
      final title = tester.widget<Text>(find.text(titleText));
      expect(title.maxLines, 4, reason: '$layout');
      expect(title.overflow, TextOverflow.ellipsis, reason: '$layout');
      expect(tester.takeException(), isNull, reason: '$layout');
    }
  });

  testWidgets(
    'comic collection padding is 8 portrait and 24 landscape in every layout',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);
      final container = await pump(
        tester,
        const Scaffold(body: ComicGrid(comics: [_comic])),
        _Library(),
        _Source(),
        loadImage: (_) async => _png,
        textScale: 1.3,
      );

      for (final size in [
        const Size(320, 640),
        const Size(840, 1200),
        const Size(1280, 800),
      ]) {
        tester.view.physicalSize = size;
        for (final layout in LayoutType.values) {
          container.read(comicLayoutProvider.notifier).set(layout);
          await tester.pumpAndSettle();
          final card = layout == LayoutType.list
              ? find
                    .descendant(
                      of: find.byType(Card),
                      matching: find.byType(InkWell),
                    )
                    .first
              : find.byType(Card).first;
          final rect = tester.getRect(card);
          final horizontalPadding = size.width > size.height ? 24.0 : 8.0;
          expect(rect.left, closeTo(horizontalPadding, 0.1));
          if (layout == LayoutType.list) {
            expect(rect.right, closeTo(size.width - horizontalPadding, 0.1));
          }
          expect(tester.takeException(), isNull, reason: '$size $layout');
        }
      }
    },
  );

  testWidgets('big comic cards show only a real source date inside the cover', (
    tester,
  ) async {
    await StorageService.setBool('comic_grid', true);
    const dated = Comic(
      source: 'fixture',
      id: 'dated',
      title: 'Dated book',
      cover: 'dated-cover',
      extra: {'sourceDate': '2024-05-12T09:30:00Z'},
    );
    const invalid = Comic(
      source: 'fixture',
      id: 'invalid',
      title: 'Invalid date',
      cover: 'invalid-cover',
      extra: {'sourceDate': 'unknown'},
    );
    final container = await pump(
      tester,
      const Scaffold(body: ComicGrid(comics: [dated, invalid, _comic])),
      _Library(),
      _Source(),
    );
    expect(find.text('2024-05-12'), findsOneWidget);
    final badgeFinder = find
        .ancestor(of: find.text('2024-05-12'), matching: find.byType(Container))
        .first;
    final badge = tester.getRect(badgeFinder);
    final decoration =
        tester.widget<Container>(badgeFinder).decoration as BoxDecoration;
    expect(decoration.borderRadius, BorderRadius.circular(4));
    expect(decoration.color, Colors.black.withValues(alpha: 0.7));
    final cover = tester.getRect(find.byType(ComicImage).first);
    expect(badge.right, closeTo(cover.right - 6, 0.1));
    expect(badge.bottom, closeTo(cover.bottom - 6, 0.1));
    expect(badge.right, greaterThan(cover.center.dx));
    expect(find.text('unknown'), findsNothing);
    expect(find.text('Fixture tag'), findsNothing);
    container.read(comicLayoutProvider.notifier).set(LayoutType.list);
    await tester.pumpAndSettle();
    expect(find.text('2024-05-12'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final (
        size,
        gridWidth,
        gridInset,
        gridGap,
        listInset,
        gridFont,
        listFont,
      )
      in [
        (const Size(320, 640), 304.0, 8.0, 8.0, 8.0, 12.0, 14.0),
        (const Size(390, 844), 183.0, 8.0, 8.0, 8.0, 12.0, 14.0),
        (const Size(1000, 600), 904 / 3, 24.0, 24.0, 24.0, 14.5, 16.0),
      ]) {
    testWidgets('comic cards match Audio spacing and title at $size', (
      tester,
    ) async {
      await StorageService.setBool('comic_grid', true);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const second = Comic(
        source: 'fixture',
        id: 'second',
        title: 'Second book',
        cover: 'second-cover',
      );
      final container = await pump(
        tester,
        const Scaffold(body: ComicGrid(comics: [_comic, second])),
        _Library(),
        _Source(),
        loadImage: (_) async => _widePng,
      );
      final cards = find.byType(Card);
      final first = tester.getRect(cards.at(0));
      final next = tester.getRect(cards.at(1));
      expect(first.left, closeTo(gridInset, 0.1));
      expect(first.width, closeTo(gridWidth, 0.1));
      if (size.width == 320) {
        expect(next.top - first.bottom, closeTo(gridGap, 0.1));
      } else {
        expect(next.left - first.right, closeTo(gridGap, 0.1));
      }
      final gridTitle = tester.widget<Text>(find.text('Fixture book'));
      expect(gridTitle.style?.fontSize, gridFont);
      expect(gridTitle.style?.fontWeight, FontWeight.bold);
      expect(
        gridTitle.style?.letterSpacing,
        Theme.of(
          tester.element(find.text('Fixture book')),
        ).textTheme.titleSmall?.letterSpacing,
      );
      expect(find.text('fixture'), findsNothing);

      container.read(comicLayoutProvider.notifier).set(LayoutType.smallGrid);
      await tester.pumpAndSettle();
      final smallGridCards = find.byType(Card);
      final smallGridFirst = tester.getRect(smallGridCards.at(0));
      final smallGridNext = tester.getRect(smallGridCards.at(1));
      final smallGridInset = size.width > size.height ? 24.0 : 8.0;
      final smallGridGap = smallGridInset;
      final smallGridColumns = size.width > size.height ? 5 : 3;
      final smallGridCardWidth =
          (size.width -
              smallGridInset * 2 -
              smallGridGap * (smallGridColumns - 1)) /
          smallGridColumns;
      expect(smallGridFirst.left, closeTo(smallGridInset, 0.1));
      expect(smallGridFirst.width, closeTo(smallGridCardWidth, 0.1));
      expect(
        smallGridNext.left - smallGridFirst.right,
        closeTo(smallGridGap, 0.1),
      );
      final smallGridTitle = tester.widget<Text>(find.text('Fixture book'));
      expect(
        smallGridTitle.style?.fontSize,
        size.width > size.height ? 13.5 : 11,
      );
      expect(smallGridTitle.style?.fontWeight, FontWeight.bold);

      container.read(comicLayoutProvider.notifier).set(LayoutType.list);
      await tester.pumpAndSettle();
      final listCards = find.byType(Card);
      final listFirst = tester.getRect(
        find
            .descendant(of: listCards.at(0), matching: find.byType(InkWell))
            .first,
      );
      final listNext = tester.getRect(
        find
            .descendant(of: listCards.at(1), matching: find.byType(InkWell))
            .first,
      );
      expect(listFirst.left, closeTo(listInset, 0.1));
      expect(listFirst.right, closeTo(size.width - listInset, 0.1));
      expect(listNext.top - listFirst.bottom, closeTo(16, 0.1));
      final listTitle = tester.widget<Text>(find.text('Fixture book'));
      expect(listTitle.style?.fontSize, listFont);
      expect(listTitle.style?.fontWeight, FontWeight.bold);
      expect(listTitle.style?.letterSpacing, gridTitle.style?.letterSpacing);
      expect(find.text('fixture'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final layout in LayoutType.values) {
    for (final (label, bytes, ratio) in [
      ('wide', _widePng, 180 / 100),
      ('tall', _tallPng, 100 / 220),
    ]) {
      testWidgets('$label comic cover uses its real ratio in $layout layout', (
        tester,
      ) async {
        await StorageService.setString('comic_layout_type', layout.name);
        await pump(
          tester,
          const Scaffold(body: ComicGrid(comics: [_comic])),
          _Library(),
          _Source(),
          loadImage: (_) async => bytes,
        );
        final frame = tester.getRect(find.byType(WorkCoverClip));
        final image = tester.getRect(find.byType(ComicImage));
        expect(frame, image);
        expect(frame.width / frame.height, closeTo(ratio, 0.001));
        expect(
          tester.widget<ComicImage>(find.byType(ComicImage)).fit,
          BoxFit.contain,
        );
        final clip = tester.widget<ClipRRect>(
          find
              .ancestor(
                of: find.byType(ComicImage),
                matching: find.byType(ClipRRect),
              )
              .first,
        );
        expect(
          clip.borderRadius,
          BorderRadius.circular(workCoverCompactRadius),
        );
        if (layout != LayoutType.list) {
          final card = tester.getRect(find.byType(Card));
          expect((frame.left - card.left).abs(), lessThan(1));
          expect((frame.right - card.right).abs(), lessThan(1));
          expect(card.height, greaterThan(frame.height));
          expect(card.bottom, greaterThan(frame.bottom));
        } else {
          expect(frame.width, 112);
          expect(
            tester.getRect(find.byType(Card)).bottom,
            greaterThan(frame.bottom),
          );
        }
        expect(
          find.text('Fixture tag'),
          layout == LayoutType.list ? findsOneWidget : findsNothing,
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('updated local cover keeps the previous image until ready', (
    tester,
  ) async {
    final page = ValueNotifier(const ComicPage('fixture-cover'));
    final replacement = Completer<Uint8List>();
    addTearDown(page.dispose);
    await pump(
      tester,
      Scaffold(
        body: ValueListenableBuilder<ComicPage>(
          valueListenable: page,
          builder: (context, value, _) =>
              ComicCover(source: 'fixture', page: value, maxWidth: 120),
        ),
      ),
      _Library(),
      _Source(),
      loadImage: (value) =>
          value.localPath == null ? Future.value(_widePng) : replacement.future,
    );
    expectVisibleComicCoverRatio(tester, 180 / 100);
    page.value = const ComicPage('fixture-cover', localPath: 'offline');
    await tester.pump();
    expectVisibleComicCoverRatio(tester, 180 / 100);
    expect(
      find.descendant(
        of: find.byType(ComicImage),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsNothing,
    );
    replacement.complete(_tallPng);
    await tester.pumpAndSettle();
    expectVisibleComicCoverRatio(tester, 100 / 220);
  });

  testWidgets('comic detail title stays close to the back button', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(tester, const Scaffold(), _Library(), _Source());
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(
          MaterialPageRoute<void>(
            builder: (_) => const ComicDetailScreen(comic: _comic),
          ),
        );
    await tester.pumpAndSettle();
    final appBar = find.byType(AppBar);
    final title = find.descendant(
      of: appBar,
      matching: find.text('Fixture book'),
    );
    final back = find.descendant(of: appBar, matching: find.byType(BackButton));
    expect(
      tester.getRect(title).left - tester.getRect(back).right,
      closeTo(8, 0.1),
    );
    expect(tester.takeException(), isNull);
  });

  for (final size in [const Size(390, 844), const Size(900, 500)]) {
    testWidgets('comic detail title spacing at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const comic = Comic(
        source: 'fixture',
        id: 'spacing',
        title: 'Spacing title',
        description: 'Spacing synopsis',
      );
      await pump(
        tester,
        const ComicDetailScreen(comic: comic),
        _Library(),
        _Source()..detailResult = comic,
      );
      final title = find.byType(WorkTitleHeader);
      final following = size.width < size.height
          ? find.byWidgetPredicate(
              (widget) =>
                  widget is SelectableText && widget.data == 'Spacing synopsis',
            )
          : find.byKey(const ValueKey('comic-detail-info'));
      expect(
        tester.getTopLeft(following).dy - tester.getBottomLeft(title).dy,
        closeTo(8, 0.1),
      );
    });
  }

  testWidgets('landscape tall comic cover clips the image corners', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 350);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final image = img.Image(width: 100, height: 220);
    img.fill(image, color: img.ColorRgb8(255, 0, 255));
    final imageBytes = Uint8List.fromList(img.encodePng(image));
    await pump(
      tester,
      const ComicDetailScreen(comic: _comic),
      _Library(),
      _Source(),
      appNavigation: true,
      track: const AudioTrack(
        id: 'cover-test-audio',
        title: 'Audio',
        url: 'https://example.invalid/audio.mp3',
      ),
      loadImage: (_) async => imageBytes,
    );
    final cover = find.byKey(const ValueKey('comic-detail-cover'));
    final decodedSize = await waitForDecodedImage(
      tester,
      find.descendant(of: cover, matching: find.byType(Image)),
    );
    final clip = find.descendant(
      of: cover,
      matching: find.byType(WorkCoverClip),
    );
    final clipRect = tester.getRect(clip);
    final imageRect = Alignment.center.inscribe(
      applyBoxFit(BoxFit.contain, decodedSize, clipRect.size).destination,
      clipRect,
    );
    final pixels = await tester.runAsync(() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('app-paint')),
      );
      final image = await boundary.toImage();
      final data = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      int pixelAt(Offset position) => data.getUint32(
        (position.dy.floor() * image.width + position.dx.floor()) * 4,
      );
      final result = [
        pixelAt(imageRect.topLeft + const Offset(2, 2)),
        pixelAt(imageRect.center),
      ];
      image.dispose();
      return result;
    });
    expect(pixels![1], 0xff00ffff);
    expect(pixels[0], isNot(0xff00ffff));
    expect(clipRect.size.aspectRatio, closeTo(100 / 220, 0.001));
  });

  for (final size in [const Size(320, 640), const Size(1000, 600)]) {
    testWidgets('comic details keep toolbar actions and shared tags at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final library = _NotifyingLibrary();
      await pump(
        tester,
        const ComicDetailScreen(comic: _comic),
        library,
        _Source(),
        theme: ThemeData(appBarTheme: const AppBarTheme(centerTitle: true)),
      );
      final appBar = find.byType(AppBar);
      final appBarTitle = find.descendant(
        of: appBar,
        matching: find.text('Fixture book'),
      );
      expect(tester.getTopLeft(appBarTitle).dx, closeTo(16, 0.1));
      expect(
        find.descendant(of: appBar, matching: find.byTooltip('Download')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: appBar,
          matching: find.byTooltip('Add to local favorites'),
        ),
        findsOneWidget,
      );
      final download = tester.getCenter(find.byTooltip('Download'));
      final favorite = tester.getCenter(
        find.byTooltip('Add to local favorites'),
      );
      expect(download.dx, lessThan(favorite.dx));
      expect(download.dy, favorite.dy);
      final scrollable = find
          .descendant(
            of: find.byType(ComicDetailScreen),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Fixture tag'),
        300,
        scrollable: scrollable,
      );
      expect(find.byType(MetadataSearchChip), findsOneWidget);
      final cover = tester.getRect(
        find.byKey(const ValueKey('comic-detail-cover')),
      );
      final title = tester.getRect(find.byType(WorkTitleHeader));
      if (size.width == 320) {
        expect(cover.left, closeTo(title.left, 0.1));
        expect(cover.bottom, lessThan(title.top));
        expect(cover.width, closeTo(144, 0.1));
      } else {
        expect(cover.right, lessThan(title.left));
        expect(cover.width, lessThanOrEqualTo(500));
      }
      expect(
        tester
            .widget<ComicImage>(
              find.descendant(
                of: find.byKey(const ValueKey('comic-detail-cover')),
                matching: find.byType(ComicImage),
              ),
            )
            .fit,
        BoxFit.contain,
      );
      final button = tester.getRect(
        find.ancestor(
          of: find.text('Start reading'),
          matching: find.byType(FilledButton),
        ),
      );
      if (size.width == 320) {
        expect(
          button.left,
          closeTo(
            tester
                .getTopLeft(find.byKey(const ValueKey('comic-detail-info')))
                .dx,
            .1,
          ),
        );
        expect(button.bottom, lessThan(title.top));
        expect(button.left, greaterThan(cover.right));
      } else {
        expect(button.left, greaterThan(cover.right));
        expect(button.left, closeTo(title.left, 0.1));
        expect(title.bottom, lessThan(button.top));
      }
      final icon = tester.getRect(
        find.descendant(
          of: find.byType(FilledButton),
          matching: find.byIcon(Icons.menu_book),
        ),
      );
      final label = tester.getRect(find.text('Start reading'));
      expect((icon.left + label.right) / 2, closeTo(button.center.dx, 2));
      expect(icon.center.dy, closeTo(button.center.dy, 2));
      expect(find.text('Continue reading'), findsNothing);
      await library.saveProgress(_comic, 'one', 0);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byIcon(Icons.history),
        -200,
        scrollable: scrollable,
      );
      expect(find.text('Continue reading'), findsOneWidget);
      expect(find.text('Start reading'), findsNothing);
      expect(
        tester.getTopLeft(find.byIcon(Icons.history)).dx,
        closeTo(
          tester.getTopLeft(find.byKey(const ValueKey('comic-detail-info'))).dx,
          0.1,
        ),
      );
      await tester.tap(find.byTooltip('Download'));
      await tester.pumpAndSettle();
      expect(find.byType(CheckboxListTile), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in [
    const Size(320, 640),
    const Size(390, 844),
    const Size(1000, 600),
  ]) {
    testWidgets('comic dates appear above the reading action at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const comic = Comic(
        source: 'fixture',
        id: 'dated-book',
        title: 'Dated book',
        extra: {
          'publishedAt': '2020-01-02T00:00:00Z',
          'updatedAt': '2024-03-04T00:00:00Z',
        },
      );
      await pump(
        tester,
        const ComicDetailScreen(comic: comic),
        _Library(),
        _Source()..detailResult = comic,
      );
      final labels = S.of(tester.element(find.byType(ComicDetailScreen)));
      final release = find.text(labels.releaseDate);
      final updated = find.text(labels.lastUpdated);
      final cover = tester.getRect(
        find.byKey(const ValueKey('comic-detail-cover')),
      );
      final button = tester.getRect(
        find.ancestor(
          of: find.text('Start reading'),
          matching: find.byType(FilledButton),
        ),
      );
      expect(find.text('2020-01-02'), findsOneWidget);
      expect(find.text('2024-03-04'), findsOneWidget);
      expect(tester.getBottomLeft(release).dy, lessThan(button.top));
      expect(tester.getBottomLeft(updated).dy, lessThan(button.top));
      expect(
        tester.getBottomLeft(find.text('2020-01-02')).dy,
        lessThan(button.top),
      );
      expect(
        tester.getBottomLeft(find.text('2024-03-04')).dy,
        lessThan(button.top),
      );
      expect(tester.getTopLeft(release).dx, greaterThan(cover.right));
      expect(tester.getTopLeft(updated).dx, greaterThan(cover.right));
      expect(tester.takeException(), isNull);
    });
  }

  for (final published in [true, false]) {
    testWidgets(
      'comic details show the ${published ? 'release' : 'update'} date above reading',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final comic = Comic(
          source: 'fixture',
          id: 'single-date-book',
          title: 'Single date',
          extra: {published ? 'publishedAt' : 'updatedAt': '2024-03-04'},
        );
        await pump(
          tester,
          ComicDetailScreen(comic: comic),
          _Library(),
          _Source()..detailResult = comic,
        );
        final labels = S.of(tester.element(find.byType(ComicDetailScreen)));
        expect(
          find.text(published ? labels.releaseDate : labels.lastUpdated),
          findsOneWidget,
        );
        expect(
          find.text(published ? labels.lastUpdated : labels.releaseDate),
          findsNothing,
        );
        final button = tester.getRect(
          find.ancestor(
            of: find.text('Start reading'),
            matching: find.byType(FilledButton),
          ),
        );
        expect(
          tester.getBottomLeft(find.text('2024-03-04')).dy,
          lessThan(button.top),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'detail history follows library changes and offline chapter metadata',
    (tester) async {
      const comic = Comic(
        source: 'fixture',
        id: 'book',
        title: 'Fixture book',
        chapters: [ComicChapter('two', 'Online chapter')],
      );
      const progressComic = Comic(
        source: 'fixture',
        id: 'book',
        title: 'Fixture book',
        chapters: [ComicChapter('one', 'Saved offline chapter')],
      );
      final library = _NotifyingLibrary();
      await pump(
        tester,
        const ComicDetailScreen(comic: comic),
        library,
        _Source()..detailResult = comic,
      );
      expect(find.byIcon(Icons.history), findsNothing);

      expect(find.text('Start reading'), findsOneWidget);
      expect(find.text('Continue reading'), findsNothing);
      await library.saveProgress(progressComic, 'one', 0);
      await tester.pumpAndSettle();
      final page = S.of(tester.element(find.byType(ComicDetailScreen)));
      expect(
        find.text('Saved offline chapter ${page.comicPreviewPage(1)}'),
        findsOneWidget,
      );
      expect(
        tester
            .getTopLeft(
              find.text('Saved offline chapter ${page.comicPreviewPage(1)}'),
            )
            .dy,
        greaterThan(
          tester
              .getRect(
                find.ancestor(
                  of: find.text('Start reading'),
                  matching: find.byType(FilledButton),
                ),
              )
              .bottom,
        ),
      );
      expect(find.byIcon(Icons.history), findsOneWidget);
      expect(find.text('Start reading'), findsOneWidget);
      expect(find.text('Continue reading'), findsNothing);
      expect(tester.takeException(), isNull);

      await library.removeHistory(progressComic);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.history), findsNothing);
      expect(find.text('Start reading'), findsOneWidget);
      expect(find.text('Continue reading'), findsNothing);
      expect(
        find.text('Saved offline chapter ${page.comicPreviewPage(1)}'),
        findsNothing,
      );
    },
  );

  testWidgets(
    'chapter thumbnails open a page preview before reading a selected page',
    (tester) async {
      await StorageService.remove('comic_chapter_thumbnails');
      tester.view.physicalSize = const Size(320, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await StorageService.setString('comic_reading_mode', 'leftToRight');
      await StorageService.setInt('comic_preload', 0);
      final comic = Comic(
        source: 'fixture',
        id: 'book',
        title: 'Fixture book',
        description: List.filled(80, 'Synopsis').join('\n'),
        chapters: _comic.chapters,
      );
      final source = _Source()..detailResult = comic;
      final library = _Library()
        ..last = ComicProgress(comic, 'one', 7, DateTime(2026));
      final loaded = <String>[];
      await pump(
        tester,
        ComicDetailScreen(comic: comic),
        library,
        source,
        loadImage: (page) async {
          loaded.add(page.url);
          return _png;
        },
      );
      expect(source.pageRequests, isEmpty);
      await tester.scrollUntilVisible(
        find.text('Chapter 1'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      final thumbnail = find.byKey(
        const ValueKey('comic-chapter-thumbnail-one-3'),
      );
      await waitForPreviewContent(tester, thumbnail);
      final image = find.descendant(
        of: thumbnail,
        matching: find.byType(Image),
      );
      await waitForPreviewContent(tester, image);
      await waitForDecodedImage(tester, image);
      await tester.ensureVisible(thumbnail);
      await tester.pumpAndSettle();
      expect(source.pageRequests, contains('one'));
      expect(loaded.where((url) => url.startsWith('page-')).toSet(), {
        'page-0',
        'page-3',
        'page-7',
      });
      await tester.tap(thumbnail);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.byType(ComicPagePreview), findsOneWidget);
      expect(find.byType(ComicReaderScreen), findsNothing);
      expect(
        tester
            .widget<ComicPagePreview>(find.byType(ComicPagePreview))
            .initialPage,
        3,
      );
      expect(library.last?.page, 7);
      final previewTile = find.byKey(const ValueKey('comic-page-preview-3'));
      final previewImage = find.descendant(
        of: previewTile,
        matching: find.byType(RawImage),
      );
      await waitForPreviewContent(tester, previewImage);
      await tester.tap(find.byKey(const ValueKey('comic-page-preview-close')));
      await tester.pumpAndSettle();
      expect(find.byType(ComicReaderScreen), findsNothing);
      expect(library.last?.page, 7);

      await tester.tap(thumbnail);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      final selectedTile = find.byKey(const ValueKey('comic-page-preview-3'));
      final selectedImage = find.descendant(
        of: selectedTile,
        matching: find.byType(RawImage),
      );
      await waitForPreviewContent(tester, selectedImage);
      await tester.tap(selectedTile);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ComicReaderScreen>(find.byType(ComicReaderScreen))
            .initialPage,
        3,
      );
      expect(readerPageValue('4/8'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(library.last?.page, 3);
      Navigator.of(tester.element(find.byType(ComicReaderScreen))).pop();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byIcon(Icons.history),
        -400,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      final historyPage = S.of(tester.element(find.byType(ComicDetailScreen)));
      expect(
        find.text('Chapter 1 ${historyPage.comicPreviewPage(4)}'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final size in [const Size(390, 844), const Size(1280, 720)]) {
    for (final withTrack in [false, true]) {
      testWidgets(
        'chapter preview covers the shared Dock at $size (track=$withTrack)',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await StorageService.remove('comic_chapter_thumbnails');
          await StorageService.setInt('comic_preload', 0);
          final library = _Library();
          final source = _Source();
          final pages = List.generate(20, (index) => ComicPage('page-$index'));
          await pump(
            tester,
            const ComicDetailScreen(comic: _comic),
            library,
            source,
            downloads: _PreviewDownloads(library, source, pages),
            appNavigation: true,
            track: withTrack
                ? const AudioTrack(
                    id: 'chapter-preview-dock-track',
                    title: 'Audio',
                    url: 'https://example.invalid/audio.mp3',
                  )
                : null,
          );
          final thumbnail = find.byKey(
            const ValueKey('comic-chapter-thumbnail-one-9'),
          );
          await waitForPreviewContent(tester, thumbnail);
          await tester.ensureVisible(thumbnail);
          await tester.pumpAndSettle();
          final dock = size.width > size.height
              ? withTrack
                    ? find.byType(MiniPlayer)
                    : find.byType(NavigationRail)
              : find.byType(AppBottomDock);
          final dockRect = tester.getRect(dock);

          await tester.tap(thumbnail);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          await tester.pump();
          final preview = find.byType(ComicPagePreview);
          final controller = tester
              .widget<ComicPagePreview>(preview)
              .scrollController;
          controller.jumpTo(controller.position.maxScrollExtent);
          await tester.pump();
          final lastPage = find.byKey(const ValueKey('comic-page-preview-19'));
          final image = find.descendant(
            of: lastPage,
            matching: find.byType(RawImage),
          );
          await waitForPreviewContent(tester, image);
          final pageRect = tester.getRect(lastPage);
          if (size.width < size.height || withTrack) {
            expect(pageRect.bottom, greaterThan(dockRect.top));
          }
          expect(
            lastPage.hitTestable(at: const Alignment(0, .9)),
            findsOneWidget,
          );
          await tester.tapAt(Offset(pageRect.center.dx, pageRect.bottom - 8));
          await tester.pumpAndSettle();
          expect(preview, findsNothing);
          expect(
            tester
                .widget<ComicReaderScreen>(find.byType(ComicReaderScreen))
                .initialPage,
            19,
          );
          Navigator.of(tester.element(find.byType(ComicReaderScreen))).pop();
          await tester.pumpAndSettle();
          expect(dock.hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('chapter previews retain distinct images after scrolling away', (
    tester,
  ) async {
    await StorageService.remove('comic_chapter_thumbnails');
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final comic = Comic(
      source: 'fixture',
      id: 'book',
      title: 'Fixture book',
      chapters: List.generate(
        12,
        (i) => ComicChapter('chapter-$i', 'Chapter ${i + 1}'),
      ),
    );
    final source = _DistinctChapterPageSource()..detailResult = comic;
    final imageRequests = <String>[];
    final images = <String, Uint8List>{};
    await pump(
      tester,
      ComicDetailScreen(comic: comic),
      _Library(),
      source,
      loadImage: (page) async {
        imageRequests.add(page.url);
        await Future<void>.delayed(Duration.zero);
        return images.putIfAbsent(page.url, () => Uint8List.fromList(_png));
      },
    );
    final scrollable = find.byType(Scrollable).first;
    final thumbnails = [
      for (final page in [0, 3, 7])
        find.byKey(ValueKey('comic-chapter-thumbnail-chapter-0-$page')),
    ];
    await tester.scrollUntilVisible(
      thumbnails.first,
      250,
      scrollable: scrollable,
    );
    for (final thumbnail in thumbnails) {
      await waitForPreviewContent(tester, thumbnail);
      final image = find.descendant(
        of: thumbnail,
        matching: find.byType(Image),
      );
      await waitForPreviewContent(tester, image);
      await waitForDecodedImage(tester, image);
    }
    await pumpFrames(tester, frames: 3);
    final position = tester.state<ScrollableState>(scrollable).position;
    final firstChapterOffset = position.pixels;

    for (var revisit = 0; revisit < 2; revisit++) {
      await tester.scrollUntilVisible(
        find.text('Chapter 12'),
        300,
        scrollable: scrollable,
      );
      for (final page in [0, 3, 7]) {
        final image = find.descendant(
          of: find.byKey(ValueKey('comic-chapter-thumbnail-chapter-11-$page')),
          matching: find.byType(Image),
        );
        await waitForPreviewContent(tester, image);
        await waitForDecodedImage(tester, image);
      }
      await tester.pumpAndSettle();
      expect(thumbnails.first.hitTestable(), findsNothing);
      position.jumpTo(firstChapterOffset);
      await tester.pump();
      for (final thumbnail in thumbnails) {
        expect(thumbnail.hitTestable(), findsOneWidget);
        expect(
          tester
              .widget<RawImage>(
                find.descendant(of: thumbnail, matching: find.byType(RawImage)),
              )
              .image,
          isNotNull,
        );
        expect(
          find.descendant(
            of: thumbnail,
            matching: find.byType(CircularProgressIndicator),
          ),
          findsNothing,
        );
      }
      await tester.pumpAndSettle();
    }
    expect(source.pageRequests, containsAll(['chapter-0', 'chapter-11']));
    expect(source.pageRequests, hasLength(source.pageRequests.toSet().length));
    expect(imageRequests, contains('chapter-11/page-0'));
    expect(imageRequests, hasLength(imageRequests.toSet().length));
    expect(tester.takeException(), isNull);
  });

  testWidgets('chapter previews reuse an in-flight listing after scrolling', (
    tester,
  ) async {
    await StorageService.remove('comic_chapter_thumbnails');
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final comic = Comic(
      source: 'fixture',
      id: 'book',
      title: 'Fixture book',
      chapters: List.generate(
        12,
        (i) => ComicChapter('chapter-$i', 'Chapter ${i + 1}'),
      ),
    );
    final gate = Completer<List<ComicPage>>();
    final source = _DistinctChapterPageSource()
      ..detailResult = comic
      ..pageGates['chapter-0'] = gate;
    await pump(
      tester,
      ComicDetailScreen(comic: comic),
      _Library(),
      source,
      settle: false,
    );
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Chapter 1'),
      250,
      scrollable: scrollable,
    );
    await pumpFrames(tester, frames: 3);
    final position = tester.state<ScrollableState>(scrollable).position;
    final firstChapterOffset = position.pixels;
    await tester.scrollUntilVisible(
      find.text('Chapter 12'),
      300,
      scrollable: scrollable,
    );
    await tester.pumpAndSettle();
    position.jumpTo(firstChapterOffset);
    await pumpFrames(tester, frames: 3);
    expect(source.pageRequests.where((id) => id == 'chapter-0'), hasLength(1));
    gate.complete(List.generate(8, (i) => ComicPage('chapter-0/page-$i')));
    final thumbnail = find.byKey(
      const ValueKey('comic-chapter-thumbnail-chapter-0-0'),
    );
    await waitForPreviewContent(tester, thumbnail);
    await tester.pumpAndSettle();
    expect(thumbnail.hitTestable(), findsOneWidget);
    expect(source.pageRequests.where((id) => id == 'chapter-0'), hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'hidden chapter previews wait for their tab before loading images',
    (tester) async {
      await StorageService.remove('comic_chapter_thumbnails');
      tester.view.physicalSize = const Size(320, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const comic = Comic(
        source: 'fixture',
        id: 'preview-tab-book',
        title: 'Preview tab book',
        cover: 'fixture-cover',
        chapters: [ComicChapter('one', 'Chapter 1')],
      );
      final gate = Completer<List<ComicPage>>();
      final source = _DistinctChapterPageSource()
        ..commentsEnabled = true
        ..detailResult = comic
        ..pageGates['one'] = gate;
      final loaded = <String>[];
      await pump(
        tester,
        const ComicDetailScreen(comic: comic),
        _Library(),
        source,
        loadImage: (page) async {
          loaded.add(page.url);
          return _png;
        },
        settle: false,
      );
      final scrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('Chapter 1'),
        250,
        scrollable: scrollable,
      );
      await pumpFrames(tester, frames: 3);
      expect(source.pageRequests, ['one']);
      final labels = S.of(tester.element(find.byType(ComicDetailScreen)));
      await tester.tap(find.text(labels.comicComments));
      await tester.pumpAndSettle();

      gate.complete(List.generate(8, (i) => ComicPage('one/page-$i')));
      await tester.pumpAndSettle();
      expect(loaded.where((url) => url.startsWith('one/page-')), isEmpty);

      await tester.tap(find.text(labels.comicChapters));
      await tester.pumpAndSettle();
      expect(loaded.where((url) => url.startsWith('one/page-')).toSet(), {
        'one/page-0',
        'one/page-3',
        'one/page-7',
      });
      expect(source.pageRequests, ['one']);
      await tester.tap(find.text(labels.comicComments));
      await tester.pumpAndSettle();
      await tester.tap(find.text(labels.comicChapters));
      await tester.pumpAndSettle();
      expect(loaded.where((url) => url.startsWith('one/page-')), hasLength(3));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('chapter thumbnails retry a failed page listing', (tester) async {
    final source = _Source()..failedChapter = 'one';
    final pagesCache = <String, Future<List<ComicPage>>>{};
    await pump(
      tester,
      Scaffold(
        body: ComicChapterThumbnails(
          comic: _comic,
          chapter: const ComicChapter('one', 'Chapter 1'),
          pagesCache: pagesCache,
          onSelected: (_, _) {},
        ),
      ),
      _Library(),
      source,
    );
    expect(find.text('Retry'), findsOneWidget);
    source.failedChapter = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('comic-chapter-thumbnail-one-7')),
      findsOneWidget,
    );
    expect(source.pageRequests, ['one', 'one']);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'chapter detail previews reuse offline pages without source requests',
    (tester) async {
      await StorageService.remove('comic_chapter_thumbnails');
      final source = _Source()..failedChapter = 'one';
      final library = _Library();
      final downloads = _PreviewDownloads(
        library,
        source,
        List.generate(
          8,
          (i) => ComicPage('page-$i', localPath: 'offline-$i.png'),
        ),
      );
      final loaded = <String?>[];
      await pump(
        tester,
        const ComicDetailScreen(comic: _comic),
        library,
        source,
        downloads: downloads,
        loadImage: (page) async {
          loaded.add(page.localPath);
          return _png;
        },
      );
      await tester.scrollUntilVisible(
        find.text('Chapter 1'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      final thumbnail = find.byKey(
        const ValueKey('comic-chapter-thumbnail-one-3'),
      );
      await waitForPreviewContent(tester, thumbnail);
      expect(source.pageRequests, isEmpty);
      expect(loaded.whereType<String>().toSet(), {
        'offline-0.png',
        'offline-3.png',
        'offline-7.png',
      });
      await tester.tap(thumbnail);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      final selectedTile = find.byKey(const ValueKey('comic-page-preview-3'));
      final selectedImage = find.descendant(
        of: selectedTile,
        matching: find.byType(RawImage),
      );
      await waitForPreviewContent(tester, selectedImage);
      expect(loaded, contains('offline-3.png'));
      await tester.tap(selectedTile);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ComicReaderScreen>(find.byType(ComicReaderScreen))
            .initialPage,
        3,
      );
      expect(source.pageRequests, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('chapter thumbnail setting persists and prevents page requests', (
    tester,
  ) async {
    await StorageService.remove('comic_chapter_thumbnails');
    final source = _Source();
    final library = _Library();
    await pump(tester, const ComicSettingsScreen(), library, source);
    final title = find.text('Chapter thumbnails');
    await tester.ensureVisible(title);
    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(StorageService.getBool('comic_chapter_thumbnails'), isFalse);
    await pump(
      tester,
      const ComicDetailScreen(comic: _comic),
      _Library(),
      source,
    );
    await tester.scrollUntilVisible(
      find.text('Chapter 1'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.byType(ComicChapterThumbnails), findsNothing);
    expect(source.pageRequests, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('comic metadata uses shared styles and deduplicates tags', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await StorageService.setBool('comic_chapter_thumbnails', false);
    const comic = Comic(
      source: 'fixture',
      id: 'book',
      title: 'Fixture book',
      tags: ['Fixture tag', 'Fixture tag', 'Other tag'],
      chapters: [
        ComicChapter('one', 'Chapter 1'),
        ComicChapter('two', 'Chapter 2'),
      ],
      extra: {
        'authors': ['Fixture author'],
        'publishedAt': '2026-01-02T00:00:00Z',
        'updatedAt': '2026-02-03T00:00:00Z',
      },
    );
    await pump(
      tester,
      const ComicDetailScreen(comic: comic),
      _Library(),
      _Source()..detailResult = comic,
    );
    await tester.scrollUntilVisible(
      find.text('Fixture tag'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Fixture tag'), findsOneWidget);
    expect(find.text('Fixture author'), findsOneWidget);
    expect(find.text('2026-01-02'), findsOneWidget);
    expect(find.text('2026-02-03'), findsOneWidget);
    final author = tester.widget<MetadataSearchChip>(
      find.ancestor(
        of: find.text('Fixture author'),
        matching: find.byType(MetadataSearchChip),
      ),
    );
    expect(author.fontSize, 12);
    expect(author.borderRadius, 6);
    expect(tester.takeException(), isNull);
  });

  testWidgets('EH labels translate without changing the tag search', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const comic = Comic(
      source: 'ehentai',
      id: 'book',
      title: 'EH book',
      tags: ['language:english', 'other:missing'],
      chapters: [ComicChapter('one', 'Chapter 1')],
    );
    final source = _Source('ehentai')..detailResult = comic;
    await pump(
      tester,
      const ComicDetailScreen(comic: comic),
      _Library(),
      source,
      locale: const Locale('zh'),
      ehTagTranslations: {'rows:language': '语言', 'language:english': '英语'},
    );

    await tester.scrollUntilVisible(
      find.text('语言:英语'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('语言:英语'), findsOneWidget);
    expect(find.text('other:missing'), findsOneWidget);
    await tester.tap(find.text('语言:英语'));
    await tester.pumpAndSettle();
    final search = tester.widget<ComicSearchScreen>(
      find.byType(ComicSearchScreen),
    );
    expect(search.initialSource, 'ehentai');
    expect(search.initialQuery, 'language:english');
    expect(source.searchQueries, contains('language:english'));
  });

  testWidgets('EH list labels translate without affecting other sources', (
    tester,
  ) async {
    const ehComic = Comic(
      source: 'ehentai',
      id: 'book',
      title: 'EH book',
      cover: 'eh-cover',
      tags: ['language:english'],
    );
    const otherComic = Comic(
      source: 'fixture',
      id: 'other',
      title: 'Other book',
      cover: 'other-cover',
      tags: ['language:english'],
    );
    await pump(
      tester,
      const Scaffold(body: ComicGrid(comics: [ehComic, otherComic])),
      _Library(),
      _Source('ehentai'),
      other: _Source(),
      locale: const Locale('zh'),
      ehTagTranslations: {'rows:language': '语言', 'language:english': '英语'},
      loadImage: (_) async => Uint8List.fromList(_png),
      settle: false,
    );

    await waitForFinder(tester, find.text('语言:英语'));
    expect(find.text('language:english'), findsOneWidget);
  });

  testWidgets('EH detail labels use Traditional Chinese and keep the search', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const comic = Comic(
      source: 'ehentai',
      id: 'book',
      title: 'EH book',
      tags: ['language:english', 'other:missing'],
      chapters: [ComicChapter('one', 'Chapter 1')],
    );
    final source = _Source('ehentai')..detailResult = comic;
    await pump(
      tester,
      const ComicDetailScreen(comic: comic),
      _Library(),
      source,
      locale: const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
      ehTagTranslations: {'rows:language': '语言', 'language:english': '英语'},
    );

    await tester.scrollUntilVisible(
      find.text('語言:英語'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('語言:英語'), findsOneWidget);
    expect(find.text('other:missing'), findsOneWidget);
    await tester.tap(find.text('語言:英語'));
    await tester.pumpAndSettle();
    final search = tester.widget<ComicSearchScreen>(
      find.byType(ComicSearchScreen),
    );
    expect(search.initialQuery, 'language:english');
    expect(source.searchQueries, contains('language:english'));
  });

  testWidgets('EH list labels use Traditional Chinese', (tester) async {
    final locale = ValueNotifier(
      const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
    );
    addTearDown(locale.dispose);
    const ehComic = Comic(
      source: 'ehentai',
      id: 'book',
      title: 'EH book',
      cover: 'eh-cover',
      tags: ['language:english'],
    );
    const otherComic = Comic(
      source: 'fixture',
      id: 'other',
      title: 'Other book',
      cover: 'other-cover',
      tags: ['language:english'],
    );
    await pump(
      tester,
      Builder(
        builder: (context) => ValueListenableBuilder<Locale>(
          valueListenable: locale,
          builder: (context, locale, child) => Localizations.override(
            context: context,
            locale: locale,
            child: child!,
          ),
          child: const Scaffold(body: ComicGrid(comics: [ehComic, otherComic])),
        ),
      ),
      _Library(),
      _Source('ehentai'),
      other: _Source(),
      locale: const Locale('zh'),
      ehTagTranslations: {'rows:language': '语言', 'language:english': '英语'},
      loadImage: (_) async => Uint8List.fromList(_png),
      settle: false,
    );

    await waitForFinder(tester, find.text('語言:英語'));
    expect(find.text('語言:英語'), findsOneWidget);
    expect(find.text('language:english'), findsOneWidget);

    locale.value = const Locale('zh');
    await tester.pumpAndSettle();
    expect(find.text('语言:英语'), findsOneWidget);
    locale.value = const Locale('en');
    await tester.pumpAndSettle();
    expect(find.text('language:english'), findsNWidgets(2));
  });

  testWidgets('EH tags keep their original text in a non-Chinese locale', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const comic = Comic(
      source: 'ehentai',
      id: 'book',
      title: 'EH book',
      tags: ['language:english'],
      chapters: [ComicChapter('one', 'Chapter 1')],
    );
    await pump(
      tester,
      const ComicDetailScreen(comic: comic),
      _Library(),
      _Source('ehentai')..detailResult = comic,
      ehTagTranslations: {'language:english': '英语'},
    );

    await tester.scrollUntilVisible(
      find.text('language:english'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('language:english'), findsOneWidget);
    expect(find.text('英语'), findsNothing);
  });

  testWidgets('EH tags retry after an offline request when details open', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const comic = Comic(
      source: 'ehentai',
      id: 'book',
      title: 'EH retry book',
      cover: 'eh-cover',
      tags: ['language:english'],
      chapters: [ComicChapter('one', 'Chapter 1')],
    );
    var attempts = 0;
    final pending = StreamController<Map<String, String>>.broadcast();
    addTearDown(pending.close);
    await pump(
      tester,
      Consumer(
        builder: (context, ref, _) {
          ref.watch(ehTagTranslationsProvider);
          return Scaffold(
            body: FilledButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const ComicDetailScreen(comic: comic),
                ),
              ),
              child: const Text('Open EH details'),
            ),
          );
        },
      ),
      _Library(),
      _Source('ehentai')..detailResult = comic,
      locale: const Locale('zh'),
      ehTagTranslationStream: () =>
          ++attempts == 1 ? Stream.value(<String, String>{}) : pending.stream,
    );

    expect(attempts, 1);
    await tester.tap(find.text('Open EH details'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    Navigator.of(tester.element(find.byType(ComicDetailScreen))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open EH details'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    pending.add({'rows:language': '语言', 'language:english': '英语'});
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('语言:英语'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('语言:英语'), findsOneWidget);
  });

  testWidgets('comic comments display avatars and localized creation times', (
    tester,
  ) async {
    await StorageService.setBool('comic_chapter_thumbnails', false);
    final createdAt = DateTime.utc(2026, 1, 2, 3, 4);
    final source = _Source()
      ..commentsEnabled = true
      ..commentsResult = [
        ComicComment(
          'Reader',
          'Timed comment',
          createdAt: createdAt,
          avatar: const ComicPage('fixture-avatar'),
          score: '5',
        ),
        const ComicComment('Other reader', 'Untimed comment'),
      ];
    final loaded = <String>[];
    await pump(
      tester,
      const ComicDetailScreen(comic: _comic),
      _Library(),
      source,
      loadImage: (page) async {
        loaded.add(page.url);
        return _png;
      },
    );
    final labels = S.of(tester.element(find.byType(ComicDetailScreen)));
    final comments = find.text(labels.comicComments);
    expect(source.commentReads, 0);
    await tester.scrollUntilVisible(
      comments,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(comments);
    await tester.pumpAndSettle();
    final avatar = find.byWidgetPredicate(
      (widget) => widget is ComicCover && widget.page.url == 'fixture-avatar',
    );
    final avatarImage = find.descendant(
      of: avatar,
      matching: find.byType(Image),
    );
    await waitForPreviewContent(tester, avatarImage);
    await waitForDecodedImage(tester, avatarImage);
    await tester.pumpAndSettle();
    expect(
      find.text(
        labels.comicCommentTime(createdAt.toLocal(), createdAt.toLocal()),
      ),
      findsOneWidget,
    );
    expect(find.text('5'), findsOneWidget);
    expect(find.byIcon(Icons.person_outline), findsOneWidget);
    expect(loaded, contains('fixture-avatar'));
    expect(find.text('Untimed comment'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('comment tab loads on selection and remains read only', (
    tester,
  ) async {
    final source = _Source()..commentsEnabled = true;
    await pump(
      tester,
      const ComicDetailScreen(comic: _comic),
      _Library(),
      source,
    );
    final labels = S.of(tester.element(find.byType(ComicDetailScreen)));
    final comments = find.text(labels.comicComments);
    expect(find.text(labels.comicChapters), findsOneWidget);
    expect(find.text('Existing comment'), findsNothing);
    expect(source.commentReads, 0);
    await tester.scrollUntilVisible(
      comments,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(comments);
    await tester.pumpAndSettle();
    expect(source.commentReads, 1);
    expect(find.text('Existing comment'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('pending comments settle after switching back to chapters', (
    tester,
  ) async {
    final source = _Source()
      ..commentsEnabled = true
      ..commentGate = Completer<List<ComicComment>>();
    await pump(
      tester,
      const ComicDetailScreen(comic: _comic),
      _Library(),
      source,
    );
    final labels = S.of(tester.element(find.byType(ComicDetailScreen)));
    final chapters = find.text(labels.comicChapters);
    final comments = find.text(labels.comicComments);
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(comments, 200, scrollable: scrollable);
    await tester.tap(comments);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(source.commentReads, 1);

    await tester.tap(chapters);
    await tester.pumpAndSettle();

    expect(source.commentReads, 1);
    expect(
      tester
          .widget<TabBar>(find.byKey(const ValueKey('comic-detail-tabs')))
          .controller!
          .index,
      0,
    );
    expect(find.text('Chapter 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('comic detail tabs animate and reverse horizontal drags', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final source = _Source()..commentsEnabled = true;
    await pump(
      tester,
      const ComicDetailScreen(comic: _comic),
      _Library(),
      source,
    );
    final labels = S.of(tester.element(find.byType(ComicDetailScreen)));
    final commentsTab = find.text(labels.comicComments);
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(commentsTab, 200, scrollable: scrollable);

    final pageView = find.byType(SliverTabPageView, skipOffstage: false);
    double pagePosition() =>
        tester.widget<SliverTabPageView>(pageView).position.value;

    expect(pagePosition(), 0);
    expect(source.commentReads, 0);
    final chapter = find.text('Chapter 1');
    final chapterLeft = tester.getTopLeft(chapter).dx;
    await tester.tap(commentsTab);
    expect(source.commentReads, 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final middlePosition = pagePosition();
    expect(middlePosition, greaterThan(0));
    expect(middlePosition, lessThan(1));
    expect(tester.getTopLeft(chapter).dx, lessThan(chapterLeft));
    expect(
      tester
          .widget<TabBar>(find.byKey(const ValueKey('comic-detail-tabs')))
          .controller!
          .animation!
          .value,
      closeTo(middlePosition, 0.01),
    );
    await tester.pumpAndSettle();
    expect(pagePosition(), 1);
    expect(find.text('Existing comment'), findsOneWidget);

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Existing comment')),
    );
    await gesture.moveBy(const Offset(120, 0));
    await tester.pump(const Duration(milliseconds: 80));
    expect(pagePosition(), lessThan(1));
    await gesture.moveBy(const Offset(-120, 0));
    await tester.pump(const Duration(milliseconds: 80));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(pagePosition(), 1);
    expect(source.commentReads, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reducing motion during a tab change restores the short page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final reduceMotion = ValueNotifier(false);
    addTearDown(reduceMotion.dispose);
    final comic = Comic(
      source: 'fixture',
      id: 'motion-book',
      title: 'Motion book',
      cover: 'fixture-cover',
      chapters: List.generate(
        40,
        (index) => ComicChapter('motion-$index', 'Motion chapter $index'),
      ),
    );
    final source = _Source()
      ..detailResult = comic
      ..commentsEnabled = true
      ..commentsResult = const [];
    await pump(
      tester,
      ComicDetailScreen(comic: comic),
      _Library(),
      source,
      reduceMotionNotifier: reduceMotion,
    );
    final labels = S.of(tester.element(find.byType(ComicDetailScreen)));
    final tabs = find.byKey(const ValueKey('comic-detail-tabs'));
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Motion chapter 39'),
      800,
      scrollable: scrollable,
    );
    final position = tester.state<ScrollableState>(scrollable).position;
    final chapterOffset = position.pixels;
    expect(source.commentReads, 0);

    await tester.tap(find.text(labels.comicComments));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final pageView = find.byType(SliverTabPageView, skipOffstage: false);
    final transitionPosition = tester
        .widget<SliverTabPageView>(pageView)
        .position
        .value;
    expect(transitionPosition, greaterThan(0));
    expect(transitionPosition, lessThan(1));
    reduceMotion.value = true;
    await tester.pump();
    await tester.pumpAndSettle();

    expect(source.commentReads, 1);
    expect(tester.widget<SliverTabPageView>(pageView).position.value, 1);
    expect(
      tester.widget<SliverTabPageView>(pageView).transitionSourceIndex,
      isNull,
    );
    expect(tester.widget<TabBar>(tabs).controller!.index, 1);
    expect(position.pixels, lessThan(chapterOffset));
    expect(
      tester.getTopLeft(tabs).dy,
      closeTo(tester.getRect(find.byType(AppBar)).bottom, 0.1),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'comic detail reflows across rotation and retains the selected comment tab',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final comic = Comic(
        source: 'fixture',
        id: 'layout-book',
        title: 'Layout book',
        cover: 'fixture-cover',
        description: List.filled(24, 'Synopsis text').join(' '),
        extra: const {
          'authors': ['Layout author'],
        },
        tags: const ['Layout tag'],
        chapters: List.generate(
          40,
          (index) => ComicChapter('layout-$index', 'Layout chapter $index'),
        ),
      );
      final source = _Source()
        ..detailResult = comic
        ..commentsEnabled = true
        ..commentsResult = const [ComicComment('Reader', 'Layout comment')]
        ..commentGate = Completer<List<ComicComment>>();
      await pump(tester, ComicDetailScreen(comic: comic), _Library(), source);

      final coverFinder = find.byKey(const ValueKey('comic-detail-cover'));
      final infoFinder = find.byKey(const ValueKey('comic-detail-info'));
      final titleFinder = find.byType(WorkTitleHeader);
      expect(
        tester.getRect(infoFinder).left,
        closeTo(tester.getRect(coverFinder).right + 16, 0.1),
      );
      expect(
        tester.getBottomLeft(coverFinder).dy,
        lessThan(tester.getTopLeft(titleFinder).dy),
      );
      expect(
        tester.getBottomLeft(infoFinder).dy,
        lessThan(tester.getTopLeft(titleFinder).dy),
      );
      expect(find.text('Layout chapter 39'), findsNothing);
      expect(source.commentReads, 0);
      expect(tester.takeException(), isNull);

      final labels = S.of(tester.element(find.byType(ComicDetailScreen)));
      final tabsFinder = find.byKey(const ValueKey('comic-detail-tabs'));
      final scrollable = find
          .descendant(
            of: find.byKey(const PageStorageKey<String>('comic-detail-scroll')),
            matching: find.byType(Scrollable),
          )
          .first;
      tester.view.physicalSize = const Size(900, 500);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(coverFinder).right,
        lessThan(tester.getRect(titleFinder).left),
      );
      expect(
        tester.getTopLeft(infoFinder).dy,
        greaterThan(tester.getBottomLeft(titleFinder).dy),
      );
      final landscapeCover = tester.getRect(coverFinder);
      final position = tester.state<ScrollableState>(scrollable).position;
      final initialOffset = position.pixels;
      await tester.dragFrom(const Offset(700, 430), const Offset(0, -180));
      await tester.pumpAndSettle();
      expect(tester.getRect(coverFinder), landscapeCover);
      expect(position.pixels, greaterThan(initialOffset));
      expect(source.commentReads, 0);
      expect(tester.takeException(), isNull);

      for (final size in [const Size(568, 320), const Size(390, 844)]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(source.commentReads, 0);
        expect(
          tester.state<ScrollableState>(scrollable).position.pixels,
          greaterThan(0),
        );
        expect(tester.takeException(), isNull);
      }
      final lastChapter = find.text('Layout chapter 39');
      for (
        var attempt = 0;
        attempt < 10 && lastChapter.evaluate().isEmpty;
        attempt++
      ) {
        final chapterPosition = tester
            .state<ScrollableState>(scrollable)
            .position;
        chapterPosition.jumpTo(chapterPosition.maxScrollExtent);
        await tester.pumpAndSettle();
      }
      expect(find.text('Layout chapter 39'), findsOneWidget);
      final chapterTop = tester.getTopLeft(lastChapter).dy;

      await tester.tap(find.text(labels.comicComments));
      await tester.pump();
      expect(source.commentReads, 1);
      expect(find.text('Layout comment'), findsNothing);
      source.commentGate!.complete(source.commentsResult);
      await tester.pumpAndSettle();
      final commentFinder = find.text('Layout comment');
      final commentPosition = tester
          .state<ScrollableState>(scrollable)
          .position;
      commentPosition.jumpTo(commentPosition.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(commentFinder, findsOneWidget);
      expect(
        tester.getTopLeft(tabsFinder).dy,
        closeTo(tester.getRect(find.byType(AppBar)).bottom, 0.1),
      );

      for (final size in [
        const Size(900, 500),
        const Size(568, 320),
        const Size(390, 844),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        final rotatedPosition = tester
            .state<ScrollableState>(scrollable)
            .position;
        rotatedPosition.jumpTo(rotatedPosition.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(tester.widget<TabBar>(tabsFinder).controller!.index, 1);
        expect(commentFinder, findsOneWidget);
        expect(source.commentReads, 1);
        expect(tester.takeException(), isNull);
      }
      final commentTop = tester.getTopLeft(commentFinder).dy;
      await tester.tap(find.text(labels.comicChapters));
      await tester.pumpAndSettle();
      expect(commentFinder, findsNothing);
      expect(tester.getTopLeft(lastChapter).dy, closeTo(chapterTop, 1));
      await tester.tap(find.text(labels.comicComments));
      await tester.pumpAndSettle();
      expect(commentFinder, findsOneWidget);
      expect(tester.getTopLeft(commentFinder).dy, closeTo(commentTop, 1));
      expect(source.commentReads, 1);
      expect(tester.takeException(), isNull);
    },
  );

  for (final hasComments in [false, true]) {
    testWidgets(
      'comic detail fits enlarged text across rotation (comments: $hasComments)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final source = _Source()..commentsEnabled = hasComments;
        await pump(
          tester,
          const ComicDetailScreen(comic: _comic),
          _Library(),
          source,
          textScale: 1.4,
        );
        final labels = S.of(tester.element(find.byType(ComicDetailScreen)));
        final tabs = find.byKey(const ValueKey('comic-detail-tabs'));
        final chapterTab = hasComments
            ? find.descendant(
                of: tabs,
                matching: find.text(labels.comicChapters),
              )
            : find.text(labels.comicChapters);
        final commentTab = find.descendant(
          of: tabs,
          matching: find.text(labels.comicComments),
        );
        final visibleTab = hasComments ? commentTab : chapterTab;
        final scrollable = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(
          visibleTab,
          200,
          scrollable: scrollable,
        );
        await tester.pumpAndSettle();
        expect(commentTab, hasComments ? findsOneWidget : findsNothing);
        expect(chapterTab, findsOneWidget);
        expect(tester.takeException(), isNull);

        tester.view.physicalSize = const Size(568, 320);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          visibleTab,
          200,
          scrollable: scrollable,
        );
        await tester.pumpAndSettle();
        expect(commentTab, hasComments ? findsOneWidget : findsNothing);
        expect(chapterTab, findsOneWidget);
        expect(source.commentReads, 0);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('comment tab retries after a login-required response', (
    tester,
  ) async {
    final source = _Source()
      ..commentsEnabled = true
      ..commentsError = const ComicSourceException(
        'login required',
        loginRequired: true,
      );
    await pump(
      tester,
      const ComicDetailScreen(comic: _comic),
      _Library(),
      source,
    );
    final labels = S.of(tester.element(find.byType(ComicDetailScreen)));
    final commentsTab = find.text(labels.comicComments);
    await tester.scrollUntilVisible(
      commentsTab,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(commentsTab);
    await tester.pumpAndSettle();
    expect(find.text(labels.comicLoginRequired), findsOneWidget);
    expect(find.text(labels.comicSettings), findsOneWidget);
    expect(source.commentReads, 1);

    source.commentsError = null;
    await tester.tap(find.text(labels.retry));
    await tester.pumpAndSettle();
    expect(source.commentReads, 2);
    expect(find.text('Existing comment'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('offscreen detail tags are built only when scrolled into view', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final listing = Comic(
      source: 'fixture',
      id: 'book',
      title: 'Fixture book',
      cover: 'fixture-cover',
      description: List.filled(60, 'Synopsis line.').join('\n'),
      tags: List.generate(40, (index) => 'Tag $index'),
    );
    final source = _Source()..detailResult = listing;
    await pump(
      tester,
      const ComicDetailScreen(comic: _comic),
      _Library(),
      source,
    );
    expect(find.byType(MetadataSearchChip), findsNothing);
    final scrollable = find
        .descendant(
          of: find.byType(ComicDetailScreen),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('Tag 39'),
      320,
      scrollable: scrollable,
    );
    expect(find.text('Tag 39'), findsOneWidget);
    expect(find.byType(MetadataSearchChip), findsWidgets);
  });

  testWidgets('detail cover fills the available height after a window resize', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(
      tester,
      const ComicDetailScreen(comic: _comic),
      _Library(),
      _Source(),
    );
    final cover = find.byKey(const ValueKey('comic-detail-cover'));
    expect(tester.getSize(cover).width, closeTo(144, 0.1));
    tester.view.physicalSize = const Size(900, 600);
    await tester.pumpAndSettle();
    final viewport = tester.getSize(
      find.byKey(const PageStorageKey<String>('comic-detail-scroll')),
    );
    final bottomInset = MediaQuery.paddingOf(tester.element(cover)).bottom;
    final availableCoverHeight = viewport.height - 16 - bottomInset;
    final resizedCover = tester.getSize(cover);
    expect(resizedCover.height, closeTo(resizedCover.width * 160 / 100, 0.1));
    expect(
      resizedCover.width,
      closeTo(
        math.min(viewport.width * 2 / 3 - 32, availableCoverHeight * 100 / 160),
        0.1,
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'detail cover fills the viewport after opening from a rail-narrowed grid',
    (tester) async {
      await StorageService.setBool('comic_grid', true);
      tester.view.physicalSize = const Size(1000, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pump(
        tester,
        const Scaffold(
          body: Align(
            alignment: Alignment.centerRight,
            child: SizedBox(
              width: 920,
              height: 600,
              child: ComicGrid(comics: [_comic]),
            ),
          ),
        ),
        _Library(),
        _Source(),
      );
      final cardCover = tester.getSize(find.byType(ComicImage)).width;
      expect(cardCover, closeTo(824 / 3, 0.1));
      await waitForComicCardImage(tester, 'Fixture book');
      await tester.tap(find.text('Fixture book'));
      await tester.pumpAndSettle();
      final detailCover = find.byKey(const ValueKey('comic-detail-cover'));
      final landscapeViewport = tester.getSize(
        find.byKey(const PageStorageKey<String>('comic-detail-scroll')),
      );
      final bottomInset = MediaQuery.paddingOf(
        tester.element(detailCover),
      ).bottom;
      final landscapeCover = tester.getSize(detailCover);
      final landscapeHeight = landscapeViewport.height - 16 - bottomInset;
      expect(
        landscapeCover.width,
        closeTo(
          math.min(
            landscapeViewport.width * 2 / 3 - 32,
            landscapeHeight * 100 / 160,
          ),
          0.1,
        ),
      );
      expect(landscapeCover.height, closeTo(landscapeHeight, 0.1));
      expect(landscapeCover.width, greaterThan(cardCover));
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      final portraitCover = tester.getSize(detailCover);
      final portraitViewport = tester.getSize(
        find.byKey(const PageStorageKey<String>('comic-detail-scroll')),
      );
      final portraitBottomInset = MediaQuery.paddingOf(
        tester.element(detailCover),
      ).bottom;
      final portraitHeight = portraitViewport.height - 16 - portraitBottomInset;
      expect(
        portraitCover.width,
        closeTo(
          math.min(
            (portraitViewport.width - 32 - 16) / 2,
            portraitHeight * 100 / 160,
          ),
          0.1,
        ),
      );
      expect(portraitCover.width, closeTo(171, 0.1));
      expect(
        portraitCover.height,
        closeTo(portraitCover.width * 160 / 100, 0.1),
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final size in [
    const Size(320, 640),
    const Size(390, 844),
    const Size(768, 1024),
    const Size(800, 850),
    const Size(568, 320),
    const Size(1000, 600),
  ]) {
    for (final (label, bytes, ratio) in [
      ('wide', _widePng, 180 / 100),
      ('tall', _tallPng, 100 / 220),
    ]) {
      testWidgets('$label detail cover and right-inset reading at $size', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await pump(
          tester,
          const ComicDetailScreen(comic: _comic),
          _Library(),
          _Source(),
          loadImage: (_) async => bytes,
        );
        final cover = tester.getRect(
          find.byKey(const ValueKey('comic-detail-cover')),
        );
        expect(cover.width / cover.height, closeTo(ratio, 0.001));
        final viewport = tester.getSize(
          find.byKey(const PageStorageKey<String>('comic-detail-scroll')),
        );
        final isLandscape = size.width > size.height;
        final detailPadding = isLandscape || size.width > 320 ? 16.0 : 8.0;
        final availableCoverWidth = isLandscape
            ? viewport.width * 2 / 3 - 32
            : (viewport.width - detailPadding * 2 - 16) / 2;
        final availableCoverHeight =
            viewport.height -
            (isLandscape ? 16 : detailPadding) -
            MediaQuery.paddingOf(
              tester.element(find.byKey(const ValueKey('comic-detail-cover'))),
            ).bottom;
        final expectedWidth = math.min(
          availableCoverWidth,
          availableCoverHeight * ratio,
        );
        expect(cover.width, closeTo(expectedWidth, 0.1));
        expect(cover.height, lessThanOrEqualTo(availableCoverHeight));
        final info = tester.getRect(
          find.byKey(const ValueKey('comic-detail-info')),
        );
        expect(info.left, greaterThan(cover.right));
        if (!isLandscape) {
          expect(info.left, closeTo(cover.right + 16, 0.1));
          expect(info.top, closeTo(cover.top, 0.1));
        }
        final button = tester.getRect(
          find.ancestor(
            of: find.text('Start reading'),
            matching: find.byType(FilledButton),
          ),
        );
        final title = tester.getRect(find.byType(WorkTitleHeader));
        if (!isLandscape) {
          expect(button.left, closeTo(info.left, 0.1));
          expect(button.bottom, lessThan(title.top));
          expect(cover.bottom, lessThan(title.top));
        } else {
          expect(cover.right, lessThan(title.left));
          expect(button.left, closeTo(title.left, 0.1));
          expect(title.bottom, lessThan(button.top));
        }
        expect(button.left, greaterThan(cover.right));
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('detail metadata appears during push while chapter rows wait', (
    tester,
  ) async {
    const listing = Comic(
      source: 'fixture',
      id: 'book',
      title: 'Fixture book',
      cover: 'fixture-cover',
      description: 'Listing synopsis',
      tags: ['Fixture tag'],
      chapters: [ComicChapter('one', 'Chapter 1')],
    );
    final source = _Source()
      ..commentsEnabled = true
      ..chapterGate = Completer<List<ComicChapter>>()
      ..detailResult = const Comic(
        source: 'fixture',
        id: 'book',
        title: 'Loaded metadata',
        cover: 'fixture-cover',
        chapters: [ComicChapter('one', 'Chapter 1')],
      );
    await pump(
      tester,
      const Scaffold(body: Text('Origin')),
      _Library(),
      source,
      theme: AppTheme.lightTheme(null),
    );
    final navigator = Navigator.of(tester.element(find.text('Origin')));
    final route = MaterialPageRoute<void>(
      builder: (_) => const ComicDetailScreen(comic: listing),
    );
    navigator.push(route);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(route.animation!.status, AnimationStatus.forward);
    expect(source.detailRequests, 1);
    expect(source.chapterRequests, 1);
    expect(find.text('Listing synopsis'), findsOneWidget);
    expect(find.text('Fixture tag'), findsOneWidget);
    final labels = S.of(tester.element(find.byType(ComicDetailScreen)));
    expect(find.text('Chapter 1'), findsNothing);
    expect(
      tester.widget<WorkTitleHeader>(find.byType(WorkTitleHeader)).title,
      'Fixture book',
    );
    expect(
      tester
          .widget<IconButton>(
            find.ancestor(
              of: find.byTooltip('Download'),
              matching: find.byType(IconButton),
            ),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.ancestor(
              of: find.text('Start reading'),
              matching: find.byType(FilledButton),
            ),
          )
          .onPressed,
      isNull,
    );
    source.chapterGate!.complete(
      List.generate(
        1000,
        (index) => ComicChapter('chapter-$index', 'Loaded chapter $index'),
      ),
    );
    await tester.pump();
    final rows = find.byWidgetPredicate(
      (widget) =>
          widget is ListTile &&
          widget.title is Text &&
          ((widget.title! as Text).data?.startsWith('Loaded chapter ') ??
              false),
    );
    expect(rows, findsNothing);
    expect(find.text('Loaded chapter 999'), findsNothing);
    await tester.pumpAndSettle();
    expect(
      tester.widget<WorkTitleHeader>(find.byType(WorkTitleHeader)).title,
      'Loaded metadata',
    );
    expect(rows.evaluate().length, lessThan(30));
    final scrollable = find
        .descendant(
          of: find.byType(ComicDetailScreen),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('Loaded chapter 999'),
      4000,
      scrollable: scrollable,
      maxScrolls: 50,
    );
    expect(find.text('Loaded chapter 999'), findsOneWidget);
    expect(rows.evaluate().length, lessThan(30));
    await tester.scrollUntilVisible(
      find.text(labels.comicComments),
      200,
      scrollable: scrollable,
    );
    expect(source.commentReads, 0);
    await tester.tap(find.text(labels.comicComments));
    await tester.pumpAndSettle();
    expect(source.commentReads, 1);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text('Origin'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'detail paints listing data before metadata and chapters finish',
    (tester) async {
      const listing = Comic(
        source: 'fixture',
        id: 'book',
        title: 'Fixture book',
        cover: 'fixture-cover',
      );
      final source = _Source()
        ..detailGate = Completer<Comic>()
        ..chapterGate = Completer<List<ComicChapter>>();
      await pump(
        tester,
        const ComicDetailScreen(comic: listing),
        _Library(),
        source,
        settle: false,
      );
      expect(find.byKey(const ValueKey('comic-detail-cover')), findsOneWidget);
      expect(find.byType(WorkTitleHeader), findsOneWidget);
      expect(source.detailRequests, 1);
      final downloadButton = find.ancestor(
        of: find.byTooltip('Download'),
        matching: find.byType(IconButton),
      );
      expect(tester.widget<IconButton>(downloadButton).onPressed, isNull);
      source.detailGate!.complete(
        const Comic(
          source: 'fixture',
          id: 'book',
          title: 'Fixture book',
          cover: 'fixture-cover',
          description: 'Loaded synopsis',
          rating: '4.5',
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('Loaded synopsis'), findsOneWidget);
      expect(source.chapterRequests, 1);
      expect(tester.widget<IconButton>(downloadButton).onPressed, isNull);
      source.chapterGate!.complete(_comic.chapters);
      await tester.pumpAndSettle();
      expect(find.text('Chapter 1'), findsOneWidget);
      expect(tester.widget<IconButton>(downloadButton).onPressed, isNotNull);
      final timings = LogService.instance.logs
          .where(
            (entry) =>
                entry.tag == 'Comics' && entry.message.startsWith('Detail '),
          )
          .map((entry) => entry.message)
          .toList();
      expect(
        timings.any((message) => message.contains('first visible')),
        isTrue,
      );
      expect(timings.any((message) => message.contains('metadata')), isTrue);
      expect(timings.any((message) => message.contains('chapters')), isTrue);
    },
  );

  testWidgets('metadata and chapter failures wait for the entry route', (
    tester,
  ) async {
    final source = _Source()
      ..detailFails = true
      ..chapterGate = Completer<List<ComicChapter>>();
    await pump(
      tester,
      const Scaffold(body: Text('Origin')),
      _Library(),
      source,
      settle: false,
    );
    final navigator = Navigator.of(tester.element(find.text('Origin')));
    final route = MaterialPageRoute<void>(
      builder: (_) => const ComicDetailScreen(comic: _comic),
    );
    navigator.push(route);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(source.detailRequests, 1);
    expect(source.chapterRequests, 1);
    expect(find.text('detail unavailable'), findsNothing);
    expect(find.text('chapters unavailable'), findsNothing);
    expect(find.text('Chapter 1'), findsNothing);

    source.chapterGate!.complete(_comic.chapters);
    await tester.pump();
    expect(find.text('detail unavailable'), findsNothing);
    expect(find.text('Chapter 1'), findsNothing);

    await tester.pumpAndSettle();
    expect(find.text('detail unavailable'), findsOneWidget);
    expect(find.text('chapters unavailable'), findsNothing);
    final scrollable = find
        .descendant(
          of: find.byType(ComicDetailScreen),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('Chapter 1'),
      400,
      scrollable: scrollable,
    );
    expect(find.text('Chapter 1'), findsOneWidget);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('popping detail before metadata returns drops the late result', (
    tester,
  ) async {
    final source = _Source()..detailGate = Completer<Comic>();
    await pump(
      tester,
      const Scaffold(body: Text('Origin')),
      _Library(),
      source,
      settle: false,
    );
    final navigator = Navigator.of(tester.element(find.text('Origin')));
    final route = MaterialPageRoute<void>(
      builder: (_) => const ComicDetailScreen(comic: _comic),
    );
    navigator.push(route);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(source.detailRequests, 1);
    navigator.pop();
    await tester.pumpAndSettle();

    source.detailGate!.complete(
      const Comic(source: 'fixture', id: 'book', title: 'Late metadata'),
    );
    await tester.pump();
    expect(find.text('Origin'), findsOneWidget);
    expect(find.text('Late metadata'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('detail keeps list-only dates for local favorites', (
    tester,
  ) async {
    const listing = Comic(
      source: 'fixture',
      id: 'book',
      title: 'Fixture book',
      cover: 'fixture-cover',
      extra: {
        'sourceDate': '2024-05-12',
        'publishedAt': '2024-04-11',
        'updatedAt': '2024-05-12',
      },
    );
    final library = _Library();
    await pump(
      tester,
      const ComicDetailScreen(comic: listing),
      library,
      _Source(),
    );
    await tester.tap(find.byTooltip('Add to local favorites'));
    await tester.pumpAndSettle();
    expect(library.lastFavorite?.coverDate, '2024-05-12');
    expect(library.lastFavorite?.publishedDate, '2024-04-11');
    expect(library.lastFavorite?.updatedDate, '2024-05-12');
    expect(tester.takeException(), isNull);
  });

  for (final reduceMotion in [false, true]) {
    testWidgets(
      'reader control overlays animate without moving pages; reduced motion $reduceMotion',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final library = _Library();
        await pump(
          tester,
          const ComicReaderScreen(
            comic: _comic,
            chapter: ComicChapter('one', 'Chapter 1'),
            initialPage: 3,
          ),
          library,
          _Source(),
          track: const AudioTrack(
            id: 'reader-track',
            title: 'Audio',
            url: 'https://example.invalid/audio.mp3',
          ),
          reduceMotion: reduceMotion,
        );
        final page = tester.getRect(
          find.byType(FutureBuilder<Uint8List>).first,
        );
        final top = find.byKey(const ValueKey('comic-reader-top-controls'));
        final bottom = find.byKey(
          const ValueKey('comic-reader-bottom-controls'),
        );
        final topMaterial = find
            .descendant(of: top, matching: find.byType(Material))
            .first;
        final bottomMaterial = find
            .descendant(of: bottom, matching: find.byType(Material))
            .first;
        final hiddenTop = tester.getTopLeft(topMaterial).dy;
        final hiddenBottom = tester.getTopLeft(bottomMaterial).dy;
        for (final overlay in [top, bottom]) {
          final slide = tester.widget<AnimatedSlide>(overlay);
          expect(
            slide.duration,
            reduceMotion ? Duration.zero : const Duration(milliseconds: 300),
          );
          expect(slide.curve, Curves.ease);
          expect(
            find.descendant(
              of: overlay,
              matching: find.byType(AnimatedOpacity),
            ),
            findsNothing,
          );
        }
        expect(find.byType(MiniPlayer), findsOneWidget);
        await tester.tapAt(const Offset(195, 420));
        await tester.pump(const Duration(milliseconds: 300));
        if (!reduceMotion) {
          await tester.pump(const Duration(milliseconds: 150));
          final topPosition = tester.getTopLeft(topMaterial).dy;
          final bottomPosition = tester.getTopLeft(bottomMaterial).dy;
          expect(topPosition, greaterThan(hiddenTop));
          expect(topPosition, lessThan(0));
          expect(bottomPosition, lessThan(hiddenBottom));
          await tester.pump(const Duration(milliseconds: 200));
        }
        await tester.pumpAndSettle();
        expect(
          tester.getRect(find.byType(FutureBuilder<Uint8List>).first),
          page,
        );
        if (!reduceMotion) {
          final topSlide = tester.widget<AnimatedSlide>(top);
          final bottomSlide = tester.widget<AnimatedSlide>(bottom);
          expect(topSlide.offset, Offset.zero);
          expect(bottomSlide.offset, Offset.zero);
        }
        expect(readerPageValue('4/8'), findsOneWidget);
        expect(find.byType(MiniPlayer), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        for (final overlay in [top, bottom]) {
          expect(
            tester
                .widget<IgnorePointer>(
                  find
                      .ancestor(
                        of: overlay,
                        matching: find.byType(IgnorePointer),
                      )
                      .first,
                )
                .ignoring,
            isTrue,
          );
          expect(
            tester
                .widget<ExcludeFocus>(
                  find
                      .ancestor(
                        of: overlay,
                        matching: find.byType(ExcludeFocus),
                      )
                      .first,
                )
                .excluding,
            isTrue,
          );
          expect(
            tester
                .widget<ExcludeSemantics>(
                  find
                      .ancestor(
                        of: overlay,
                        matching: find.byType(ExcludeSemantics),
                      )
                      .first,
                )
                .excluding,
            isTrue,
          );
        }
        expect(
          tester.getRect(find.byType(FutureBuilder<Uint8List>).first),
          page,
        );
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
        expect(library.last?.page, 3);
      },
    );
  }

  testWidgets(
    'metadata and chapter failures retain the cover and retry locally',
    (tester) async {
      const listing = Comic(
        source: 'fixture',
        id: 'book',
        title: 'Fixture book',
      );
      final source = _Source()
        ..detailFails = true
        ..chaptersFail = true;
      await pump(
        tester,
        const ComicDetailScreen(comic: listing),
        _Library(),
        source,
      );
      expect(find.byType(WorkTitleHeader), findsOneWidget);
      expect(find.text('detail unavailable'), findsOneWidget);
      final scrollable = find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('chapters unavailable'),
        200,
        scrollable: scrollable,
      );
      expect(find.text('chapters unavailable'), findsOneWidget);
      source.detailFails = false;
      await tester.ensureVisible(find.text('Retry').first);
      await tester.tap(find.text('Retry').first);
      await tester.pumpAndSettle();
      expect(find.text('detail unavailable'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('chapters unavailable'),
        200,
        scrollable: scrollable,
      );
      expect(find.text('chapters unavailable'), findsOneWidget);
      source.chaptersFail = false;
      await tester.ensureVisible(find.text('Retry'));
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Chapter 1'), findsOneWidget);
      expect(source.detailRequests, 2);
      expect(source.chapterRequests, 2);
    },
  );

  testWidgets('downloaded comic keeps the incoming source favorite', (
    tester,
  ) async {
    final library = _Library();
    library.savedTasks.add(
      ComicDownloadTask(
        comic: _comic,
        chapter: _comic.chapters.first,
        directory: 'offline',
        status: ComicDownloadStatus.complete,
      ).toJson(),
    );
    final source = _Source()..loggedIn = true;
    await pump(
      tester,
      const ComicDetailScreen(
        downloadedOnly: true,
        comic: Comic(
          source: 'fixture',
          id: 'book',
          title: 'Fixture book',
          extra: {'isFavorite': true, 'favoriteId': '99'},
        ),
      ),
      library,
      source,
    );

    expect(find.byIcon(Icons.bookmark), findsOneWidget);
    await tester.tap(comicSourceFavoriteButton());
    await tester.pumpAndSettle();
    expect(source.favoriteValues, [false]);
    expect(source.favoriteComics.single.extra['favoriteId'], '99');
    expect(find.byIcon(Icons.bookmark_add_outlined), findsOneWidget);
  });

  testWidgets('downloaded detail follows changes to completed chapters', (
    tester,
  ) async {
    final library = _Library();
    for (final chapter in _comic.chapters) {
      library.savedTasks.add(
        ComicDownloadTask(
          comic: _comic,
          chapter: chapter,
          directory: 'offline',
          status: chapter == _comic.chapters.first
              ? ComicDownloadStatus.complete
              : ComicDownloadStatus.paused,
        ).toJson(),
      );
    }
    final source = _Source();
    final container = await pump(
      tester,
      const ComicDetailScreen(comic: _comic, downloadedOnly: true),
      library,
      source,
    );
    final downloads = container.read(comicDownloadsProvider);
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Chapter 1'),
      200,
      scrollable: scrollable,
    );
    expect(find.text('Chapter 2'), findsNothing);

    downloads.tasks.last.status = ComicDownloadStatus.complete;
    // Removing the first task delivers both changes in one notification.
    await downloads.remove(downloads.tasks.first);
    await tester.pumpAndSettle();
    expect(find.text('Chapter 1'), findsNothing);
    expect(find.text('Chapter 2'), findsOneWidget);

    await downloads.remove(downloads.tasks.single);
    await tester.pumpAndSettle();
    expect(find.text('Chapter 2'), findsNothing);
    await tester.ensureVisible(find.text('Start reading'));
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Start reading'),
          )
          .onPressed,
      isNull,
    );
    expect(source.chapterRequests, 0);
  });

  for (final hasHistory in [false, true]) {
    testWidgets(
      'online detail waits for the source catalog (history $hasHistory)',
      (tester) async {
        final library = _Library();
        if (hasHistory) {
          library.last = ComicProgress(_comic, 'two', 3, DateTime(2026));
        }
        final savedChapter = hasHistory
            ? _comic.chapters.first
            : _comic.chapters.last;
        library.savedTasks.add(
          ComicDownloadTask(
            comic: _comic.withChapters([savedChapter]),
            chapter: savedChapter,
            directory: 'offline',
            status: ComicDownloadStatus.complete,
            coverPath: 'offline-cover',
          ).toJson(),
        );
        final chapters = Completer<List<ComicChapter>>();
        final source = _Source()..chapterGate = chapters;
        await pump(
          tester,
          const ComicDetailScreen(comic: _comic),
          library,
          source,
          settle: false,
        );
        final read = find.widgetWithText(
          FilledButton,
          hasHistory ? 'Continue reading' : 'Start reading',
        );
        expect(tester.widget<FilledButton>(read).onPressed, isNull);
        chapters.complete(_comic.chapters);
        await tester.pumpAndSettle();
        expect(tester.widget<FilledButton>(read).onPressed, isNotNull);

        expect(source.detailRequests, 1);
        expect(source.chapterRequests, 1);
        final cover = tester.widget<ComicImage>(
          find.descendant(
            of: find.byKey(const ValueKey('comic-detail-cover')),
            matching: find.byType(ComicImage),
          ),
        );
        expect(cover.page.localPath, 'offline-cover');
        await tester.tap(read);
        await tester.pumpAndSettle();
        final reader = tester.widget<ComicReaderScreen>(
          find.byType(ComicReaderScreen),
        );
        expect(reader.comic!.chapters.map((chapter) => chapter.id), [
          'one',
          'two',
        ]);
        expect(reader.chapter!.id, hasHistory ? 'two' : 'one');
        expect(readerPageValue(hasHistory ? '4/8' : '1/8'), findsOneWidget);
      },
    );
  }

  testWidgets(
    'online detail can read its download after source requests fail',
    (tester) async {
      final library = _Library();
      library.savedTasks.add(
        ComicDownloadTask(
          comic: _comic,
          chapter: _comic.chapters.last,
          directory: 'offline',
          status: ComicDownloadStatus.complete,
        ).toJson(),
      );
      final source = _Source()
        ..detailFails = true
        ..chaptersFail = true;
      await pump(
        tester,
        const ComicDetailScreen(comic: _comic),
        library,
        source,
        downloads: _PreviewDownloads(library, source, const [
          ComicPage('local'),
        ]),
      );
      expect(find.text('detail unavailable'), findsOneWidget);
      await tester.tap(find.text('Start reading'));
      await tester.pumpAndSettle();
      final reader = tester.widget<ComicReaderScreen>(
        find.byType(ComicReaderScreen),
      );
      expect(reader.chapter!.id, 'two');
      expect(reader.comic!.chapters.map((c) => c.id), ['two']);
      expect(source.pageRequests, isEmpty);
    },
  );

  testWidgets('detail metadata retry recovers chapters from an empty listing', (
    tester,
  ) async {
    const listing = Comic(source: 'fixture', id: 'book', title: 'Fixture book');
    final source = _Source()..detailFails = true;
    await pump(
      tester,
      const ComicDetailScreen(comic: listing),
      _Library(),
      source,
    );
    expect(find.text('detail unavailable'), findsOneWidget);

    source.detailFails = false;
    await tester.ensureVisible(find.text('Retry'));
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('detail unavailable'), findsNothing);
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Start reading'),
    );
    expect(button.onPressed, isNotNull);
    await tester.scrollUntilVisible(
      find.text('Chapter 1'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Chapter 1'), findsOneWidget);
  });

  testWidgets('repeated start reading opens one reader', (tester) async {
    final library = _Library();
    await pump(
      tester,
      const ComicDetailScreen(comic: _comic),
      library,
      _Source(),
    );
    library.progressGate = Completer<ComicProgress?>();
    final start = tester.getCenter(
      find.widgetWithText(FilledButton, 'Start reading'),
    );
    await tester.tapAt(start);
    await tester.tapAt(start);
    library.progressGate!.complete(null);
    await tester.pumpAndSettle();
    expect(find.byType(ComicReaderScreen, skipOffstage: false), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ComicDetailScreen), findsOneWidget);
  });

  for (final search in [false, true]) {
    testWidgets(
      'completed offline comic opens without metadata requests (search $search)',
      (tester) async {
        if (search) {
          await StorageService.setString('comic_layout_type', 'bigGrid');
        }
        final library = _Library();
        library.savedTasks.add(
          ComicDownloadTask(
            comic: _comic,
            chapter: _comic.chapters.first,
            directory: 'offline',
            status: ComicDownloadStatus.complete,
            coverPath: 'offline-cover',
          ).toJson(),
        );
        final source = _Source();
        await pump(tester, const ComicScreen(), library, source);
        await selectComicPage(tester, 3);
        await tester.pumpAndSettle();
        if (search) {
          await tester.tap(find.byKey(const ValueKey('library-page-search')));
          await tester.pumpAndSettle();
        }
        await waitForComicCardImage(tester, _comic.title);
        await tester.tap(find.text(_comic.title).hitTestable());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Chapter 1'), findsNothing);
        expect(source.detailRequests, 0);
        expect(source.chapterRequests, 0);
        await tester.pumpAndSettle();
        expect(source.detailRequests, 0);
        expect(source.chapterRequests, 0);
        final cover = tester.widget<ComicImage>(
          find.descendant(
            of: find.byKey(const ValueKey('comic-detail-cover')),
            matching: find.byType(ComicImage),
          ),
        );
        expect(cover.page.localPath, 'offline-cover');
        await tester.scrollUntilVisible(
          find.text('Chapter 1'),
          300,
          scrollable: find
              .descendant(
                of: find.byType(ComicDetailScreen),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(find.text('Chapter 1'), findsOneWidget);
        expect(find.text('Chapter 2'), findsNothing);
        await tester.pageBack();
        await tester.pumpAndSettle();
      },
    );
  }

  for (final layout in LayoutType.values) {
    testWidgets(
      'comic $layout high-resolution cover stays sized into detail and returns',
      (tester) async {
        await StorageService.setString('comic_layout_type', layout.name);
        tester.view.physicalSize = const Size(780, 1688);
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);
        await pump(
          tester,
          const Scaffold(body: ComicGrid(comics: [_comic])),
          _Library(),
          _Source(),
          loadImage: (_) async => Uint8List.fromList(_highResolutionPng),
        );
        await waitForComicCardImage(tester, 'Fixture book');
        final cardCover = find.byType(ComicCover);
        await expectComicCoverDecodeMatchesDisplay(tester, cardCover, 1800);
        final sourceImage = find.descendant(
          of: cardCover,
          matching: find.byType(Image),
        );
        final sourceProvider = tester.widget<Image>(sourceImage).image;
        final sourceKey = await sourceProvider.obtainKey(
          ImageConfiguration.empty,
        );
        final hero = find.descendant(
          of: find.byType(ComicCover),
          matching: find.byType(Hero),
        );
        expect(hero, findsNothing);
        final start = tester.getRect(find.byType(ComicImage).first);
        await tester.tap(find.text('Fixture book'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byType(ComicDetailScreen), findsOneWidget);
        expect(hero, findsOneWidget);
        expectVisibleComicCoverRatio(tester, 180 / 100);
        expectComicCoversAttached();
        final detailCoverFinder = find.byKey(
          const ValueKey('comic-detail-cover'),
        );
        final route = ModalRoute.of(tester.element(detailCoverFinder))!;
        expect(route.animation!.status, AnimationStatus.forward);
        for (
          var frame = 0;
          frame < 20 && route.animation!.status != AnimationStatus.completed;
          frame++
        ) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(route.animation!.status, AnimationStatus.completed);
        final detailImageFinder = find.descendant(
          of: detailCoverFinder,
          matching: find.byType(Image),
        );
        final heldProvider = tester.widget<Image>(detailImageFinder).image;
        expect(
          await heldProvider.obtainKey(ImageConfiguration.empty),
          sourceKey,
        );
        await tester.pump();
        final upgradedProvider = tester.widget<Image>(detailImageFinder).image;
        expect(upgradedProvider, isA<ResizeImage>());
        await tester.pumpAndSettle();
        final destination = tester.getRect(
          find.byKey(const ValueKey('comic-detail-cover')),
        );
        await expectComicCoverDecodeMatchesDisplay(
          tester,
          find.byKey(const ValueKey('comic-detail-cover')),
          1800,
        );
        expect(destination.width, closeTo((390 - 32 - 16) / 2, 0.1));
        await tester.tap(find.byTooltip('Back'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expectVisibleComicCoverRatio(tester, 180 / 100);
        expectComicCoversAttached();
        await tester.pumpAndSettle();
        expect(find.byType(ComicDetailScreen), findsNothing);
        expect(tester.getRect(find.byType(ComicImage).first), start);
        await expectComicCoverDecodeMatchesDisplay(
          tester,
          find.byType(ComicCover),
          1800,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('comic detail cover resize width is capped by source width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await pump(
      tester,
      const ComicDetailScreen(comic: _comic),
      _Library(),
      _Source(),
      loadImage: (_) async => _png,
    );
    final detailCover = find.byKey(const ValueKey('comic-detail-cover'));
    await expectComicCoverDecodeMatchesDisplay(tester, detailCover, 100);
  });

  for (final size in [const Size(390, 844), const Size(1280, 720)]) {
    testWidgets('detail cover opens a preview from its loaded bytes at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final library = _Library();
      final loadedPages = <ComicPage>[];
      final container = await pump(
        tester,
        const ComicDetailScreen(comic: _comic),
        library,
        _Source(),
        appNavigation: true,
        track: const AudioTrack(
          id: 'comic-cover-preview-track',
          title: 'Audio',
          url: 'https://example.invalid/audio.mp3',
        ),
        loadImage: (page) async {
          loadedPages.add(page);
          return _widePng;
        },
      );
      final cover = find.byKey(const ValueKey('comic-detail-cover'));
      await waitForDecodedImage(
        tester,
        find.descendant(of: cover, matching: find.byType(Image)),
      );
      final coverRect = tester.getRect(cover);
      final sourceHero = find.descendant(
        of: cover,
        matching: find.byType(Hero),
      );
      expect(sourceHero, findsOneWidget);
      final artworkRect = tester.getRect(sourceHero);
      final imageRequests = loadedPages.length;

      await tester.tap(cover);
      final preview = find.byType(CoverPreviewDialog);
      await waitForFinder(tester, preview);
      await tester.pumpAndSettle();

      expect(preview, findsOneWidget);
      expect(
        tester.widget<CoverPreviewDialog>(preview).imageBytes,
        same(_widePng),
      );
      expect(loadedPages.length, imageRequests);
      expect(tester.getRect(cover), coverRect);
      expect(container.read(comicReaderActiveProvider), isFalse);
      expect(library.last, isNull);
      final frame = tester.getSize(
        find.byKey(const ValueKey('cover-preview-image-frame')),
      );
      expect(frame.aspectRatio, closeTo(1.8, 0.001));
      expect(
        tester.getRect(find.byKey(const ValueKey('cover-preview-background'))),
        Offset.zero & size,
      );
      expect(
        tester.getCenter(
          find.byKey(const ValueKey('cover-preview-image-frame')),
        ),
        size.center(Offset.zero),
      );

      await tester.tapAt(tester.getCenter(preview));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final flight = find.byKey(
        const ValueKey('player-cover-preview-flight-frame'),
      );
      expect(flight, findsOneWidget);
      expect(tester.getRect(flight), isNot(artworkRect));
      await tester.pumpAndSettle();
      expect(preview, findsNothing);
      expect(tester.getRect(cover), coverRect);
      expect(library.last, isNull);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('detail cover stays loaded while the reader covers and returns', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(
      tester,
      const ComicDetailScreen(comic: _comic),
      _Library(),
      _Source(),
      loadImage: (_) async => _widePng,
    );
    final detailCover = find.byKey(const ValueKey('comic-detail-cover'));
    final detailImage = find.descendant(
      of: detailCover,
      matching: find.byType(Image),
    );
    await waitForDecodedImage(tester, detailImage);
    final initialProvider = tester.widget<Image>(detailImage).image;
    final initialKey = await initialProvider.obtainKey(
      ImageConfiguration.empty,
    );

    await Scrollable.ensureVisible(
      tester.element(find.text('Start reading')),
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start reading'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final coveredDetail = find.byKey(
      const ValueKey('comic-detail-cover'),
      skipOffstage: false,
    );
    final coveredImage = find.descendant(
      of: coveredDetail,
      matching: find.byType(Image),
      skipOffstage: false,
    );
    expect(coveredImage, findsOneWidget);
    expect(
      await tester
          .widget<Image>(coveredImage)
          .image
          .obtainKey(ImageConfiguration.empty),
      initialKey,
    );

    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(ComicReaderScreen))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      await tester
          .widget<Image>(coveredImage)
          .image
          .obtainKey(ImageConfiguration.empty),
      initialKey,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed replacement cover keeps the decoded listing image', (
    tester,
  ) async {
    final updated = Comic(
      source: 'fixture',
      id: 'book',
      title: 'Fixture book',
      cover: 'changed-cover',
      chapters: _comic.chapters,
    );
    final source = _Source()..detailGate = Completer<Comic>();
    final loadedPages = <String?>[];
    await pump(
      tester,
      const ComicDetailScreen(comic: _comic),
      _Library(),
      source,
      settle: false,
      loadImage: (page) {
        loadedPages.add(page.url);
        if (page.url == 'changed-cover') {
          return Future.error(StateError('replacement unavailable'));
        }
        return Future.value(_widePng);
      },
    );
    await waitForCoverBytes(tester, _widePng);
    source.detailGate!.complete(updated);
    await tester.pumpAndSettle();
    expect(loadedPages, contains('changed-cover'));
    expect(memoryImageForBytes(_widePng), findsOneWidget);
    final raw = find.descendant(
      of: find.byKey(const ValueKey('comic-detail-cover')),
      matching: find.byType(RawImage),
    );
    expect(tester.widget<RawImage>(raw).image, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('search cover stays with its page into detail', (tester) async {
    await pump(
      tester,
      const ComicSearchScreen(initialSource: 'fixture', initialQuery: 'book'),
      _Library(),
      _Source(),
      loadImage: (_) async => _widePng,
    );
    await tester.tap(comicAdvancedFilterButton(tester));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Grouped results'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    final hero = find.descendant(
      of: find.byType(ComicCover),
      matching: find.byType(Hero),
    );
    expect(hero, findsNothing);
    final start = tester.getRect(find.byType(WorkCoverClip));
    expect(start.width / start.height, closeTo(180 / 100, 0.001));
    await tester.tap(find.text('Fixture book'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expectVisibleComicCoverRatio(tester, 180 / 100);
    expectComicCoversAttached();
    await tester.pumpAndSettle();
    expect(find.byType(ComicDetailScreen), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expectVisibleComicCoverRatio(tester, 180 / 100);
    expectComicCoversAttached();
    await tester.pumpAndSettle();
    expect(hero, findsNothing);
  });

  testWidgets('reduced motion omits the comic cover Hero', (tester) async {
    await pump(
      tester,
      const Scaffold(body: ComicGrid(comics: [_comic])),
      _Library(),
      _Source(),
      reduceMotion: true,
    );
    final hero = find.descendant(
      of: find.byType(ComicCover),
      matching: find.byType(Hero),
    );
    expect(hero, findsNothing);
    expectVisibleComicCoverRatio(tester, 100 / 160);
    await tester.tap(find.text('Fixture book'));
    await tester.pumpAndSettle();
    expect(find.byType(ComicDetailScreen), findsOneWidget);
    expect(hero, findsNothing);
    expectVisibleComicCoverRatio(tester, 100 / 160);
  });

  for (final grid in [false, true]) {
    testWidgets('comic $grid card and cover appear together at final size', (
      tester,
    ) async {
      await StorageService.setBool('comic_grid', grid);
      final image = Completer<Uint8List>();
      var loads = 0;
      await pump(
        tester,
        const Scaffold(body: ComicGrid(comics: [_comic])),
        _Library(),
        _Source(),
        loadImage: (_) {
          loads++;
          return image.future;
        },
        settle: false,
      );
      expect(find.byType(Card, skipOffstage: false), findsOneWidget);
      expectComicCardHidden(tester);
      expect(find.text('Fixture book', skipOffstage: false), findsOneWidget);
      expect(find.text('Fixture book').hitTestable(), findsNothing);
      expect(
        find.byType(CircularProgressIndicator).hitTestable(),
        findsOneWidget,
      );
      expect(loads, 1);
      image.complete(_widePng);
      await tester.pumpAndSettle();
      expect(find.byType(Card, skipOffstage: false), findsOneWidget);
      final cover = tester.getRect(find.byType(ComicImage));
      expect(cover.width / cover.height, closeTo(180 / 100, 0.001));
      expect(loads, 1);
      expect(tester.takeException(), isNull);
    });
  }

  for (final layout in LayoutType.values) {
    testWidgets(
      'unselected comic cover remains visible on detail return ($layout)',
      (tester) async {
        await StorageService.setString('comic_layout_type', layout.name);
        const other = Comic(
          source: 'fixture',
          id: 'other',
          title: 'Other comic',
          cover: 'other-cover',
        );
        var loads = 0;
        await pump(
          tester,
          const Scaffold(body: ComicGrid(comics: [_comic, other])),
          _Library(),
          _Source(),
          loadImage: (_) {
            loads++;
            return Future.value(Uint8List.fromList(_widePng));
          },
        );
        await waitForComicCardImage(tester, 'Fixture book');
        await waitForComicCardImage(tester, 'Other comic');
        final cover = find.byWidgetPredicate(
          (widget) =>
              widget is ComicCover &&
              widget.source == other.source &&
              widget.page.url == other.cover,
        );
        final raw = find.descendant(of: cover, matching: find.byType(RawImage));
        expect(tester.widget<RawImage>(raw).image, isNotNull);
        final image = tester.widget<Image>(
          find.descendant(of: cover, matching: find.byType(Image)),
        );
        final cacheKey = await image.image.obtainKey(ImageConfiguration.empty);
        final originalState = tester.state(cover);
        await tester.tap(find.text('Fixture book'));
        await tester.pumpAndSettle();
        PaintingBinding.instance.imageCache.clear();
        final cacheStatus = PaintingBinding.instance.imageCache.statusForKey(
          cacheKey,
        );
        expect(cacheStatus.live, isFalse);
        expect(cacheStatus.keepAlive, isFalse);
        expect(cacheStatus.pending, isFalse);
        await tester.tap(find.byTooltip('Back'));
        await tester.pump();
        for (var frame = 0; frame < 30; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(tester.state(cover), same(originalState));
          expect(raw, findsOneWidget, reason: 'frame=$frame');
          expect(
            tester.widget<RawImage>(raw).image,
            isNotNull,
            reason: 'frame=$frame',
          );
        }
        expect(loads, 2);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('loaded comic cover stays visible throughout page push and pop', (
    tester,
  ) async {
    var loads = 0;
    await pump(
      tester,
      const Scaffold(body: ComicGrid(comics: [_comic])),
      _Library(),
      _Source(),
      loadImage: (_) {
        loads++;
        return Future.value(_widePng);
      },
    );
    await waitForComicCardImage(tester, 'Fixture book');
    expect(loads, 1);
    await tester.tap(find.text('Fixture book'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(loads, 1);
    expect(find.byType(ComicImage), findsWidgets);
    expectVisibleComicCoverRatio(tester, 180 / 100);
    expectComicCoversAttached();
    expect(
      find.descendant(
        of: find.byType(ComicImage),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsNothing,
    );
    expect(find.byType(Image), findsWidgets);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(loads, 1);
    expect(find.byType(ComicImage), findsWidgets);
    expectVisibleComicCoverRatio(tester, 180 / 100);
    expectComicCoversAttached();
    expect(
      find.descendant(
        of: find.byType(ComicImage),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsNothing,
    );
    expect(find.byType(Image), findsWidgets);
  });

  testWidgets('comic cover stays blurred while a new size decodes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(120, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = await pump(
      tester,
      Scaffold(
        body: Center(
          child: ComicCover(source: _comic.source, page: _comic.coverPage),
        ),
      ),
      _Library(),
      _Source(),
      loadImage: (_) async => _highResolutionPng,
      reduceMotion: true,
    );
    final privacy = container.read(privacyModeSettingsProvider.notifier);
    await privacy.setBlurCoverInApp(true);
    await privacy.setEnabled(true);

    final cover = find.byType(ComicCover);
    final image = find.descendant(of: cover, matching: find.byType(Image));
    final rawImage = find.descendant(
      of: image,
      matching: find.byType(RawImage),
    );
    final blur = find.ancestor(
      of: rawImage,
      matching: find.byType(ImageFiltered),
    );
    await waitForDecodedImage(tester, image);
    expect(blur, findsOneWidget);

    tester.view.physicalSize = const Size(200, 600);
    await tester.pump();
    expect(tester.getSize(cover).width, 200);
    expect(tester.widget<RawImage>(rawImage).image!.width, 120);
    expect(blur, findsOneWidget);

    expect((await waitForDecodedImage(tester, image)).width, 200);
    expect(blur, findsOneWidget);
  });

  for (final layout in LayoutType.values) {
    testWidgets('comic covers honor in-app privacy in ${layout.name}', (
      tester,
    ) async {
      await StorageService.setString(
        ComicLayoutNotifier.preferenceKey,
        layout.name,
      );
      final library = _Library()
        ..last = ComicProgress(_comic, 'one', 0, DateTime(2026));
      final container = await pump(
        tester,
        const ComicScreen(),
        library,
        _Source(),
      );
      await waitForComicCardImage(tester, _comic.title);
      final card = comicCardForTitle(_comic.title);
      final cardBlur = find.descendant(
        of: card,
        matching: find.byType(ImageFiltered),
      );
      final privacy = container.read(privacyModeSettingsProvider.notifier);

      await privacy.setEnabled(true);
      await tester.pump();
      expect(cardBlur, findsNothing);

      await privacy.setBlurCoverInApp(true);
      await tester.pump();
      expect(cardBlur, findsOneWidget);

      await tester.tap(find.text(_comic.title));
      await tester.pumpAndSettle();
      final detailCover = find.byKey(const ValueKey('comic-detail-cover'));
      await waitForDecodedImage(
        tester,
        find.descendant(of: detailCover, matching: find.byType(Image)),
      );
      final detailBlur = find.descendant(
        of: detailCover,
        matching: find.byType(ImageFiltered),
      );
      expect(detailBlur, findsOneWidget);

      await tester.tap(detailCover);
      final preview = find.byType(CoverPreviewDialog);
      await waitForFinder(tester, preview);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: preview, matching: find.byType(ImageFiltered)),
        findsOneWidget,
      );
      await tester.tapAt(tester.getCenter(preview));
      await tester.pumpAndSettle();

      await privacy.setEnabled(false);
      await tester.pump();
      expect(detailBlur, findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(cardBlur, findsNothing);

      await privacy.setEnabled(true);
      await selectComicPage(tester, 2);
      await tester.pumpAndSettle();
      await waitForComicCardImage(tester, _comic.title);
      expect(
        find.descendant(
          of: find.byType(LocalHistoryCard),
          matching: find.byType(ImageFiltered),
        ),
        findsOneWidget,
      );
    });
  }

  for (final grid in [false, true]) {
    testWidgets(
      'dated $grid card keeps its badge rule during page transitions',
      (tester) async {
        await StorageService.setBool('comic_grid', grid);
        const dated = Comic(
          source: 'fixture',
          id: 'book',
          title: 'Fixture book',
          cover: 'fixture-cover',
          extra: {'sourceDate': '2024-05-12'},
        );
        await pump(
          tester,
          const Scaffold(body: ComicGrid(comics: [dated])),
          _Library(),
          _Source(),
          loadImage: (_) async => _widePng,
        );
        expect(find.text('2024-05-12'), grid ? findsOneWidget : findsNothing);
        await tester.tap(find.text('Fixture book'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('2024-05-12'), grid ? findsOneWidget : findsNothing);
        expectVisibleComicCoverRatio(tester, 180 / 100);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Back'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('2024-05-12'), grid ? findsOneWidget : findsNothing);
        expectVisibleComicCoverRatio(tester, 180 / 100);
        await tester.pumpAndSettle();
        expect(find.text('2024-05-12'), grid ? findsOneWidget : findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final size in [const Size(390, 844), const Size(700, 360)]) {
    testWidgets('reading button centers a longer translation at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final library = _Library()
        ..last = ComicProgress(_comic, 'one', 0, DateTime(2026));
      await pump(
        tester,
        Builder(
          builder: (context) => Localizations.override(
            context: context,
            locale: const Locale('en'),
            child: MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.4)),
              child: const ComicDetailScreen(comic: _comic),
            ),
          ),
        ),
        library,
        _Source(),
      );
      final buttonFinder = find.ancestor(
        of: find.text('Continue reading'),
        matching: find.byType(FilledButton),
      );
      final button = tester.getRect(buttonFinder);
      final icon = tester.getRect(
        find.descendant(
          of: buttonFinder,
          matching: find.byIcon(Icons.menu_book),
        ),
      );
      final label = tester.getRect(find.text('Continue reading'));
      expect(icon.left, greaterThan(button.left));
      expect(label.right, lessThan(button.right));
      expect((icon.left + label.right) / 2, closeTo(button.center.dx, 2));
      expect(icon.center.dy, closeTo(button.center.dy, 2));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'failed cover keeps its placeholder through page transitions and retries',
    (tester) async {
      final pending = Completer<Uint8List>();
      var loads = 0;
      await pump(
        tester,
        const Scaffold(body: ComicGrid(comics: [_comic])),
        _Library(),
        _Source(),
        loadImage: (_) =>
            ++loads == 1 ? pending.future : Future.value(_widePng),
        settle: false,
      );
      expect(find.byType(Card, skipOffstage: false), findsOneWidget);
      expectComicCardHidden(tester);
      pending.completeError(StateError('cover failed'));
      await tester.pumpAndSettle();
      expect(find.byType(Card), findsOneWidget);
      await tester.tap(find.text('Fixture book'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final cover = tester.getRect(find.byType(ComicImage).first);
      expect(cover.width / cover.height, closeTo(2 / 3, 0.001));
      expectComicCoversAttached();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Retry'), findsWidgets);
      await tester.tap(find.byTooltip('Retry').last);
      await tester.pumpAndSettle();
      expect(loads, 2);
      expectVisibleComicCoverRatio(tester, 180 / 100);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('comic detail route keeps the Dock at the source page bottom', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => openComic(context, _comic),
              child: const Text('Open comic'),
            ),
          ),
        ),
        bottomNavigationBar: AppBottomDock(
          selectedIndex: 1,
          onDestinationSelected: (_) {},
          miniPlayer: const MiniPlayer(),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.library_music),
              label: 'Audio',
            ),
            NavigationDestination(icon: Icon(Icons.menu_book), label: 'Comics'),
            NavigationDestination(
              icon: Icon(Icons.settings),
              label: 'Settings',
            ),
          ],
        ),
      ),
      _Library(),
      _Source(),
      track: const AudioTrack(
        id: 'dock-track',
        title: 'Audio',
        url: 'https://example.invalid/audio.mp3',
      ),
    );
    final sourceRect = tester.getRect(find.byType(MiniPlayer));
    await tester.tap(find.text('Open comic'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getRect(find.byType(AppBottomDock)).bottom, 844);
    expect(tester.getRect(find.byType(MiniPlayer).last).bottom, 844);
    await tester.pumpAndSettle();
    expect(find.byType(ComicDetailScreen), findsOneWidget);
    expect(find.byType(MiniPlayer), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getRect(find.byType(AppBottomDock)).bottom, 844);
    expect(tester.getRect(find.byType(MiniPlayer).last).bottom, 844);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(MiniPlayer)), sourceRect);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'comic search keeps the Dock and Mini Player at their page bottoms',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pump(
        tester,
        Scaffold(
          body: const ComicScreen(),
          bottomNavigationBar: AppBottomDock(
            selectedIndex: 1,
            onDestinationSelected: (_) {},
            miniPlayer: const MiniPlayer(),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.library_music),
                label: 'Audio',
              ),
              NavigationDestination(
                icon: Icon(Icons.menu_book),
                label: 'Comics',
              ),
              NavigationDestination(
                icon: Icon(Icons.settings),
                label: 'Settings',
              ),
            ],
          ),
        ),
        _Library(),
        _Source(),
        track: const AudioTrack(
          id: 'search-track',
          title: 'Audio',
          url: 'https://example.invalid/audio.mp3',
        ),
      );
      await tester.tap(find.byKey(const ValueKey('library-page-search')));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getRect(find.byType(AppBottomDock)).bottom, 844);
      expect(tester.getRect(find.byType(MiniPlayer).last).bottom, 844);
      await tester.pumpAndSettle();
      expect(find.byType(ComicSearchScreen), findsOneWidget);
      expect(find.byType(MiniPlayer), findsOneWidget);
      final searchScreen = tester.widget<ComicSearchScreen>(
        find.byType(ComicSearchScreen),
      );
      expect(searchScreen.initialSource, 'fixture');
      expect(searchScreen.initialQuery, '');
      expect(searchScreen.libraryTab, isNull);
      final searchField = find
          .descendant(
            of: find.byType(ComicSearchScreen),
            matching: find.byType(EditableText),
          )
          .first;
      expect(
        tester.widget<EditableText>(searchField).focusNode.hasFocus,
        isFalse,
      );
      await tester.tap(find.byTooltip('Back'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getRect(find.byType(AppBottomDock)).bottom, 844);
      expect(tester.getRect(find.byType(MiniPlayer).last).bottom, 844);
      await tester.pumpAndSettle();
      expect(find.byType(ComicSearchScreen), findsNothing);
      expect(find.byType(MiniPlayer), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'comic categories and nested results keep each Mini Player at its page bottom',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pump(
        tester,
        Scaffold(
          body: const ComicScreen(),
          bottomNavigationBar: AppBottomDock(
            selectedIndex: 1,
            onDestinationSelected: (_) {},
            miniPlayer: const MiniPlayer(),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.library_music),
                label: 'Audio',
              ),
              NavigationDestination(
                icon: Icon(Icons.menu_book),
                label: 'Comics',
              ),
              NavigationDestination(
                icon: Icon(Icons.settings),
                label: 'Settings',
              ),
            ],
          ),
        ),
        _Library(),
        _Source(),
        track: const AudioTrack(
          id: 'search-track',
          title: 'Audio',
          url: 'https://example.invalid/audio.mp3',
        ),
      );
      final pageTitle = find.byKey(const ValueKey('library-page-title'));
      final s = S.of(tester.element(pageTitle));
      await openComicDrawer(tester);
      await tapComicDrawerItem(tester, s.comicCategories);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getRect(find.byType(AppBottomDock)).bottom, 844);
      expect(tester.getRect(find.byType(MiniPlayer).last).bottom, 844);
      expect(
        find.byKey(const ValueKey('player-artwork-flight-frame')),
        findsNothing,
      );
      await tester.pumpAndSettle();
      expect(find.byType(ComicCategoryScreen), findsOneWidget);
      expect(find.byType(MiniPlayer), findsOneWidget);
      await tester.tap(find.text('Fixture category'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final nestedDock = tester.getRect(find.byType(MiniPlayer).last);
      expect(nestedDock.bottom, 844);
      expect(
        find.byKey(const ValueKey('player-artwork-flight-frame')),
        findsNothing,
      );
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(ComicSearchScreen))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        tester.getRect(find.byType(MiniPlayer).last).bottom,
        nestedDock.bottom,
      );
      expect(
        find.byKey(const ValueKey('player-artwork-flight-frame')),
        findsNothing,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getRect(find.byType(AppBottomDock)).bottom, 844);
      expect(tester.getRect(find.byType(MiniPlayer).last).bottom, 844);
      expect(
        find.byKey(const ValueKey('player-artwork-flight-frame')),
        findsNothing,
      );
      await tester.pumpAndSettle();
      expect(find.byType(ComicCategoryScreen), findsNothing);
      expect(find.byType(MiniPlayer), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'aggregate retry preserves successful sources and supports both layouts',
    (tester) async {
      final source = _Source();
      final other = _Source('other')..fail = true;
      await pump(
        tester,
        const ComicSearchScreen(
          initialSource: 'fixture',
          initialQuery: 'query',
        ),
        _Library(),
        source,
        other: other,
      );
      await tester.tap(comicAdvancedFilterButton(tester));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Grouped results'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Fixture book'), findsOneWidget);
      final successfulCalls = source.searches;
      other.fail = false;
      await tester.ensureVisible(find.text('Retry'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(source.searches, successfulCalls);
      expect(find.text('Other book'), findsOneWidget);
      await tester.tap(comicAdvancedFilterButton(tester));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Merged results'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Fixture book'), findsOneWidget);
      expect(find.text('Other book'), findsOneWidget);
    },
  );
  testWidgets(
    'local and source favorites can change independently while a source request is pending',
    (tester) async {
      final library = _FavoriteNotifyingLibrary();
      final gate = Completer<void>();
      final source = _Source()
        ..loggedIn = true
        ..favoriteGate = gate;
      await pump(
        tester,
        const ComicDetailScreen(comic: _comic),
        library,
        source,
      );
      await tester.tap(comicSourceFavoriteButton());
      await tester.pump();
      await tester.tap(find.byTooltip('Add to local favorites'));
      await tester.pump();
      expect(library.favoriteKeys, contains(_comic.key));
      expect(source.favoriteValues, [true]);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.star), findsOneWidget);
      expect(find.byIcon(Icons.bookmark), findsOneWidget);
      await tester.tap(find.byTooltip('Remove from local favorites'));
      await tester.pumpAndSettle();
      expect(library.favoriteKeys, isEmpty);
      expect(source.favoriteValues, [true]);
      expect(find.byIcon(Icons.bookmark), findsOneWidget);
      await tester.tap(comicSourceFavoriteButton());
      await tester.pumpAndSettle();
      expect(source.favoriteValues, [true, false]);
      expect(library.favoriteWrites, 2);
    },
  );

  testWidgets(
    'local favorite failure retries without reading or writing source favorites',
    (tester) async {
      final library = _Library()..favoriteFails = true;
      final source = _Source()
        ..loggedIn = true
        ..favoritesFail = true;
      await pump(
        tester,
        const ComicDetailScreen(comic: _comic),
        library,
        source,
      );
      await tester.tap(find.byTooltip('Add to local favorites'));
      await tester.pumpAndSettle();
      expect(library.favoriteKeys, isEmpty);
      expect(find.byIcon(Icons.star_outline), findsOneWidget);
      expect(source.favoriteReads, 0);
      expect(source.favoriteWrites, 0);
      library.favoriteFails = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(library.favoriteKeys, contains(_comic.key));
      expect(source.favoriteReads, 0);
      expect(source.favoriteWrites, 0);
    },
  );

  testWidgets('reader local favorites keep comics from another source', (
    tester,
  ) async {
    const otherComic = Comic(
      source: 'other',
      id: 'book',
      title: 'Other book',
      chapters: [ComicChapter('one', 'Chapter 1')],
    );
    final library = _FavoriteNotifyingLibrary()..favoriteKeys.add(_comic.key);
    final source = _Source('other')
      ..loggedIn = true
      ..favoriteFails = true;
    await pump(
      tester,
      const ComicReaderScreen(
        comic: otherComic,
        chapter: ComicChapter('one', 'Chapter 1'),
      ),
      library,
      source,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Favorites'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to local favorites'));
    await tester.pumpAndSettle();
    expect(library.favoriteKeys, {_comic.key, otherComic.key});
    expect(source.favoriteWrites, 0);
    await tester.tap(find.byTooltip('Favorites'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove from local favorites'));
    await tester.pumpAndSettle();
    expect(library.favoriteKeys, {_comic.key});
    expect(source.favoriteWrites, 0);
  });

  for (final detailAuthor in ['Author A', 'Author B']) {
    testWidgets(
      'comic detail refreshes a title favorite when missing listing authors resolve to $detailAuthor',
      (tester) async {
        final saved = _withComicAuthors(_comic, ['Author A']);
        const listing = Comic(
          source: 'other',
          id: 'other-book',
          title: 'Fixture book',
        );
        final detail = _withComicAuthors(listing, [detailAuthor]);
        final gate = Completer<Comic>();
        final source = _Source('other')..detailGate = gate;
        final library = _TitleFavoriteLibrary()
          ..favoriteTitles.add(saved.localFavoriteId)
          ..knownSources[saved.key] = saved;
        await pump(
          tester,
          const ComicDetailScreen(comic: listing),
          library,
          source,
          settle: false,
        );
        await pumpFrames(tester);
        expect(find.byIcon(Icons.star), findsOneWidget);
        gate.complete(detail);
        await tester.pumpAndSettle();
        expect(
          find.byIcon(
            detailAuthor == 'Author A' ? Icons.star : Icons.star_outline,
          ),
          findsOneWidget,
        );
        expect(library.favoriteWrites, 0);
        expect(library.rememberedSources, 1);
      },
    );
  }

  testWidgets(
    'comic detail retains listing authors when details omit them before source lookup',
    (tester) async {
      final listing = _withComicAuthors(_comic, ['Author A']);
      final wrong = _withComicAuthors(
        const Comic(source: 'other', id: 'wrong', title: 'Fixture book'),
        ['Author B'],
      );
      final match = _withComicAuthors(
        const Comic(source: 'other', id: 'right', title: 'Fixture book'),
        ['Author A'],
      );
      final other = _Source('other')
        ..searchResult = [wrong, match]
        ..detailResult = match;
      final library = _TitleFavoriteLibrary()
        ..favoriteTitles.add(listing.localFavoriteId)
        ..knownSources[listing.key] = listing;
      await pump(
        tester,
        ComicDetailScreen(comic: listing),
        library,
        _Source()..detailResult = _comic,
        other: other,
      );
      tester
          .widget<MediaSourceMenu<String>>(find.byType(MediaSourceMenu<String>))
          .onSelected('other');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ComicDetailScreen>(find.byType(ComicDetailScreen))
            .comic
            .key,
        match.key,
      );
      expect(find.byIcon(Icons.star), findsOneWidget);
      expect(await library.isFavorite(wrong), isFalse);
    },
  );

  testWidgets(
    'comic detail does not bind conflicting listing and detail authors',
    (tester) async {
      final listing = _withComicAuthors(_comic, ['Author A']);
      final detail = _withComicAuthors(_comic, ['Author B']);
      final library = _TitleFavoriteLibrary()
        ..favoriteTitles.add(listing.localFavoriteId)
        ..knownSources[listing.key] = listing;
      await pump(
        tester,
        ComicDetailScreen(comic: listing),
        library,
        _Source()..detailResult = detail,
      );
      expect(find.byIcon(Icons.star_outline), findsOneWidget);
      expect(library.rememberedSources, 0);
      expect(await library.isFavorite(listing), isTrue);
      expect(await library.isFavorite(detail), isFalse);
    },
  );

  testWidgets(
    'reopened favorite uses saved authors when switching from an uncredited page',
    (tester) async {
      final prior = _withComicAuthors(
        const Comic(source: 'prior', id: 'prior-book', title: 'Fixture book'),
        ['Author A'],
      );
      final wrong = _withComicAuthors(
        const Comic(source: 'other', id: 'wrong', title: 'Fixture book'),
        ['Author B'],
      );
      final match = _withComicAuthors(
        const Comic(source: 'other', id: 'right', title: 'Fixture book'),
        ['Author A'],
      );
      final library = _TitleFavoriteLibrary();
      await library.favorite(_comic, true, sources: [prior]);
      final other = _Source('other')
        ..searchResult = [wrong, match]
        ..detailResult = match;
      await pump(
        tester,
        const ComicDetailScreen(comic: _comic),
        library,
        _Source(),
        other: other,
      );
      expect(find.byTooltip('Remove from local favorites'), findsOneWidget);
      tester
          .widget<MediaSourceMenu<String>>(find.byType(MediaSourceMenu<String>))
          .onSelected('other');
      await tester.pumpAndSettle();
      final switched = tester.widget<ComicDetailScreen>(
        find.byType(ComicDetailScreen),
      );
      expect(switched.comic.key, match.key);
      expect(switched.sourceComics[_comic.source]!.authors, isEmpty);
      expect(library.knownSources, isNot(contains(wrong.key)));
    },
  );

  testWidgets(
    'reopened favorite checks an uncredited search result against saved authors',
    (tester) async {
      final prior = _withComicAuthors(
        const Comic(source: 'prior', id: 'prior-book', title: 'Fixture book'),
        ['Author A'],
      );
      const candidate = Comic(
        source: 'other',
        id: 'wrong',
        title: 'Fixture book',
      );
      final library = _TitleFavoriteLibrary();
      await library.favorite(_comic, true, sources: [prior]);
      final other = _Source('other')
        ..searchResult = [candidate]
        ..detailResult = _withComicAuthors(candidate, ['Author B']);
      await pump(
        tester,
        const ComicDetailScreen(comic: _comic),
        library,
        _Source(),
        other: other,
      );
      tester
          .widget<MediaSourceMenu<String>>(find.byType(MediaSourceMenu<String>))
          .onSelected('other');
      await tester.pumpAndSettle();
      expect(other.detailRequests, 1);
      final current = tester.widget<ComicDetailScreen>(
        find.byType(ComicDetailScreen),
      );
      expect(current.comic.key, _comic.key);
      expect(library.knownSources, isNot(contains(candidate.key)));
    },
  );

  testWidgets(
    'comic source history does not connect different authors through a missing-author page',
    (tester) async {
      final prior = _withComicAuthors(
        const Comic(source: 'prior', id: 'prior-book', title: 'Fixture book'),
        ['Author A'],
      );
      final wrong = _withComicAuthors(
        const Comic(source: 'other', id: 'wrong', title: 'Fixture book'),
        ['Author B'],
      );
      final match = _withComicAuthors(
        const Comic(source: 'other', id: 'right', title: 'Fixture book'),
        ['Author A'],
      );
      final other = _Source('other')
        ..searchResult = [wrong, match]
        ..detailResult = match;
      final library = _TitleFavoriteLibrary();
      await pump(
        tester,
        ComicDetailScreen(
          comic: _comic,
          sourceComics: {'prior': prior, 'other': wrong},
        ),
        library,
        _Source(),
        other: other,
      );
      tester
          .widget<MediaSourceMenu<String>>(find.byType(MediaSourceMenu<String>))
          .onSelected('other');
      await tester.pumpAndSettle();
      final switched = tester.widget<ComicDetailScreen>(
        find.byType(ComicDetailScreen),
      );
      expect(switched.comic.key, match.key);
      expect(other.searches, 1);
      expect(switched.sourceComics['fixture']!.authors, isEmpty);
      expect(
        switched.sourceComics.values.every(match.hasCompatibleAuthors),
        isTrue,
      );
      await tester.tap(find.byTooltip('Add to local favorites'));
      await tester.pumpAndSettle();
      expect(
        library.lastFavoriteSources.every(match.hasCompatibleAuthors),
        isTrue,
      );
      expect(await library.isFavorite(wrong), isFalse);
    },
  );

  testWidgets(
    'comic known source without authors is verified before switching',
    (tester) async {
      final current = _withComicAuthors(_comic, ['Author A']);
      const candidate = Comic(
        source: 'other',
        id: 'other-book',
        title: 'Fixture book',
      );
      final wrong = _withComicAuthors(candidate, ['Author B']);
      final other = _Source('other')
        ..searchResult = []
        ..detailResult = wrong;
      await pump(
        tester,
        ComicDetailScreen(
          comic: current,
          sourceComics: const {'other': candidate},
        ),
        _Library(),
        _Source()..detailResult = current,
        other: other,
      );
      tester
          .widget<MediaSourceMenu<String>>(find.byType(MediaSourceMenu<String>))
          .onSelected('other');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ComicDetailScreen>(find.byType(ComicDetailScreen))
            .comic
            .source,
        'fixture',
      );
      expect(other.detailRequests, 1);
      expect(other.searches, 1);
    },
  );

  testWidgets(
    'comic missing-author details use the historical author for the local star',
    (tester) async {
      final saved = _withComicAuthors(
        const Comic(source: 'saved', id: 'saved-book', title: 'Fixture book'),
        ['Author A'],
      );
      final prior = _withComicAuthors(
        const Comic(source: 'prior', id: 'prior-book', title: 'Fixture book'),
        ['Author B'],
      );
      final library = _TitleFavoriteLibrary()
        ..favoriteTitles.add(saved.localFavoriteId)
        ..knownSources[saved.key] = saved;
      await pump(
        tester,
        ComicDetailScreen(comic: _comic, sourceComics: {'prior': prior}),
        library,
        _Source(),
      );
      expect(find.byIcon(Icons.star_outline), findsOneWidget);
      await tester.tap(find.byTooltip('Add to local favorites'));
      await tester.pumpAndSettle();
      expect(library.favoriteTitles, hasLength(2));
      expect(library.lastFavorite!.authors, isEmpty);
      expect(await library.isFavorite(prior), isTrue);
      expect(await library.isFavorite(saved), isTrue);
    },
  );

  testWidgets(
    'comic source response is ignored when same-title metadata changes the author',
    (tester) async {
      final listing = _withComicAuthors(_comic, ['Author A']);
      final changed = _withComicAuthors(_comic, ['Author B']);
      final detailGate = Completer<Comic>();
      final searchGate = Completer<ComicResult>();
      final source = _Source()..detailGate = detailGate;
      final other = _Source('other')..searchGates[1] = searchGate;
      await pump(
        tester,
        ComicDetailScreen(comic: listing),
        _Library(),
        source,
        other: other,
        settle: false,
      );
      await pumpFrames(tester);
      tester
          .widget<MediaSourceMenu<String>>(find.byType(MediaSourceMenu<String>))
          .onSelected('other');
      await tester.pump();
      expect(other.searches, 1);
      detailGate.complete(changed);
      await pumpFrames(tester);
      searchGate.complete(
        ComicResult([
          _withComicAuthors(
            const Comic(
              source: 'other',
              id: 'other-book',
              title: 'Fixture book',
            ),
            ['Author A'],
          ),
        ]),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ComicDetailScreen>(find.byType(ComicDetailScreen))
            .comic
            .source,
        'fixture',
      );
      expect(other.detailRequests, 0);
    },
  );

  testWidgets(
    'comic detail switches saved title sources and returns to the list in one step',
    (tester) async {
      const otherComic = Comic(
        source: 'other',
        id: 'other-book',
        title: 'Fixture book',
        chapters: [ComicChapter('other-one', 'Other chapter')],
        extra: {'isFavorite': false},
      );
      final source = _Source()
        ..loggedIn = true
        ..detailResult = _comic;
      final other = _Source('other')
        ..loggedIn = true
        ..detailResult = otherComic;
      final library = _TitleFavoriteLibrary()
        ..favoriteTitles.add(_comic.favoriteTitle!)
        ..knownSources.addAll({_comic.key: _comic, otherComic.key: otherComic})
        ..progressByKey[otherComic.key] = ComicProgress(
          otherComic,
          'other-one',
          2,
          DateTime(2026),
        );
      final container = await pump(
        tester,
        const Scaffold(body: ComicGrid(comics: [_comic])),
        library,
        source,
        other: other,
      );
      final selectedSource = container.read(comicSelectedSourceProvider);
      await waitForComicCardImage(tester, 'Fixture book');
      await tester.tap(find.text('Fixture book'));
      await tester.pumpAndSettle();
      final s = S.of(tester.element(find.byType(ComicDetailScreen)));
      await tester.tap(find.byTooltip(s.switchComicSource));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<String>, 'Other'),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ComicDetailScreen>(find.byType(ComicDetailScreen))
            .comic
            .source,
        'other',
      );
      expect(find.byIcon(Icons.star), findsOneWidget);
      expect(other.searches, 0);
      expect(container.read(comicSelectedSourceProvider), selectedSource);
      await tester.ensureVisible(find.text('Continue reading'));
      await tester.tap(find.text('Continue reading'));
      await tester.pumpAndSettle();
      final reader = tester.widget<ComicReaderScreen>(
        find.byType(ComicReaderScreen),
      );
      expect(reader.comic!.key, otherComic.key);
      expect(reader.chapter!.id, 'other-one');
      expect(reader.initialPage, 2);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Remove from local favorites'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.star_outline), findsOneWidget);
      final menu = tester.widget<MediaSourceMenu<String>>(
        find.byType(MediaSourceMenu<String>),
      );
      menu.onSelected('fixture');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ComicDetailScreen>(find.byType(ComicDetailScreen))
            .comic
            .source,
        'fixture',
      );
      expect(source.searches, 0);
      expect(find.byIcon(Icons.star_outline), findsOneWidget);
      await tester.tap(find.byTooltip('Add to local favorites'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.star), findsOneWidget);
      expect(container.read(comicSelectedSourceProvider), selectedSource);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(ComicDetailScreen), findsNothing);
      expect(find.byType(ComicGrid), findsOneWidget);
    },
  );

  testWidgets(
    'comic source lookup remembers a saved title even when target details rename it',
    (tester) async {
      const match = Comic(
        source: 'other',
        id: 'other-book',
        title: 'Fixture book',
        extra: {'isFavorite': true},
      );
      const details = Comic(
        source: 'other',
        id: 'other-book',
        title: 'Other language title',
        chapters: [ComicChapter('other-one', 'Other chapter')],
      );
      final source = _Source()..detailResult = _comic;
      final other = _Source('other')
        ..searchResult = [match]
        ..detailResult = details;
      final library = _TitleFavoriteLibrary()
        ..favoriteTitles.add(_comic.favoriteTitle!)
        ..knownSources[_comic.key] = _comic;
      final container = await pump(
        tester,
        const ComicDetailScreen(comic: _comic, downloadedOnly: true),
        library,
        source,
        other: other,
      );
      final selectedSource = container.read(comicSelectedSourceProvider);
      tester
          .widget<MediaSourceMenu<String>>(find.byType(MediaSourceMenu<String>))
          .onSelected('other');
      await tester.pumpAndSettle();
      final switched = tester.widget<ComicDetailScreen>(
        find.byType(ComicDetailScreen),
      );
      expect(switched.comic.source, 'other');
      expect(switched.downloadedOnly, isFalse);
      expect(switched.comic.extra.containsKey('isFavorite'), isFalse);
      expect(find.text('Other language title'), findsWidgets);
      expect(find.byIcon(Icons.star), findsOneWidget);
      expect(other.searches, 1);
      expect(container.read(comicSelectedSourceProvider), selectedSource);
      tester
          .widget<MediaSourceMenu<String>>(find.byType(MediaSourceMenu<String>))
          .onSelected('fixture');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ComicDetailScreen>(find.byType(ComicDetailScreen))
            .comic
            .source,
        'fixture',
      );
      expect(source.searches, 0);
      expect(find.byIcon(Icons.star), findsOneWidget);
    },
  );

  for (final inReader in [false, true]) {
    testWidgets(
      'comic source switch keeps the first star after a rename (reader: $inReader)',
      (tester) async {
        const target = Comic(source: 'other', id: '20', title: 'Fixture book');
        final other = _Source('other')
          ..searchResult = [target]
          ..detailResult = const Comic(
            source: 'other',
            id: '20',
            title: 'Other language title',
            chapters: [ComicChapter('one', 'Chapter 1')],
          );
        final library = _TitleFavoriteLibrary();
        await pump(
          tester,
          const ComicDetailScreen(comic: _comic),
          library,
          _Source(),
          other: other,
        );
        final menu = find.byType(MediaSourceMenu<String>);
        tester.widget<MediaSourceMenu<String>>(menu).onSelected('other');
        await tester.pumpAndSettle();
        expect(find.text('Other language title'), findsWidgets);
        if (inReader) {
          await tester.ensureVisible(find.text('Start reading'));
          await tester.tap(find.text('Start reading'));
          await tester.pumpAndSettle();
          await tester.sendKeyEvent(LogicalKeyboardKey.space);
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('Favorites'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Add to local favorites'));
          await tester.pumpAndSettle();
          await tester.binding.handlePopRoute();
        } else {
          await tester.tap(find.byTooltip('Add to local favorites'));
        }
        await tester.pumpAndSettle();
        expect(await library.isFavorite(_comic), isTrue);
        tester.widget<MediaSourceMenu<String>>(menu).onSelected('fixture');
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.star), findsOneWidget);
        expect(library.favoriteTitles, hasLength(1));
      },
    );
  }

  testWidgets(
    'comic source listing matches a favorite before details rename it',
    (tester) async {
      const listing = Comic(source: 'other', id: '20', title: 'Fixture book');
      const detail = Comic(
        source: 'other',
        id: '20',
        title: 'Other language title',
      );
      final library = _TitleFavoriteLibrary()
        ..favoriteTitles.add(_comic.favoriteTitle!);
      await pump(
        tester,
        const ComicDetailScreen(comic: listing),
        library,
        _Source(),
        other: _Source('other')..detailResult = detail,
      );
      expect(find.text(detail.title), findsWidgets);
      expect(find.byIcon(Icons.star), findsOneWidget);
      expect(await library.isFavorite(detail), isTrue);
    },
  );

  testWidgets(
    'comic source lookup keeps a valid title when details only give an ID',
    (tester) async {
      final other = _Source('other')
        ..searchResult = const [
          Comic(source: 'other', id: '20', title: 'Fixture book'),
        ]
        ..detailResult = const Comic(source: 'other', id: '20', title: '20');
      await pump(
        tester,
        const ComicDetailScreen(comic: _comic),
        _TitleFavoriteLibrary(),
        _Source(),
        other: other,
      );
      final menu = find.byType(MediaSourceMenu<String>);
      tester.widget<MediaSourceMenu<String>>(menu).onSelected('other');
      await tester.pumpAndSettle();
      expect(find.text('Fixture book'), findsWidgets);
      expect(tester.widget<MediaSourceMenu<String>>(menu).current, 'other');
      tester.widget<MediaSourceMenu<String>>(menu).onSelected('fixture');
      await tester.pumpAndSettle();
      expect(tester.widget<MediaSourceMenu<String>>(menu).current, 'fixture');
    },
  );

  for (final failure in [false, true]) {
    testWidgets(
      'comic source lookup keeps current details on missing match or error (failure: $failure)',
      (tester) async {
        final source = _Source()..detailResult = _comic;
        final other = _Source('other')
          ..searchResult = []
          ..fail = failure;
        final container = await pump(
          tester,
          const ComicDetailScreen(comic: _comic),
          _Library(),
          source,
          other: other,
        );
        final selectedSource = container.read(comicSelectedSourceProvider);
        final s = S.of(tester.element(find.byType(ComicDetailScreen)));
        tester
            .widget<MediaSourceMenu<String>>(
              find.byType(MediaSourceMenu<String>),
            )
            .onSelected('other');
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<ComicDetailScreen>(find.byType(ComicDetailScreen))
              .comic
              .source,
          'fixture',
        );
        expect(
          find.text(
            failure
                ? s.workSourceLoadFailed('Other')
                : s.workSourceNotFound('Other'),
          ),
          findsOneWidget,
        );
        expect(container.read(comicSelectedSourceProvider), selectedSource);
        expect(
          tester
              .widget<MediaSourceMenu<String>>(
                find.byType(MediaSourceMenu<String>),
              )
              .loading,
          isFalse,
        );
      },
    );
  }

  testWidgets('comic source lookup ignores responses after settings change', (
    tester,
  ) async {
    final gate = Completer<ComicResult>();
    final source = _Source()..detailResult = _comic;
    final other = _Source('other')..searchGates[1] = gate;
    final container = await pump(
      tester,
      const ComicDetailScreen(comic: _comic),
      _Library(),
      source,
      other: other,
    );
    tester
        .widget<MediaSourceMenu<String>>(find.byType(MediaSourceMenu<String>))
        .onSelected('other');
    await tester.pump();
    expect(other.searches, 1);
    container.read(comicSettingsRevisionProvider.notifier).state++;
    await tester.pump();
    gate.complete(
      const ComicResult([
        Comic(source: 'other', id: 'other-book', title: 'Fixture book'),
      ]),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ComicDetailScreen>(find.byType(ComicDetailScreen))
          .comic
          .source,
      'fixture',
    );
    expect(find.text('Other language title'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'comic source menu keeps the disabled current source and hides when no target is enabled',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await StorageService.setBool('comic_fixture_enabled', false);
      final container = await pump(
        tester,
        const ComicDetailScreen(comic: _comic),
        _Library(),
        _Source(),
        other: _Source('other'),
      );
      final menu = tester.widget<MediaSourceMenu<String>>(
        find.byType(MediaSourceMenu<String>),
      );
      expect(menu.sources, {'fixture': 'Fixture', 'other': 'Other'});
      await tester.tap(find.byTooltip(menu.tooltip));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(CheckedPopupMenuItem<String>, 'Other'),
        findsOneWidget,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await StorageService.setBool('comic_other_enabled', false);
      container.read(comicSettingsRevisionProvider.notifier).state++;
      await tester.pumpAndSettle();
      expect(find.byType(MediaSourceMenu<String>), findsNothing);
      expect(find.text('Fixture'), findsOneWidget);
    },
  );

  testWidgets(
    'comic source login failure keeps current details and offers comic settings',
    (tester) async {
      final other = _Source('other')
        ..searchError = const ComicSourceException(
          'sign in',
          loginRequired: true,
        );
      await pump(
        tester,
        const ComicDetailScreen(comic: _comic),
        _Library(),
        _Source(),
        other: other,
      );
      final s = S.of(tester.element(find.byType(ComicDetailScreen)));
      tester
          .widget<MediaSourceMenu<String>>(find.byType(MediaSourceMenu<String>))
          .onSelected('other');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ComicDetailScreen>(find.byType(ComicDetailScreen))
            .comic
            .source,
        'fixture',
      );
      expect(find.text(s.comicLoginRequired), findsOneWidget);
      await tester.tap(find.text(s.comicSettings));
      await tester.pumpAndSettle();
      expect(find.byType(ComicSettingsScreen), findsOneWidget);
    },
  );

  testWidgets('opening the reader cancels a pending comic source switch', (
    tester,
  ) async {
    final gate = Completer<ComicResult>();
    final other = _Source('other')..searchGates[1] = gate;
    await pump(
      tester,
      const ComicDetailScreen(comic: _comic),
      _Library(),
      _Source(),
      other: other,
    );
    tester
        .widget<MediaSourceMenu<String>>(find.byType(MediaSourceMenu<String>))
        .onSelected('other');
    await tester.pump();
    await tester.ensureVisible(find.text('Start reading'));
    await tester.tap(find.text('Start reading'));
    await tester.pumpAndSettle();
    expect(find.byType(ComicReaderScreen), findsOneWidget);
    gate.complete(
      const ComicResult([
        Comic(source: 'other', id: 'other-book', title: 'Fixture book'),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ComicReaderScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ComicDetailScreen>(find.byType(ComicDetailScreen))
          .comic
          .source,
      'fixture',
    );
    expect(
      tester
          .widget<MediaSourceMenu<String>>(find.byType(MediaSourceMenu<String>))
          .loading,
      isFalse,
    );
  });

  testWidgets(
    'comic detail refreshes title favorite status after placeholder metadata loads',
    (tester) async {
      const placeholder = Comic(source: 'fixture', id: 'book', title: 'book');
      final gate = Completer<Comic>();
      final source = _Source()..detailGate = gate;
      final library = _TitleFavoriteLibrary()
        ..favoriteTitles.add(_comic.favoriteTitle!);
      await pump(
        tester,
        const ComicDetailScreen(comic: placeholder),
        library,
        source,
        other: _Source('other'),
        settle: false,
      );
      await tester.pump();
      final star = tester.widget<IconButton>(
        find.ancestor(
          of: find.byTooltip('Add to local favorites'),
          matching: find.byType(IconButton),
        ),
      );
      expect(star.onPressed, isNull);
      expect(find.byType(MediaSourceMenu<String>), findsNothing);
      gate.complete(_comic);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.star), findsOneWidget);
      expect(find.byType(MediaSourceMenu<String>), findsOneWidget);
      expect(library.favoriteWrites, 0);
    },
  );

  testWidgets(
    'source favorite failure never silently writes a local favorite',
    (tester) async {
      final source = _Source()
        ..loggedIn = true
        ..favoriteFails = true;
      final library = _Library();
      await pump(
        tester,
        const ComicDetailScreen(comic: _comic),
        library,
        source,
      );
      await tester.tap(comicSourceFavoriteButton());
      await tester.pumpAndSettle();
      expect(source.favoriteWrites, 1);
      expect(library.favoriteWrites, 0);
      source.loggedIn = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(library.favoriteWrites, 0);
      expect(
        find.text('Sign in to this source in comic settings.'),
        findsOneWidget,
      );
      source.loggedIn = true;
      source.favoriteFails = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(source.favoriteWrites, 2);
      expect(library.favoriteWrites, 0);
      expect(find.text('Save locally'), findsNothing);
      source.loggedIn = false;
      await tester.tap(comicSourceFavoriteButton());
      await tester.pumpAndSettle();
      expect(library.favoriteWrites, 0);
    },
  );
  testWidgets(
    'comic detail shows a local favorite in the theme color and removes it anonymously',
    (tester) async {
      final library = _Library()..favoriteKeys.add(_comic.key);
      final colorScheme = ColorScheme.fromSeed(seedColor: Colors.purple);
      final container = await pump(
        tester,
        const ComicDetailScreen(comic: _comic),
        library,
        _Source(),
        theme: ThemeData(colorScheme: colorScheme),
      );

      final icon = tester.widget<Icon>(find.byIcon(Icons.star));
      expect(icon.color, colorScheme.primary);
      final appBar = find.byType(AppBar);
      final download = find.descendant(
        of: appBar,
        matching: find.byTooltip('Download'),
      );
      final favorite = find.descendant(
        of: appBar,
        matching: find.byTooltip('Remove from local favorites'),
      );
      expect(
        tester.getCenter(favorite).dx - tester.getCenter(download).dx,
        closeTo(80, 0.1),
      );
      for (final action in [download, favorite]) {
        final button = find.ancestor(
          of: action,
          matching: find.byType(IconButton),
        );
        expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
        final icon = find.descendant(of: button, matching: find.byType(Icon));
        expect(tester.getSize(icon), const Size(24, 24));
      }
      await tester.tap(find.byTooltip('Remove from local favorites'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.star_outline), findsOneWidget);
      expect(library.favoriteWrites, 1);
      expect(library.favoriteKeys, isEmpty);
      expect(container.read(comicRemoteFavoritesRevisionProvider), 0);
    },
  );
  testWidgets(
    'canceling a source favorite keeps local state after failure and can retry',
    (tester) async {
      const comic = Comic(
        source: 'fixture',
        id: 'remote-book',
        title: 'Remote book',
        extra: {'isFavorite': true},
      );
      final library = _Library()..favoriteKeys.add(comic.key);
      final source = _Source()
        ..loggedIn = true
        ..favoriteFails = true
        ..detailResult = comic;
      final container = await pump(
        tester,
        const ComicDetailScreen(comic: comic),
        library,
        source,
      );

      await tester.tap(comicSourceFavoriteButton());
      await tester.pumpAndSettle();
      expect(source.favoriteValues, [false]);
      expect(library.favoriteWrites, 0);
      expect(library.favoriteKeys, contains(comic.key));
      expect(find.byIcon(Icons.bookmark), findsOneWidget);
      expect(container.read(comicRemoteFavoritesRevisionProvider), 0);

      source.loggedIn = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(source.favoriteValues, [false]);
      expect(library.favoriteKeys, contains(comic.key));
      expect(
        find.text('Sign in to this source in comic settings.'),
        findsOneWidget,
      );

      source.loggedIn = true;
      source.favoriteFails = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(source.favoriteValues, [false, false]);
      expect(library.favoriteWrites, 0);
      expect(library.favoriteKeys, contains(comic.key));
      expect(find.byIcon(Icons.bookmark_add_outlined), findsOneWidget);
      expect(container.read(comicRemoteFavoritesRevisionProvider), 1);
    },
  );
  testWidgets('favorite keeps details that arrive during the request', (
    tester,
  ) async {
    const comic = Comic(
      source: 'fixture',
      id: 'race-book',
      title: 'Listing title',
      extra: {'isFavorite': false},
    );
    final source = _Source()
      ..loggedIn = true
      ..detailGate = Completer<Comic>()
      ..favoriteGate = Completer<void>();
    final library = _Library();
    await pump(
      tester,
      const ComicDetailScreen(comic: comic),
      library,
      source,
      settle: false,
    );

    await tester.tap(comicSourceFavoriteButton());
    await tester.pump();
    source.detailGate!.complete(
      const Comic(
        source: 'fixture',
        id: 'race-book',
        title: 'Loaded title',
        description: 'Loaded description',
        extra: {'isFavorite': false},
      ),
    );
    await pumpFrames(tester, frames: 8);
    expect(
      tester.widget<WorkTitleHeader>(find.byType(WorkTitleHeader)).title,
      'Loaded title',
    );
    source.favoriteGate!.complete();
    await tester.pumpAndSettle();

    expect(
      tester.widget<WorkTitleHeader>(find.byType(WorkTitleHeader)).title,
      'Loaded title',
    );
    await tester.tap(find.byTooltip('Add to local favorites'));
    await tester.pumpAndSettle();
    expect(library.lastFavorite?.title, 'Loaded title');
    expect(library.lastFavorite?.description, 'Loaded description');
  });

  testWidgets(
    'comic detail ignores a repeated tap while adding, then cancels on the next tap',
    (tester) async {
      const comic = Comic(
        source: 'fixture',
        id: 'toggle-book',
        title: 'Toggle book',
        extra: {'isFavorite': false},
      );
      final gate = Completer<void>();
      final source = _Source()
        ..loggedIn = true
        ..detailResult = comic
        ..favoriteGate = gate;
      final library = _Library();
      final container = await pump(
        tester,
        const ComicDetailScreen(comic: comic),
        library,
        source,
      );

      await tester.tap(comicSourceFavoriteButton());
      await tester.pump();
      await tester.tap(comicSourceFavoriteButton());
      await tester.pump();
      expect(source.favoriteValues, [true]);
      expect(library.favoriteWrites, 0);

      gate.complete();
      await tester.pumpAndSettle();
      expect(library.favoriteWrites, 0);
      expect(library.lastFavorite, isNull);
      expect(container.read(comicRemoteFavoritesRevisionProvider), 1);

      await tester.tap(comicSourceFavoriteButton());
      await tester.pumpAndSettle();
      expect(source.favoriteValues, [true, false]);
      expect(library.favoriteWrites, 0);
      expect(library.favoriteKeys, isEmpty);
      expect(find.byIcon(Icons.bookmark_add_outlined), findsOneWidget);
      expect(container.read(comicRemoteFavoritesRevisionProvider), 2);
    },
  );
  testWidgets('reader favorite can be removed again in details', (
    tester,
  ) async {
    const comic = Comic(
      source: 'fixture',
      id: 'book',
      title: 'Fixture book',
      chapters: [ComicChapter('one', 'Chapter 1')],
      extra: {'isFavorite': true},
    );
    final library = _FavoriteNotifyingLibrary()..favoriteKeys.add(comic.key);
    final source = _Source()
      ..loggedIn = true
      ..detailResult = comic;
    await pump(tester, const ComicDetailScreen(comic: comic), library, source);

    await tester.tap(comicSourceFavoriteButton());
    await tester.pumpAndSettle();
    expect(source.favoriteValues, [false]);
    await Scrollable.ensureVisible(
      tester.element(find.text('Start reading')),
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start reading'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Favorites'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('comic-source-favorite-action')),
    );
    await tester.pumpAndSettle();
    expect(source.favoriteValues, [false, true]);

    source.favoritesResponse = [comic];
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(comicSourceFavoriteButton());
    await tester.pumpAndSettle();
    expect(source.favoriteValues, [false, true, false]);
    expect(library.favoriteKeys, contains(comic.key));
  });

  testWidgets(
    'account changes discard source favorite state and keep local favorites',
    (tester) async {
      const comic = Comic(
        source: 'fixture',
        id: 'book',
        title: 'Fixture book',
        extra: {'isFavorite': true},
      );
      final source = _Source()
        ..loggedIn = true
        ..detailResult = comic
        ..favoritesResponse = [];
      final library = _Library()..favoriteKeys.add(comic.key);
      final container = await pump(
        tester,
        const ComicDetailScreen(comic: comic),
        library,
        source,
      );
      expect(find.byIcon(Icons.bookmark), findsOneWidget);
      container.read(comicSettingsRevisionProvider.notifier).state++;
      await tester.pumpAndSettle();
      expect(
        container.read(comicSourceFavoriteStateProvider(comic.key)),
        isNull,
      );
      expect(find.byIcon(Icons.star), findsOneWidget);
      await tester.tap(comicSourceFavoriteButton());
      await tester.pumpAndSettle();
      expect(source.favoriteReads, 1);
      expect(source.favoriteValues, [true]);
      expect(library.favoriteWrites, 0);
      expect(library.favoriteKeys, contains(comic.key));
    },
  );

  testWidgets(
    'source response from the previous account does not restore its favorite marker',
    (tester) async {
      const comic = Comic(
        source: 'fixture',
        id: 'book',
        title: 'Fixture book',
        extra: {'isFavorite': false},
      );
      final gate = Completer<void>();
      final source = _Source()
        ..loggedIn = true
        ..detailResult = comic
        ..favoriteGate = gate;
      final container = await pump(
        tester,
        const ComicDetailScreen(comic: comic),
        _Library(),
        source,
      );
      await tester.tap(comicSourceFavoriteButton());
      await tester.pump();
      container.read(comicSettingsRevisionProvider.notifier).state++;
      await tester.pump();
      gate.complete();
      await tester.pumpAndSettle();
      expect(
        container.read(comicSourceFavoriteStateProvider(comic.key)),
        isNull,
      );
      expect(find.byIcon(Icons.bookmark), findsNothing);
      expect(find.byIcon(Icons.star_outline), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'account changes clear source errors and invalidate the old detail retry',
    (tester) async {
      final source = _Source()
        ..loggedIn = true
        ..favoriteFails = true;
      final container = await pump(
        tester,
        const ComicDetailScreen(comic: _comic),
        _Library(),
        source,
      );
      await tester.tap(comicSourceFavoriteButton());
      await tester.pumpAndSettle();
      final retry = tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Retry'))
          .onPressed!;
      expect(source.favoriteWrites, 1);
      container.read(comicSettingsRevisionProvider.notifier).state++;
      await tester.pumpAndSettle();
      expect(find.text('favorite rejected'), findsNothing);
      source.favoriteFails = false;
      retry();
      await tester.pumpAndSettle();
      expect(source.favoriteWrites, 1);
    },
  );

  testWidgets(
    'late source failure from the previous account does not offer a detail retry',
    (tester) async {
      final gate = Completer<void>();
      final source = _Source()
        ..loggedIn = true
        ..favoriteGate = gate
        ..favoriteFails = true;
      final container = await pump(
        tester,
        const ComicDetailScreen(comic: _comic),
        _Library(),
        source,
      );
      await tester.tap(comicSourceFavoriteButton());
      await tester.pump();
      container.read(comicSettingsRevisionProvider.notifier).state++;
      await tester.pump();
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('favorite rejected'), findsNothing);
      expect(find.text('Retry'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'reader source retry from the previous account cannot write again',
    (tester) async {
      final source = _Source()
        ..loggedIn = true
        ..favoriteFails = true;
      final container = await pump(
        tester,
        const ComicReaderScreen(
          comic: _comic,
          chapter: ComicChapter('one', 'Chapter 1'),
        ),
        _Library(),
        source,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Favorites'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('comic-source-favorite-action')),
      );
      await tester.pumpAndSettle();
      final retry = tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Retry'))
          .onPressed!;
      expect(source.favoriteWrites, 1);
      container.read(comicSettingsRevisionProvider.notifier).state++;
      await tester.pump();
      source.favoriteFails = false;
      retry();
      await tester.pumpAndSettle();
      expect(source.favoriteWrites, 1);
    },
  );

  testWidgets(
    'reader waits for local favorite status and submits the displayed target',
    (tester) async {
      final gate = Completer<bool>();
      final library = _Library()..favoriteReadGate = gate;
      await pump(
        tester,
        const ComicReaderScreen(
          comic: _comic,
          chapter: ComicChapter('one', 'Chapter 1'),
        ),
        library,
        _Source(),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Favorites'));
      await tester.pumpAndSettle();
      MenuItemButton localItem() => tester.widget<MenuItemButton>(
        find.widgetWithText(MenuItemButton, 'Add to local favorites'),
      );
      expect(localItem().onPressed, isNull);
      gate.complete(false);
      await tester.pumpAndSettle();
      final add = localItem().onPressed!;
      library.favoriteReadGate = null;
      library.favoriteKeys.add(_comic.key);
      add();
      await tester.pumpAndSettle();
      expect(library.favoriteKeys, contains(_comic.key));
      expect(library.favoriteWrites, 1);
    },
  );

  testWidgets(
    'unknown reader source status first reveals an existing favorite before removal',
    (tester) async {
      final source = _Source()
        ..loggedIn = true
        ..favoritesResponse = [_comic];
      await pump(
        tester,
        const ComicReaderScreen(
          comic: _comic,
          chapter: ComicChapter('one', 'Chapter 1'),
        ),
        _Library(),
        source,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Favorites'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('comic-source-favorite-action')),
      );
      await tester.pumpAndSettle();
      expect(source.favoriteWrites, 0);
      await tester.tap(find.byTooltip('Favorites'));
      await tester.pumpAndSettle();
      expect(find.text('Remove from online favorites'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('comic-source-favorite-action')),
      );
      await tester.pumpAndSettle();
      expect(source.favoriteValues, [false]);
    },
  );

  testWidgets(
    'HT source removal retains the discovered record when retrying a failure',
    (tester) async {
      const comic = Comic(source: 'htmanga', id: '42', title: 'Saved HT book');
      final source = _Source('htmanga')
        ..loggedIn = true
        ..detailResult = comic
        ..favoriteFails = true
        ..favoritesResponse = const [
          Comic(
            source: 'htmanga',
            id: '42',
            title: 'HT book',
            extra: {'favoriteId': '99'},
          ),
        ];
      await pump(
        tester,
        const ComicDetailScreen(comic: comic),
        _Library(),
        source,
      );
      await tester.tap(comicSourceFavoriteButton());
      await tester.pumpAndSettle();
      expect(source.favoriteWrites, 0);
      await tester.tap(comicSourceFavoriteButton());
      await tester.pumpAndSettle();
      expect(source.favoriteComics.single.extra['favoriteId'], '99');
      source.favoriteFails = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(source.favoriteValues, [false, false]);
      expect(source.favoriteComics.last.extra['favoriteId'], '99');
    },
  );

  testWidgets(
    'reader HT removal retry retains the discovered favorite record',
    (tester) async {
      const comic = Comic(
        source: 'htmanga',
        id: '42',
        title: 'Saved HT book',
        chapters: [ComicChapter('one', 'Chapter 1')],
      );
      final source = _Source('htmanga')
        ..loggedIn = true
        ..favoriteFails = true
        ..favoritesResponse = const [
          Comic(
            source: 'htmanga',
            id: '42',
            title: 'HT book',
            extra: {'favoriteId': '99'},
          ),
        ];
      await pump(
        tester,
        const ComicReaderScreen(
          comic: comic,
          chapter: ComicChapter('one', 'Chapter 1'),
        ),
        _Library(),
        source,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Favorites'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('comic-source-favorite-action')),
      );
      await tester.pumpAndSettle();
      expect(source.favoriteWrites, 0);
      await tester.tap(find.byTooltip('Favorites'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('comic-source-favorite-action')),
      );
      await tester.pumpAndSettle();
      expect(source.favoriteComics.single.extra['favoriteId'], '99');
      source.favoriteFails = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(source.favoriteValues, [false, false]);
      expect(source.favoriteComics.last.extra['favoriteId'], '99');
    },
  );

  testWidgets('HT favorite IDs survive details metadata', (tester) async {
    const comic = Comic(
      source: 'htmanga',
      id: '42',
      title: 'HT book',
      extra: {'favoriteId': '99'},
    );
    final source = _Source('htmanga')
      ..loggedIn = true
      ..detailResult = const Comic(
        source: 'htmanga',
        id: '42',
        title: 'HT book details',
      );
    final container = await pump(
      tester,
      const ComicDetailScreen(comic: comic),
      _Library(),
      source,
    );

    expect(find.byIcon(Icons.bookmark), findsOneWidget);
    await tester.tap(comicSourceFavoriteButton());
    await tester.pumpAndSettle();
    expect(source.favoriteValues, [false]);
    expect(source.favoriteComics.single.extra['favoriteId'], '99');
    expect(source.favoriteReads, 0);
    expect(container.read(comicRemoteFavoritesRevisionProvider), 1);
  });
  testWidgets(
    'unknown source status is checked without removing a local favorite',
    (tester) async {
      const comic = Comic(source: 'htmanga', id: '42', title: 'HT book');
      final library = _Library()..favoriteKeys.add(comic.key);
      final source = _Source('htmanga')
        ..loggedIn = true
        ..detailResult = comic
        ..favoritesResponse = const [
          Comic(
            source: 'htmanga',
            id: '42',
            title: 'HT book',
            extra: {'favoriteId': '99'},
          ),
        ];
      final container = await pump(
        tester,
        const ComicDetailScreen(comic: comic),
        library,
        source,
      );

      await tester.tap(comicSourceFavoriteButton());
      await tester.pumpAndSettle();

      expect(source.favoriteReads, 1);
      expect(source.favoriteValues, isEmpty);
      expect(find.byTooltip('Remove from online favorites'), findsOneWidget);
      await tester.tap(comicSourceFavoriteButton());
      await tester.pumpAndSettle();
      expect(source.favoriteValues, [false]);
      expect(source.favoriteComics.single.extra['favoriteId'], '99');
      expect(library.favoriteKeys, contains(comic.key));
      expect(container.read(comicRemoteFavoritesRevisionProvider), 1);
    },
  );
  testWidgets('NH favorite marker survives details without that field', (
    tester,
  ) async {
    const comic = Comic(
      source: 'nhentai',
      id: '42',
      title: 'NH book',
      extra: {'isFavorite': true},
    );
    await pump(
      tester,
      const ComicDetailScreen(comic: comic),
      _Library(),
      _Source('nhentai')
        ..loggedIn = true
        ..detailResult = const Comic(
          source: 'nhentai',
          id: '42',
          title: 'NH book details',
        ),
    );

    expect(find.byIcon(Icons.bookmark), findsOneWidget);
  });
  testWidgets('changing comic favorites preserves the visited home page', (
    tester,
  ) async {
    final source = _PaginatedSource(
      List.generate(
        40,
        (i) => Comic(
          source: 'fixture',
          id: 'home-$i',
          title: 'Home $i',
          cover: 'home-cover-$i',
        ),
      ),
      [_comic],
    )..loggedIn = true;
    await pump(tester, const ComicScreen(), _Library(), source);

    final s = S.of(tester.element(find.byType(ComicScreen)));
    final grid = find.byType(ComicGrid);
    final next = find.text(s.nextPage).hitTestable();
    await tester.scrollUntilVisible(
      next,
      400,
      scrollable: find.descendant(of: grid, matching: find.byType(Scrollable)),
    );
    await tester.tap(next);
    await pumpFrames(tester);
    expect(tester.widget<ComicGrid>(grid).comics.single.id, _comic.id);
    expect(source.cursors, [null, 'second-page']);

    await openComicDrawer(tester);
    await tapComicDrawerItem(tester, s.comicLocalFavorites);
    await tester.pumpAndSettle();
    await openComicDrawer(tester);
    await tapComicDrawerItem(tester, s.comicOnlineFavorites);
    await tester.pumpAndSettle();
    expect(source.favoriteReads, 1);
    expect(StorageService.getBool('comic_online_favorites'), isTrue);
    await tapComicDrawerItem(tester, s.navHome);
    await tester.pumpAndSettle();
    expect(tester.widget<ComicGrid>(grid).comics.single.id, _comic.id);
    expect(source.cursors, [null, 'second-page']);

    await openComicDrawer(tester);
    await tapComicDrawerItem(tester, s.comicSettings);
    await tester.pumpAndSettle();
    final preference = find.text(s.comicDefaultOnlineFavorites);
    await tester.ensureVisible(preference);
    await tester.tap(preference);
    await tester.pumpAndSettle();
    expect(StorageService.getBool('comic_online_favorites'), isFalse);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(tester.widget<ComicGrid>(grid).comics.single.id, _comic.id);
    expect(source.cursors, [null, 'second-page']);
    await openComicDrawer(tester);
    await tapComicDrawerItem(tester, s.comicLocalFavorites);
    await tester.pumpAndSettle();
    expect(tester.widget<ComicGrid>(grid).comics, isEmpty);
  });

  testWidgets(
    'unsupported comic sources keep favorites local without sign-in',
    (tester) async {
      await StorageService.setBool('comic_online_favorites', true);
      final source = _Source()..remoteFavorites = false;
      const localFavorite = Comic(
        source: 'fixture',
        id: 'local-only',
        title: 'Local favorite',
      );
      final library = _Library()..favoritesResult = [localFavorite];
      final container = await pump(
        tester,
        const ComicScreen(),
        library,
        source,
      );
      final s = S.of(tester.element(find.byType(ComicScreen)));
      await openComicDrawer(tester);
      await tapComicDrawerItem(tester, s.comicLocalFavorites);
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      container.read(comicOnlineFavoritesProvider.notifier).set(true);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ComicGrid>(find.byType(ComicGrid))
            .comics
            .map((c) => c.id),
        [localFavorite.id],
      );
      expect(source.favoriteReads, 0);
      expect(StorageService.getBool('comic_online_favorites'), isTrue);
      expect(find.text(s.comicLoginRequired), findsNothing);
      expect(find.text(s.comicSettings), findsNothing);
    },
  );

  for (final loggedIn in [false, true]) {
    testWidgets(
      'comic home ignores online favorites preference when loggedIn=$loggedIn',
      (tester) async {
        await StorageService.setBool('comic_online_favorites', true);
        final source = _Source()..loggedIn = loggedIn;
        final container = await pump(
          tester,
          const ComicScreen(),
          _Library(),
          source,
        );
        final s = S.of(tester.element(find.byType(ComicScreen)));

        expect(find.text('Fixture book'), findsOneWidget);
        expect(find.text('Online favorite'), findsNothing);
        expect(source.favoriteReads, 0);

        container.read(comicSettingsRevisionProvider.notifier).state++;
        await tester.pumpAndSettle();
        expect(find.text('Fixture book'), findsOneWidget);
        expect(source.favoriteReads, 0);

        await openComicDrawer(tester);
        await tapComicDrawerItem(tester, s.comicOnlineFavorites);
        await tester.pumpAndSettle();
        if (loggedIn) {
          expect(find.text('Online favorite'), findsOneWidget);
          expect(source.favoriteReads, 1);
        } else {
          expect(
            find.text('Sign in to this source in comic settings.'),
            findsOneWidget,
          );
          expect(source.favoriteReads, 0);
        }

        await selectComicSource(tester, source.name);
        await tester.pumpAndSettle();
        expect(find.text('Fixture book'), findsOneWidget);
      },
    );
  }

  testWidgets('comic tabs preserve home content after switching to history', (
    tester,
  ) async {
    const historyComic = Comic(
      source: 'fixture',
      id: 'history',
      title: 'History book',
      cover: 'history-cover',
    );
    final historyGate = Completer<Uint8List>();
    var homeLoads = 0;
    var historyLoads = 0;
    final library = _Library()
      ..last = ComicProgress(historyComic, 'one', 0, DateTime(2026));
    await pump(
      tester,
      const ComicScreen(),
      library,
      _Source(),
      loadImage: (page) {
        if (page.url == historyComic.cover) {
          historyLoads++;
          return historyGate.future;
        }
        homeLoads++;
        return Future.value(_widePng);
      },
      settle: false,
    );
    expect(find.byType(FloatingActionButton), findsNothing);
    await waitForComicCardImage(tester, 'Fixture book');
    expect(find.text('Fixture book'), findsOneWidget);
    final homeCover = find.byWidgetPredicate(
      (widget) => widget is ComicCover && widget.page.url == _comic.cover,
      skipOffstage: false,
    );
    final homeState = tester.state(homeCover);
    final homeRawImage = find.descendant(
      of: homeCover,
      matching: find.byType(RawImage, skipOffstage: false),
      skipOffstage: false,
    );
    expect(tester.widget<RawImage>(homeRawImage).image, isNotNull);
    expect(homeLoads, 1);
    final pages = tester
        .widget<PageView>(find.byKey(const ValueKey('comic-tab-pages')))
        .controller!;
    final pageTitle = find.byKey(const ValueKey('library-page-title'));
    final s = S.of(tester.element(pageTitle));

    await selectComicPage(tester, 2);
    await tester.pump();
    expect(pages.page, lessThan(2));
    expect(tester.widget<Text>(pageTitle).data, s.libraryHistory);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 16));
    expect(pages.position.isScrollingNotifier.value, isFalse);
    expect(historyLoads, 1);
    expect(homeCover, findsOneWidget);
    expect(tester.state(homeCover), same(homeState));
    expect(tester.widget<RawImage>(homeRawImage).image, isNotNull);
    expect(find.text('History book', skipOffstage: false), findsOneWidget);
    expect(
      find.byType(CircularProgressIndicator).hitTestable(),
      findsOneWidget,
      reason:
          'A newly selected comic page keeps its first-screen gate; '
          'page=${pages.page}.',
    );
    expect(find.text('History book').hitTestable(), findsNothing);
    historyGate.complete(_png);
    await tester.pump();
    await waitForComicCardImage(tester, 'History book');
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator).hitTestable(), findsNothing);
    expectComicCardReady(tester, 'History book');

    await selectComicSource(tester, 'Fixture');
    await tester.pump();
    expect(pages.page, greaterThan(0));
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.byType(CircularProgressIndicator).hitTestable(),
      findsNothing,
      reason: 'Returning to an already shown comic page keeps it revealed.',
    );
    final historyCover = find.byWidgetPredicate(
      (widget) => widget is ComicCover && widget.page.url == historyComic.cover,
      skipOffstage: false,
    );
    expect(historyCover, findsOneWidget);
    final historyState = tester.state(historyCover);
    final historyRawImage = find.descendant(
      of: historyCover,
      matching: find.byType(RawImage, skipOffstage: false),
      skipOffstage: false,
    );
    expect(tester.widget<RawImage>(historyRawImage).image, isNotNull);
    expect(homeCover, findsOneWidget);
    expect(tester.state(homeCover), same(homeState));
    await tester.pumpAndSettle();
    expect(tester.state(historyCover), same(historyState));
    expectComicCardReady(tester, 'Fixture book');
    expect(find.text('Fixture book'), findsOneWidget);
    expect(historyLoads, 1);
    expect(homeLoads, 1);
    expect(tester.takeException(), isNull);
  });
  testWidgets('main comic navigation animates and retains comic state', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final source = _Source();
    var coverRequests = 0;
    await pump(
      tester,
      ProviderScope(
        overrides: [
          worksProvider.overrideWith((ref) => _IdleWorks(ref)),
          downloadSummaryProvider.overrideWith(
            (ref) => Stream.value(const DownloadTaskSummary.empty()),
          ),
          downloadTaskIdsProvider.overrideWith(
            (ref) => Stream.value(<String>[]),
          ),
        ],
        child: const MainScreen(),
      ),
      _Library(),
      source,
      appNavigation: true,
      loadImage: (_) {
        coverRequests++;
        return Future.value(_png);
      },
    );
    final pagesFinder = find.byKey(const ValueKey('main-tab-pages'));
    final pages = tester.widget<PageView>(pagesFinder).controller!;
    final navigation = find.byType(NavigationBar);
    void select(int index) =>
        tester.widget<NavigationBar>(navigation).onDestinationSelected!(index);

    select(1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(pages.page, greaterThan(0));
    expect(pages.page, lessThan(1));
    expect(source.searches, 1);
    await tester.pumpAndSettle();
    expect(pages.page, 1);
    await pumpFrames(tester, frames: 2);
    final comicState = tester.state(
      find.byType(ComicScreen, skipOffstage: false),
    );
    expect(find.byType(ComicCover, skipOffstage: false), findsOneWidget);
    expect(coverRequests, greaterThan(0));
    final preparedRequests = coverRequests;
    final pageView = tester.widget<PageView>(pagesFinder);
    expect(pageView.scrollCacheExtent.value, 0);
    expect(pageView.allowImplicitScrolling, isFalse);

    select(0);
    await tester.pump();
    expect(pages.page, greaterThan(0));
    await tester.pumpAndSettle();
    expect(pages.page, 0);
    expect(coverRequests, preparedRequests);
    select(1);
    await tester.pump();
    expect(pages.page, lessThan(1));
    await tester.pumpAndSettle();
    expect(pages.page, 1);
    expect(find.byType(ComicCover), findsWidgets);
    expect(coverRequests, preparedRequests);
    expect(tester.state(find.byType(ComicScreen)), same(comicState));
    select(0);
    await tester.pump();
    expect(pages.page, greaterThan(0));
    await tester.pumpAndSettle();
    expect(pages.page, 0);
    select(1);
    await tester.pump();
    expect(pages.page, lessThan(1));
    await tester.pumpAndSettle();
    expect(pages.page, 1);
    expect(find.byType(ComicCover), findsWidgets);
    expect(coverRequests, preparedRequests);
    expect(source.searches, 1);
    expect(tester.state(find.byType(ComicScreen)), same(comicState));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'comic grid warms the current slice and reuses display-size decoded covers',
    (tester) async {
      await StorageService.setString('comic_layout_type', LayoutType.list.name);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final comics = List.generate(
        12,
        (index) => Comic(
          source: 'fixture',
          id: 'prefetch-$index',
          title: 'Prefetch $index',
          cover: 'prefetch-cover-$index',
        ),
      );
      final gates = {
        for (var index = 0; index < comics.length; index++)
          comics[index].cover: Completer<Uint8List>(),
      };
      final bytes = {
        for (var index = 0; index < comics.length; index++)
          comics[index].cover: Uint8List.fromList(_png),
      };
      final starts = <String, int>{};
      await pump(
        tester,
        Scaffold(body: ComicGrid(comics: comics)),
        _Library(),
        _Source(),
        loadImage: (page) {
          starts.update(page.url, (count) => count + 1, ifAbsent: () => 1);
          return gates[page.url]!.future;
        },
        settle: false,
      );

      expect(starts, isNotEmpty);
      expect(starts.length, lessThan(comics.length));
      expect(
        starts.length,
        lessThanOrEqualTo(4),
        reason: 'Visible cards must enter the bounded queue before loading.',
      );
      for (var frame = 0; frame < 80; frame++) {
        if (find
            .byType(CircularProgressIndicator)
            .hitTestable()
            .evaluate()
            .isEmpty) {
          break;
        }
        for (final url in starts.keys) {
          final gate = gates[url]!;
          if (!gate.isCompleted) gate.complete(bytes[url]!);
        }
        await tester.pump(const Duration(milliseconds: 16));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      expect(
        find.byType(CircularProgressIndicator).hitTestable(),
        findsNothing,
      );
      for (var frame = 0; frame < 40; frame++) {
        if (starts.keys.any((url) => !gates[url]!.isCompleted)) break;
        await tester.pump(const Duration(milliseconds: 16));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      expect(
        starts.keys.any((url) => !gates[url]!.isCompleted),
        isTrue,
        reason: 'The initial screen should leave one background cover pending.',
      );
      final beforeScroll = starts.keys.toSet();
      final grid = find.byType(ComicGrid);
      final scrollable = find
          .descendant(of: grid, matching: find.byType(Scrollable))
          .first;
      final position = tester.state<ScrollableState>(scrollable).position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
      final viewportRect = tester.getRect(
        find.descendant(of: scrollable, matching: find.byType(Viewport)).first,
      );
      final newlyVisible = <String>{};
      for (final comic in comics) {
        final card = comicCardForTitle(comic.title, skipOffstage: false);
        if (card.evaluate().isEmpty) continue;
        final rect = tester.getRect(card.first);
        if (rect.left.isFinite &&
            rect.top.isFinite &&
            rect.right.isFinite &&
            rect.bottom.isFinite &&
            rect.overlaps(viewportRect) &&
            !beforeScroll.contains(comic.cover)) {
          newlyVisible.add(comic.cover);
        }
      }
      expect(newlyVisible, isNotEmpty);
      for (
        var frame = 0;
        frame < 12 && starts.length == beforeScroll.length;
        frame++
      ) {
        await tester.pump(const Duration(milliseconds: 16));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      final firstAfterScroll = starts.keys
          .where((url) => !beforeScroll.contains(url))
          .toSet();
      expect(firstAfterScroll, isNotEmpty);
      expect(
        firstAfterScroll,
        everyElement(isIn(newlyVisible)),
        reason: 'Newly visible covers must precede queued background covers.',
      );
      tester.state<ScrollableState>(scrollable).position.jumpTo(0);
      await tester.pump();
      for (
        var frame = 0;
        frame < 120 && starts.length < comics.length;
        frame++
      ) {
        for (final url in starts.keys.toList()) {
          final gate = gates[url]!;
          if (!gate.isCompleted) gate.complete(bytes[url]!);
        }
        await tester.pump(const Duration(milliseconds: 16));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      expect(starts.keys.toSet(), {for (final comic in comics) comic.cover});
      expect(starts.values, everyElement(1));
      for (final url in starts.keys) {
        final gate = gates[url]!;
        if (!gate.isCompleted) gate.complete(bytes[url]!);
      }
      await tester.pump();

      final prefetchedBytes = bytes[comics.last.cover]!;
      final prefetchedProvider = ResizeImage(
        MemoryImage(prefetchedBytes),
        width: 100,
      );
      final prefetchedKey = await prefetchedProvider.obtainKey(
        ImageConfiguration.empty,
      );
      var prefetchedStatus = PaintingBinding.instance.imageCache.statusForKey(
        prefetchedKey,
      );
      for (var frame = 0; frame < 120 && !prefetchedStatus.keepAlive; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        prefetchedStatus = PaintingBinding.instance.imageCache.statusForKey(
          prefetchedKey,
        );
      }
      for (var frame = 0; frame < 8 && prefetchedStatus.live; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        prefetchedStatus = PaintingBinding.instance.imageCache.statusForKey(
          prefetchedKey,
        );
      }
      expect(
        prefetchedStatus.keepAlive,
        isTrue,
        reason:
            'The 112px list cover should warm its source-capped 100px decode; '
            'status=$prefetchedStatus.',
      );
      expect(
        prefetchedStatus.live,
        isFalse,
        reason: 'Page prefetch must release its temporary image listener.',
      );

      await tester.scrollUntilVisible(
        find.text('Prefetch ${comics.length - 1}'),
        240,
        scrollable: scrollable,
      );
      await waitForComicCardImage(tester, 'Prefetch ${comics.length - 1}');
      expect(starts[comics.last.cover], 1);
      expect(memoryImageForBytes(prefetchedBytes), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final layout in LayoutType.values) {
    testWidgets(
      'prewarmed unseen comic card appears on the first scroll frame ($layout)',
      (tester) async {
        await StorageService.setString('comic_layout_type', layout.name);
        tester.view.physicalSize = const Size(390, 500);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final comics = List.generate(
          40,
          (index) => Comic(
            source: 'fixture',
            id: 'fast-scroll-$layout-$index',
            title: 'Fast Scroll $index',
            cover: 'fast-scroll-cover-$layout-$index',
          ),
        );
        final bytes = {
          for (final comic in comics) comic.cover: Uint8List.fromList(_png),
        };
        final starts = <String, int>{};
        await pump(
          tester,
          Scaffold(
            body: ComicGrid(comics: comics, footer: const SizedBox(height: 80)),
          ),
          _Library(),
          _Source(),
          loadImage: (page) {
            starts.update(page.url, (count) => count + 1, ifAbsent: () => 1);
            return Future.value(bytes[page.url]!);
          },
          settle: false,
        );

        for (
          var frame = 0;
          frame < 160 &&
              find
                  .byType(CircularProgressIndicator)
                  .hitTestable()
                  .evaluate()
                  .isNotEmpty;
          frame++
        ) {
          await tester.pump(const Duration(milliseconds: 16));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
        }
        expectComicCardReady(tester, 'Fast Scroll 0');
        final firstImage = find.descendant(
          of: comicCardForTitle('Fast Scroll 0'),
          matching: find.byType(Image),
        );
        final firstImageProvider = tester.widget<Image>(firstImage.first).image;
        final cacheWidth = (firstImageProvider as ResizeImage).width!;

        for (
          var frame = 0;
          frame < 160 && starts.length < comics.length;
          frame++
        ) {
          await tester.pump(const Duration(milliseconds: 16));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
        }
        for (var frame = 0; frame < 160; frame++) {
          var allDecoded = true;
          for (final comic in comics) {
            final provider = ResizeImage(
              MemoryImage(bytes[comic.cover]!),
              width: cacheWidth,
            );
            final key = await provider.obtainKey(ImageConfiguration.empty);
            if (!PaintingBinding.instance.imageCache
                .statusForKey(key)
                .keepAlive) {
              allDecoded = false;
              break;
            }
          }
          if (allDecoded) break;
          await tester.pump(const Duration(milliseconds: 16));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
        }
        expect(starts.keys.toSet(), {for (final comic in comics) comic.cover});
        await tester.pump();
        await tester.pump();
        final scrollable = find
            .descendant(
              of: find.byType(ComicGrid),
              matching: find.byType(Scrollable),
            )
            .first;
        Set<String> visibleTitles() {
          final viewport = tester.getRect(
            find
                .descendant(of: scrollable, matching: find.byType(Viewport))
                .first,
          );
          final visible = <String>{};
          for (final comic in comics) {
            final card = comicCardForTitle(comic.title);
            if (card.evaluate().isNotEmpty &&
                tester.getRect(card.first).overlaps(viewport)) {
              visible.add(comic.title);
            }
          }
          return visible;
        }

        final previouslyVisible = visibleTitles();
        final middleComic = comics[comics.length ~/ 2];
        expect(previouslyVisible, isNot(contains(middleComic.title)));
        final middleProvider = ResizeImage(
          MemoryImage(bytes[middleComic.cover]!),
          width: cacheWidth,
        );
        final middleKey = await middleProvider.obtainKey(
          ImageConfiguration.empty,
        );
        expect(
          PaintingBinding.instance.imageCache.statusForKey(middleKey).live,
          isFalse,
          reason: 'A never-visible middle cover must release its listener.',
        );
        for (final comic in comics) {
          final provider = ResizeImage(
            MemoryImage(bytes[comic.cover]!),
            width: cacheWidth,
          );
          final key = await provider.obtainKey(ImageConfiguration.empty);
          final status = PaintingBinding.instance.imageCache.statusForKey(key);
          expect(
            status.keepAlive,
            isTrue,
            reason: '${comic.title} should be decoded before the fast scroll.',
          );
        }
        tester
            .state<ScrollableState>(scrollable)
            .position
            .jumpTo(
              tester
                  .state<ScrollableState>(scrollable)
                  .position
                  .maxScrollExtent,
            );
        await tester.pump();
        final newlyVisible = visibleTitles().difference(previouslyVisible);
        expect(
          newlyVisible,
          isNotEmpty,
          reason: 'The fast scroll should reveal previously unseen cards.',
        );
        for (final title in newlyVisible) {
          final card = comicCardForTitle(title);
          final visibility = find.ancestor(
            of: card,
            matching: find.byType(Visibility),
          );
          expect(tester.widget<Visibility>(visibility).visible, isTrue);
          final rawImage = find.descendant(
            of: card,
            matching: find.byType(RawImage),
          );
          expect(tester.widget<RawImage>(rawImage).image, isNotNull);
        }
        for (
          var frame = 0;
          frame < 40 &&
              PaintingBinding.instance.imageCache.statusForKey(middleKey).live;
          frame++
        ) {
          await tester.pump(const Duration(milliseconds: 16));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
        }
        final currentlyVisible = visibleTitles();
        final visited = {...previouslyVisible, ...currentlyVisible};
        expect(
          visited,
          isNot(contains(middleComic.title)),
          reason: 'The middle card should remain outside both viewports.',
        );
        expect(
          PaintingBinding.instance.imageCache.statusForKey(middleKey).live,
          isFalse,
          reason:
              'A never-visible middle cover must not stay live after scroll.',
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'high-DPI comic grid admits two new visible covers while background work is held',
    (tester) async {
      await StorageService.setString(
        'comic_layout_type',
        LayoutType.smallGrid.name,
      );
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final comics = List.generate(
        40,
        (index) => Comic(
          source: 'fixture',
          id: 'dpr3-scroll-$index',
          title: 'DPR3 Scroll $index',
          cover: 'dpr3-scroll-cover-$index',
        ),
      );
      final largeCoverBytes = img.encodePng(
        img.Image(width: 1200, height: 1800),
      );
      final bytes = {
        for (final comic in comics)
          comic.cover: Uint8List.fromList(largeCoverBytes),
      };
      final gates = {
        for (final comic in comics) comic.cover: Completer<Uint8List>(),
      };
      final starts = <String, int>{};

      await pump(
        tester,
        Scaffold(
          body: ComicGrid(comics: comics, footer: const SizedBox(height: 80)),
        ),
        _Library(),
        _Source(),
        loadImage: (page) {
          starts.update(page.url, (count) => count + 1, ifAbsent: () => 1);
          return gates[page.url]!.future;
        },
        settle: false,
      );

      final scrollable = find.descendant(
        of: find.byType(ComicGrid, skipOffstage: false),
        matching: find.byType(Scrollable, skipOffstage: false),
        skipOffstage: false,
      );
      final viewport = find.descendant(
        of: scrollable,
        matching: find.byType(Viewport, skipOffstage: false),
        skipOffstage: false,
      );
      Set<String> visibleCovers() {
        final rect = tester.getRect(viewport.first);
        return {
          for (final comic in comics)
            if (comicCardForTitle(
                  comic.title,
                  skipOffstage: false,
                ).evaluate().isNotEmpty &&
                tester
                    .getRect(
                      comicCardForTitle(comic.title, skipOffstage: false),
                    )
                    .overlaps(rect))
              comic.cover,
        };
      }

      final initialVisible = visibleCovers();
      expect(initialVisible, isNotEmpty);
      for (var frame = 0; frame < 320; frame++) {
        for (final cover in initialVisible) {
          final gate = gates[cover]!;
          if (starts.containsKey(cover) && !gate.isCompleted) {
            gate.complete(bytes[cover]!);
          }
        }
        if (starts.keys.any((cover) => !initialVisible.contains(cover))) break;
        await tester.pump(const Duration(milliseconds: 16));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      final backgroundStarted = starts.keys
          .where((cover) => !initialVisible.contains(cover))
          .toSet();
      expect(backgroundStarted, isNotEmpty);
      expect(
        backgroundStarted.every((cover) => !gates[cover]!.isCompleted),
        isTrue,
      );

      final visibleBeforeScroll = visibleCovers();
      final startsBeforeScroll = starts.keys.toSet();
      tester.state<ScrollableState>(scrollable.first).position.jumpTo(600);
      await tester.pump();
      await tester.pump();

      final visibleAfterScroll = visibleCovers();
      final newlyVisible = visibleAfterScroll.difference(visibleBeforeScroll);
      expect(newlyVisible.length, greaterThanOrEqualTo(2));
      final newlyStarted = starts.keys
          .toSet()
          .difference(startsBeforeScroll)
          .where(newlyVisible.contains)
          .toSet();
      expect(
        newlyStarted.length,
        greaterThanOrEqualTo(2),
        reason:
            'Two newly visible high-DPI covers should get foreground loader '
            'slots while background requests remain unresolved. '
            'started=$newlyStarted, visible=$newlyVisible, '
            'allStarts=${starts.keys.toList()}.',
      );

      for (final cover in newlyStarted) {
        gates[cover]!.complete(bytes[cover]!);
      }
      for (var frame = 0; frame < 120; frame++) {
        final allReady = newlyStarted.every((cover) {
          final card = comicCardForTitle(
            comics.firstWhere((comic) => comic.cover == cover).title,
            skipOffstage: false,
          );
          final image = find.descendant(
            of: card,
            matching: find.byType(RawImage, skipOffstage: false),
            skipOffstage: false,
          );
          return image.evaluate().isNotEmpty &&
              tester.widget<RawImage>(image.first).image != null;
        });
        if (allReady) break;
        await tester.pump(const Duration(milliseconds: 16));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      for (final cover in newlyStarted) {
        final comic = comics.firstWhere((item) => item.cover == cover);
        expectComicCardReady(tester, comic.title);
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'next-screen high-DPI comic cover stays decoded under page cache pressure',
    (tester) async {
      await StorageService.setString(
        'comic_layout_type',
        LayoutType.smallGrid.name,
      );
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final cache = PaintingBinding.instance.imageCache;
      final oldMaximumSizeBytes = cache.maximumSizeBytes;
      cache.clear();
      cache.clearLiveImages();
      cache.maximumSizeBytes = 12 * 1024 * 1024;
      addTearDown(() {
        cache.clear();
        cache.maximumSizeBytes = oldMaximumSizeBytes;
      });

      final comics = List.generate(
        40,
        (index) => Comic(
          source: 'fixture',
          id: 'dpr3-window-$index',
          title: 'DPR3 Window $index',
          cover: 'dpr3-window-cover-$index',
        ),
      );
      final coverBytes = img.encodePng(img.Image(width: 1200, height: 1800));
      final bytes = {
        for (final comic in comics) comic.cover: Uint8List.fromList(coverBytes),
      };
      final starts = <String, int>{};
      await pump(
        tester,
        Scaffold(body: ComicGrid(comics: comics)),
        _Library(),
        _Source(),
        loadImage: (page) {
          starts.update(page.url, (count) => count + 1, ifAbsent: () => 1);
          return Future.value(bytes[page.url]!);
        },
        settle: false,
      );

      final scrollable = find.descendant(
        of: find.byType(ComicGrid, skipOffstage: false),
        matching: find.byType(Scrollable, skipOffstage: false),
        skipOffstage: false,
      );
      final viewport = find.descendant(
        of: scrollable,
        matching: find.byType(Viewport, skipOffstage: false),
        skipOffstage: false,
      );
      Set<String> visibleCovers() {
        final viewportRect = tester.getRect(viewport.first);
        return {
          for (final comic in comics)
            if (comicCardForTitle(
                  comic.title,
                  skipOffstage: false,
                ).evaluate().isNotEmpty &&
                tester
                    .getRect(
                      comicCardForTitle(comic.title, skipOffstage: false),
                    )
                    .overlaps(viewportRect))
              comic.cover,
        };
      }

      final initialVisible = visibleCovers();
      expect(initialVisible, isNotEmpty);
      for (var frame = 0; frame < 640; frame++) {
        final startedAll = starts.length == comics.length;
        final pendingImages = cache.pendingImageCount;
        if (startedAll && pendingImages == 0) break;
        await tester.pump(const Duration(milliseconds: 16));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      expect(starts.keys.toSet(), {for (final comic in comics) comic.cover});

      final firstImage = find.descendant(
        of: comicCardForTitle(comics.first.title, skipOffstage: false),
        matching: find.byType(Image, skipOffstage: false),
        skipOffstage: false,
      );
      final cacheWidth =
          (tester.widget<Image>(firstImage.first).image as ResizeImage).width!;
      final lastProvider = ResizeImage(
        MemoryImage(bytes[comics.last.cover]!),
        width: cacheWidth,
      );
      final lastKey = await lastProvider.obtainKey(ImageConfiguration.empty);
      for (var frame = 0; frame < 160; frame++) {
        final lastStatus = cache.statusForKey(lastKey);
        if (cache.pendingImageCount == 0 &&
            lastStatus.keepAlive &&
            !lastStatus.pending) {
          break;
        }
        await tester.pump(const Duration(milliseconds: 16));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }

      final lastVisibleIndex = comics.lastIndexWhere(
        (comic) => initialVisible.contains(comic.cover),
      );
      final targetIndex =
          lastVisibleIndex + initialVisible.length.clamp(2, 8).toInt() - 2;
      expect(targetIndex, lessThan(comics.length));
      final target = comics[targetIndex];
      expect(initialVisible, isNot(contains(target.cover)));
      final targetProvider = ResizeImage(
        MemoryImage(bytes[target.cover]!),
        width: cacheWidth,
      );
      final targetKey = await targetProvider.obtainKey(
        ImageConfiguration.empty,
      );
      final targetStatus = cache.statusForKey(targetKey);
      expect(
        targetStatus.live && !targetStatus.pending,
        isTrue,
        reason:
            'A decoded cover in the next-screen window should retain its '
            'frame while the full page is prewarmed; status=$targetStatus, '
            'current=${cache.currentSizeBytes}, maximum=${cache.maximumSizeBytes}.',
      );

      tester.state<ScrollableState>(scrollable.first).position.jumpTo(600);
      await tester.pump();
      final visibleAfterScroll = visibleCovers();
      expect(visibleAfterScroll, contains(target.cover));
      final targetCard = comicCardForTitle(target.title, skipOffstage: false);
      final visibility = find.ancestor(
        of: targetCard,
        matching: find.byType(Visibility, skipOffstage: false),
      );
      expect(tester.widget<Visibility>(visibility.first).visible, isTrue);
      final rawImage = find.descendant(
        of: targetCard,
        matching: find.byType(RawImage, skipOffstage: false),
        skipOffstage: false,
      );
      expect(
        tester.widget<RawImage>(rawImage.first).image,
        isNotNull,
        reason:
            'The next-screen card should paint its decoded frame on the '
            'first scroll frame under decoded-cache pressure.',
      );
      expect(starts.values, everyElement(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('visible comic cards wait together behind their spinners', (
    tester,
  ) async {
    await StorageService.setString('comic_layout_type', LayoutType.list.name);
    tester.view.physicalSize = const Size(390, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final comics = List.generate(
      20,
      (index) => Comic(
        source: 'fixture',
        id: 'cohort-$index',
        title: 'Cohort $index',
        cover: 'cohort-cover-$index',
      ),
    );
    final cohortPng = img.encodePng(img.Image(width: 100, height: 150));
    final bytes = {
      for (final comic in comics) comic.cover: Uint8List.fromList(cohortPng),
    };
    final gates = {
      for (final comic in comics) comic.cover: Completer<Uint8List>(),
    };
    final starts = <String, int>{};
    await pump(
      tester,
      Scaffold(body: ComicGrid(comics: comics)),
      _Library(),
      _Source(),
      loadImage: (page) {
        starts.update(page.url, (count) => count + 1, ifAbsent: () => 1);
        return gates[page.url]!.future;
      },
      settle: false,
    );

    for (var frame = 0; frame < 40 && starts.length < 2; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    expect(starts.length, greaterThanOrEqualTo(2));
    final heldCover = starts.keys.first;
    final failedCover = starts.keys.last;
    gates[failedCover]!.completeError(StateError('fixture image failed'));

    var stableStarts = 0;
    var previousStartCount = starts.length;
    for (var frame = 0; frame < 80; frame++) {
      for (final cover in starts.keys) {
        final gate = gates[cover]!;
        if (cover != heldCover && !gate.isCompleted) {
          gate.complete(bytes[cover]!);
        }
      }
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      if (starts.length == previousStartCount) {
        stableStarts++;
      } else {
        stableStarts = 0;
        previousStartCount = starts.length;
      }
      if (stableStarts >= 5) break;
    }
    expect(gates[heldCover]!.isCompleted, isFalse);
    expect(
      find.byType(CircularProgressIndicator).hitTestable(),
      findsOneWidget,
    );
    expect(find.byType(Card).hitTestable(), findsNothing);

    gates[heldCover]!.complete(bytes[heldCover]!);
    for (var frame = 0; frame < 100; frame++) {
      if (find
          .byType(CircularProgressIndicator)
          .hitTestable()
          .evaluate()
          .isEmpty) {
        break;
      }
      for (final cover in starts.keys) {
        final gate = gates[cover]!;
        if (!gate.isCompleted) gate.complete(bytes[cover]!);
      }
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    expect(
      find.byType(CircularProgressIndicator).hitTestable(),
      findsNothing,
      reason: 'A slow non-visible cover must not hold the initial viewport.',
    );
    for (var frame = 0; frame < 40; frame++) {
      if (starts.keys.any((cover) => !gates[cover]!.isCompleted)) break;
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    expect(
      starts.keys.any((cover) => !gates[cover]!.isCompleted),
      isTrue,
      reason: 'Background prefetch should continue after the visible cohort.',
    );
    final scrollable = find
        .descendant(
          of: find.byType(ComicGrid),
          matching: find.byType(Scrollable),
        )
        .first;
    final viewportRect = tester.getRect(
      find.descendant(of: scrollable, matching: find.byType(Viewport)).first,
    );
    final visibleComics = <Comic>[];
    for (final comic in comics) {
      final title = find.text(comic.title);
      if (title.evaluate().isNotEmpty &&
          tester.getRect(title.first).overlaps(viewportRect)) {
        visibleComics.add(comic);
      }
    }
    expect(visibleComics.length, greaterThanOrEqualTo(2));
    for (final comic in visibleComics) {
      if (comic.cover == failedCover) {
        final card = comicCardForTitle(comic.title);
        final visibility = find.ancestor(
          of: card,
          matching: find.byType(Visibility),
        );
        expect(tester.widget<Visibility>(visibility).visible, isTrue);
        expect(find.text(comic.title).hitTestable(), findsOneWidget);
      } else {
        expectComicCardReady(tester, comic.title);
      }
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('comic grid reprioritizes cards revealed by wide cover ratios', (
    tester,
  ) async {
    await StorageService.setString('comic_layout_type', LayoutType.list.name);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final comics = List.generate(
      12,
      (index) => Comic(
        source: 'fixture',
        id: 'wide-prefetch-$index',
        title: 'Wide Prefetch $index',
        cover: 'wide-prefetch-cover-$index',
      ),
    );
    final starts = <String, int>{};
    await pump(
      tester,
      Scaffold(body: ComicGrid(comics: comics)),
      _Library(),
      _Source(),
      loadImage: (page) {
        starts.update(page.url, (count) => count + 1, ifAbsent: () => 1);
        return Future.value(_widePng);
      },
      settle: false,
    );

    for (var frame = 0; frame < 120 && starts.length < comics.length; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    List<String> visibleAtGateRelease = [];
    for (var frame = 0; frame < 160; frame++) {
      if (find
          .byType(CircularProgressIndicator)
          .hitTestable()
          .evaluate()
          .isEmpty) {
        final scrollable = find
            .descendant(
              of: find.byType(ComicGrid),
              matching: find.byType(Scrollable),
            )
            .first;
        final viewportRect = tester.getRect(
          find
              .descendant(of: scrollable, matching: find.byType(Viewport))
              .first,
        );
        for (final comic in comics) {
          final title = find.text(comic.title);
          if (title.evaluate().isNotEmpty &&
              tester.getRect(title.first).overlaps(viewportRect)) {
            visibleAtGateRelease.add(comic.title);
          }
        }
        break;
      }
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    expect(visibleAtGateRelease.length, greaterThan(2));
    for (final title in visibleAtGateRelease) {
      expectComicCardReady(tester, title);
    }
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }

    final scrollable = find
        .descendant(
          of: find.byType(ComicGrid),
          matching: find.byType(Scrollable),
        )
        .first;
    final viewportRect = tester.getRect(
      find.descendant(of: scrollable, matching: find.byType(Viewport)).first,
    );
    final visibleTitles = <String>[];
    for (final comic in comics) {
      final title = find.text(comic.title, skipOffstage: false);
      if (title.evaluate().isNotEmpty &&
          tester.getRect(title.first).overlaps(viewportRect)) {
        visibleTitles.add(comic.title);
      }
    }

    expect(starts.keys, containsAll(comics.map((comic) => comic.cover)));
    expect(visibleTitles.length, greaterThan(2));
    for (final title in visibleTitles) {
      expectComicCardReady(tester, title);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('leaving a motion-prepared comic page stops pending cover work', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final source = _BatchSource();
    final gates = <String, Completer<Uint8List>>{};
    var coverRequests = 0;
    await pump(
      tester,
      ProviderScope(
        overrides: [
          worksProvider.overrideWith((ref) => _IdleWorks(ref)),
          downloadSummaryProvider.overrideWith(
            (ref) => Stream.value(const DownloadTaskSummary.empty()),
          ),
          downloadTaskIdsProvider.overrideWith(
            (ref) => Stream.value(<String>[]),
          ),
        ],
        child: const MainScreen(),
      ),
      _Library(),
      source,
      appNavigation: true,
      loadImage: (page) {
        coverRequests++;
        return gates.putIfAbsent(page.url, Completer<Uint8List>.new).future;
      },
    );
    final navigation = find.byType(NavigationBar);
    void select(int index) =>
        tester.widget<NavigationBar>(navigation).onDestinationSelected!(index);

    select(1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(ComicCover, skipOffstage: false), findsWidgets);
    expect(coverRequests, greaterThan(0));
    expect(coverRequests, lessThan(12));

    await pumpFrames(tester, frames: 25);
    final pendingRequests = coverRequests;
    expect(pendingRequests, lessThan(12));

    select(0);
    await tester.pump();
    await pumpFrames(tester, frames: 5);
    expect(coverRequests, pendingRequests);

    for (final gate in gates.values) {
      if (!gate.isCompleted) gate.complete(_png);
    }
    await pumpFrames(tester, frames: 5);
    expect(
      coverRequests,
      pendingRequests,
      reason:
          'Resolving an already-started cover after leaving the tab must not '
          'start queued background covers.',
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('retrying a visible comic cover stays inside the bounded queue', (
    tester,
  ) async {
    await StorageService.setString('comic_layout_type', LayoutType.list.name);
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final comics = List.generate(
      12,
      (index) => Comic(
        source: 'fixture',
        id: 'retry-$index',
        title: 'Retry $index',
        cover: 'retry-cover-$index',
      ),
    );
    final retry = Completer<Uint8List>();
    final pendingCovers = {
      for (final index in [8, 9, 10, 11])
        'retry-cover-$index': Completer<Uint8List>(),
    };
    final starts = <String, int>{};
    var activeLoads = 0;
    var maxActiveLoads = 0;
    Future<Uint8List> loadImage(ComicPage page) {
      final attempt = starts.update(
        page.url,
        (count) => count + 1,
        ifAbsent: () => 1,
      );
      activeLoads++;
      maxActiveLoads = math.max(maxActiveLoads, activeLoads);
      final future = switch (page.url) {
        'retry-cover-0' when attempt == 1 => Future<Uint8List>.error(
          StateError('cover failed'),
        ),
        'retry-cover-0' => retry.future,
        _ when pendingCovers.containsKey(page.url) =>
          pendingCovers[page.url]!.future,
        _ => Future<Uint8List>.value(_png),
      };
      return future.whenComplete(() => activeLoads--);
    }

    await pump(
      tester,
      Scaffold(body: ComicGrid(comics: comics)),
      _Library(),
      _Source(),
      loadImage: loadImage,
      settle: false,
    );
    for (
      var frame = 0;
      frame < 40 && find.byTooltip('Retry').evaluate().isEmpty;
      frame++
    ) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    expect(find.byTooltip('Retry'), findsWidgets);

    final scrollable = find
        .descendant(
          of: find.byType(ComicGrid),
          matching: find.byType(Scrollable),
        )
        .first;
    final position = tester.state<ScrollableState>(scrollable).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    for (
      var frame = 0;
      frame < 80 &&
          [8, 9, 10, 11].any((index) => starts['retry-cover-$index'] != 1);
      frame++
    ) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    final bottomViewport = tester.getRect(
      find.descendant(of: scrollable, matching: find.byType(Viewport)).first,
    );
    final visibleAtBottom = <int>[];
    for (var index = 0; index < comics.length; index++) {
      final title = find.text(comics[index].title, skipOffstage: false);
      if (title.evaluate().isNotEmpty &&
          tester.getRect(title.first).overlaps(bottomViewport)) {
        visibleAtBottom.add(index);
      }
    }
    expect(visibleAtBottom, containsAll([8, 9, 10, 11]));
    expect(activeLoads, 4);
    for (final index in [8, 9, 10, 11]) {
      expect(starts['retry-cover-$index'], 1);
    }

    position.jumpTo(0);
    await tester.pump();
    final visibleRetryButton = find.byTooltip('Retry').hitTestable();
    for (
      var frame = 0;
      frame < 24 && visibleRetryButton.evaluate().isEmpty;
      frame++
    ) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    expect(visibleRetryButton, findsOneWidget);
    expect(starts['retry-cover-0'], 1);
    await tester.tap(visibleRetryButton);
    await tester.pump();
    expect(
      starts['retry-cover-0'],
      1,
      reason: 'A visible retry must wait while all four queue slots are held.',
    );
    pendingCovers['retry-cover-8']!.complete(_png);
    for (var frame = 0; frame < 80 && starts['retry-cover-0'] != 2; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    expect(starts['retry-cover-0'], 2);
    expect(maxActiveLoads, lessThanOrEqualTo(4));

    retry.complete(_png);
    for (final gate in pendingCovers.values) {
      if (!gate.isCompleted) gate.complete(_png);
    }
    await waitForComicCardImage(tester, 'Retry 0');
    expect(maxActiveLoads, lessThanOrEqualTo(4));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'a failed visible cover stays failed after entering the upcoming window',
    (tester) async {
      await StorageService.setString('comic_layout_type', LayoutType.list.name);
      tester.view.physicalSize = const Size(390, 500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final comics = List.generate(
        12,
        (index) => Comic(
          source: 'fixture',
          id: 'failed-window-$index',
          title: 'Failed window $index',
          cover: 'failed-window-cover-$index',
        ),
      );
      final failedCover = Completer<Uint8List>();
      final starts = <String, int>{};
      await pump(
        tester,
        Scaffold(body: ComicGrid(comics: comics)),
        _Library(),
        _Source(),
        loadImage: (page) {
          starts.update(page.url, (count) => count + 1, ifAbsent: () => 1);
          return page.url == comics[5].cover
              ? failedCover.future
              : Future.value(_png);
        },
        settle: false,
      );
      for (
        var frame = 0;
        frame < 40 &&
            find
                .byType(CircularProgressIndicator)
                .hitTestable()
                .evaluate()
                .isNotEmpty;
        frame++
      ) {
        await tester.pump(const Duration(milliseconds: 16));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }

      final scrollable = find
          .descendant(
            of: find.byType(ComicGrid),
            matching: find.byType(Scrollable),
          )
          .first;
      final targetTitle = find.text(comics[5].title, skipOffstage: false);
      await tester.scrollUntilVisible(
        targetTitle,
        120,
        scrollable: scrollable,
        maxScrolls: 20,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final viewport = find.descendant(
        of: scrollable,
        matching: find.byType(Viewport),
      );
      expect(
        tester
            .getRect(targetTitle.first)
            .overlaps(tester.getRect(viewport.first)),
        isTrue,
      );
      expect(starts[comics[5].cover], 1);
      failedCover.completeError(StateError('cover failed'));

      final targetRetry = find.descendant(
        of: comicCardForTitle(comics[5].title, skipOffstage: false),
        matching: find.byTooltip('Retry', skipOffstage: false),
      );
      for (
        var frame = 0;
        frame < 24 && targetRetry.evaluate().isEmpty;
        frame++
      ) {
        await tester.pump(const Duration(milliseconds: 16));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      expect(targetRetry, findsOneWidget);
      expect(starts[comics[5].cover], 1);

      final position = tester.state<ScrollableState>(scrollable).position;
      position.jumpTo(0);
      await tester.pump();
      for (var frame = 0; frame < 24; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      await tester.scrollUntilVisible(
        targetTitle,
        120,
        scrollable: scrollable,
        maxScrolls: 20,
      );
      for (var frame = 0; frame < 4; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      expect(
        starts[comics[5].cover],
        1,
        reason:
            'Re-preparing a cached visible failure in the nearby window must '
            'not turn it into an automatic retry.',
      );
      expect(targetRetry, findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('first comic History selection prepares its cover immediately', (
    tester,
  ) async {
    const historyComic = Comic(
      source: 'fixture',
      id: 'history',
      title: 'History book',
      cover: 'history-cover',
    );
    final library = _Library()
      ..last = ComicProgress(historyComic, 'one', 0, DateTime(2026));
    final historyCover = Completer<Uint8List>();
    var historyCoverLoads = 0;
    await pump(
      tester,
      const ComicScreen(),
      library,
      _Source(),
      loadImage: (page) {
        if (page.url == historyComic.cover) {
          historyCoverLoads++;
          return historyCover.future;
        }
        return Future.value(_png);
      },
      settle: false,
    );
    await waitForComicCardImage(tester, 'Fixture book');
    final pages = tester
        .widget<PageView>(find.byKey(const ValueKey('comic-tab-pages')))
        .controller!;
    double? readAtPage;
    library.onHistoryRead = () => readAtPage = pages.page;
    expect(library.historyReads, 0);
    await selectComicPage(tester, 2);
    await tester.pump();
    expect(pages.page, lessThan(2));
    await tester.pump(const Duration(milliseconds: 100));
    expect(readAtPage, isNotNull);
    expect(readAtPage, lessThan(2));
    final historyCovers = find.descendant(
      of: find.byKey(const ValueKey('comic-tab-2'), skipOffstage: false),
      matching: find.byType(ComicCover, skipOffstage: false),
      skipOffstage: false,
    );
    expect(historyCovers, findsOneWidget);
    expect(historyCoverLoads, 1);
    final pageView = tester.widget<PageView>(
      find.byKey(const ValueKey('comic-tab-pages')),
    );
    expect(pageView.scrollCacheExtent.value, 0);
    expect(pageView.allowImplicitScrolling, isFalse);
    historyCover.complete(_png);
    await tester.pump();
    await waitForComicCardImage(tester, 'History book');
    await tester.pumpAndSettle();
    expect(pages.page, 2);
    expect(library.historyReads, 1);
    expect(historyCovers, findsOneWidget);
    expectComicCardReady(tester, 'History book');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'comic history card shows exact progress and resumes its offline page',
    (tester) async {
      const historyComic = Comic(
        source: 'fixture',
        id: 'history-resume',
        title: 'History resume',
        cover: 'history-resume-cover',
        chapters: [ComicChapter('two', 'Chapter 2')],
      );
      final library = _NotifyingLibrary()
        ..last = ComicProgress(
          historyComic,
          'two',
          4,
          DateTime(2026),
          pageCount: 8,
        );
      final source = _Source();
      final downloads = _PreviewDownloads(
        library,
        source,
        List.generate(8, (index) => ComicPage('offline-page-$index')),
      );
      await pump(
        tester,
        const ComicScreen(),
        library,
        source,
        downloads: downloads,
      );
      final s = S.of(tester.element(find.byType(ComicScreen)));
      await selectComicPage(tester, 2);
      await tester.pumpAndSettle();
      await waitForComicCardImage(tester, 'History resume');

      final card = find.byType(LocalHistoryCard);
      expect(card, findsOneWidget);
      expect(
        find.descendant(of: card, matching: find.text('2026-01-01 00:00')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('Chapter 2')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text(s.comicPreviewPage(5))),
        findsOneWidget,
      );
      final progress = tester.widget<LinearProgressIndicator>(
        find.descendant(
          of: card,
          matching: find.byType(LinearProgressIndicator),
        ),
      );
      expect(progress.value, closeTo(5 / 8, 0.001));

      final resume = find.descendant(
        of: card,
        matching: find.byTooltip(s.comicContinue),
      );
      expect(resume, findsOneWidget);
      await tester.tap(resume);
      await tester.pumpAndSettle();
      final reader = find.byType(ComicReaderScreen);
      expect(reader, findsOneWidget);
      expect(tester.widget<ComicReaderScreen>(reader).initialPage, 4);
      expect(readerPageValue('5/8'), findsOneWidget);
      expect(source.pageRequests, isEmpty);

      Navigator.of(tester.element(reader)).pop();
      await tester.pumpAndSettle();
      expect(library.last?.chapterId, 'two');
      expect(library.last?.page, 4);
      expect(library.last?.pageCount, 8);
      await tester.longPress(card);
      await tester.pumpAndSettle();
      final delete = find.widgetWithText(TextButton, s.delete);
      expect(delete, findsOneWidget);
      await tester.tap(delete);
      await tester.pumpAndSettle();
      expect(library.last, isNull);
      expect(find.byType(LocalHistoryCard), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'comic history pagination keeps progress cards and prefetches first covers',
    (tester) async {
      await StorageService.setInt('comic_page_size_preference', 20);
      final history = List.generate(
        25,
        (index) => ComicProgress(
          Comic(
            source: 'fixture',
            id: 'history-$index',
            title: 'History $index',
            cover: 'history-cover-$index',
            chapters: const [ComicChapter('one', 'Chapter 1')],
          ),
          'one',
          index,
          DateTime(2026),
          pageCount: 40,
        ),
      );
      final library = _Library()..historyResult = history;
      final firstCover = Completer<Uint8List>();
      var firstCoverLoads = 0;
      await pump(
        tester,
        const ComicScreen(),
        library,
        _Source(),
        loadImage: (page) {
          if (page.url == 'history-cover-0') {
            firstCoverLoads++;
            return firstCover.future;
          }
          return Future.value(_png);
        },
        settle: false,
      );
      await waitForComicCardImage(tester, 'Fixture book');
      await selectComicPage(tester, 2);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(firstCoverLoads, 1);
      firstCover.complete(_png);
      await tester.pump();
      await waitForComicCardImage(tester, 'History 0');
      await tester.pumpAndSettle();

      final grid = find.byType(ComicGrid);
      expect(tester.widget<ComicGrid>(grid).comics, hasLength(20));
      expect(tester.widget<ComicGrid>(grid).history, hasLength(20));
      expect(tester.widget<ComicGrid>(grid).comics.first.id, 'history-0');
      expect(firstCoverLoads, 1);

      final scrollable = find.descendant(
        of: grid,
        matching: find.byType(Scrollable),
      );
      final next = find.descendant(of: grid, matching: find.text('Next'));
      await tester.scrollUntilVisible(
        next.hitTestable(),
        400,
        scrollable: scrollable,
        maxScrolls: 40,
      );
      await tester.tap(next);
      await pumpFrames(tester);
      await waitForComicCardImage(tester, 'History 20');

      expect(tester.widget<ComicGrid>(grid).comics, hasLength(5));
      expect(tester.widget<ComicGrid>(grid).history, hasLength(5));
      expect(tester.widget<ComicGrid>(grid).comics.first.id, 'history-20');
      expect(library.historyReads, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('comic history refresh keeps the newest progress snapshot', (
    tester,
  ) async {
    const staleComic = Comic(
      source: 'fixture',
      id: 'stale-history',
      title: 'Stale history',
      cover: 'stale-history-cover',
      chapters: [ComicChapter('one', 'Chapter 1')],
    );
    const currentComic = Comic(
      source: 'fixture',
      id: 'current-history',
      title: 'Current history',
      cover: 'current-history-cover',
      chapters: [ComicChapter('one', 'Chapter 1')],
    );
    final library = _QueuedHistoryLibrary()
      ..historyResult = [
        ComicProgress(staleComic, 'one', 1, DateTime(2026), pageCount: 8),
      ];
    await pump(tester, const ComicScreen(), library, _Source(), settle: false);
    await waitForComicCardImage(tester, 'Fixture book');
    await selectComicPage(tester, 2);
    await tester.pumpAndSettle();
    await waitForComicCardImage(tester, 'Stale history');
    final initialReads = library.historyReads;

    final staleRefresh = Completer<List<ComicProgress>>();
    final currentRefresh = Completer<List<ComicProgress>>();
    library.historyResponses.addAll([
      staleRefresh.future,
      currentRefresh.future,
    ]);
    library.refresh();
    await tester.pump();
    expect(library.historyReads, initialReads + 1);

    library.refresh();
    await tester.pump();
    expect(library.historyReads, initialReads + 2);

    currentRefresh.complete([
      ComicProgress(currentComic, 'one', 6, DateTime(2026), pageCount: 9),
    ]);
    staleRefresh.complete([
      ComicProgress(staleComic, 'one', 1, DateTime(2026), pageCount: 8),
    ]);
    await tester.pump();
    await tester.pumpAndSettle();

    final grid = find.descendant(
      of: find.byKey(const ValueKey('comic-tab-2')),
      matching: find.byType(ComicGrid),
    );
    final gridWidget = tester.widget<ComicGrid>(grid);
    expect(gridWidget.comics.first.id, currentComic.id);
    expect(gridWidget.history[currentComic.key]?.page, 6);
    expect(gridWidget.history[currentComic.key]?.pageCount, 9);
    expect(gridWidget.history.containsKey(staleComic.key), isFalse);
    expect(find.text('Current history'), findsOneWidget);
    expect(find.text('Stale history'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('comic page selection animates and retains home state', (
    tester,
  ) async {
    await pump(tester, const ComicScreen(), _Library(), _Source());
    final pagesFinder = find.byKey(const ValueKey('comic-tab-pages'));
    final pages = tester.widget<PageView>(pagesFinder).controller!;
    final home = tester.state(find.byKey(const ValueKey('comic-tab-0')));
    final pageTitle = find.byKey(const ValueKey('library-page-title'));
    final s = S.of(tester.element(pageTitle));
    await selectComicPage(tester, 2);
    await tester.pump();
    expect(pages.page, lessThan(2));
    expect(tester.widget<Text>(pageTitle).data, s.libraryHistory);
    await tester.pumpAndSettle();
    expect(pages.page, 2);
    expect(
      tester.state(
        find.byKey(const ValueKey('comic-tab-0'), skipOffstage: false),
      ),
      same(home),
    );
    await selectComicSource(tester, 'Fixture');
    await tester.pump();
    expect(pages.page, greaterThan(0));
    await tester.pumpAndSettle();
    expect(pages.page, 0);
    expect(tester.widget<Text>(pageTitle).data, s.navHome);
    await selectComicPage(tester, 1);
    await tester.pump();
    expect(pages.page, lessThan(1));
    expect(tester.widget<Text>(pageTitle).data, s.comicLocalFavorites);
    await tester.pumpAndSettle();
    expect(pages.page, 1);
    await selectComicPage(tester, 0);
    await tester.pump();
    expect(pages.page, greaterThan(0));
    expect(tester.widget<Text>(pageTitle).data, s.navHome);
    await tester.pumpAndSettle();
    expect(pages.page, 0);
    expect(tester.state(find.byKey(const ValueKey('comic-tab-0'))), same(home));
    expect(find.text('Fixture book'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'distant drawer selection leaves intermediate libraries unloaded',
    (tester) async {
      final library = _Library();
      await pump(tester, const ComicScreen(), library, _Source());
      expect(library.favoriteReads, 0);
      expect(library.historyReads, 0);
      await selectComicPage(tester, 3);
      await tester.pump();
      await pumpFrames(tester);
      await tester.pumpAndSettle();
      expect(library.favoriteReads, 0);
      expect(library.historyReads, 0);
      await selectComicSource(tester, 'Fixture');
      await tester.pump();
      await pumpFrames(tester);
      await tester.pumpAndSettle();
      expect(library.favoriteReads, 0);
      expect(library.historyReads, 0);
      await selectComicPage(tester, 1);
      await tester.pump();
      await pumpFrames(tester, frames: 2);
      expect(library.favoriteReads, 1);
      expect(library.historyReads, 0);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'reader changes mode without losing the real page and saves on exit',
    (tester) async {
      final library = _Library();
      final container = await pump(
        tester,
        const ComicReaderScreen(
          comic: _comic,
          chapter: ComicChapter('one', 'Chapter 1'),
          initialPage: 5,
        ),
        library,
        _Source(),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(readerPageValue('6/8'), findsOneWidget);
      for (final mode in ComicReadingMode.values.where(
        (m) => m != ComicReadingMode.continuous,
      )) {
        container.read(comicReadingModeProvider.notifier).state = mode;
        await tester.pumpAndSettle();
        expect(readerPageValue('6/8'), findsOneWidget, reason: mode.name);
      }
      container.read(comicReadingModeProvider.notifier).state =
          ComicReadingMode.continuous;
      await tester.pumpAndSettle();
      expect(library.last?.chapterId, 'one');
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(library.last?.page, greaterThanOrEqualTo(4));
    },
  );
  testWidgets(
    'failed chapter transition preserves the last readable chapter progress',
    (tester) async {
      final library = _Library();
      await pump(
        tester,
        const ComicReaderScreen(
          comic: _comic,
          chapter: ComicChapter('one', 'Chapter 1'),
          initialPage: 5,
        ),
        library,
        _Source()..failedChapter = 'two',
      );
      await tester.tapAt(tester.getCenter(find.byType(Scaffold)));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Choose chapters'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Chapter 2'));
      await tester.pumpAndSettle();
      expect(find.text('Chapter unavailable'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(library.last?.chapterId, 'one');
      expect(library.last?.page, 5);
      expect(library.last?.pageCount, 8);
    },
  );
  testWidgets('loading a new chapter does not save its page count', (
    tester,
  ) async {
    final library = _Library();
    final source = _DistinctChapterPageSource();
    final chapterGate = Completer<List<ComicPage>>();
    source.pageGates['two'] = chapterGate;
    await pump(
      tester,
      const ComicReaderScreen(
        comic: _comic,
        chapter: ComicChapter('one', 'Chapter 1'),
        initialPage: 5,
      ),
      library,
      source,
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(library.last?.chapterId, 'one');
    expect(library.last?.pageCount, 8);

    await tester.tapAt(tester.getCenter(find.byType(Scaffold)));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Choose chapters'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Chapter 2'));
    await tester.pump();
    expect(source.pageRequests.where((id) => id == 'two'), hasLength(1));

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(library.last?.chapterId, 'one');
    expect(library.last?.page, 5);
    expect(library.last?.pageCount, 8);
    chapterGate.complete(List.generate(3, (i) => ComicPage('late-$i')));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'reader has one Mini Player and retains progress after the full player closes',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final library = _Library();
      await pump(
        tester,
        const ComicReaderScreen(
          comic: _comic,
          chapter: ComicChapter('one', 'Chapter 1'),
          initialPage: 3,
        ),
        library,
        _Source(),
        track: const AudioTrack(
          id: 'reader-track',
          title: 'Audio',
          url: 'https://example.invalid/audio.mp3',
        ),
      );
      await tester.tapAt(tester.getCenter(find.byType(Scaffold)));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.byType(MiniPlayer), findsOneWidget);
      expect(readerPageValue('4/8'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mini-player-artwork-frame')));
      await tester.pumpAndSettle();
      expect(find.byType(AudioPlayerScreen), findsOneWidget);
      Navigator.of(tester.element(find.byType(AudioPlayerScreen))).pop();
      await tester.pumpAndSettle();
      expect(find.byType(MiniPlayer), findsOneWidget);
      expect(readerPageValue('4/8'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(library.last?.page, 3);
    },
  );
  for (final size in [const Size(390, 844), const Size(1024, 768)]) {
    for (final emptyComments in [false, true]) {
      testWidgets(
        'details swipe through comment blank space at $size (empty=$emptyComments)',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final source = _Source()..commentsEnabled = true;
          if (emptyComments) source.commentsResult = [];
          final comic = size.width > size.height
              ? Comic(
                  source: _comic.source,
                  id: _comic.id,
                  title: _comic.title,
                  cover: _comic.cover,
                  chapters: _comic.chapters,
                  description: List.filled(
                    60,
                    'Long comic metadata.',
                  ).join('\n'),
                )
              : _comic;
          source.detailResult = comic;
          await pump(
            tester,
            ComicDetailScreen(comic: comic),
            _Library(),
            source,
            appNavigation: true,
          );
          final tabs = find.byKey(const ValueKey('comic-detail-tabs'));
          await tester.scrollUntilVisible(
            tabs,
            300,
            scrollable: find
                .descendant(
                  of: find.byType(ComicDetailScreen),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.pumpAndSettle();
          final viewport = tester.getRect(
            find.byKey(const PageStorageKey<String>('comic-detail-scroll')),
          );
          final y = math.min(
            viewport.bottom - 60,
            tester.getRect(tabs).bottom + 220,
          );
          if (emptyComments) {
            await tester.tap(find.text('Comments'));
          } else {
            await tester.dragFrom(
              Offset(viewport.left + viewport.width * .88, y),
              Offset(-viewport.width * .76, 0),
            );
          }
          await tester.pumpAndSettle();
          expect(tester.widget<TabBar>(tabs).controller!.index, 1);
          await tester.dragFrom(
            Offset(viewport.left + viewport.width * .12, y),
            Offset(viewport.width * .76, 0),
          );
          await tester.pumpAndSettle();
          expect(tester.widget<TabBar>(tabs).controller!.index, 0);
          expect(source.commentReads, 1);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  for (final size in [const Size(1024, 768), const Size(768, 1024)]) {
    testWidgets('tablet reader expands the chapter page preview at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await StorageService.setString('comic_reading_mode', 'leftToRight');
      await pump(
        tester,
        const ComicReaderScreen(
          comic: _comic,
          chapter: ComicChapter('one', 'Chapter 1'),
          initialPage: 4,
        ),
        _Library(),
        _Source(),
      );
      await waitForDecodedImage(tester, find.byType(Image).first);
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(find.byType(PageView)));
      await tester.pump(kDoubleTapTimeout);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('comic-page-preview')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      final preview = tester.getRect(find.byType(ComicPagePreview));
      final landscape = size.width > size.height;
      expect(
        preview.width,
        closeTo(
          math.min(960, landscape ? size.width * .8 : size.width - 48),
          .1,
        ),
      );
      if (landscape) expect(preview.height, greaterThan(size.height * .9));
      await tester.tap(find.byKey(const ValueKey('comic-page-preview-close')));
      await tester.pumpAndSettle();
      expect(readerPageValue('5/8'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('tablet details match the audio cover gutter beside the Dock', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(
      tester,
      const ComicDetailScreen(comic: _comic, initialCoverAspectRatio: 1.8),
      _Library(),
      _Source(),
      appNavigation: true,
      loadImage: (_) async => _widePng,
      settle: false,
    );
    await pumpFrames(tester, frames: 30);
    final cover = tester.getRect(
      find.byKey(const ValueKey('comic-detail-cover')),
    );
    final rail = tester.getRect(find.byType(NavigationRail));
    final comicGap = cover.left - rail.right;
    await pump(
      tester,
      WorkDetailResponsiveLayout(
        coverBuilder: (_, __) => WorkCoverFrame(
          layers: [Image.memory(_widePng, key: const ValueKey('audio-cover'))],
        ),
        infoSliver: const SliverToBoxAdapter(child: Text('Audio information')),
      ),
      _Library(),
      _Source(),
      appNavigation: true,
    );
    final audioCover = tester.getRect(
      find.byKey(const ValueKey('audio-cover')),
    );
    final audioRail = tester.getRect(find.byType(NavigationRail));
    expect(comicGap, closeTo(audioCover.left - audioRail.right, .1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('tablet details align start and continue reading with metadata', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(768, 1024);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final library = _NotifyingLibrary();
    await pump(
      tester,
      const ComicDetailScreen(comic: _comic),
      library,
      _Source(),
      appNavigation: true,
    );
    for (final label in ['Start reading', 'Continue reading']) {
      final info = tester.getRect(
        find.byKey(const ValueKey('comic-detail-info')),
      );
      final button = tester.getRect(find.widgetWithText(FilledButton, label));
      expect(button.left, closeTo(info.left, .1));
      if (label == 'Start reading') {
        await library.saveProgress(_comic, 'one', 3);
        await tester.pumpAndSettle();
      }
    }
    expect(tester.takeException(), isNull);
  });

  for (final size in [
    const Size(1024, 768),
    const Size(768, 1024),
    const Size(900, 850),
    const Size(600, 960),
  ]) {
    testWidgets('tablet details expand both chapter previews at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await StorageService.setBool('comic_chapter_thumbnails', true);
      await pump(
        tester,
        const ComicDetailScreen(comic: _comic),
        _Library(),
        _Source(),
        appNavigation: true,
      );
      final first = find.byKey(const ValueKey('comic-chapter-thumbnail-one-0'));
      await waitForPreviewContent(tester, first);
      await tester.ensureVisible(first);
      await tester.pumpAndSettle();
      final row = tester.getRect(find.byType(ComicChapterThumbnails).first);
      final last = tester.getRect(
        find.byKey(const ValueKey('comic-chapter-thumbnail-one-7')),
      );
      expect(last.right, closeTo(row.right, .1));
      expect(tester.getSize(first).width, closeTo((row.width - 16) / 3, .1));
      final image = find.descendant(
        of: first,
        matching: find.byType(ComicCover),
      );
      expect(tester.getSize(image).height, greaterThan(120));
      final viewport = tester.getSize(find.byType(ComicDetailScreen));
      await tester.tap(first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      final preview = tester.getRect(find.byType(ComicPagePreview));
      final landscape = size.width > size.height;
      final expectedWidth = math.min(
        960,
        landscape ? viewport.width * .8 : viewport.width - 48,
      );
      expect(preview.width, closeTo(expectedWidth, .1));
      if (landscape) expect(preview.height, greaterThan(viewport.height * .9));
      await tester.tap(find.byKey(const ValueKey('comic-page-preview-close')));
      await tester.pumpAndSettle();
      expect(find.byType(ComicPagePreview), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('search failure stays in the search page and can retry', (
    tester,
  ) async {
    final source = _Source()..fail = true;
    await pump(
      tester,
      const ComicSearchScreen(initialSource: 'fixture', initialQuery: 'test'),
      _Library(),
      source,
    );
    expect(find.text('fixture error'), findsOneWidget);
    source.fail = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Fixture book'), findsOneWidget);
  });

  testWidgets('switching grouped mode cancels the paged loading indicator', (
    tester,
  ) async {
    final gate = Completer<ComicResult>();
    final source = _Source()..searchGates[1] = gate;
    await pump(
      tester,
      const ComicSearchScreen(initialSource: 'fixture', initialQuery: 'book'),
      _Library(),
      source,
      settle: false,
    );
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    await tester.tap(comicAdvancedFilterButton(tester));
    await pumpFrames(tester, frames: 20);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Grouped results'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await pumpFrames(tester, frames: 20);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(LinearProgressIndicator), findsNothing);

    gate.complete(const ComicResult([_comic]));
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('switching from grouped mode clears its pending sources', (
    tester,
  ) async {
    final source = _Source();
    await pump(
      tester,
      const ComicSearchScreen(initialSource: 'fixture', initialQuery: 'book'),
      _Library(),
      source,
    );
    final gate = Completer<ComicResult>();
    source.searchGates[source.searches + 1] = gate;

    await tester.tap(comicAdvancedFilterButton(tester));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Grouped results'));
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsWidgets);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Single source'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(LinearProgressIndicator), findsNothing);

    gate.complete(const ComicResult([_comic]));
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });
}
