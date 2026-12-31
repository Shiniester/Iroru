import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iroru/l10n/app_localizations.dart';
import 'package:iroru/src/models/search_query.dart';
import 'package:iroru/src/models/search_scope_session.dart';
import 'package:iroru/src/models/search_type.dart';
import 'package:iroru/src/screens/search_screen.dart';
import 'package:iroru/src/screens/scoped_search_result_screen.dart';
import 'package:iroru/src/screens/work_detail_screen.dart';
import 'package:iroru/src/widgets/work_cover_image.dart';
import 'package:iroru/src/services/kikoeru_api_service.dart'
    show KikoeruApiService;
import 'package:iroru/src/services/storage_service.dart';
import 'package:iroru/src/providers/auth_provider.dart';
import 'package:iroru/src/providers/collection_layout_provider.dart';
import 'package:iroru/src/providers/local_favorites_provider.dart';
import 'package:iroru/src/providers/audio_provider.dart';
import 'package:iroru/src/providers/works_provider.dart' show LayoutType;
import 'package:iroru/src/widgets/enhanced_work_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_local_favorites_database.dart';

class _ScopeApi extends KikoeruApiService {
  final markFilters = <String?>[];
  final markPages = <int>[];
  final playlistPages = <String, int>{};
  final getWorkRefreshes = <bool>[];
  List<Map<String, dynamic>>? playlistTags;
  Completer<void>? secondPlaylistGate;
  CancelToken? pendingMarkToken;
  Completer<Map<String, dynamic>>? pendingMarks;
  bool returnMetadataAfterRefresh = false;
  bool singleMark = false;
  int failMarkCalls = 0;
  int? failMarkPage;
  int failGetWorkCalls = 0;
  String firstMarkTitle = 'Need page one';

  @override
  Future<Map<String, dynamic>> getMyReviews({
    int page = 1,
    int pageSize = 20,
    String? filter,
    String order = 'updated_at',
    String sort = 'desc',
    CancelToken? cancelToken,
  }) {
    markFilters.add(filter);
    markPages.add(page);
    if (failMarkCalls > 0) {
      failMarkCalls--;
      return Future.error(StateError('mark source unavailable'));
    }
    if (page == failMarkPage) {
      return Future.error(StateError('mark page unavailable'));
    }
    if (pendingMarks != null) {
      pendingMarkToken = cancelToken;
      return pendingMarks!.future;
    }
    return Future.value({
      'works': [
        if (page == 1) {'id': 1, 'title': firstMarkTitle},
        if (!singleMark && page == 2) {'id': 2, 'title': 'Need page two'},
      ],
      'pagination': {
        'currentPage': page,
        'pageSize': 1,
        'totalCount': singleMark ? 1 : 2,
      },
    });
  }

  @override
  Future<Map<String, dynamic>> getWork(
    int workId, {
    bool forceRefresh = false,
    CancelToken? cancelToken,
  }) async {
    getWorkRefreshes.add(forceRefresh);
    if (failGetWorkCalls > 0) {
      failGetWorkCalls--;
      throw StateError('work metadata unavailable');
    }
    return {
      'id': workId,
      'title': 'Need metadata',
      if (returnMetadataAfterRefresh && forceRefresh)
        'tags': [
          {'id': 1, 'name': 'Relaxing'},
        ],
    };
  }

  @override
  Future<Map<String, dynamic>> getUserPlaylists({
    int page = 1,
    int pageSize = 20,
    String filterBy = 'all',
    CancelToken? cancelToken,
  }) async => {
    'playlists': [
      if (page == 1)
        {
          'id': 'first',
          'name': 'First',
          'user_name': 'user',
          'privacy': 0,
          'works_count': 1,
        },
      if (page == 1)
        {
          'id': 'second',
          'name': 'Second',
          'user_name': 'user',
          'privacy': 0,
          'works_count': 1,
        },
    ],
    'pagination': {'currentPage': page, 'pageSize': 20, 'totalCount': 2},
  };

  @override
  Future<Map<String, dynamic>> getPlaylistWorks({
    required String playlistId,
    int page = 1,
    int pageSize = 12,
    CancelToken? cancelToken,
  }) async {
    playlistPages[playlistId] = page;
    final gate = secondPlaylistGate;
    if (playlistId == 'second' && gate != null) await gate.future;
    return {
      'works': [
        {
          'id': 10,
          'title': 'Need shared work',
          if (playlistTags != null) 'tags': playlistTags,
          if (playlistTags == null && playlistId == 'second')
            'tags': [
              {'id': 2, 'name': 'Later metadata'},
            ],
        },
      ],
      'pagination': {'currentPage': page, 'pageSize': 20, 'totalCount': 1},
    };
  }
}

class _CoverAuth extends AuthNotifier {
  _CoverAuth() : super(_ScopeApi()) {
    state = const AuthState(host: 'https://covers.invalid');
  }
}

class _NoImageCache extends Fake implements BaseCacheManager {
  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) => const Stream.empty();
}

Future<void> _pumpSearch(
  WidgetTester tester, {
  required _ScopeApi api,
  required SearchQuery query,
  SearchScopeSession? session,
  Widget? home,
  bool withCovers = false,
  LocalFavoritesDatabase? favorites,
  Locale locale = const Locale('en'),
}) async {
  SharedPreferences.setMockInitialValues({});
  await StorageService.initCritical(
    preferences: await SharedPreferences.getInstance(),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (favorites != null)
          localFavoritesDatabaseProvider.overrideWithValue(favorites),
        if (withCovers) authProvider.overrideWith((ref) => _CoverAuth()),
        kikoeruApiServiceProvider.overrideWith((ref) => api),
        currentTrackProvider.overrideWith((ref) => Stream.value(null)),
      ],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home:
            home ??
            ScopedSearchResultScreen(
              query: query,
              session: session ?? SearchScopeSession(),
            ),
      ),
    ),
  );
}

SearchQuery _query(
  SearchScope scope,
  SearchType type,
  String value, {
  String? progressFilter,
}) => SearchQuery(
  scope: scope,
  progressFilter: progressFilter,
  conditions: [SearchCondition(id: 'condition', type: type, value: value)],
);

void main() {
  testWidgets('local favorite search follows removals without loading marks', (
    tester,
  ) async {
    final previousCache = CachedNetworkImageProvider.defaultCacheManager;
    CachedNetworkImageProvider.defaultCacheManager = _NoImageCache();
    addTearDown(
      () => CachedNetworkImageProvider.defaultCacheManager = previousCache,
    );
    final api = _ScopeApi();
    final db = FakeLocalFavoritesDatabase();
    for (final (id, title) in [(42, 'Rain sounds'), (-42, 'Ocean waves')]) {
      await db.save(
        LocalFavoriteType.audio,
        LocalMediaItem(id: '$id', details: {'id': id, 'title': title}),
      );
    }
    await _pumpSearch(
      tester,
      api: api,
      query: _query(SearchScope.localFavorites, SearchType.keyword, 'waves'),
      favorites: db,
    );
    await tester.pumpAndSettle();
    final s = S.of(tester.element(find.byType(ScopedSearchResultScreen)));
    expect(find.text('Ocean waves'), findsOneWidget);
    expect(find.text('Rain sounds'), findsNothing);
    await tester.tap(find.byTooltip(s.removeLocalFavorite));
    await tester.pumpAndSettle();
    expect(find.text(s.scopedSearchNoResults), findsOneWidget);
    expect((await db.list(LocalFavoriteType.audio)).single.id, '42');
    expect(api.markPages, isEmpty);
    expect(api.getWorkRefreshes, isEmpty);
  });

  testWidgets('scoped results follow the shared audio layout', (tester) async {
    final api = _ScopeApi()..singleMark = true;
    await _pumpSearch(
      tester,
      api: api,
      query: _query(SearchScope.onlineMarks, SearchType.keyword, 'Need'),
    );
    await tester.pumpAndSettle();

    final card = find.byType(EnhancedWorkCard).first;
    expect(tester.widget<EnhancedWorkCard>(card).isListLayout, isFalse);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ScopedSearchResultScreen)),
    );
    container.read(audioLayoutProvider.notifier).set(LayoutType.list);
    await tester.pumpAndSettle();

    expect(container.read(audioLayoutProvider), LayoutType.list);
    expect(tester.widget<EnhancedWorkCard>(card).isListLayout, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rapid scope changes keep the last completed results', (
    tester,
  ) async {
    final api = _ScopeApi()..singleMark = true;
    final session = SearchScopeSession();
    SearchQuery query(String progress) => _query(
      SearchScope.onlineMarks,
      SearchType.keyword,
      'Need',
      progressFilter: progress,
    );

    final activeQuery = ValueNotifier(query('listening'));
    addTearDown(activeQuery.dispose);
    await _pumpSearch(
      tester,
      api: api,
      query: activeQuery.value,
      home: Scaffold(
        body: ValueListenableBuilder<SearchQuery>(
          valueListenable: activeQuery,
          builder: (_, current, __) => ScopedSearchResultScreen(
            query: current,
            session: session,
            embedded: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Need page one'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'initial results');

    final pending = Completer<Map<String, dynamic>>();
    api.pendingMarks = pending;
    activeQuery.value = query('listened');
    await tester.pump();
    await tester.pump();
    expect(find.text('Need page one'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'first update');

    activeQuery.value = query('on_hold');
    await tester.pump();
    await tester.pump();
    expect(find.text('Need page one'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'second update');

    pending.complete({
      'works': <Map<String, dynamic>>[],
      'pagination': {'currentPage': 1, 'pageSize': 1, 'totalCount': 0},
    });
    await tester.pumpAndSettle();
    expect(find.text('Need page one'), findsNothing);
  });

  testWidgets('a partial update failure keeps the last completed results', (
    tester,
  ) async {
    final api = _ScopeApi();
    final session = SearchScopeSession();
    SearchQuery query(String progress) => _query(
      SearchScope.onlineMarks,
      SearchType.keyword,
      'Need',
      progressFilter: progress,
    );

    final activeQuery = ValueNotifier(query('listening'));
    addTearDown(activeQuery.dispose);
    await _pumpSearch(
      tester,
      api: api,
      query: activeQuery.value,
      home: Scaffold(
        body: ValueListenableBuilder<SearchQuery>(
          valueListenable: activeQuery,
          builder: (_, current, __) => ScopedSearchResultScreen(
            query: current,
            session: session,
            embedded: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Need page one'), findsOneWidget);

    api.firstMarkTitle = 'Need new partial';
    api.failMarkPage = 2;
    activeQuery.value = query('listened');
    await tester.pumpAndSettle();
    final l10n = await S.delegate.load(const Locale('en'));
    expect(find.text('Need page one'), findsOneWidget);
    expect(find.text('Need new partial'), findsNothing);
    expect(find.text(l10n.searchUpdateFailedShowingPrevious), findsOneWidget);

    api.failMarkPage = null;
    await tester.tap(find.text(l10n.retry));
    await tester.pumpAndSettle();
    expect(find.text('Need page one'), findsNothing);
    expect(find.text('Need new partial'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('editing after failed updates keeps the last completed results', (
    tester,
  ) async {
    final api = _ScopeApi()..singleMark = true;
    final session = SearchScopeSession();
    final activeQuery = ValueNotifier(
      _query(SearchScope.onlineMarks, SearchType.keyword, 'Need'),
    );
    addTearDown(activeQuery.dispose);
    await _pumpSearch(
      tester,
      api: api,
      query: activeQuery.value,
      home: Scaffold(
        body: ValueListenableBuilder<SearchQuery>(
          valueListenable: activeQuery,
          builder: (_, current, __) => ScopedSearchResultScreen(
            query: current,
            session: session,
            embedded: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Need page one'), findsOneWidget);
    final l10n = await S.delegate.load(const Locale('en'));

    for (final tag in ['Sleep', 'Relaxing']) {
      api.failGetWorkCalls = 1;
      activeQuery.value = _query(SearchScope.onlineMarks, SearchType.tag, tag);
      await tester.pumpAndSettle();
      expect(find.text('Need page one'), findsOneWidget);
      expect(find.text(l10n.searchUpdateFailedShowingPrevious), findsOneWidget);
    }

    api.returnMetadataAfterRefresh = true;
    await tester.tap(find.text(l10n.retry));
    await tester.pumpAndSettle();
    expect(find.text('Need page one'), findsNothing);
    expect(find.text('Need metadata'), findsOneWidget);
    expect(find.text(l10n.searchUpdateFailedShowingPrevious), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('online scoped results pass their displayed cover to details', (
    tester,
  ) async {
    final previousCache = CachedNetworkImageProvider.defaultCacheManager;
    CachedNetworkImageProvider.defaultCacheManager = _NoImageCache();
    addTearDown(() {
      CachedNetworkImageProvider.defaultCacheManager = previousCache;
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
    });
    await _pumpSearch(
      tester,
      api: _ScopeApi()..singleMark = true,
      query: _query(SearchScope.onlineMarks, SearchType.keyword, 'Need'),
      withCovers: true,
    );
    await tester.pumpAndSettle();
    final cover = tester
        .widget<WorkCoverImage>(find.byType(WorkCoverImage))
        .image;
    await tester.tap(find.text('Need page one'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final detail = tester.widget<WorkDetailScreen>(
      find.byType(WorkDetailScreen),
    );
    expect(
      await detail.initialCoverImageProvider!.obtainKey(
        ImageConfiguration.empty,
      ),
      await cover.obtainKey(ImageConfiguration.empty),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'online mark search passes its selected state and reads every page',
    (tester) async {
      final api = _ScopeApi();
      await _pumpSearch(
        tester,
        api: api,
        query: _query(
          SearchScope.onlineMarks,
          SearchType.keyword,
          'Need',
          progressFilter: 'listening',
        ),
      );
      await tester.pumpAndSettle();

      expect(api.markFilters, ['listening', 'listening']);
      expect(api.markPages, [1, 2]);
      expect(find.text('Need page one'), findsOneWidget);
      expect(find.text('Need page two'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('playlist works are deduplicated with all owning playlists', (
    tester,
  ) async {
    final api = _ScopeApi();
    await _pumpSearch(
      tester,
      api: api,
      query: _query(SearchScope.playlists, SearchType.keyword, 'Need'),
    );
    await tester.pumpAndSettle();

    expect(api.playlistPages.keys, containsAll(['first', 'second']));
    expect(find.text('Need shared work'), findsOneWidget);
    expect(find.text('In playlists: First, Second'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('playlist tag search matches the Chinese display name', (
    tester,
  ) async {
    final api = _ScopeApi()
      ..playlistTags = [
        {'id': 4, 'name': '纯爱/甜蜜'},
      ];
    await _pumpSearch(
      tester,
      api: api,
      query: _query(SearchScope.playlists, SearchType.tag, '亲热/甜蜜'),
      locale: const Locale('zh'),
    );
    await tester.pumpAndSettle();

    expect(find.text('Need shared work'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('restored tag search matches after the language changes', (
    tester,
  ) async {
    final api = _ScopeApi()
      ..playlistTags = [
        {'id': 4, 'name': '纯爱/甜蜜'},
      ];
    final query = _query(SearchScope.playlists, SearchType.tag, '亲热/甜蜜');
    await _pumpSearch(
      tester,
      api: api,
      query: query,
      locale: const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
      home: const SearchScreen(
        scope: SearchScope.playlists,
        initialKeyword: '亲热/甜蜜',
        initialSearchParams: {
          'conditions': [
            {'searchType': 'tag', 'value': '亲热/甜蜜', 'isExclude': false},
          ],
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Need shared work'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a language change during a tag search keeps matching works', (
    tester,
  ) async {
    final gate = Completer<void>();
    final api = _ScopeApi()
      ..playlistTags = [
        {'id': 4, 'name': '纯爱/甜蜜'},
      ]
      ..secondPlaylistGate = gate;
    final query = _query(SearchScope.playlists, SearchType.tag, '亲热/甜蜜');
    final session = SearchScopeSession();
    final locale = ValueNotifier(const Locale('zh'));
    addTearDown(locale.dispose);
    await _pumpSearch(
      tester,
      api: api,
      query: query,
      home: ValueListenableBuilder<Locale>(
        valueListenable: locale,
        builder: (context, value, _) => Localizations.override(
          context: context,
          locale: value,
          child: ScopedSearchResultScreen(query: query, session: session),
        ),
      ),
    );
    for (var i = 0; i < 20 && !api.playlistPages.containsKey('second'); i++) {
      await tester.pump();
    }
    expect(api.playlistPages.containsKey('second'), isTrue);
    await tester.pump();
    expect(find.text('Need shared work'), findsOneWidget);

    locale.value = const Locale.fromSubtags(
      languageCode: 'zh',
      scriptCode: 'Hant',
    );
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();

    expect(find.text('Need shared work'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unresolved metadata is force-refreshed and then matched', (
    tester,
  ) async {
    final api = _ScopeApi()
      ..returnMetadataAfterRefresh = true
      ..singleMark = true;
    await _pumpSearch(
      tester,
      api: api,
      query: _query(SearchScope.onlineMarks, SearchType.tag, 'relax'),
    );
    await tester.pumpAndSettle();

    expect(api.getWorkRefreshes, [false, true]);
    expect(find.text('Need metadata'), findsOneWidget);
    expect(find.textContaining('could not be checked'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a known false condition avoids fetching missing metadata', (
    tester,
  ) async {
    final api = _ScopeApi()..singleMark = true;
    await _pumpSearch(
      tester,
      api: api,
      query: SearchQuery(
        scope: SearchScope.onlineMarks,
        conditions: const [
          SearchCondition(
            id: 'keyword',
            type: SearchType.keyword,
            value: 'absent',
          ),
          SearchCondition(id: 'tag', type: SearchType.tag, value: 'relax'),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(api.getWorkRefreshes, isEmpty);
    expect(find.text('No matching works.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('closing a scope search cancels its pending source request', (
    tester,
  ) async {
    final api = _ScopeApi()..pendingMarks = Completer<Map<String, dynamic>>();
    final query = _query(SearchScope.onlineMarks, SearchType.keyword, 'Need');
    await _pumpSearch(
      tester,
      api: api,
      query: query,
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => ScopedSearchResultScreen(
                  query: query,
                  session: SearchScopeSession(),
                ),
              ),
            ),
            child: const Text('Open search'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open search'));
    await tester.pump();
    await tester.pump();
    expect(api.pendingMarkToken, isNotNull);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(api.pendingMarkToken!.isCancelled, isTrue);

    api.pendingMarks!.complete({
      'works': [
        {'id': 1, 'title': 'Late response'},
      ],
      'pagination': {'currentPage': 1, 'pageSize': 1, 'totalCount': 1},
    });
    await tester.pump();
    expect(find.text('Late response'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('source failures stay incomplete and retry can recover', (
    tester,
  ) async {
    final api = _ScopeApi()..failMarkCalls = 1;
    await _pumpSearch(
      tester,
      api: api,
      query: _query(SearchScope.onlineMarks, SearchType.keyword, 'Need'),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Some items could not be loaded. Results may be incomplete.'),
      findsOneWidget,
    );
    expect(find.text('No matching works.'), findsNothing);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Need page one'), findsOneWidget);
    expect(find.text('No matching works.'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'metadata request failure can be retried without rereading source',
    (tester) async {
      final api = _ScopeApi()
        ..singleMark = true
        ..returnMetadataAfterRefresh = true
        ..failGetWorkCalls = 1;
      await _pumpSearch(
        tester,
        api: api,
        query: _query(SearchScope.onlineMarks, SearchType.tag, 'relax'),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Could not check 1 item'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(api.markPages, [1]);
      expect(api.getWorkRefreshes, [false, true]);
      expect(find.text('Need metadata'), findsOneWidget);
      expect(find.text('No matching works.'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a complete session reuses source entries for a changed query', (
    tester,
  ) async {
    final api = _ScopeApi();
    final session = SearchScopeSession();
    final firstQuery = _query(
      SearchScope.onlineMarks,
      SearchType.keyword,
      'Need',
    );
    final changedQuery = _query(
      SearchScope.onlineMarks,
      SearchType.keyword,
      'two',
    );
    await _pumpSearch(
      tester,
      api: api,
      query: firstQuery,
      session: session,
      home: Builder(
        builder: (context) => Scaffold(
          body: Column(
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => ScopedSearchResultScreen(
                      query: firstQuery,
                      session: session,
                    ),
                  ),
                ),
                child: const Text('Open first'),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => ScopedSearchResultScreen(
                      query: changedQuery,
                      session: session,
                    ),
                  ),
                ),
                child: const Text('Open changed'),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open first'));
    await tester.pumpAndSettle();
    expect(api.markPages, [1, 2]);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open changed'));
    await tester.pumpAndSettle();

    expect(api.markPages, [1, 2]);
    expect(find.text('Need page two'), findsOneWidget);
    expect(find.text('Need page one'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a canceled response cannot replace a newer scope search', (
    tester,
  ) async {
    final api = _ScopeApi()..pendingMarks = Completer<Map<String, dynamic>>();
    final session = SearchScopeSession();
    final oldQuery = _query(SearchScope.onlineMarks, SearchType.keyword, 'old');
    final newQuery = _query(
      SearchScope.onlineMarks,
      SearchType.keyword,
      'Need',
    );
    await _pumpSearch(
      tester,
      api: api,
      query: oldQuery,
      session: session,
      home: Builder(
        builder: (context) => Scaffold(
          body: Column(
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => ScopedSearchResultScreen(
                      query: oldQuery,
                      session: session,
                    ),
                  ),
                ),
                child: const Text('Open old'),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => ScopedSearchResultScreen(
                      query: newQuery,
                      session: session,
                    ),
                  ),
                ),
                child: const Text('Open new'),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open old'));
    await tester.pump();
    await tester.pump();
    final oldResponse = api.pendingMarks!;
    final oldToken = api.pendingMarkToken;
    expect(oldToken, isNotNull);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(oldToken!.isCancelled, isTrue);

    api.pendingMarks = null;
    await tester.tap(find.text('Open new'));
    await tester.pumpAndSettle();
    expect(find.text('Need page one'), findsOneWidget);
    oldResponse.complete({
      'works': [
        {'id': 99, 'title': 'Late old result'},
      ],
      'pagination': {'currentPage': 1, 'pageSize': 1, 'totalCount': 1},
    });
    await tester.pumpAndSettle();

    expect(find.text('Late old result'), findsNothing);
    expect(find.text('Need page one'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
