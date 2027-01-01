import 'package:iroru/src/screens/settings_screen.dart';
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:iroru/src/comics/ui/comic_screen.dart';
import 'package:iroru/src/videos/ui/video_downloads_screen.dart';
import 'package:iroru/src/videos/ui/video_screen.dart';
import 'package:iroru/src/videos/ui/video_search_screen.dart';
import 'package:iroru/src/videos/ui/video_settings_screen.dart';
import 'package:iroru/src/videos/video_downloads.dart';
import 'package:iroru/src/videos/video_providers.dart';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart'
    show BaseCacheManager, FileResponse;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iroru/l10n/app_localizations.dart';
import 'package:iroru/src/models/download_task_change.dart';
import 'package:iroru/src/providers/download_provider.dart';
import 'package:iroru/src/providers/audio_provider.dart';
import 'package:iroru/src/providers/history_provider.dart';
import 'package:iroru/src/providers/local_favorites_provider.dart';
import 'package:iroru/src/providers/collection_layout_provider.dart';
import 'package:iroru/src/providers/my_reviews_provider.dart';
import 'package:iroru/src/providers/playlists_provider.dart';
import 'package:iroru/src/providers/works_provider.dart';
import 'package:iroru/src/providers/subtitle_library_provider.dart';
import 'package:iroru/src/providers/player_work_details_provider.dart';
import 'package:iroru/src/screens/audio_screen.dart';
import 'package:iroru/src/screens/audio_player_screen.dart';
import 'package:iroru/src/screens/search_screen.dart';
import 'package:iroru/src/screens/search_result_screen.dart';
import 'package:iroru/src/services/kikoeru_api_service.dart'
    hide kikoeruApiServiceProvider;
import 'package:iroru/src/services/storage_service.dart';
import 'package:iroru/src/services/remote_asset_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iroru/src/providers/auth_provider.dart'
    show AuthNotifier, AuthState, authProvider, kikoeruApiServiceProvider;
import 'package:iroru/src/models/user.dart';
import 'package:iroru/src/models/work.dart';
import 'package:iroru/src/models/sort_options.dart';
import 'package:iroru/src/models/search_type.dart';
import 'package:iroru/src/screens/blocked_items_screen.dart';
import 'package:iroru/src/models/history_record.dart';
import 'package:iroru/src/models/search_query.dart';
import 'package:iroru/src/providers/my_tabs_display_provider.dart';
import 'package:iroru/src/providers/settings_provider.dart';
import 'package:iroru/src/screens/main_screen.dart';
import 'package:iroru/src/screens/llm_settings_screen.dart';
import 'package:iroru/src/screens/preferences_screen.dart';
import 'package:iroru/src/screens/works_screen.dart';
import 'package:iroru/src/screens/work_detail_screen.dart';
import 'package:iroru/src/screens/history_screen.dart';
import 'package:iroru/src/screens/playlists_screen.dart';
import 'package:iroru/src/screens/local_downloads_screen.dart';
import 'package:iroru/src/screens/subtitle_library_screen.dart';
import 'package:iroru/src/widgets/global_audio_player_wrapper.dart';
import 'package:iroru/src/widgets/app_navigation_scope.dart';
import 'package:iroru/src/widgets/app_navigation_shell.dart';
import 'package:iroru/src/widgets/async_state_view.dart';
import 'package:iroru/src/widgets/library_page_scaffold.dart';
import 'package:iroru/src/widgets/responsive_dialog.dart';
import 'package:iroru/src/widgets/app_bottom_dock.dart';
import 'package:iroru/src/widgets/app_bottom_dock_transition.dart';
import 'package:iroru/src/widgets/file_explorer_widget.dart';
import 'package:iroru/src/widgets/mini_player.dart';
import 'package:iroru/src/widgets/player/player_route.dart';
import 'package:iroru/src/widgets/player/playlist_dialog.dart';
import 'package:iroru/src/widgets/volume_control.dart';
import 'package:iroru/src/models/audio_track.dart';
import 'package:iroru/src/providers/artwork_theme_provider.dart';
import 'package:iroru/src/models/audio_source.dart' as audio_source;
import 'package:iroru/src/providers/audio_source_provider.dart';
import 'package:iroru/src/providers/lyric_provider.dart';
import 'package:iroru/src/services/audio_player_service.dart';
import 'package:just_audio/just_audio.dart';
import 'package:iroru/src/utils/theme.dart';
import 'package:iroru/src/utils/l10n_extensions.dart';
import 'package:iroru/src/widgets/pagination_bar.dart';
import 'package:iroru/src/utils/snackbar_util.dart';
import 'package:iroru/src/widgets/settings_section.dart';
import 'package:iroru/src/widgets/works_grid_view.dart';

import 'helpers/fake_local_favorites_database.dart';

class _Reviews extends MyReviewsNotifier {
  _Reviews(Ref ref) : super(KikoeruApiService(), ref);

  void populate() {
    final works = List.generate(
      40,
      (i) => Work(id: 200 + i, title: 'Marked $i'),
    );
    state = state.copyWith(
      works: works,
      rawWorks: works,
      totalCount: 40,
      hasMore: false,
    );
  }

  @override
  Future<void> load({
    bool refresh = false,
    int? targetPage,
    bool append = false,
    bool supersede = false,
  }) async {}
}

class _History extends HistoryNotifier {
  _History(super.ref);

  void populate() {
    state = HistoryState(
      records: List.generate(
        40,
        (i) => HistoryRecord(
          work: Work(id: 100 + i, title: 'History $i'),
          lastPlayedTime: DateTime(2026),
        ),
      ),
      totalCount: 40,
      pageSize: 40,
      hasMore: false,
    );
  }

  @override
  Future<void> load({
    bool refresh = false,
    bool force = false,
    int? targetPage,
  }) async {}
}

class _Works extends WorksNotifier {
  int loadWorksCalls = 0;

  _Works(Ref ref) : super(KikoeruApiService(), ref) {
    state = WorksState(
      modeStates: {
        for (final mode in DisplayMode.values)
          mode: WorksModeSnapshot(
            works: List.generate(30, (i) => Work(id: i + 1, title: 'Work $i')),
            hasMore: false,
          ),
      },
    );
  }

  void requireVerification({bool clearWorks = false}) {
    state = state.copyWith(
      modeStates: {
        ...state.modeStates,
        state.displayMode: state.modeStates[state.displayMode]!.copyWith(
          works: clearWorks ? const [] : null,
          rawWorks: clearWorks ? const [] : null,
          error: '[jp-asmr-verification-required]',
        ),
      },
    );
  }

  void fail() {
    state = state.copyWith(
      modeStates: {
        ...state.modeStates,
        state.displayMode: state.modeStates[state.displayMode]!.copyWith(
          error: 'network failed',
        ),
      },
    );
  }

  void useDistinctModeTitles() {
    final modeStates = Map<DisplayMode, WorksModeSnapshot>.from(
      state.modeStates,
    );
    for (final mode in DisplayMode.values) {
      final works = List.generate(
        30,
        (i) => Work(id: i + 1, title: '${mode.name} $i'),
      );
      modeStates[mode] = modeStates[mode]!.copyWith(
        works: works,
        rawWorks: works,
      );
    }
    state = state.copyWith(modeStates: modeStates);
  }

  @override
  Future<void> loadWorks({
    bool refresh = false,
    int? targetPage,
    bool append = false,
    bool supersede = false,
  }) async {
    loadWorksCalls++;
  }
}

class _SubtitleLibrary extends SubtitleLibraryNotifier {}

class _FailFirstFavoriteSave extends FakeLocalFavoritesDatabase {
  var _first = true;

  @override
  Future<void> save(LocalFavoriteType type, LocalMediaItem item) async {
    if (_first) {
      _first = false;
      throw const FileSystemException('Cannot write favorites');
    }
    await super.save(type, item);
  }
}

class _EmptyPlaylistsApi extends KikoeruApiService {
  @override
  Future<Map<String, dynamic>> getUserPlaylists({
    int page = 1,
    int pageSize = 20,
    String filterBy = 'all',
    dynamic cancelToken,
  }) async => {'playlists': <dynamic>[]};
}

class _PendingDetailsApi extends KikoeruApiService {
  final metadata = Completer<Map<String, dynamic>>();
  int metadataRequests = 0;
  @override
  Future<Map<String, dynamic>> getWork(
    int id, {
    bool forceRefresh = false,
    dynamic cancelToken,
  }) {
    metadataRequests++;
    return metadata.future;
  }

  @override
  Future<List<dynamic>> getWorkTracks(
    int id, {
    bool forceRefresh = false,
  }) async => [];

  @override
  Future<Map<String, dynamic>> getWorksByTag({
    required int tagId,
    int page = 1,
    int pageSize = 40,
    String? order,
    String? sort,
    int? subtitle,
    int? seed,
    dynamic cancelToken,
  }) async => {'works': <dynamic>[]};
}

class _SourceDetailsApi extends _PendingDetailsApi {
  final searches = <(audio_source.AudioSource, String)>[];
  final results = <Map<String, dynamic>>[];
  bool failSearch = false;

  @override
  Future<Map<String, dynamic>> searchWorks({
    required String keyword,
    int page = 1,
    int pageSize = 40,
    audio_source.AudioSource source = audio_source.AudioSource.asmrOne,
    List<SearchCondition> conditions = const [],
    String? order,
    String? sort,
    int? subtitle,
    int? seed,
    bool includeTranslationWorks = true,
    AgeRating ageRating = AgeRating.all,
    dynamic cancelToken,
  }) async {
    searches.add((source, keyword));
    if (failSearch) throw const SocketException('Offline');
    return {'works': results};
  }

  @override
  Future<Map<String, dynamic>> getWork(
    int id, {
    bool forceRefresh = false,
    dynamic cancelToken,
  }) async => {'id': id, 'title': 'Details $id'};
}

Future<void> _changeWorkSource(WidgetTester tester, String label) async {
  final s = S.of(tester.element(find.byType(WorkDetailScreen)));
  final menu = find.byTooltip(s.switchWorkSource);
  await tester.ensureVisible(menu);
  await tester.pumpAndSettle();
  await tester.tap(menu);
  await tester.pumpAndSettle();
  await tester.tap(
    find.widgetWithText(CheckedPopupMenuItem<audio_source.AudioSource>, label),
  );
  await tester.pumpAndSettle();
}

class _PendingCoverLease extends Fake implements RemoteAssetLease {
  final completed = Completer<File>();
  @override
  Future<File> get file => completed.future;
  @override
  Future<void> release() async {}
}

class _PendingCoverCache extends Fake implements RemoteAssetImageCacheManager {
  @override
  RemoteAssetLease acquireFile(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool speculative = false,
    bool forceRevalidate = false,
  }) => _PendingCoverLease();
}

class _ImmediateArtworkSeedLoader implements ArtworkSeedLoader {
  @override
  Future<Color> load(ArtworkSeedRequest request) async => Colors.blue;
}

class _PendingSubtitleFolderPicker extends FilePicker {
  final result = Completer<String?>();
  int calls = 0;

  @override
  Future<String?> getDirectoryPath({
    String? dialogTitle,
    bool lockParentWindow = false,
    String? initialDirectory,
  }) {
    calls++;
    return result.future;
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

class _EmptyVideoDownloads extends VideoDownloads {
  _EmptyVideoDownloads({required super.client, required super.library});

  @override
  Future<void> initialize() async {}
}

Future<void> _pumpAudioScreen(
  WidgetTester tester,
  ValueNotifier<bool> reduced, {
  Widget screen = const AudioScreen(),
  bool settle = true,
  AudioTrack? track,
  Stream<AudioTrack?>? currentTrackStream,
  ThemeData? theme,
  VoidCallback? onHistoryCreated,
  GlobalKey? sceneKey,
  KikoeruApiService? detailApi,
  PlayerWorkDetailsData? playerWorkDetails,
  ArtworkSeedLoader? artworkSeedLoader,
  LocalFavoritesDatabase? favorites,
}) async {
  final navigationController = screen is MainScreen
      ? AppNavigationController()
      : null;
  if (navigationController != null) {
    addTearDown(navigationController.dispose);
  }
  final app = ProviderScope(
    overrides: [
      if (favorites != null)
        localFavoritesDatabaseProvider.overrideWithValue(favorites),
      if (detailApi != null)
        kikoeruApiServiceProvider.overrideWithValue(detailApi),
      if (detailApi != null)
        workDetailCoverCacheProvider.overrideWithValue(_PendingCoverCache()),
      if (playerWorkDetails != null)
        playerWorkDetailsProvider.overrideWith(
          (ref) async => playerWorkDetails,
        ),
      if (artworkSeedLoader != null)
        artworkSeedLoaderProvider.overrideWithValue(artworkSeedLoader),
      authProvider.overrideWith(
        (ref) => _AuthenticatedAudio(
          host: detailApi == null ? 'https://api.asmr-200.com' : '',
        ),
      ),
      myReviewsProvider.overrideWith((ref) => _Reviews(ref)),
      worksProvider.overrideWith((ref) => _Works(ref)),
      subtitleLibraryProvider.overrideWith((ref) => _SubtitleLibrary()),
      historyProvider.overrideWith((ref) {
        onHistoryCreated?.call();
        return _History(ref);
      }),
      downloadSummaryProvider.overrideWith(
        (ref) => Stream.value(const DownloadTaskSummary.empty()),
      ),
      downloadTaskIdsProvider.overrideWith((ref) => Stream.value(<String>[])),
      videoDownloadsProvider.overrideWith(
        (ref) => _EmptyVideoDownloads(
          client: ref.read(videoClientProvider),
          library: ref.read(videoLibraryProvider),
        ),
      ),
      currentTrackProvider.overrideWith(
        (ref) => currentTrackStream ?? Stream.value(track),
      ),
      if (track != null) ...[
        isTrackLoadingProvider.overrideWith((ref) => Stream.value(false)),
        positionProvider.overrideWith((ref) => Stream.value(Duration.zero)),
        durationProvider.overrideWith(
          (ref) => Stream.value(const Duration(minutes: 4)),
        ),
        playerStateProvider.overrideWith(
          (ref) => Stream.value(PlayerState(false, ProcessingState.ready)),
        ),
        queueProvider.overrideWith((ref) => Stream.value([track])),
        manualSkipAvailabilityProvider.overrideWith(
          (ref) => Stream.value(ManualSkipAvailability.unavailable),
        ),
        lyricAutoLoaderProvider.overrideWith((ref) {}),
      ],
    ],
    child: MaterialApp(
      theme: theme,
      localizationsDelegates: S.localizationsDelegates,
      supportedLocales: S.supportedLocales,
      navigatorObservers: [
        if (navigationController != null) navigationController,
      ],
      builder: navigationController == null
          ? null
          : (context, navigator) => AppNavigationShell(
              controller: navigationController,
              child: navigator!,
            ),
      home: ValueListenableBuilder<bool>(
        valueListenable: reduced,
        child: screen,
        builder: (context, value, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: value),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pumpWidget(
    sceneKey == null ? app : RepaintBoundary(key: sceneKey, child: app),
  );
  if (settle) await tester.pumpAndSettle();
}

void _pushGlobalAudioDetail(BuildContext context, String label) {
  unawaited(
    pushWorkDetailRoute(
      context,
      builder: (_) => GlobalAudioPlayerWrapper(
        child: Scaffold(body: Center(child: Text(label))),
      ),
    ),
  );
}

Future<void> _commitAndroidBackGesture(WidgetTester tester) async {
  Future<void> sendBackGesture(MethodCall call) =>
      tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'flutter/backgesture',
        const StandardMethodCodec().encodeMethodCall(call),
        (_) {},
      );

  await sendBackGesture(
    const MethodCall('startBackGesture', <String, dynamic>{
      'touchOffset': <double>[5, 300],
      'progress': 0.0,
      'swipeEdge': 0,
    }),
  );
  await tester.pump();
  await sendBackGesture(const MethodCall('commitBackGesture'));
  await tester.pumpAndSettle();
}

PageController _pages(WidgetTester tester) => tester
    .widget<PageView>(find.byKey(const ValueKey('audio-tab-pages')))
    .controller!;

LibraryPageScaffold _library(WidgetTester tester) => tester.widget(
  find.descendant(
    of: find.byType(AudioScreen),
    matching: find.byType(LibraryPageScaffold),
  ),
);

String _pageLabel(S s, String page) => switch (page) {
  'onlineMarks' => s.libraryMarks,
  'history' => s.libraryHistory,
  'localFavorites' => s.localFavorites,
  'playlists' => s.libraryFavorites,
  'downloads' => s.libraryDownloads,
  'subtitleLibrary' => s.librarySubtitles,
  'popular' => s.displayModePopular,
  'recommended' => s.displayModeRecommended,
  _ => s.navHome,
};

LibraryDrawerSection _section(WidgetTester tester, String title) =>
    _library(tester).drawerChildren
        .whereType<LibraryDrawerSection>()
        .firstWhere((section) => section.title == title);

String _audioPageSection(S s, String page) => switch (page) {
  'onlineMarks' || 'playlists' => s.libraryAccount,
  'popular' || 'recommended' || 'home' => s.libraryContent,
  _ => s.libraryLocal,
};

List<LibraryDrawerSection> _audioPageSections(WidgetTester tester) {
  final s = S.of(tester.element(find.byType(AudioScreen)));
  return _library(tester).drawerChildren
      .whereType<LibraryDrawerSection>()
      .where(
        (section) =>
            section.title == s.libraryAccount ||
            section.title == s.libraryContent ||
            section.title == s.libraryLocal,
      )
      .toList();
}

List<LibraryDrawerTile> _audioPageTiles(WidgetTester tester) {
  final s = S.of(tester.element(find.byType(AudioScreen)));
  return _audioPageSections(tester)
      .expand((section) => section.children.whereType<LibraryDrawerTile>())
      .where(
        (tile) => tile.title != s.accountManagement && tile.title != s.login,
      )
      .toList();
}

LibraryDrawerTile _audioPageTile(WidgetTester tester, String page) {
  final s = S.of(tester.element(find.byType(AudioScreen)));
  return _section(tester, _audioPageSection(s, page)).children
      .whereType<LibraryDrawerTile>()
      .singleWhere((tile) => tile.title == _pageLabel(s, page));
}

void _requestAudioPage(WidgetTester tester, String page) {
  final s = S.of(tester.element(find.byType(AudioScreen)));
  final section = _section(tester, _audioPageSection(s, page));
  final tiles = section.children.whereType<LibraryDrawerTile>();
  final tile = tiles.firstWhere((tile) => tile.title == _pageLabel(s, page));
  tile.onTap!();
}

void _requestAudioSource(WidgetTester tester, audio_source.AudioSource source) {
  final s = S.of(tester.element(find.byType(AudioScreen)));
  final section = _section(tester, s.librarySources);
  final tile = section.children.whereType<LibraryDrawerTile>().firstWhere(
    (tile) => tile.title == source.label,
  );
  tile.onTap!();
}

FractionalTranslation _outgoingAudioTransition(WidgetTester tester) =>
    tester.widget<FractionalTranslation>(
      find
          .ancestor(
            of: find.byType(RawImage),
            matching: find.byType(FractionalTranslation),
          )
          .first,
    );

ScrollController _worksScroll(WidgetTester tester) => tester
    .widget<CustomScrollView>(
      find.descendant(
        of: find.byType(WorksScreen),
        matching: find.byType(CustomScrollView),
      ),
    )
    .controller!;

LibraryDrawerTile _browseTile(WidgetTester tester, String title) {
  final s = S.of(tester.element(find.byType(AudioScreen)));
  final pageOptions = _audioPageTiles(
    tester,
  ).expand((page) => page.children.whereType<LibraryDrawerTile>());
  final browseOptions = _section(
    tester,
    s.libraryBrowseOptions,
  ).children.whereType<LibraryDrawerTile>();
  return [
    ...pageOptions,
    ...browseOptions,
  ].firstWhere((tile) => tile.title == title);
}

void _advancedSearch(WidgetTester tester) => _library(tester).onSearch!();

class _AuthenticatedAudio extends AuthNotifier {
  _AuthenticatedAudio({String host = 'https://api.asmr-200.com'})
    : super(KikoeruApiService()) {
    state = AuthState(
      currentUser: const User(name: 'listener'),
      host: host,
      isLoggedIn: true,
    );
  }
  int retryCalls = 0;
  Completer<bool>? retryResult;

  void browseAnonymously(String host) => state = AuthState(host: host);

  void setOffline(bool offline) {
    state = state.copyWith(
      isLoggedIn: !offline,
      error: offline ? 'offline' : null,
    );
  }

  @override
  Future<void> retryConnection() async {
    retryCalls++;
    final result = retryResult;
    if (result != null) {
      setOffline(false);
      setOffline(!await result.future);
    }
  }

  @override
  Future<void> enterAnonymous({String? host}) async {}
}

void main() {
  setUp(() async {
    CachedNetworkImageProvider.defaultCacheManager = _NoImageCache();
    SharedPreferences.setMockInitialValues({
      AudioLayoutNotifier.preferenceKey: LayoutType.list.name,
      'my_tabs_show_playlists': false,
      'my_tabs_show_subtitle_library': false,
    });
    await StorageService.initCritical(
      preferences: await SharedPreferences.getInstance(),
    );
  });

  for (final size in [const Size(390, 844), const Size(1280, 720)]) {
    testWidgets(
      'offline audio shows retry and settings in the content ($size)',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final reduced = ValueNotifier(true);
        addTearDown(reduced.dispose);
        await _pumpAudioScreen(
          tester,
          reduced,
          screen: const MainScreen(),
          theme: AppTheme.lightTheme(null),
        );
        final context = tester.element(find.byType(AudioScreen));
        final auth =
            ProviderScope.containerOf(context).read(authProvider.notifier)
                as _AuthenticatedAudio;
        final navigation = AppNavigationScope.of(context);
        final s = S.of(context);
        final header = find.byKey(const ValueKey('library-menu-button'));
        final initialTop = tester.getTopLeft(header).dy;
        auth.setOffline(true);
        await tester.pumpAndSettle();
        final message = find.text(s.offlineModeMessage);
        expect(message, findsOneWidget);
        expect(
          find.ancestor(of: message, matching: find.byType(TopNoticeCard)),
          findsNothing,
        );
        expect(tester.getTopLeft(header).dy, initialTop);

        final settings = find.widgetWithText(TextButton, s.audioSettings);
        expect(settings.hitTestable(), findsOneWidget);
        await tester.tap(settings);
        await tester.pumpAndSettle();
        expect(find.byType(SettingsScreen), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();

        _requestAudioPage(tester, 'downloads');
        await tester.pumpAndSettle();
        expect(find.text(s.offlineModeMessage), findsNothing);
        expect(find.byType(FloatingActionButton), findsOneWidget);
        await tester.tap(find.byType(FloatingActionButton));
        expect(navigation.tabNavigator(appAudioTabIndex)!.canPop(), isTrue);
        navigation.tabNavigator(appAudioTabIndex)!.pop();
        await tester.pumpAndSettle();

        _requestAudioPage(tester, 'home');
        await tester.pumpAndSettle();
        final retry = find.widgetWithText(FilledButton, s.retry);
        expect(retry.hitTestable(), findsOneWidget);
        await tester.tap(retry);
        await tester.pumpAndSettle();
        await tester.tap(retry);
        await tester.pumpAndSettle();
        expect(auth.retryCalls, 2);
        expect(retry.hitTestable(), findsOneWidget);

        final failure = Completer<bool>();
        auth.retryResult = failure;
        await tester.tap(retry);
        await tester.pump();
        expect(find.text(s.offlineModeMessage), findsOneWidget);
        expect(tester.widget<FilledButton>(retry).onPressed, isNull);
        await tester.tap(retry);
        expect(auth.retryCalls, 3);
        failure.complete(false);
        await tester.pumpAndSettle();
        expect(tester.widget<FilledButton>(retry).onPressed, isNotNull);

        final success = Completer<bool>();
        auth.retryResult = success;
        await tester.tap(retry);
        await tester.pump();
        expect(auth.retryCalls, 4);
        success.complete(true);
        await tester.pumpAndSettle();
        expect(find.text(s.offlineModeMessage), findsNothing);
        expect(tester.getTopLeft(header).dy, initialTop);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('offline connection view follows the ASMR.ONE source only', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      AudioSourceNotifier.preferenceKey,
      audio_source.AudioSource.jpAsmr.name,
    );
    final reduced = ValueNotifier(true);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced);
    final context = tester.element(find.byType(AudioScreen));
    final auth =
        ProviderScope.containerOf(context).read(authProvider.notifier)
            as _AuthenticatedAudio;
    final message = S.of(context).offlineModeMessage;

    auth.setOffline(true);
    await tester.pumpAndSettle();
    expect(find.text(message), findsNothing);

    _requestAudioSource(tester, audio_source.AudioSource.asmrOne);
    await tester.pumpAndSettle();
    expect(find.text(message), findsOneWidget);

    _requestAudioSource(tester, audio_source.AudioSource.jpAsmr);
    await tester.pumpAndSettle();
    expect(find.text(message), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('source load failures use the top notice for every source', (
    tester,
  ) async {
    for (final source in audio_source.AudioSource.values) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(AudioSourceNotifier.preferenceKey, source.name);
      final reduced = ValueNotifier(true);
      addTearDown(reduced.dispose);
      await _pumpAudioScreen(tester, reduced);
      final context = tester.element(find.byType(AudioScreen));
      final container = ProviderScope.containerOf(context);
      final s = S.of(context);

      (container.read(worksProvider.notifier) as _Works).fail();
      await tester.pumpAndSettle();

      final notice = find.ancestor(
        of: find.text(s.loadFailed),
        matching: find.byType(TopNoticeCard),
      );
      expect(notice, findsOneWidget);
      expect(container.read(audioSourceProvider), source);
      expect(
        tester.getRect(notice).top,
        greaterThanOrEqualTo(
          tester
              .getRect(find.byKey(const ValueKey('library-page-header')))
              .bottom,
        ),
      );

      await tester.pumpWidget(const SizedBox.shrink());
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('offline audio keeps page geometry through player and popups', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final reduced = ValueNotifier(false);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(
      tester,
      reduced,
      screen: const MainScreen(),
      theme: AppTheme.lightTheme(null),
      track: const AudioTrack(
        id: 'offline-player-track',
        title: 'Offline audio',
        url: 'https://example.invalid/audio.mp3',
      ),
    );
    final context = tester.element(find.byType(AudioScreen));
    final navigation = AppNavigationScope.of(context);
    final auth =
        ProviderScope.containerOf(context).read(authProvider.notifier)
            as _AuthenticatedAudio;
    final message = S.of(context).offlineModeMessage;
    auth.setOffline(true);
    await tester.pumpAndSettle();
    final pages = find.byKey(
      const ValueKey('audio-tab-pages'),
      skipOffstage: false,
    );
    final viewport = tester.getRect(pages);
    unawaited(
      navigation.navigator!.push<void>(
        AudioPlayerPageRoute<void>(
          builder: (_) => const Scaffold(
            body: SizedBox.expand(key: ValueKey('offline-player-viewport')),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.getRect(pages), viewport);
    expect(find.text(message).hitTestable(), findsNothing);
    expect(
      tester.getSize(find.byKey(const ValueKey('offline-player-viewport'))),
      const Size(1280, 720),
    );
    await tester.pumpAndSettle();
    navigation.navigator!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.getRect(pages), viewport);
    await tester.pumpAndSettle();
    expect(tester.getRect(pages), viewport);
    expect(find.text(message).hitTestable(), findsOneWidget);

    unawaited(
      showResponsiveBottomSheet<void>(
        context: context,
        builder: (sheetContext) => BottomSheetMenu(
          children: [
            ListTile(
              title: const Text('Offline sheet action'),
              onTap: () => Navigator.of(sheetContext).pop(),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(message).hitTestable(), findsNothing);
    await tester.tap(find.text('Offline sheet action'));
    await tester.pumpAndSettle();
    expect(find.text(message).hitTestable(), findsOneWidget);
    expect(tester.getRect(pages), viewport);

    unawaited(
      showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Close offline dialog'),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(message).hitTestable(), findsNothing);
    await tester.tap(find.text('Close offline dialog'));
    await tester.pumpAndSettle();
    expect(find.text(message).hitTestable(), findsOneWidget);
    expect(tester.getRect(pages), viewport);

    addTearDown(SnackBarUtil.clearAll);
    SnackBarUtil.showInfo(context, 'Global offline notification');
    await tester.pumpAndSettle();
    expect(find.text('Global offline notification'), findsOneWidget);
    expect(find.text(message).hitTestable(), findsOneWidget);
    SnackBarUtil.clearAll();
    await tester.pumpAndSettle();
    expect(find.text('Global offline notification'), findsNothing);
    expect(find.text(message).hitTestable(), findsOneWidget);
    auth.setOffline(false);
    await tester.pumpAndSettle();
    expect(find.text(message), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('queue history is nested under history and opens without audio', (
    tester,
  ) async {
    final reduced = ValueNotifier(true);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced);
    _requestAudioPage(tester, 'history');
    await tester.pumpAndSettle();

    const entryKey = ValueKey('audio-queue-history-entry');
    final historyEntry = _audioPageTile(tester, 'history').children
        .whereType<LibraryDrawerTile>()
        .singleWhere((tile) => tile.key == entryKey);
    final s = S.of(tester.element(find.byType(AudioScreen)));
    expect(
      _section(tester, s.libraryLocal).children
          .whereType<LibraryDrawerTile>()
          .where((tile) => tile.key == entryKey),
      isEmpty,
    );

    historyEntry.onTap!();
    await tester.pumpAndSettle();

    expect(find.byType(AudioPlayerScreen), findsOneWidget);
    expect(find.byType(PlayerQueueBrowser), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(AudioPlayerScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('audio account entry is available in the account section', (
    tester,
  ) async {
    final reduced = ValueNotifier(true);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced);

    final s = S.of(tester.element(find.byType(AudioScreen)));
    final account = _section(tester, s.libraryAccount).children
        .whereType<LibraryDrawerTile>()
        .singleWhere((tile) => tile.title == s.accountManagement);
    expect(account.onTap, isNotNull);
  });

  testWidgets('JP errors use the common retry view', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      AudioSourceNotifier.preferenceKey,
      audio_source.AudioSource.jpAsmr.name,
    );
    final reduced = ValueNotifier(true);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced);
    final screen = find.byType(AudioScreen);
    final container = ProviderScope.containerOf(tester.element(screen));
    final s = S.of(tester.element(screen));
    expect(container.read(worksProvider).works, isNotEmpty);

    (container.read(worksProvider.notifier) as _Works).requireVerification(
      clearWorks: true,
    );
    await tester.pumpAndSettle();

    expect(container.read(worksProvider).works, isEmpty);
    final retryView = find.ancestor(
      of: find.textContaining('[jp-asmr-verification-required]'),
      matching: find.byType(AsyncStateView),
    );
    expect(retryView, findsOneWidget);
    expect(
      find.descendant(of: retryView, matching: find.text(s.loadFailed)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: retryView, matching: find.text(s.retry)),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('audio home remains visible after rotating the main screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final reduced = ValueNotifier(false);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced, screen: const MainScreen());
    final audioState = tester.state(find.byType(AudioScreen));
    final worksState = tester.state(find.byType(WorksScreen));
    for (final size in [const Size(844, 390), const Size(390, 844)]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      expect(find.byType(WorksScreen), findsOneWidget);
      expect(find.text('Work 0'), findsOneWidget);
      expect(tester.state(find.byType(AudioScreen)), same(audioState));
      expect(tester.state(find.byType(WorksScreen)), same(worksState));
      expect(tester.takeException(), isNull);
    }
    tester
        .widget<NavigationBar>(find.byType(NavigationBar))
        .onDestinationSelected!(3);
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(844, 390);
    await tester.pumpAndSettle();
    expect(
      tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex,
      3,
    );
    final pages = tester
        .widget<PageView>(find.byKey(const ValueKey('main-tab-pages')))
        .controller!;
    expect(pages.page, 3);
    expect(pages.positions.length, 1);
    expect(find.byType(SettingsSectionList), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'source switch hides JP-unsupported tabs and restores ASMR tabs',
    (tester) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        AudioSourceNotifier.preferenceKey,
        audio_source.AudioSource.jpAsmr.name,
      );
      await prefs.setBool('my_tabs_show_online_marks', true);
      await prefs.setBool('my_tabs_show_playlists', true);
      await prefs.setBool('my_tabs_show_subtitle_library', false);
      final reduced = ValueNotifier(true);
      addTearDown(reduced.dispose);

      await _pumpAudioScreen(tester, reduced);

      final s = S.of(tester.element(find.byType(AudioScreen)));
      List<String> pageTitles() =>
          _audioPageTiles(tester).map((tile) => tile.title).toList();
      expect(pageTitles(), [
        s.navHome,
        s.libraryHistory,
        s.libraryDownloads,
        s.localFavorites,
      ]);
      expect(
        _library(tester).drawerChildren.whereType<LibraryDrawerSection>().any(
          (section) => section.title == s.libraryAccount,
        ),
        isFalse,
      );
      expect(find.byType(TabBar), findsNothing);
      await tester.tap(find.byKey(const ValueKey('library-menu-button')));
      await tester.pumpAndSettle();
      final one = find.text(audio_source.AudioSource.asmrOne.label);
      final jp = find.text(audio_source.AudioSource.jpAsmr.label);
      expect(tester.getTopLeft(one).dy, lessThan(tester.getTopLeft(jp).dy));
      await tester.tap(one);
      await tester.pumpAndSettle();
      expect(pageTitles(), [
        s.libraryMarks,
        s.libraryFavorites,
        s.navHome,
        s.displayModePopular,
        s.displayModeRecommended,
        s.libraryHistory,
        s.libraryDownloads,
        s.localFavorites,
      ]);
      expect(_library(tester).title, s.navHome);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('audio local favorites open details and reflect removal', (
    tester,
  ) async {
    final favorites = FakeLocalFavoritesDatabase();
    const work = Work(id: -42, title: 'Saved audio');
    await favorites.save(
      LocalFavoriteType.audio,
      LocalMediaItem(id: '-42', details: work.toJson()),
    );
    final api = _PendingDetailsApi();
    final reduced = ValueNotifier(true);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(
      tester,
      reduced,
      detailApi: api,
      favorites: favorites,
    );
    final s = S.of(tester.element(find.byType(AudioScreen)));
    _requestAudioPage(tester, 'localFavorites');
    await tester.pumpAndSettle();
    expect(_library(tester).title, s.localFavorites);
    expect(find.text(work.title), findsOneWidget);
    expect(find.text(work.sourceLabel), findsOneWidget);
    await tester.tap(find.text(work.title));
    await tester.pumpAndSettle();
    expect(
      tester.widget<WorkDetailScreen>(find.byType(WorkDetailScreen)).work.id,
      work.id,
    );
    await tester.tap(find.byTooltip(s.removeLocalFavorite));
    await tester.pumpAndSettle();
    expect(find.byTooltip(s.addLocalFavorite), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text(s.noLocalFavorites), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('library-page-search')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SearchScreen>(find.byType(SearchScreen)).scope,
      SearchScope.localFavorites,
    );
  });

  testWidgets(
    'anonymous audio favorites keep metadata and survive a failed save',
    (tester) async {
      final favorites = _FailFirstFavoriteSave();
      final api = _PendingDetailsApi()
        ..metadata.complete({
          'id': 42,
          'title': 'Fetched title',
          'progress': 'listening',
          'userRating': 4,
          'tags': [
            {'id': 12, 'name': 'Rain', 'myVote': 1},
          ],
        });
      final reduced = ValueNotifier(true);
      addTearDown(reduced.dispose);
      await _pumpAudioScreen(
        tester,
        reduced,
        detailApi: api,
        favorites: favorites,
        screen: const WorkDetailScreen(
          work: Work(id: 42, title: 'Original title'),
        ),
      );
      final context = tester.element(find.byType(WorkDetailScreen));
      final s = S.of(context);
      final container = ProviderScope.containerOf(context);
      final auth = container.read(authProvider.notifier) as _AuthenticatedAudio;
      auth.browseAnonymously('https://api.asmr.one');
      await tester.pumpAndSettle();
      expect(container.read(authProvider).isAnonymous, isTrue);
      await tester.tap(find.byTooltip(s.addLocalFavorite));
      await tester.pumpAndSettle();
      expect(find.text(s.localFavoriteSaveFailed), findsOneWidget);
      expect(find.byTooltip(s.addLocalFavorite), findsOneWidget);
      expect(await favorites.list(LocalFavoriteType.audio), isEmpty);
      await tester.tap(find.byTooltip(s.addLocalFavorite));
      await tester.pumpAndSettle();
      expect(find.byTooltip(s.removeLocalFavorite), findsOneWidget);
      final item = (await favorites.list(LocalFavoriteType.audio)).single;
      final saved = Work.fromJson(item.details);
      expect(saved.title, 'Fetched title');
      expect(saved.tags!.single.name, 'Rain');
      expect(saved.tags!.single.myVote, isNull);
      expect(saved.progress, isNull);
      expect(saved.userRating, isNull);
      expect(item.details['offline'], isFalse);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    },
  );

  testWidgets('all audio sources and servers share the same local favorites', (
    tester,
  ) async {
    final db = FakeLocalFavoritesDatabase();
    const audio = LocalFavoriteType.audio;
    for (final (key, id, title) in [
      ('42', 42, 'Official'),
      ('-42', -42, 'Japanese'),
      ('84', 84, 'Custom'),
    ]) {
      await db.save(
        audio,
        LocalMediaItem(id: key, details: {'id': id, 'title': title}),
      );
    }
    final reduced = ValueNotifier(true);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced, favorites: db);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AudioScreen)),
    );
    final auth = container.read(authProvider.notifier) as _AuthenticatedAudio;
    _requestAudioPage(tester, 'localFavorites');
    await tester.pumpAndSettle();
    expect(find.text('Official'), findsOneWidget);
    expect(find.text('Custom'), findsOneWidget);
    auth.browseAnonymously('https://CUSTOM.example/audio/');
    await tester.pumpAndSettle();
    expect(find.text('Custom'), findsOneWidget);
    expect(find.text('Japanese'), findsOneWidget);
    expect(find.text('Official'), findsOneWidget);
    auth.browseAnonymously('https://api.asmr.one');
    await tester.pumpAndSettle();
    expect(find.text('Official'), findsOneWidget);
    expect(find.text('Custom'), findsOneWidget);
  });

  testWidgets(
    'a shared favorite prefers ASMR.ONE and switches back to the saved JP post',
    (tester) async {
      final favorites = FakeLocalFavoritesDatabase();
      const saved = Work(
        id: -150867,
        title: 'JP title',
        sourceId: 'RJ01707048',
      );
      await favorites.save(
        LocalFavoriteType.audio,
        LocalMediaItem(id: saved.localFavoriteId, details: saved.toJson()),
      );
      final api = _SourceDetailsApi()
        ..results.addAll([
          {'id': 150867, 'title': 'Unrelated post number'},
          {'id': 99, 'title': 'Wrong prefix', 'source_id': 'BJ01707048'},
          {'id': 1707048, 'title': 'Exact release'},
        ]);
      final reduced = ValueNotifier(true);
      addTearDown(reduced.dispose);
      await _pumpAudioScreen(
        tester,
        reduced,
        detailApi: api,
        favorites: favorites,
      );
      final s = S.of(tester.element(find.byType(AudioScreen)));
      _requestAudioPage(tester, 'localFavorites');
      await tester.pumpAndSettle();
      expect(api.searches, isEmpty);
      await tester.tap(find.text(saved.title));
      await tester.pumpAndSettle();
      Work shown() =>
          tester.widget<WorkDetailScreen>(find.byType(WorkDetailScreen)).work;
      expect(shown().id, 1707048);
      expect(api.searches, [(audio_source.AudioSource.asmrOne, 'RJ01707048')]);
      expect(find.byTooltip(s.removeLocalFavorite), findsOneWidget);
      await _changeWorkSource(tester, 'JP-ASMR');
      expect(shown().id, saved.id);
      expect(find.byTooltip(s.removeLocalFavorite), findsOneWidget);
      await _changeWorkSource(tester, 'ASMR.ONE');
      expect(shown().id, 1707048);
      expect(api.searches, hasLength(1));
      await tester.tap(find.byTooltip(s.removeLocalFavorite));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text(s.noLocalFavorites), findsOneWidget);
    },
  );

  testWidgets(
    'unknown release stays on the original source when lookup fails',
    (tester) async {
      final favorites = FakeLocalFavoritesDatabase();
      const saved = Work(id: -50, title: 'Saved JP', sourceId: 'VJ01003041');
      await favorites.save(
        LocalFavoriteType.audio,
        LocalMediaItem(id: saved.localFavoriteId, details: saved.toJson()),
      );
      final api = _SourceDetailsApi()..failSearch = true;
      final reduced = ValueNotifier(true);
      addTearDown(reduced.dispose);
      await _pumpAudioScreen(
        tester,
        reduced,
        detailApi: api,
        favorites: favorites,
      );
      final s = S.of(tester.element(find.byType(AudioScreen)));
      _requestAudioPage(tester, 'localFavorites');
      await tester.pumpAndSettle();
      await tester.tap(find.text(saved.title));
      await tester.pumpAndSettle();
      expect(
        tester.widget<WorkDetailScreen>(find.byType(WorkDetailScreen)).work.id,
        -50,
      );
      api.failSearch = false;
      api.results.add({'id': 1003041, 'title': 'Wrong prefix'});
      await _changeWorkSource(tester, 'ASMR.ONE');
      expect(find.text(s.workSourceNotFound('ASMR.ONE')), findsOneWidget);
      expect(find.byTooltip(s.removeLocalFavorite), findsOneWidget);
      expect(
        tester.widget<WorkDetailScreen>(find.byType(WorkDetailScreen)).work.id,
        -50,
      );
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'switching an ASMR.ONE release checks the JP code and shares its star',
    (tester) async {
      final db = FakeLocalFavoritesDatabase();
      final api = _SourceDetailsApi()
        ..results.addAll([
          {'id': -100000061, 'source_id': 'RJ01003041', 'title': 'Unrelated'},
          {'id': -111, 'source_id': 'VJ01003041', 'title': 'Matching page'},
        ]);
      const work = Work(
        id: 100000061,
        title: 'Video game',
        sourceId: 'VJ01003041',
      );
      await db.save(
        LocalFavoriteType.audio,
        LocalMediaItem(id: work.localFavoriteId, details: work.toJson()),
      );
      final reduced = ValueNotifier(true);
      addTearDown(reduced.dispose);
      await _pumpAudioScreen(tester, reduced, detailApi: api, favorites: db);
      final s = S.of(tester.element(find.byType(AudioScreen)));
      _requestAudioPage(tester, 'localFavorites');
      await tester.pumpAndSettle();
      await tester.tap(find.text(work.title));
      await tester.pumpAndSettle();
      expect(api.searches, isEmpty);
      await _changeWorkSource(tester, 'JP-ASMR');
      expect(api.searches, [(audio_source.AudioSource.jpAsmr, 'VJ01003041')]);
      expect(
        tester.widget<WorkDetailScreen>(find.byType(WorkDetailScreen)).work.id,
        -111,
      );
      expect(find.byTooltip(s.removeLocalFavorite), findsOneWidget);
      await tester.tap(find.byTooltip(s.removeLocalFavorite));
      await tester.pumpAndSettle();
      expect(await db.list(LocalFavoriteType.audio), isEmpty);
    },
  );

  testWidgets('JP sidebar exposes only the supported age restriction', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      AudioSourceNotifier.preferenceKey,
      audio_source.AudioSource.jpAsmr.name,
    );
    final reduced = ValueNotifier(true);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced);
    final s = S.of(tester.element(find.byType(AudioScreen)));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AudioScreen)),
    );
    final works = container.read(worksProvider.notifier) as _Works;
    final pageTitles = _audioPageTiles(
      tester,
    ).map((tile) => tile.title).toList();
    expect(pageTitles, isNot(contains(s.displayModePopular)));
    expect(pageTitles, isNot(contains(s.displayModeRecommended)));
    final homeOptions = _audioPageTile(
      tester,
      'home',
    ).children.whereType<LibraryDrawerTile>();
    expect(homeOptions.where((tile) => tile.title == s.sort), isEmpty);
    expect(
      homeOptions.where((tile) => tile.title == s.subtitleFilter),
      isEmpty,
    );
    final initialLoadCalls = works.loadWorksCalls;

    _browseTile(tester, s.ageRatingLabel).onTap!();
    await tester.pumpAndSettle();
    expect(find.text(s.ageRatingAll), findsOneWidget);
    expect(find.text(s.ageRatingGeneral), findsOneWidget);
    expect(find.text(s.ageRatingR15), findsNothing);
    expect(find.text(s.ageRatingAdult), findsNothing);
    await tester.tap(find.text(s.ageRatingGeneral));
    await tester.pumpAndSettle();
    expect(
      container.read(worksProvider).japaneseAsmrAgeRating,
      AgeRating.general,
    );
    expect(works.loadWorksCalls, initialLoadCalls + 1);

    _browseTile(tester, s.ageRatingLabel).onTap!();
    await tester.pumpAndSettle();
    await tester.tap(find.text(s.ageRatingAll));
    await tester.pumpAndSettle();
    expect(container.read(worksProvider).japaneseAsmrAgeRating, AgeRating.all);
    expect(works.loadWorksCalls, initialLoadCalls + 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ASMR sorting and JP age filtering share field text size', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      AudioSourceNotifier.preferenceKey,
      audio_source.AudioSource.asmrOne.name,
    );
    final reduced = ValueNotifier(true);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced);
    final s = S.of(tester.element(find.byType(AudioScreen)));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AudioScreen)),
    );
    final works = container.read(worksProvider.notifier) as _Works;
    final initialState = container.read(worksProvider);
    final initialLoadCalls = works.loadWorksCalls;

    Future<void> openSortOptions() async {
      _browseTile(tester, s.sort).onTap!();
      await tester.pumpAndSettle();
    }

    Future<void> selectNewSortValues() async {
      await tester.ensureVisible(find.text(s.sortDlCount));
      await tester.tap(find.text(s.sortDlCount));
      await tester.pump();
      await tester.ensureVisible(find.text(s.sortAsc));
      await tester.tap(find.text(s.sortAsc));
      await tester.pump();
      await tester.ensureVisible(find.text(s.ageRatingGeneral));
      await tester.tap(find.text(s.ageRatingGeneral));
      await tester.pump();
    }

    await openSortOptions();
    final fields = find.byKey(const ValueKey('sort-field-section'));
    expect(
      find.descendant(of: fields, matching: find.text(s.sortNsfw)),
      findsNothing,
    );
    expect(find.text('R15'), findsOneWidget);
    expect(find.text('R18'), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<AgeRating>), findsNothing);
    await selectNewSortValues();
    expect(container.read(worksProvider).sortOption, initialState.sortOption);
    expect(
      container.read(worksProvider).sortDirection,
      initialState.sortDirection,
    );
    expect(
      container.read(worksProvider).asmrOneAgeRating,
      initialState.asmrOneAgeRating,
    );
    expect(works.loadWorksCalls, initialLoadCalls);
    await tester.tap(find.text(s.cancel));
    await tester.pumpAndSettle();

    await openSortOptions();
    await selectNewSortValues();
    await tester.tap(find.text(s.confirm));
    await tester.pumpAndSettle();
    expect(container.read(worksProvider).sortOption, SortOrder.dlCount);
    expect(container.read(worksProvider).sortDirection, SortDirection.asc);
    expect(container.read(worksProvider).asmrOneAgeRating, AgeRating.general);
    expect(works.loadWorksCalls, initialLoadCalls + 1);

    Future<double> currentFieldTextSize({
      required String title,
      required String value,
    }) async {
      await tester.tap(find.byKey(const ValueKey('library-menu-button')));
      await tester.pumpAndSettle();
      final drawer = find.byKey(const ValueKey('library-drawer'));
      final fieldTitle = find
          .descendant(of: drawer, matching: find.text(title))
          .first;
      await tester.scrollUntilVisible(
        fieldTitle,
        160,
        scrollable: find
            .descendant(of: drawer, matching: find.byType(Scrollable))
            .first,
      );
      final fieldTile = find
          .ancestor(of: fieldTitle, matching: find.byType(ListTile))
          .first;
      final trailing = find.descendant(
        of: fieldTile,
        matching: find.text(value),
      );
      expect(trailing, findsOneWidget);
      return DefaultTextStyle.of(tester.element(trailing)).style.fontSize!;
    }

    final asmrFieldTextSize = await currentFieldTextSize(
      title: s.sort,
      value: s.sortDlCount,
    );
    await tester.ensureVisible(
      find.text(audio_source.AudioSource.jpAsmr.label),
    );
    await tester.tap(find.text(audio_source.AudioSource.jpAsmr.label));
    await tester.pumpAndSettle();
    expect(
      container.read(audioSourceProvider),
      audio_source.AudioSource.jpAsmr,
    );
    final jpInitialLoadCalls = works.loadWorksCalls;
    final jpFieldTextSize = await currentFieldTextSize(
      title: s.ageRatingLabel,
      value: s.ageRatingAll,
    );
    expect(jpFieldTextSize, asmrFieldTextSize);

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('library-drawer')),
        matching: find.text(s.ageRatingLabel),
      ),
    );
    await tester.pumpAndSettle();
    final ageRatingDialog = find.byType(SimpleDialog);
    Finder ageRatingOption(String label) =>
        find.descendant(of: ageRatingDialog, matching: find.text(label));
    expect(ageRatingDialog, findsOneWidget);
    expect(ageRatingOption(s.ageRatingAll), findsOneWidget);
    expect(ageRatingOption(s.ageRatingGeneral), findsOneWidget);
    expect(ageRatingOption(s.ageRatingR15), findsNothing);
    expect(ageRatingOption(s.ageRatingAdult), findsNothing);
    await tester.tap(ageRatingOption(s.ageRatingGeneral));
    await tester.pumpAndSettle();
    expect(
      container.read(worksProvider).japaneseAsmrAgeRating,
      AgeRating.general,
    );
    expect(works.loadWorksCalls, jpInitialLoadCalls + 1);

    final jpUpdatedFieldTextSize = await currentFieldTextSize(
      title: s.ageRatingLabel,
      value: s.ageRatingGeneral,
    );
    expect(jpUpdatedFieldTextSize, asmrFieldTextSize);
    expect(tester.takeException(), isNull);
  });

  for (final source in audio_source.AudioSource.values) {
    testWidgets('sidebar opens existing blocking settings for ${source.name}', (
      tester,
    ) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(AudioSourceNotifier.preferenceKey, source.name);
      final reduced = ValueNotifier(true);
      addTearDown(reduced.dispose);
      await _pumpAudioScreen(tester, reduced);
      final s = S.of(tester.element(find.byType(AudioScreen)));
      await tester.tap(find.byKey(const ValueKey('library-menu-button')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text(s.block),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('library-drawer')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(s.block));
      await tester.pumpAndSettle();
      expect(find.byType(BlockedItemsScreen), findsOneWidget);
      expect(
        tester
            .widget<BlockedItemsScreen>(find.byType(BlockedItemsScreen))
            .source,
        source,
      );
      expect(find.text(s.blockedItems), findsOneWidget);
      Navigator.of(tester.element(find.byType(BlockedItemsScreen))).pop();
      await tester.pumpAndSettle();
      expect(find.byType(BlockedItemsScreen), findsNothing);
      expect(find.byType(AudioScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Android system back restores the painted audio home after rotation',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final reduced = ValueNotifier(false);
      addTearDown(reduced.dispose);
      final scene = GlobalKey();
      await _pumpAudioScreen(
        tester,
        reduced,
        screen: const MainScreen(),
        theme: AppTheme.lightTheme(
          null,
        ).copyWith(platform: TargetPlatform.android),
        sceneKey: scene,
        detailApi: _PendingDetailsApi(),
      );
      for (final size in [const Size(844, 390), const Size(390, 844)]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
      }
      final source = tester.element(find.byType(WorksScreen));
      ProviderScope.containerOf(
        source,
      ).read(audioLayoutProvider.notifier).set(LayoutType.bigGrid);
      await tester.pumpAndSettle();
      Future<List<int>> homePixels() => tester
          .runAsync(() async {
            final boundary =
                scene.currentContext!.findRenderObject()
                    as RenderRepaintBoundary;
            final image = await boundary.toImage();
            try {
              final pixels = (await image.toByteData(
                format: ui.ImageByteFormat.rawRgba,
              ))!;
              return pixels.buffer.asUint8List().toList();
            } finally {
              image.dispose();
            }
          })
          .then((value) => value!);
      final before = await homePixels();
      final homeState = tester.state(find.byType(WorksScreen));
      pushWorkDetailRoute(
        source,
        builder: (_) =>
            const WorkDetailScreen(work: Work(id: 1, title: 'Work 0')),
      );
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byType(WorkDetailScreen), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(WorkDetailScreen), findsNothing);
      expect(tester.state(find.byType(WorksScreen)), same(homeState));
      final after = await homePixels();
      var changed = 0;
      for (var i = 0; i < before.length; i++) {
        if (before[i] != after[i]) changed++;
      }
      expect(
        changed,
        0,
        reason: 'The home body must paint again after system back.',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final withTrack in [false, true]) {
    testWidgets(
      'main content and Dock retain their layout (track=$withTrack)',
      (tester) async {
        tester.view.physicalSize = const Size(412, 844);
        tester.view.devicePixelRatio = 1;
        tester.view.padding = const FakeViewPadding(bottom: 34);
        tester.view.viewPadding = const FakeViewPadding(bottom: 34);
        addTearDown(tester.view.reset);
        final reduced = ValueNotifier(false);
        addTearDown(reduced.dispose);
        await _pumpAudioScreen(
          tester,
          reduced,
          screen: const MainScreen(),
          theme: AppTheme.lightTheme(null),
          track: withTrack
              ? const AudioTrack(
                  id: 'dock-gap-track',
                  title: 'Audio',
                  url: 'https://example.invalid/audio.mp3',
                )
              : null,
        );
        final source = find.descendant(
          of: find.byType(WorksScreen, skipOffstage: false),
          matching: find.byType(CustomScrollView, skipOffstage: false),
        );
        final scroll = tester.widget<CustomScrollView>(source).controller!;
        final dockTop = tester.getRect(find.byType(AppBottomDock)).top;
        scroll.jumpTo(scroll.position.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(
          tester.getRect(find.byType(PaginationBar)).bottom,
          lessThanOrEqualTo(dockTop),
          reason: 'Pagination must remain reachable above the Dock.',
        );
        scroll.jumpTo(400);
        await tester.pumpAndSettle();
        final offset = scroll.offset;
        final viewport = tester.getRect(source);
        final sourceContext = tester.element(source);
        pushWorkDetailRoute(
          sourceContext,
          builder: (_) => const GlobalAudioPlayerWrapper(
            child: Scaffold(body: Center(child: Text('Details'))),
          ),
        );
        await tester.pump();
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.getRect(find.byType(AppBottomDock)).top, dockTop);
        expect(tester.getSize(source), viewport.size);
        expect(scroll.offset, offset);
        await tester.pumpAndSettle();
        Navigator.of(sourceContext).pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.getRect(find.byType(AppBottomDock)).top, dockTop);
        await tester.pumpAndSettle();
        expect(tester.getRect(source), viewport);
        expect(scroll.offset, offset);
        SnackBarUtil.showInfo(sourceContext, 'Dock notice');
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<TopFloatingNoticeWidget>(
                find.byType(TopFloatingNoticeWidget),
              )
              .topOffset,
          16.0,
          reason: 'Notice placement is fixed at the top (16 dp).',
        );
        SnackBarUtil.clearAll();
        _requestAudioPage(tester, 'downloads');
        await tester.pumpAndSettle();
        expect(
          tester.getRect(find.byType(FloatingActionButton)).bottom,
          lessThanOrEqualTo(dockTop - 16),
          reason: 'Nested Scaffold buttons must remain above the Dock.',
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('audio search keeps the app tab bar at the source page bottom', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final reduced = ValueNotifier(false);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(
      tester,
      reduced,
      screen: Scaffold(
        body: const AudioScreen(),
        bottomNavigationBar: AppBottomDock(
          selectedIndex: 0,
          onDestinationSelected: (_) {},
          miniPlayer: const MiniPlayer(),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.library_music),
              label: 'Audio',
            ),
            NavigationDestination(icon: Icon(Icons.menu_book), label: 'Comics'),
          ],
        ),
      ),
      track: const AudioTrack(
        id: 'audio-search-track',
        title: 'Audio',
        url: 'https://example.invalid/audio.mp3',
      ),
    );
    _advancedSearch(tester);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getRect(find.byType(AppBottomDock)).bottom, 844);
    await tester.pumpAndSettle();
    expect(find.byType(SearchScreen), findsOneWidget);
    expect(find.byType(MiniPlayer), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getRect(find.byType(AppBottomDock)).bottom, 844);
    await tester.pumpAndSettle();
    expect(find.byType(SearchScreen), findsNothing);
    expect(find.byType(MiniPlayer), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final disableAnimations in [false, true]) {
    for (final layout in LayoutType.values) {
      testWidgets(
        'online marks retain position after visiting downloads ($disableAnimations, $layout)',
        (tester) async {
          final reduced = ValueNotifier(disableAnimations);
          addTearDown(reduced.dispose);
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(AudioLayoutNotifier.preferenceKey, layout.name);
          await _pumpAudioScreen(tester, reduced);
          final container = ProviderScope.containerOf(
            tester.element(find.byType(AudioScreen)),
          );
          (container.read(myReviewsProvider.notifier) as _Reviews).populate();
          _requestAudioPage(tester, 'onlineMarks');
          await tester.pumpAndSettle();
          ScrollController marksScroll() => tester
              .widget<CustomScrollView>(
                find.descendant(
                  of: find.byKey(const ValueKey('onlineMarks')),
                  matching: find.byType(CustomScrollView),
                ),
              )
              .controller!;
          marksScroll().jumpTo(510);
          await tester.pumpAndSettle();
          expect(
            marksScroll().offset,
            510,
            reason: 'before leaving online marks',
          );
          _requestAudioPage(tester, 'downloads');
          await tester.pumpAndSettle();
          expect(_pages(tester).page, 3);
          _requestAudioPage(tester, 'onlineMarks');
          await tester.pumpAndSettle();
          expect(_pages(tester).page, 1);
          expect(marksScroll().offset, 510);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'history retains position after returning from home ($disableAnimations, $layout)',
        (tester) async {
          final reduced = ValueNotifier(disableAnimations);
          addTearDown(reduced.dispose);
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(AudioLayoutNotifier.preferenceKey, layout.name);
          await _pumpAudioScreen(tester, reduced);
          final container = ProviderScope.containerOf(
            tester.element(find.byType(AudioScreen)),
          );
          (container.read(historyProvider.notifier) as _History).populate();
          _requestAudioPage(tester, 'history');
          await tester.pumpAndSettle();
          ScrollController historyScroll() => tester
              .widget<CustomScrollView>(
                find.descendant(
                  of: find.byType(HistoryScreen),
                  matching: find.byType(CustomScrollView),
                ),
              )
              .controller!;
          historyScroll().jumpTo(360);
          await tester.pumpAndSettle();
          expect(historyScroll().offset, 360);
          _requestAudioPage(tester, 'home');
          await tester.pumpAndSettle();
          expect(_pages(tester).page, 0);
          _requestAudioPage(tester, 'history');
          await tester.pumpAndSettle();
          expect(_pages(tester).page, 2);
          expect(historyScroll().offset, 360);
          final historyElement = tester.element(find.byType(HistoryScreen));
          _advancedSearch(tester);
          await tester.pumpAndSettle();
          await tester.tap(find.byIcon(Icons.arrow_back));
          await tester.pumpAndSettle();
          expect(historyScroll().offset, 360);
          expect(
            tester.element(find.byType(HistoryScreen)),
            same(historyElement),
          );
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'home header stays fixed while scrolling ($disableAnimations)',
      (tester) async {
        final reduced = ValueNotifier(disableAnimations);
        addTearDown(reduced.dispose);
        await _pumpAudioScreen(tester, reduced);
        final toolbar = find.byKey(const ValueKey('library-page-header'));
        final scrollView = find
            .descendant(
              of: find.byType(WorksScreen),
              matching: find.byType(CustomScrollView),
            )
            .first;
        final initialTop = tester.getTopLeft(toolbar).dy;
        await tester.drag(scrollView, const Offset(0, -300));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(toolbar).dy, closeTo(initialTop, 0.1));
        await tester.drag(scrollView, const Offset(0, 150));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(toolbar).dy, closeTo(initialTop, 0.1));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('subtitle library stays mounted across distant tab switches', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('my_tabs_show_subtitle_library', true);
    final reduced = ValueNotifier(true);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced, settle: false);
    await tester.pump(const Duration(milliseconds: 300));
    _requestAudioPage(tester, 'subtitleLibrary');
    await tester.pump(const Duration(milliseconds: 300));
    final libraryElement = tester.element(find.byType(SubtitleLibraryScreen));
    _requestAudioPage(tester, 'home');
    await tester.pump(const Duration(milliseconds: 300));
    _requestAudioPage(tester, 'subtitleLibrary');
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      tester.element(find.byType(SubtitleLibraryScreen)),
      same(libraryElement),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'reduced motion switches Audio pages, modes, and sources immediately',
    (tester) async {
      final reduced = ValueNotifier(true);
      addTearDown(reduced.dispose);
      await _pumpAudioScreen(tester, reduced);
      for (final (index, page) in [
        (1, 'onlineMarks'),
        (2, 'history'),
        (0, 'home'),
      ]) {
        _requestAudioPage(tester, page);
        await tester.pump();
        expect(_pages(tester).page, index.toDouble());
      }
      _requestAudioPage(tester, 'popular');
      await tester.pump();
      expect(_pages(tester).page, 0);
      expect(_library(tester).title, 'Popular');
      expect(find.byType(RawImage), findsNothing);

      _requestAudioSource(tester, audio_source.AudioSource.jpAsmr);
      await tester.pump();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(AudioScreen)),
      );
      expect(
        container.read(audioSourceProvider),
        audio_source.AudioSource.jpAsmr,
      );
      expect(container.read(worksProvider).displayMode, DisplayMode.all);
      expect(_pages(tester).page, 0);
      expect(_library(tester).title, 'Home');
      expect(find.byType(RawImage), findsNothing);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Audio page selection finishes when reduced motion turns on', (
    tester,
  ) async {
    final reduced = ValueNotifier(false);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AudioScreen)),
    );
    (container.read(historyProvider.notifier) as _History).populate();

    _requestAudioPage(tester, 'history');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(_pages(tester).page, lessThan(2));
    expect(find.text('History 0'), findsNothing);

    reduced.value = true;
    await tester.pump();
    expect(_pages(tester).page, 2);
    await tester.pump(const Duration(milliseconds: 200));
    expect(_pages(tester).page, 2);
    expect(find.text('History 0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'work modes slide in semantic order and restore their scroll positions',
    (tester) async {
      final reduced = ValueNotifier(false);
      addTearDown(reduced.dispose);
      await _pumpAudioScreen(tester, reduced);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(AudioScreen)),
      );
      (container.read(worksProvider.notifier) as _Works)
          .useDistinctModeTitles();
      await tester.pumpAndSettle();
      final worksState = tester.state(find.byType(WorksScreen));

      _worksScroll(tester).jumpTo(300);
      await tester.pumpAndSettle();
      expect(_worksScroll(tester).offset, 300);

      _requestAudioPage(tester, 'popular');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(RawImage), findsOneWidget);
      expect(_outgoingAudioTransition(tester).translation.dx, lessThan(0));
      expect(find.text('popular 0'), findsOneWidget);
      expect(_library(tester).title, 'Popular');
      expect(tester.state(find.byType(WorksScreen)), same(worksState));
      expect(_worksScroll(tester).offset, 0);
      await tester.pumpAndSettle();
      expect(find.byType(RawImage), findsNothing);

      _worksScroll(tester).jumpTo(240);
      await tester.pumpAndSettle();
      _requestAudioPage(tester, 'recommended');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(_outgoingAudioTransition(tester).translation.dx, lessThan(0));
      expect(find.text('recommended 0'), findsOneWidget);
      await tester.pumpAndSettle();

      _requestAudioPage(tester, 'popular');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(_outgoingAudioTransition(tester).translation.dx, greaterThan(0));
      await tester.pumpAndSettle();
      expect(_worksScroll(tester).offset, 240);

      _requestAudioPage(tester, 'home');
      await tester.pumpAndSettle();
      expect(_worksScroll(tester).offset, 300);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('rapid work-mode changes keep the last selection', (
    tester,
  ) async {
    final reduced = ValueNotifier(false);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced);

    _requestAudioPage(tester, 'popular');
    _requestAudioPage(tester, 'recommended');
    _requestAudioPage(tester, 'home');
    await tester.pump();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AudioScreen)),
    );
    expect(container.read(worksProvider).displayMode, DisplayMode.all);
    expect(_library(tester).title, 'Home');
    expect(_pages(tester).page, 0);
    expect(find.byType(RawImage), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(RawImage), findsNothing);

    container.read(worksProvider.notifier).setDisplayMode(DisplayMode.popular);
    await tester.pump();
    expect(_library(tester).title, 'Popular');
    expect(find.byType(RawImage), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    expect(_outgoingAudioTransition(tester).translation.dx, lessThan(0));
    await tester.pumpAndSettle();
    expect(_library(tester).title, 'Popular');
    expect(tester.takeException(), isNull);
  });

  testWidgets('source changes slide to home from works and collection pages', (
    tester,
  ) async {
    final reduced = ValueNotifier(false);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced);

    _requestAudioPage(tester, 'popular');
    await tester.pumpAndSettle();
    _requestAudioSource(tester, audio_source.AudioSource.jpAsmr);
    await tester.pump();
    expect(_pages(tester).page, 0);
    expect(_library(tester).title, 'Home');
    expect(find.byType(RawImage), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    expect(_outgoingAudioTransition(tester).translation.dx, lessThan(0));
    await tester.pumpAndSettle();
    expect(find.byType(RawImage), findsNothing);

    _requestAudioSource(tester, audio_source.AudioSource.jpAsmr);
    await tester.pump();
    expect(find.byType(RawImage), findsNothing);

    _requestAudioPage(tester, 'history');
    await tester.pumpAndSettle();
    _requestAudioSource(tester, audio_source.AudioSource.asmrOne);
    await tester.pump();
    expect(_pages(tester).page, 0);
    expect(_library(tester).title, 'Home');
    expect(find.byType(RawImage), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    expect(_outgoingAudioTransition(tester).translation.dx, greaterThan(0));
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(AudioScreen)),
    );
    expect(
      container.read(audioSourceProvider),
      audio_source.AudioSource.asmrOne,
    );
    expect(container.read(worksProvider).displayMode, DisplayMode.all);
    expect(_library(tester).title, 'Home');
    expect(tester.takeException(), isNull);
  });

  testWidgets('current Audio source returns to Home with a slide', (
    tester,
  ) async {
    final reduced = ValueNotifier(false);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced);
    _requestAudioPage(tester, 'popular');
    await tester.pumpAndSettle();
    _requestAudioSource(tester, audio_source.AudioSource.asmrOne);
    await tester.pump();
    expect(_library(tester).title, 'Home');
    expect(find.byType(RawImage), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    expect(_outgoingAudioTransition(tester).translation.dx, greaterThan(0));
    await tester.pumpAndSettle();

    _requestAudioPage(tester, 'history');
    await tester.pumpAndSettle();
    _requestAudioSource(tester, audio_source.AudioSource.asmrOne);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(_pages(tester).page, inExclusiveRange(0, 2));
    expect(_library(tester).title, 'Home');
    expect(find.byType(RawImage), findsNothing);
    await tester.pumpAndSettle();
    expect(_pages(tester).page, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('first library visits expose sort and open subtitle search', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('my_tabs_show_subtitle_library', true);
    final reduced = ValueNotifier(true);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced, settle: false);
    await tester.pump(const Duration(milliseconds: 300));
    final s = S.of(tester.element(find.byType(AudioScreen)));
    _requestAudioPage(tester, 'downloads');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(_browseTile(tester, s.sortOptions).onTap, isNotNull);

    _requestAudioPage(tester, 'subtitleLibrary');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(_browseTile(tester, s.importSubtitle).onTap, isNotNull);
    await tester.tap(find.byKey(const ValueKey('library-page-search')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.byWidgetPredicate(
        (widget) => widget is SubtitleLibraryScreen && widget.searchPage,
      ),
      findsOneWidget,
    );
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });

  testWidgets('reordering pages preserves history state and search scope', (
    tester,
  ) async {
    final reduced = ValueNotifier(true);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced);
    _requestAudioPage(tester, 'history');
    await tester.pumpAndSettle();
    final history = tester.state(find.byType(HistoryScreen));

    final container = ProviderScope.containerOf(
      tester.element(find.byType(AudioScreen)),
    );
    await container.read(myTabsDisplayProvider.notifier).setPageOrder([
      'history',
      ...MyTabsDisplaySettings.defaultPageOrder.where(
        (page) => page != 'history',
      ),
    ]);
    await tester.pumpAndSettle();
    expect(_pages(tester).page, 1);
    expect(_library(tester).title, 'History');
    expect(tester.state(find.byType(HistoryScreen)), same(history));

    await tester.tap(find.byKey(const ValueKey('library-page-search')));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    expect(
      tester.widget<SearchScreen>(find.byType(SearchScreen)).scope,
      SearchScope.history,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('hiding the current page preserves the works mode title', (
    tester,
  ) async {
    final reduced = ValueNotifier(true);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced);
    _requestAudioPage(tester, 'popular');
    await tester.pumpAndSettle();
    _requestAudioPage(tester, 'onlineMarks');
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AudioScreen)),
    );
    await container
        .read(myTabsDisplayProvider.notifier)
        .setShowOnlineMarks(false);
    await tester.pumpAndSettle();
    expect(_pages(tester).page, 0);
    expect(container.read(worksProvider).displayMode, DisplayMode.popular);
    expect(_library(tester).title, 'Popular');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'home entry returns to the feed and footer opens audio settings',
    (tester) async {
      final reduced = ValueNotifier(false);
      addTearDown(reduced.dispose);
      await _pumpAudioScreen(tester, reduced);
      _requestAudioPage(tester, 'history');
      await tester.pumpAndSettle();
      final s = S.of(tester.element(find.byType(AudioScreen)));
      final home =
          _section(tester, s.libraryContent).children.first
              as LibraryDrawerTile;
      expect(home.title, s.navHome);
      home.onTap!();
      await tester.pumpAndSettle();
      expect(_pages(tester).page, 0);
      expect(_library(tester).title, s.navHome);
      final settings = _library(tester).drawerFooter! as LibraryDrawerTile;
      expect(settings.title, s.audioSettings);
      settings.onTap!();
      await tester.pumpAndSettle();
      expect(
        tester.widget<SettingsScreen>(find.byType(SettingsScreen)).audioOnly,
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('online search returns to the selected Audio tab', (
    tester,
  ) async {
    final reduced = ValueNotifier(true);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced);

    expect(_pages(tester).page, 0);
    expect(_library(tester).title, 'Home');

    _requestAudioPage(tester, 'history');
    await tester.pumpAndSettle();
    final history = tester.state(find.byType(HistoryScreen));
    _advancedSearch(tester);
    await tester.pumpAndSettle();
    expect(find.byType(SearchScreen), findsOneWidget);
    expect(
      tester.widget<SearchScreen>(find.byType(SearchScreen)).scope,
      SearchScope.history,
    );
    expect(find.byTooltip('Back'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_pages(tester).page!.round(), 2);
    expect(tester.state(find.byType(HistoryScreen)), same(history));
  });

  testWidgets('sidebar pages slide and ignore horizontal dragging', (
    tester,
  ) async {
    final reduced = ValueNotifier(false);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced);
    _requestAudioPage(tester, 'onlineMarks');
    await tester.pump();
    expect(_pages(tester).page, lessThan(1));
    expect(_library(tester).title, 'Marks');
    await tester.pumpAndSettle();
    expect(_pages(tester).page, 1);
    await tester.drag(
      find.byKey(const ValueKey('audio-tab-pages')),
      const Offset(-600, 0),
    );
    await tester.pumpAndSettle();
    expect(_pages(tester).page, 1);
    _requestAudioPage(tester, 'home');
    await tester.pump();
    expect(_pages(tester).page, greaterThan(0));
    expect(_library(tester).title, 'Home');
    await tester.pumpAndSettle();
    expect(_pages(tester).page, 0);
    expect(tester.takeException(), isNull);
  });
  testWidgets('online mark search captures the selected mark state', (
    tester,
  ) async {
    final reduced = ValueNotifier(true);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AudioScreen)),
    );
    container
        .read(myReviewsProvider.notifier)
        .changeFilter(MyReviewFilter.marked);
    await tester.pumpAndSettle();
    _requestAudioPage(tester, 'onlineMarks');
    await tester.pumpAndSettle();
    _advancedSearch(tester);
    await tester.pumpAndSettle();

    final search = tester.widget<SearchScreen>(find.byType(SearchScreen));
    expect(search.scope, SearchScope.onlineMarks);
    expect(search.progressFilter, 'marked');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'optional tabs preserve identity and a hidden current tab returns home',
    (tester) async {
      final reduced = ValueNotifier(true);
      addTearDown(reduced.dispose);
      await _pumpAudioScreen(tester, reduced);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(AudioScreen)),
      );
      _requestAudioPage(tester, 'history');
      await tester.pumpAndSettle();
      await container
          .read(myTabsDisplayProvider.notifier)
          .setShowOnlineMarks(false);
      await tester.pumpAndSettle();
      expect(_pages(tester).page!.round(), 1);
      expect(find.byType(HistoryScreen), findsOneWidget);
      await container
          .read(myTabsDisplayProvider.notifier)
          .setShowOnlineMarks(true);
      await tester.pumpAndSettle();
      _requestAudioPage(tester, 'onlineMarks');
      await tester.pumpAndSettle();
      await container
          .read(myTabsDisplayProvider.notifier)
          .setShowOnlineMarks(false);
      await tester.pumpAndSettle();
      expect(_pages(tester).page!.round(), 0);
      expect(find.byType(WorksScreen), findsOneWidget);
    },
  );

  testWidgets('sidebar automatic translation shares the saved preference', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AutoTranslateWorkDetailsNotifier.preferenceKey, true);
    final reduced = ValueNotifier(true);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AudioScreen)),
    );
    final s = S.of(tester.element(find.byType(AudioScreen)));
    await tester.tap(find.byKey(const ValueKey('library-menu-button')));
    await tester.pumpAndSettle();
    final drawer = find.byKey(const ValueKey('library-drawer'));
    final translation = find.descendant(
      of: drawer,
      matching: find.text(s.autoTranslateWorkDetails),
    );
    await tester.scrollUntilVisible(
      translation,
      200,
      scrollable: find
          .descendant(of: drawer, matching: find.byType(Scrollable))
          .first,
    );
    await tester.ensureVisible(translation);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: drawer, matching: find.byType(Switch)),
      findsNothing,
    );
    expect(_browseTile(tester, s.autoTranslateWorkDetails).selected, isTrue);

    await tester.tap(translation);
    await tester.pumpAndSettle();
    expect(container.read(autoTranslateWorkDetailsProvider), isFalse);
    expect(_browseTile(tester, s.autoTranslateWorkDetails).selected, isFalse);
    expect(
      prefs.getBool(AutoTranslateWorkDetailsNotifier.preferenceKey),
      isFalse,
    );
    expect(Scaffold.of(tester.element(translation)).isDrawerOpen, isTrue);

    await container
        .read(autoTranslateWorkDetailsProvider.notifier)
        .setEnabled(true);
    await tester.pumpAndSettle();
    expect(_browseTile(tester, s.autoTranslateWorkDetails).selected, isTrue);
    await tester.tap(translation);
    await tester.pumpAndSettle();
    expect(container.read(autoTranslateWorkDetailsProvider), isFalse);
    expect(_browseTile(tester, s.autoTranslateWorkDetails).selected, isFalse);
    expect(
      prefs.getBool(AutoTranslateWorkDetailsNotifier.preferenceKey),
      isFalse,
    );

    _requestAudioPage(tester, 'history');
    await tester.pumpAndSettle();
    expect(_browseTile(tester, s.autoTranslateWorkDetails).selected, isFalse);
    _requestAudioSource(tester, audio_source.AudioSource.jpAsmr);
    await tester.pumpAndSettle();
    expect(_browseTile(tester, s.autoTranslateWorkDetails).selected, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('audio layout syncs while filters stay independent', (
    tester,
  ) async {
    final reduced = ValueNotifier(true);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced);
    final s = S.of(tester.element(find.byType(AudioScreen)));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AudioScreen)),
    );
    expect(
      _section(
        tester,
        s.libraryBrowseOptions,
      ).children.whereType<LibraryDrawerTile>().map((tile) => tile.title),
      [s.layout, s.block, s.autoTranslateWorkDetails],
    );
    expect(
      _audioPageTile(
        tester,
        'home',
      ).children.whereType<LibraryDrawerTile>().map((tile) => tile.title),
      isNot(contains(s.layout)),
    );
    final homeLayout = container.read(audioLayoutProvider);
    _browseTile(tester, 'Layout').onTap!();
    await tester.pumpAndSettle();
    expect(container.read(audioLayoutProvider), LayoutType.bigGrid);
    expect(container.read(audioLayoutProvider), isNot(homeLayout));
    expect(
      tester
          .widget<WorksGridView>(
            find.descendant(
              of: find.byKey(const ValueKey('works')),
              matching: find.byType(WorksGridView),
            ),
          )
          .layoutType,
      LayoutType.bigGrid,
    );
    _browseTile(tester, 'Subtitle filter').onTap!();
    await tester.pumpAndSettle();
    final homeSubtitleFilter = container.read(worksProvider).subtitleFilter;
    expect(homeSubtitleFilter, isNot(0));
    expect(_browseTile(tester, s.sort).onTap, isNotNull);

    for (final page in ['popular', 'recommended']) {
      _requestAudioPage(tester, page);
      await tester.pumpAndSettle();
      final options = _audioPageTile(
        tester,
        page,
      ).children.whereType<LibraryDrawerTile>().map((tile) => tile.title);
      expect(options, isNot(contains(s.sort)));
      expect(options, isNot(contains(s.layout)));
      expect(options, contains(s.subtitleFilter));
    }

    _requestAudioPage(tester, 'onlineMarks');
    await tester.pumpAndSettle();
    expect(_audioPageTile(tester, 'home').children, isEmpty);
    expect(
      _section(tester, s.libraryAccount).children
          .whereType<LibraryDrawerTile>()
          .where((tile) => tile.children.isNotEmpty)
          .map((tile) => tile.title),
      [s.libraryMarks],
    );
    final markedLabel = MyReviewFilter.marked.localizedLabel(
      tester.element(find.byType(AudioScreen)),
    );
    expect(
      _audioPageTile(
        tester,
        'onlineMarks',
      ).children.whereType<LibraryDrawerTile>().map((tile) => tile.title),
      contains(markedLabel),
    );
    expect(container.read(audioLayoutProvider), LayoutType.bigGrid);
    expect(
      _section(
        tester,
        s.libraryBrowseOptions,
      ).children.whereType<LibraryDrawerTile>().map((tile) => tile.title),
      contains(s.layout),
    );
    expect(
      _audioPageTile(
        tester,
        'onlineMarks',
      ).children.whereType<LibraryDrawerTile>().map((tile) => tile.title),
      isNot(contains(s.layout)),
    );
    final workSubtitleFilter = container.read(worksProvider).subtitleFilter;
    _browseTile(tester, 'Layout').onTap!();
    await tester.pumpAndSettle();
    expect(container.read(audioLayoutProvider), LayoutType.smallGrid);
    expect(
      tester
          .widget<WorksGridView>(
            find.descendant(
              of: find.byKey(const ValueKey('onlineMarks')),
              matching: find.byType(WorksGridView),
            ),
          )
          .layoutType,
      LayoutType.smallGrid,
    );
    _browseTile(tester, 'Subtitle filter').onTap!();
    await tester.pumpAndSettle();
    expect(container.read(myReviewsProvider).subtitleFilter, isNot(0));
    expect(container.read(worksProvider).subtitleFilter, workSubtitleFilter);
    expect(container.read(worksProvider).subtitleFilter, homeSubtitleFilter);
    final menu = find.byKey(const ValueKey('library-menu-button'));
    await tester.tap(menu);
    await tester.pumpAndSettle();
    final drawer = find.byKey(const ValueKey('library-drawer'));
    final marked = find.descendant(
      of: drawer,
      matching: find.text(markedLabel),
    );
    await tester.scrollUntilVisible(
      marked,
      250,
      scrollable: find
          .descendant(of: drawer, matching: find.byType(Scrollable))
          .first,
    );
    await tester.tap(marked);
    await tester.pumpAndSettle();
    expect(Scaffold.of(tester.element(menu)).isDrawerOpen, isTrue);
    expect(container.read(myReviewsProvider).filter, MyReviewFilter.marked);
  });

  testWidgets('playlist options stay under the selected Audio page', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('my_tabs_show_playlists', true);
    final reduced = ValueNotifier(true);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(
      tester,
      reduced,
      screen: ProviderScope(
        overrides: [
          playlistsProvider.overrideWith(
            (ref) => PlaylistsNotifier(_EmptyPlaylistsApi()),
          ),
        ],
        child: const AudioScreen(),
      ),
    );
    final s = S.of(tester.element(find.byType(AudioScreen)));

    _requestAudioPage(tester, 'playlists');
    await tester.pumpAndSettle();

    final menu = find.byKey(const ValueKey('library-menu-button'));
    await tester.tap(menu);
    await tester.pumpAndSettle();
    final drawer = find.byKey(const ValueKey('library-drawer'));
    final favoritesTile = find.descendant(
      of: drawer,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is LibraryDrawerTile && widget.title == s.libraryFavorites,
      ),
    );
    final createPlaylist = find.descendant(
      of: drawer,
      matching: find.text(s.createPlaylist),
    );
    expect(
      find.descendant(of: favoritesTile, matching: find.text(s.createPlaylist)),
      findsOneWidget,
    );
    final browseOptions = find.descendant(
      of: drawer,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is LibraryDrawerSection &&
            widget.title == s.libraryBrowseOptions,
      ),
    );
    expect(
      find.descendant(of: browseOptions, matching: find.text(s.createPlaylist)),
      findsNothing,
    );
    await tester.scrollUntilVisible(
      createPlaylist,
      250,
      scrollable: find
          .descendant(of: drawer, matching: find.byType(Scrollable))
          .first,
    );
    await tester.tap(createPlaylist);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await tester.tap(find.text(s.cancel));
    await tester.pumpAndSettle();
  });

  for (final withTrack in [false, true]) {
    testWidgets(
      'app Dock remains visible above detail routes (track=$withTrack)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final reduced = ValueNotifier(true);
        addTearDown(reduced.dispose);
        await _pumpAudioScreen(
          tester,
          reduced,
          screen: const MainScreen(),
          track: withTrack
              ? const AudioTrack(
                  id: 'detail-dock-track',
                  title: 'Audio',
                  url: 'https://example.invalid/audio.mp3',
                )
              : null,
        );

        _pushGlobalAudioDetail(
          tester.element(find.byType(WorksScreen)),
          'Browsing detail',
        );
        await tester.pumpAndSettle();

        expect(find.text('Browsing detail'), findsOneWidget);
        expect(find.byType(NavigationBar).hitTestable(), findsOneWidget);
        expect(
          find.byType(MiniPlayer, skipOffstage: false),
          withTrack ? findsOneWidget : findsNothing,
        );
        tester.view.physicalSize = const Size(844, 390);
        await tester.pumpAndSettle();
        expect(find.text('Browsing detail'), findsOneWidget);
        expect(find.byType(NavigationRail).hitTestable(), findsOneWidget);
        expect(find.byType(NavigationBar), findsNothing);
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpAndSettle();
        expect(find.text('Browsing detail'), findsOneWidget);
        expect(find.byType(NavigationBar).hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'top-level tab changes preserve browsing routes and retain audio scroll state',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final reduced = ValueNotifier(true);
      addTearDown(reduced.dispose);
      await _pumpAudioScreen(tester, reduced, screen: const MainScreen());

      final works = find.byType(WorksScreen);
      final audioState = tester.state(find.byType(AudioScreen));
      final worksState = tester.state(works);
      final scroll = tester
          .widget<CustomScrollView>(
            find.descendant(of: works, matching: find.byType(CustomScrollView)),
          )
          .controller!;
      scroll.jumpTo(400);
      await tester.pumpAndSettle();
      final audioContext = tester.element(works);
      _pushGlobalAudioDetail(audioContext, 'Audio detail');
      await tester.pumpAndSettle();

      final navigation = find.byType(NavigationBar);
      expect(navigation.hitTestable(), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: navigation,
          matching: find.byIcon(Icons.menu_book_outlined),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<NavigationBar>(navigation).selectedIndex, 1);
      expect(find.text('Audio detail'), findsNothing);
      expect(find.byType(ComicScreen), findsOneWidget);

      final comicContext = tester.element(find.byType(ComicScreen));
      _pushGlobalAudioDetail(comicContext, 'Comic detail');
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: navigation,
          matching: find.byIcon(Icons.settings_outlined),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<NavigationBar>(navigation).selectedIndex, 3);
      expect(find.text('Comic detail'), findsNothing);
      expect(find.byType(SettingsScreen), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: navigation,
          matching: find.byIcon(Icons.library_music_outlined),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<NavigationBar>(navigation).selectedIndex, 0);
      expect(find.text('Audio detail'), findsOneWidget);
      expect(find.text('Comic detail'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Audio detail'), findsNothing);
      expect(find.text('Comic detail'), findsNothing);
      expect(tester.state(find.byType(AudioScreen)), same(audioState));
      expect(tester.state(find.byType(WorksScreen)), same(worksState));
      expect(scroll.offset, 400);
      expect(tester.takeException(), isNull);
    },
  );

  for (final size in [const Size(390, 844), const Size(844, 390)]) {
    testWidgets('app tab switches release hidden input focus ($size)', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final reduced = ValueNotifier(true);
      addTearDown(reduced.dispose);
      await _pumpAudioScreen(tester, reduced, screen: const MainScreen());
      final navigation = find.byType(
        size.width > size.height ? NavigationRail : NavigationBar,
      );

      Future<void> selectTab(IconData icon) async {
        await tester.tap(
          find.descendant(of: navigation, matching: find.byIcon(icon)),
        );
        await tester.pumpAndSettle();
      }

      await selectTab(Icons.settings_outlined);
      await selectTab(Icons.library_music_outlined);
      const draftKey = ValueKey('tab-focus-draft');
      unawaited(
        pushWorkDetailRoute(
          tester.element(find.byType(AudioScreen)),
          builder: (_) => const Scaffold(
            body: Center(child: TextField(key: draftKey)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(draftKey), 'unsaved note');
      final input = tester.widget<EditableText>(
        find.descendant(
          of: find.byKey(draftKey),
          matching: find.byType(EditableText),
        ),
      );
      expect(input.focusNode.hasFocus, isTrue);
      expect(tester.testTextInput.hasAnyClients, isTrue);

      await selectTab(Icons.settings_outlined);
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(input.focusNode.hasFocus, isFalse);
      expect(tester.testTextInput.hasAnyClients, isFalse);
      input.focusNode.requestFocus();
      await tester.pump();
      expect(input.focusNode.hasFocus, isFalse);
      expect(input.controller.text, 'unsaved note');

      await selectTab(Icons.library_music_outlined);
      expect(find.text('unsaved note'), findsOneWidget);
      await tester.enterText(find.byKey(draftKey), 'edited note');
      expect(input.controller.text, 'edited note');
      expect(input.focusNode.hasFocus, isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('landscape buttons track the selected tab and search scope', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final reduced = ValueNotifier(true);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced, screen: const MainScreen());
    final menu = find.byKey(const ValueKey('library-menu-button'));
    final search = find.byKey(const ValueKey('library-page-search'));
    final rail = find.byType(NavigationRail);
    Future<void> selectTab(IconData icon) async {
      await tester.tap(find.descendant(of: rail, matching: find.byIcon(icon)));
      await tester.pumpAndSettle();
    }

    _requestAudioPage(tester, 'history');
    await tester.pumpAndSettle();
    await tester.tap(search);
    await tester.pumpAndSettle();
    expect(
      tester.widget<SearchScreen>(find.byType(SearchScreen)).scope,
      SearchScope.history,
    );
    expect(tester.widget<IconButton>(menu).onPressed, isNull);
    expect(tester.widget<IconButton>(search).onPressed, isNull);

    await selectTab(Icons.menu_book_outlined);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(ComicScreen),
        matching: find.byType(Drawer),
      ),
      findsOneWidget,
    );
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await selectTab(Icons.settings_outlined);
    expect(tester.widget<IconButton>(menu).onPressed, isNull);
    expect(tester.widget<IconButton>(search).onPressed, isNull);
    await selectTab(Icons.library_music_outlined);
    expect(find.byType(SearchScreen), findsOneWidget);
    expect(tester.widget<IconButton>(menu).onPressed, isNull);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(menu).onPressed, isNotNull);
    expect(tester.widget<IconButton>(search).onPressed, isNotNull);
    expect(_library(tester).title, 'History');
  });

  testWidgets(
    'landscape NavigationRail remains selected after a tab detail returns',
    (tester) async {
      tester.view.physicalSize = const Size(844, 390);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final reduced = ValueNotifier(true);
      addTearDown(reduced.dispose);
      await _pumpAudioScreen(tester, reduced, screen: const MainScreen());

      final navigation = find.byType(NavigationRail);
      final settingsLabel = S
          .of(tester.element(find.byType(MainScreen)))
          .navSettings;
      await tester.tap(
        find.descendant(
          of: navigation,
          matching: find.byIcon(Icons.settings_outlined),
        ),
      );
      await tester.pumpAndSettle();
      final settingsContext = tester.element(find.byType(SettingsScreen));
      _pushGlobalAudioDetail(settingsContext, 'Landscape detail');
      await tester.pumpAndSettle();

      expect(find.text('Landscape detail'), findsOneWidget);
      expect(navigation.hitTestable(), findsOneWidget);
      expect(tester.widget<NavigationRail>(navigation).selectedIndex, 3);
      Navigator.of(settingsContext).pop();
      await tester.pumpAndSettle();
      expect(navigation.hitTestable(), findsOneWidget);
      expect(tester.widget<NavigationRail>(navigation).selectedIndex, 3);
      expect(
        find.descendant(of: navigation, matching: find.text(settingsLabel)),
        findsOneWidget,
      );
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('subtitle source changes leave general translation unchanged', (
    tester,
  ) async {
    final reduced = ValueNotifier(true);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced, screen: const PreferencesScreen());
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(PreferencesScreen));
    final strings = S.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    expect(find.text(strings.generalTranslation), findsOneWidget);
    expect(find.text(strings.subtitleTranslation), findsOneWidget);
    final sources = find.text(strings.translationSource);
    expect(sources, findsNWidgets(2));
    await tester.ensureVisible(sources.last);
    await tester.tap(sources.last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(TranslationSource.youdao.localizedName(context)));
    await tester.pumpAndSettle();
    expect(container.read(subtitleTranslationSourceProvider), TranslationSource.youdao);
    expect(container.read(translationSourceProvider), TranslationSource.google);
  });

  testWidgets('LLM configuration stays in the Settings tab history', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('llm_settings_prompt', 'Test translation prompt');
    final reduced = ValueNotifier(true);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced, screen: const MainScreen());
    final navBar = find.byType(NavigationBar);
    await tester.tap(
      find.descendant(
        of: navBar,
        matching: find.byIcon(Icons.settings_outlined),
      ),
    );
    await tester.pumpAndSettle();
    unawaited(
      Navigator.of(tester.element(find.byType(SettingsScreen))).push<void>(
        MaterialPageRoute<void>(builder: (_) => const PreferencesScreen()),
      ),
    );
    await tester.pumpAndSettle();
    final pageContext = tester.element(find.byType(PreferencesScreen));
    final strings = S.of(pageContext);
    await tester.tap(find.text(strings.translationSource).first);
    await tester.pumpAndSettle();
    await tester.tap(
      find.text(TranslationSource.llm.localizedName(pageContext)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(strings.goToConfigure));
    await tester.pumpAndSettle();
    expect(find.byType(LLMSettingsScreen), findsOneWidget);
    final apiKey = find.widgetWithText(TextFormField, 'API Key');
    await tester.enterText(apiKey, 'draft-api-key');

    await tester.tap(
      find.descendant(
        of: navBar,
        matching: find.byIcon(Icons.menu_book_outlined),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ComicScreen), findsOneWidget);
    expect(find.byType(LLMSettingsScreen), findsNothing);

    await tester.tap(
      find.descendant(
        of: navBar,
        matching: find.byIcon(Icons.settings_outlined),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(LLMSettingsScreen), findsOneWidget);
    expect(
      tester.widget<TextFormField>(apiKey).controller!.text,
      'draft-api-key',
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(PreferencesScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'app tab switches preserve the Audio route stack and system back',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final reduced = ValueNotifier(true);
      addTearDown(reduced.dispose);
      await _pumpAudioScreen(tester, reduced, screen: const MainScreen());
      final l10n = S.of(tester.element(find.byType(AudioScreen)));

      void pushPage(BuildContext context, String label, {Key? inputKey}) {
        unawaited(
          pushWorkDetailRoute(
            context,
            builder: (_) => Scaffold(
              body: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(label),
                    if (inputKey != null) TextField(key: inputKey),
                  ],
                ),
              ),
            ),
          ),
        );
      }

      pushPage(tester.element(find.byType(AudioScreen)), 'Search');
      await tester.pumpAndSettle();
      pushPage(tester.element(find.text('Search')), 'Work A');
      await tester.pumpAndSettle();
      const draftKey = ValueKey('work-b-draft');
      pushPage(
        tester.element(find.text('Work A')),
        'Work B',
        inputKey: draftKey,
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(draftKey), 'unsaved note');
      expect(find.text('Work B'), findsOneWidget);

      await tester.tap(find.text(l10n.navSettings));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
      await tester.tap(find.text(l10n.navMy));
      await tester.pumpAndSettle();
      expect(find.text('Work B'), findsOneWidget);
      expect(
        tester
            .widget<EditableText>(
              find.descendant(
                of: find.byKey(draftKey),
                matching: find.byType(EditableText),
              ),
            )
            .controller
            .text,
        'unsaved note',
      );

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Work A'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Search'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(AudioScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'root back shows exit hint before leaving',
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final reduced = ValueNotifier(true);
      addTearDown(reduced.dispose);
      await _pumpAudioScreen(tester, reduced, screen: const MainScreen());
      final l10n = S.of(tester.element(find.byType(AudioScreen)));
      final exitCalls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'SystemNavigator.pop') exitCalls.add(call);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      await tester.binding.handlePopRoute();
      await tester.pump();

      expect(find.text(l10n.pressBackAgainToExit), findsOneWidget);
      expect(find.byType(AudioScreen), findsOneWidget);
      expect(exitCalls, isEmpty);

      await tester.binding.handlePopRoute();
      await tester.pump();

      expect(exitCalls, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'back inside a tab route skips the exit hint',
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final reduced = ValueNotifier(true);
      addTearDown(reduced.dispose);
      await _pumpAudioScreen(tester, reduced, screen: const MainScreen());
      final l10n = S.of(tester.element(find.byType(AudioScreen)));

      unawaited(
        pushWorkDetailRoute(
          tester.element(find.byType(AudioScreen)),
          builder: (_) =>
              const Scaffold(body: Center(child: Text('Tab route'))),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Tab route'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.text('Tab route'), findsNothing);
      expect(find.text(l10n.pressBackAgainToExit), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'back handled by a blocking tab route skips the exit hint',
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final reduced = ValueNotifier(true);
      addTearDown(reduced.dispose);
      await _pumpAudioScreen(tester, reduced, screen: const MainScreen());
      final l10n = S.of(tester.element(find.byType(AudioScreen)));
      var blocked = 0;

      unawaited(
        Navigator.of(tester.element(find.byType(AudioScreen))).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => PopScope(
              canPop: false,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop) blocked++;
              },
              child: const Scaffold(
                body: Center(child: Text('Blocked tab route')),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(blocked, 1);
      expect(find.text('Blocked tab route'), findsOneWidget);
      expect(find.text(l10n.pressBackAgainToExit), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Video Settings opens downloads in the existing Videos tab', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final reduced = ValueNotifier(true);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced, screen: const MainScreen());
    final main = tester.element(find.byType(MainScreen));
    final navigation = AppNavigationScope.of(main);
    final labels = S.of(main);
    final search = find.byKey(const ValueKey('library-page-search'));
    final settings = find.byIcon(Icons.settings_outlined);

    await tester.tap(find.byIcon(Icons.video_library_outlined));
    await tester.pumpAndSettle();
    final video = tester.state(find.byType(VideoScreen));
    final stack = navigation.tabNavigator(appVideoTabIndex)!;
    await tester.tap(search);
    await tester.pumpAndSettle();
    expect(find.byType(VideoSearchScreen), findsOneWidget);
    expect(stack.canPop(), isTrue);
    unawaited(
      stack.push<void>(
        MaterialPageRoute(
          builder: (_) => const Scaffold(body: Text('Video detail')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Video detail'), findsOneWidget);
    final menu = find.byKey(const ValueKey('library-menu-button'));
    expect(tester.widget<IconButton>(menu).onPressed, isNull);
    expect(tester.widget<IconButton>(search).onPressed, isNull);

    await tester.tap(settings);
    await tester.pumpAndSettle();
    await tester.tap(find.text(labels.videoSettings));
    await tester.pumpAndSettle();
    final videoSettings = tester.state(find.byType(VideoSettingsScreen));
    final downloads = find.text(labels.videoDownloads);
    await tester.ensureVisible(downloads);
    await tester.pumpAndSettle();
    await tester.tap(downloads);
    await tester.pumpAndSettle();
    expect(navigation.selectedIndex, appVideoTabIndex);
    expect(tester.state(find.byType(VideoScreen)), same(video));
    expect(find.byType(VideoDownloadsScreen), findsOneWidget);
    expect(stack.canPop(), isFalse);
    expect(find.byType(BackButton), findsNothing);
    expect(find.byKey(const ValueKey('library-page-header')), findsNothing);
    await tester.tap(search);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<VideoSearchScreen>(find.byType(VideoSearchScreen))
          .historyContext
          .entryScope,
      'downloads',
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(VideoDownloadsScreen), findsOneWidget);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    final drawer = find.byKey(const ValueKey('library-drawer'));
    expect(drawer, findsOneWidget);
    await tester.tap(settings);
    await tester.pumpAndSettle();
    expect(tester.state(find.byType(VideoSettingsScreen)), same(videoSettings));
    expect(tester.widget<IconButton>(search).onPressed, isNull);
    await tester.tap(downloads);
    await tester.pumpAndSettle();
    expect(find.byType(VideoDownloadsScreen), findsOneWidget);
    expect(drawer, findsNothing);
    expect(stack.canPop(), isFalse);
  });

  testWidgets('Comic and Video tabs preserve their route state', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final reduced = ValueNotifier(true);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced, screen: const MainScreen());

    final mainScreen = tester.element(find.byType(MainScreen));
    final navigation = AppNavigationScope.of(mainScreen);
    final navigationBar = find.byType(NavigationBar);

    Future<void> selectTab(IconData icon) async {
      await tester.tap(
        find.descendant(of: navigationBar, matching: find.byIcon(icon)),
      );
      await tester.pumpAndSettle();
    }

    await selectTab(Icons.menu_book_outlined);
    final comicNavigator = navigation.tabNavigator(1)!;
    comicNavigator.push<void>(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(
          body: Center(child: TextField(key: ValueKey('comic-detail-draft'))),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('comic-detail-draft')),
      'comic note',
    );

    await selectTab(Icons.video_library_outlined);
    final videoNavigator = navigation.tabNavigator(appVideoTabIndex)!;
    videoNavigator.push<void>(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(
          body: Center(child: TextField(key: ValueKey('video-detail-draft'))),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('video-detail-draft')),
      'video note',
    );

    await selectTab(Icons.menu_book_outlined);
    expect(
      tester
          .widget<EditableText>(
            find.descendant(
              of: find.byKey(const ValueKey('comic-detail-draft')),
              matching: find.byType(EditableText),
            ),
          )
          .controller
          .text,
      'comic note',
    );
    await selectTab(Icons.video_library_outlined);
    expect(videoNavigator.canPop(), isTrue);
    expect(
      tester
          .widget<EditableText>(
            find.descendant(
              of: find.byKey(const ValueKey('video-detail-draft')),
              matching: find.byType(EditableText),
            ),
          )
          .controller
          .text,
      'video note',
    );
    await selectTab(Icons.menu_book_outlined);
    expect(comicNavigator.canPop(), isTrue);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ComicScreen), findsOneWidget);
    expect(comicNavigator.canPop(), isFalse);
    expect(videoNavigator.canPop(), isTrue);

    await selectTab(Icons.video_library_outlined);
    expect(
      tester
          .widget<EditableText>(
            find.descendant(
              of: find.byKey(const ValueKey('video-detail-draft')),
              matching: find.byType(EditableText),
            ),
          )
          .controller
          .text,
      'video note',
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(VideoScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final foreground in ['home', 'detail', 'sheet']) {
    testWidgets(
      'Android back preserves the detail in an inactive tab ($foreground)',
      variant: TargetPlatformVariant.only(TargetPlatform.android),
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final reduced = ValueNotifier(false);
        addTearDown(reduced.dispose);
        await _pumpAudioScreen(
          tester,
          reduced,
          screen: const MainScreen(),
          theme: AppTheme.lightTheme(null),
        );
        final audioContext = tester.element(find.byType(AudioScreen));
        final l10n = S.of(audioContext);
        const backgroundLabel = 'Background Audio detail';
        _pushGlobalAudioDetail(audioContext, backgroundLabel);
        await tester.pumpAndSettle();

        await tester.tap(find.text(l10n.navSettings));
        await tester.pumpAndSettle();
        final settings = find.byType(SettingsScreen);
        expect(settings.hitTestable(), findsOneWidget);

        const foregroundLabel = 'Foreground Settings page';
        final foregroundPage = find.text(foregroundLabel);
        switch (foreground) {
          case 'detail':
            unawaited(
              pushBottomDockRoute(
                tester.element(settings),
                builder: (_) => const Scaffold(body: Text(foregroundLabel)),
              ),
            );
          case 'sheet':
            unawaited(
              showResponsiveBottomSheet<void>(
                context: tester.element(settings),
                builder: (_) =>
                    const SizedBox(height: 80, child: Text(foregroundLabel)),
              ),
            );
        }
        if (foreground != 'home') {
          await tester.pumpAndSettle();
          expect(foregroundPage.hitTestable(), findsOneWidget);
        }

        await _commitAndroidBackGesture(tester);

        expect(foregroundPage, findsNothing);
        expect(settings.hitTestable(), findsOneWidget);
        if (foreground == 'home') {
          expect(find.text(l10n.pressBackAgainToExit), findsOneWidget);
        }
        await tester.tap(find.text(l10n.navMy));
        await tester.pumpAndSettle();
        expect(find.text(backgroundLabel).hitTestable(), findsOneWidget);
      },
    );
  }

  testWidgets(
    'iOS edge back pops only the active tab detail',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final reduced = ValueNotifier(false);
      addTearDown(reduced.dispose);
      await _pumpAudioScreen(tester, reduced, screen: const MainScreen());

      final navigation = AppNavigationScope.of(
        tester.element(find.byType(MainScreen)),
      );
      final navigationBar = find.byType(NavigationBar);
      final audioNavigator = navigation.tabNavigator(appAudioTabIndex)!;

      unawaited(
        pushWorkDetailRoute(
          tester.element(find.byType(AudioScreen)),
          builder: (_) => const Scaffold(body: Text('Audio search')),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      unawaited(
        pushWorkDetailRoute(
          tester.element(find.text('Audio search')),
          builder: (_) => const Scaffold(body: Text('Audio work A')),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        ModalRoute.of(tester.element(find.text('Audio work A')))?.navigator,
        same(audioNavigator),
      );

      await tester.tap(
        find.descendant(
          of: navigationBar,
          matching: find.byIcon(Icons.menu_book_outlined),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      unawaited(
        pushWorkDetailRoute(
          tester.element(find.byType(ComicScreen)),
          builder: (_) => const Scaffold(body: Text('Comic detail')),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(
        find.descendant(
          of: navigationBar,
          matching: find.byIcon(Icons.library_music_outlined),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final gesture = await tester.startGesture(const Offset(2, 400));
      await gesture.moveBy(const Offset(180, 0));
      await tester.pump(const Duration(milliseconds: 16));
      expect(audioNavigator.userGestureInProgress, isTrue);
      await gesture.moveBy(const Offset(150, 0));
      await tester.pump(const Duration(milliseconds: 16));
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(find.text('Audio search'), findsOneWidget);
      expect(navigation.selectedIndex, appAudioTabIndex);

      await tester.tap(
        find.descendant(
          of: navigationBar,
          matching: find.byIcon(Icons.menu_book_outlined),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Comic detail'), findsOneWidget);
      expect(
        ModalRoute.of(tester.element(find.text('Comic detail')))?.isCurrent,
        isTrue,
      );
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(ComicScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  for (final size in [const Size(390, 844), const Size(1280, 720)]) {
    testWidgets('player work details preserve navigation animation at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final reduced = ValueNotifier(false);
      addTearDown(reduced.dispose);
      const track = AudioTrack(
        id: 'prompt-dock-track',
        title: 'Prompt dock work',
        url: 'https://example.invalid/prompt.mp3',
        workId: 42,
      );
      final detailApi = _PendingDetailsApi();
      await _pumpAudioScreen(
        tester,
        reduced,
        screen: const MainScreen(),
        track: track,
        detailApi: detailApi,
        playerWorkDetails: const PlayerWorkDetailsData(
          track: track,
          work: Work(id: 42, title: 'Prompt dock work'),
          fileTree: [],
          variants: [],
          fileTreeId: '42:prompt',
        ),
        artworkSeedLoader: _ImmediateArtworkSeedLoader(),
      );
      final navigation = size.width > size.height
          ? find.byType(NavigationRail)
          : find.byType(AppBottomDock);
      final navigationRect = tester.getRect(navigation);
      final miniRect = tester.getRect(find.byType(MiniPlayer));
      var playerExitCompleted = false;
      var requestsBeforeDetail = 0;
      Future<({int playerGone, int navigationShown})> measureTransition({
        bool checkDetailReadiness = false,
      }) async {
        int? playerGone;
        int? navigationShown;
        for (var frame = 0; frame < 50; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          if (checkDetailReadiness && !playerExitCompleted) {
            expect(detailApi.metadataRequests, requestsBeforeDetail);
          }
          final player = find.byType(AudioPlayerScreen);
          if (playerGone == null &&
              (player.evaluate().isEmpty ||
                  tester.getTopLeft(player).dy >= size.height - 8)) {
            playerGone = frame;
          }
          if (navigationShown == null && navigation.evaluate().isNotEmpty) {
            final bounds = tester.getRect(navigation);
            if (size.width > size.height
                ? bounds.right > 1
                : bounds.top < size.height - 1) {
              navigationShown = frame;
            }
          }
          if (playerGone != null && navigationShown != null) {
            return (playerGone: playerGone, navigationShown: navigationShown);
          }
        }
        throw TestFailure(
          'Player or navigation did not complete the transition',
        );
      }

      unawaited(
        openAudioPlayer<void>(tester.element(find.byType(AudioScreen))),
      );
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(AudioPlayerScreen))).pop();
      await tester.pump();
      final normalTransition = await measureTransition();
      await tester.pumpAndSettle();
      unawaited(
        openAudioPlayer<void>(tester.element(find.byType(AudioScreen))),
      );
      await tester.pumpAndSettle();
      final playerRoute =
          ModalRoute.of(tester.element(find.byType(AudioPlayerScreen)))!
              as TransitionRoute<dynamic>;
      unawaited(playerRoute.completed.then((_) => playerExitCompleted = true));
      requestsBeforeDetail = detailApi.metadataRequests;

      await tester.tap(
        find.byKey(
          ValueKey(
            size.width >= playerWideLayoutBreakpoint
                ? 'player-track-title-button-wide'
                : 'player-track-title-button',
          ),
        ),
      );
      await tester.pump();
      final detailTransition = await measureTransition(
        checkDetailReadiness: true,
      );
      expect(
        detailTransition.navigationShown - detailTransition.playerGone,
        lessThanOrEqualTo(
          normalTransition.navigationShown - normalTransition.playerGone + 1,
        ),
      );
      expect(find.byType(WorkDetailScreen), findsOneWidget);
      for (
        var frame = 0;
        frame < 50 && tester.getRect(navigation) != navigationRect;
        frame++
      ) {
        expect(detailApi.metadataRequests, requestsBeforeDetail);
        expect(find.byType(FileExplorerWidget), findsNothing);
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();
      expect(tester.getRect(navigation), navigationRect);
      expect(tester.getRect(find.byType(MiniPlayer)), miniRect);
      expect(detailApi.metadataRequests, greaterThan(requestsBeforeDetail));
      expect(find.byType(FileExplorerWidget), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in [const Size(390, 844), const Size(1280, 720)]) {
    testWidgets('player tag search matches work detail transition at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final reduced = ValueNotifier(false);
      addTearDown(reduced.dispose);
      const track = AudioTrack(
        id: 'tag-handoff-track',
        title: 'Tag handoff work',
        url: 'https://example.invalid/tag-handoff.mp3',
        workId: 42,
      );
      await _pumpAudioScreen(
        tester,
        reduced,
        screen: const MainScreen(),
        track: track,
        detailApi: _PendingDetailsApi(),
        playerWorkDetails: const PlayerWorkDetailsData(
          track: track,
          work: Work(
            id: 42,
            title: 'Tag handoff work',
            tags: [Tag(id: 999999, name: 'Player test tag')],
          ),
          fileTree: [],
          variants: [],
          fileTreeId: '42:tag-handoff',
        ),
        artworkSeedLoader: _ImmediateArtworkSeedLoader(),
      );
      final navigation = size.width > size.height
          ? find.byType(NavigationRail)
          : find.byType(AppBottomDock);

      Future<List<({double player, double page, Rect? navigation})>> sample(
        TransitionRoute<dynamic> player,
        TransitionRoute<dynamic> page,
      ) async {
        final playerAnimation = player.animation!;
        final pageAnimation = page.animation!;
        final frames = <({double player, double page, Rect? navigation})>[];
        for (var frame = 0; frame < 48; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          frames.add((
            player: playerAnimation.value,
            page: pageAnimation.value,
            navigation: navigation.evaluate().isEmpty
                ? null
                : tester.getRect(navigation),
          ));
        }
        return frames;
      }

      Future<TransitionRoute<dynamic>> openPlayer() async {
        unawaited(
          openAudioPlayer<void>(tester.element(find.byType(AudioScreen))),
        );
        await tester.pumpAndSettle();
        return ModalRoute.of(tester.element(find.byType(AudioPlayerScreen)))!
            as TransitionRoute<dynamic>;
      }

      final titlePlayer = await openPlayer();
      await tester.tap(
        find.byKey(
          ValueKey(
            size.width >= playerWideLayoutBreakpoint
                ? 'player-track-title-button-wide'
                : 'player-track-title-button',
          ),
        ),
      );
      await tester.pump();
      final detailRoute =
          ModalRoute.of(
                tester.element(
                  find.byType(WorkDetailScreen, skipOffstage: false),
                ),
              )!
              as TransitionRoute<dynamic>;
      final detailNavigator = detailRoute.navigator;
      final detailFrames = await sample(titlePlayer, detailRoute);
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(WorkDetailScreen))).pop();
      await tester.pumpAndSettle();

      final tagPlayer = await openPlayer();
      await tester.drag(
        find.byKey(
          ValueKey(
            size.width >= playerWideLayoutBreakpoint
                ? 'wide-right-pages'
                : 'compact-player-pages',
          ),
        ),
        Offset(size.width >= playerWideLayoutBreakpoint ? 450 : 320, 0),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Player test tag'));
      await tester.tap(find.text('Player test tag'));
      await tester.pump();
      final searchRoute =
          ModalRoute.of(
                tester.element(
                  find.byType(SearchResultScreen, skipOffstage: false),
                ),
              )!
              as TransitionRoute<dynamic>;
      final searchFrames = await sample(tagPlayer, searchRoute);

      for (var frame = 0; frame < detailFrames.length; frame++) {
        final detail = detailFrames[frame];
        final search = searchFrames[frame];
        expect(
          search.player,
          closeTo(detail.player, 0.02),
          reason: 'frame $frame',
        );
        expect(search.page, closeTo(detail.page, 0.02), reason: 'frame $frame');
        if (detail.navigation == null) {
          expect(search.navigation, isNull, reason: 'frame $frame');
        } else {
          expect(search.navigation, isNotNull, reason: 'frame $frame');
          expect(search.navigation!.left, closeTo(detail.navigation!.left, 1));
          expect(search.navigation!.top, closeTo(detail.navigation!.top, 1));
        }
      }
      await tester.pumpAndSettle();
      expect(find.byType(AudioPlayerScreen, skipOffstage: false), findsNothing);
      expect(searchRoute.navigator, same(detailNavigator));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('player details return from an immersive root route to Audio', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final reduced = ValueNotifier(false);
    addTearDown(reduced.dispose);
    const track = AudioTrack(
      id: 'handoff-track',
      title: 'Handoff work',
      url: 'https://example.invalid/handoff.mp3',
      workId: 42,
    );
    const work = Work(id: 42, title: 'Handoff work');
    await _pumpAudioScreen(
      tester,
      reduced,
      screen: const MainScreen(),
      track: track,
      playerWorkDetails: const PlayerWorkDetailsData(
        track: track,
        work: work,
        fileTree: [],
        variants: [],
        fileTreeId: '42:handoff',
      ),
      artworkSeedLoader: _ImmediateArtworkSeedLoader(),
    );

    final navigation = AppNavigationScope.of(
      tester.element(find.byType(MainScreen)),
    );
    unawaited(
      pushWorkDetailRoute(
        tester.element(find.byType(AudioScreen)),
        builder: (_) => const Scaffold(body: Text('Audio before player')),
      ),
    );
    await tester.pumpAndSettle();
    final navBar = find.byType(NavigationBar);
    await tester.tap(
      find.descendant(
        of: navBar,
        matching: find.byIcon(Icons.menu_book_outlined),
      ),
    );
    await tester.pump();
    expect(navigation.selectedIndex, 1);
    await tester.pump(const Duration(milliseconds: 500));
    final dockTop = tester.getTopLeft(find.byType(AppBottomDock)).dy;
    unawaited(
      AppNavigationScope.navigatorOf(
        tester.element(find.byType(ComicScreen)),
      ).push<void>(
        MaterialPageRoute<void>(
          settings: appImmersiveRouteSettings,
          builder: (_) => const Scaffold(body: Text('Comic reader')),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    unawaited(openAudioPlayer(tester.element(find.text('Comic reader'))));
    await tester.pumpAndSettle();
    expect(find.byType(AudioPlayerScreen), findsOneWidget);
    expect(navigation.selectedIndex, 1);
    final playerContext = tester.element(find.byType(AudioPlayerScreen));
    final playerRoute =
        ModalRoute.of(playerContext)! as TransitionRoute<dynamic>;
    var playerExitCompleted = false;
    unawaited(playerRoute.completed.then((_) => playerExitCompleted = true));
    expect(navigation.tabNavigator(appAudioTabIndex), isNotNull);
    expect(ModalRoute.of(playerContext)?.isCurrent, isTrue);
    expect(
      ProviderScope.containerOf(
        playerContext,
      ).read(playerWorkDetailsProvider).valueOrNull?.work.id,
      work.id,
    );

    await tester.tap(find.byKey(const ValueKey('player-track-title-button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(playerExitCompleted, isFalse);
    expect(find.byType(AppBottomDock), findsNothing);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(playerExitCompleted, isTrue);
    expect(tester.getTopLeft(find.byType(AppBottomDock)).dy, closeTo(844, 1));
    await tester.pump(const Duration(milliseconds: 80));
    expect(
      tester.getTopLeft(find.byType(AppBottomDock)).dy,
      greaterThan(dockTop),
    );
    expect(tester.getTopLeft(find.byType(AppBottomDock)).dy, lessThan(844));
    await tester.pump(const Duration(milliseconds: 520));
    expect(find.byType(WorkDetailScreen), findsOneWidget);
    expect(find.byType(AudioPlayerScreen), findsNothing);
    expect(find.text('Comic reader'), findsNothing);
    expect(navigation.selectedIndex, appAudioTabIndex);

    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Audio before player'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('subtitle import progress closes on the Audio tab navigator', (
    tester,
  ) async {
    final picker = _PendingSubtitleFolderPicker();
    FilePicker.platform = picker;
    final reduced = ValueNotifier(true);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced, screen: const MainScreen());
    final navigation = AppNavigationScope.of(
      tester.element(find.byType(MainScreen)),
    );
    navigation
        .tabNavigator(appAudioTabIndex)!
        .push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const SubtitleLibraryScreen(),
          ),
        );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final library = tester.state<SubtitleLibraryScreenState>(
      find.byType(SubtitleLibraryScreen),
    );
    library.importFromDrawer();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final l10n = S.of(tester.element(find.byType(SubtitleLibraryScreen)));
    await tester.tap(find.text(l10n.importFolder));
    await tester.pump();
    expect(picker.calls, 1);
    expect(find.byType(AlertDialog), findsOneWidget);

    picker.result.complete(null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(SubtitleLibraryScreen), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('full audio player hides the Dock and restores it on return', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final reduced = ValueNotifier(true);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(
      tester,
      reduced,
      screen: const MainScreen(),
      track: const AudioTrack(
        id: 'full-player-dock-track',
        title: 'Audio',
        url: 'https://example.invalid/audio.mp3',
      ),
    );

    expect(find.byType(NavigationBar).hitTestable(), findsOneWidget);
    final gesture = await tester.startGesture(
      tester.getCenter(
        find.byKey(const ValueKey('mini-player-upward-launcher')),
      ),
    );
    await gesture.moveBy(const Offset(0, -400));
    await tester.pump();
    await tester.pump();
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byType(AudioPlayerScreen), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(
      find.byType(NavigationBar, skipOffstage: false).hitTestable(),
      findsNothing,
    );
    expect(
      find.byType(NavigationRail, skipOffstage: false).hitTestable(),
      findsNothing,
    );

    final playerContext = tester.element(find.byType(AudioPlayerScreen));
    _pushGlobalAudioDetail(playerContext, 'Player work detail');
    await tester.pumpAndSettle();
    expect(find.text('Player work detail'), findsOneWidget);
    expect(find.byType(NavigationBar).hitTestable(), findsNothing);
    expect(find.byType(MiniPlayer, skipOffstage: false), findsNothing);
    Navigator.of(playerContext).pop();
    await tester.pumpAndSettle();
    expect(find.byType(AudioPlayerScreen), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    unawaited(
      showDialog<void>(
        context: playerContext,
        builder: (_) => const AlertDialog(content: Text('Player modal')),
      ),
    );
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byType(NavigationBar), findsNothing);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(NavigationBar), findsNothing);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar).hitTestable(), findsOneWidget);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      0,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Android back closes the full player before the tab detail',
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final reduced = ValueNotifier(false);
      addTearDown(reduced.dispose);
      await _pumpAudioScreen(
        tester,
        reduced,
        screen: const MainScreen(),
        theme: AppTheme.lightTheme(null),
        track: const AudioTrack(
          id: 'back-player-track',
          title: 'Back player track',
          url: 'https://example.invalid/audio.mp3',
        ),
      );
      _pushGlobalAudioDetail(
        tester.element(find.byType(AudioScreen)),
        'Detail below player',
      );
      await tester.pumpAndSettle();
      final detail = find.text('Detail below player');
      expect(detail.hitTestable(), findsOneWidget);
      final detailRoute = ModalRoute.of(tester.element(detail))!;

      await tester.tap(find.text('Back player track'));
      await tester.pumpAndSettle();
      expect(find.byType(AudioPlayerScreen), findsOneWidget);

      await _commitAndroidBackGesture(tester);

      expect(
        (
          playerVisible: find.byType(AudioPlayerScreen).evaluate().isNotEmpty,
          detailActive: detailRoute.isActive,
        ),
        (playerVisible: false, detailActive: true),
      );
      expect(detail.hitTestable(), findsOneWidget);

      await _commitAndroidBackGesture(tester);
      expect(detail, findsNothing);
      expect(find.byType(AudioScreen), findsOneWidget);
    },
  );

  testWidgets(
    'back cancels a player launch preview without popping the tab detail',
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final reduced = ValueNotifier(false);
      addTearDown(reduced.dispose);
      await _pumpAudioScreen(
        tester,
        reduced,
        screen: const MainScreen(),
        track: const AudioTrack(
          id: 'back-cancel-preview-track',
          title: 'Audio',
          url: 'https://example.invalid/audio.mp3',
        ),
      );
      final l10n = S.of(tester.element(find.byType(AudioScreen)));
      final navigation = AppNavigationScope.of(
        tester.element(find.byType(AudioScreen)),
      );
      const detailKey = ValueKey('preview-back-tab-detail');
      unawaited(
        pushWorkDetailRoute(
          tester.element(find.byType(AudioScreen)),
          builder: (_) => const Scaffold(
            body: Center(
              child: Text('Preview back tab detail', key: detailKey),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(detailKey), findsOneWidget);
      expect(navigation.tabNavigator(appAudioTabIndex)!.canPop(), isTrue);
      final detailRoute = ModalRoute.of(tester.element(find.byKey(detailKey)))!;
      expect(detailRoute.popGestureEnabled, isTrue);

      final gesture = await tester.startGesture(
        tester.getCenter(
          find.byKey(const ValueKey('mini-player-upward-launcher')),
        ),
      );
      await gesture.moveBy(const Offset(0, -120));
      await tester.pump();
      await tester.pump();
      expect(
        find.byType(AudioPlayerScreen, skipOffstage: false),
        findsOneWidget,
      );
      expect(detailRoute.popGestureEnabled, isFalse);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.byType(AudioPlayerScreen, skipOffstage: false), findsNothing);
      expect(find.byKey(detailKey), findsOneWidget);
      expect(navigation.tabNavigator(appAudioTabIndex)!.canPop(), isTrue);
      expect(find.text(l10n.pressBackAgainToExit), findsNothing);

      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(find.byType(AudioPlayerScreen), findsNothing);
      expect(find.byKey(detailKey), findsOneWidget);
      expect(detailRoute.popGestureEnabled, isTrue);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(detailKey), findsNothing);
      expect(find.byType(AudioScreen), findsOneWidget);
      expect(find.text(l10n.pressBackAgainToExit), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'player launch preview shields taps after covering the tab detail',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final reduced = ValueNotifier(false);
      addTearDown(reduced.dispose);
      await _pumpAudioScreen(
        tester,
        reduced,
        screen: const MainScreen(),
        track: const AudioTrack(
          id: 'preview-hit-shield-track',
          title: 'Audio',
          url: 'https://example.invalid/audio.mp3',
        ),
      );

      var taps = 0;
      const targetKey = ValueKey('preview-covered-tap-target');
      unawaited(
        pushWorkDetailRoute(
          tester.element(find.byType(AudioScreen)),
          builder: (_) => Scaffold(
            body: Center(
              child: GestureDetector(
                key: targetKey,
                behavior: HitTestBehavior.opaque,
                onTap: () => taps++,
                child: const SizedBox(
                  width: 180,
                  height: 80,
                  child: Center(child: Text('Covered page action')),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(targetKey).hitTestable(), findsOneWidget);
      final targetCenter = tester.getCenter(find.byKey(targetKey));
      final gesture = await tester.startGesture(
        tester.getCenter(
          find.byKey(const ValueKey('mini-player-upward-launcher')),
        ),
      );
      await gesture.moveBy(const Offset(0, -120));
      await tester.pump();
      await tester.pump();
      expect(
        find.byType(AudioPlayerScreen, skipOffstage: false),
        findsOneWidget,
      );

      await gesture.moveBy(const Offset(0, -600));
      await tester.pump();
      expect(
        tester
            .getTopLeft(
              find.byKey(
                const ValueKey('player-route-vertical-translation'),
                skipOffstage: false,
              ),
            )
            .dy,
        lessThan(targetCenter.dy),
      );
      await tester.tapAt(targetCenter);
      await tester.pump();
      expect(taps, 0);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.byType(AudioPlayerScreen), findsOneWidget);
      expect(taps, 0);

      Navigator.of(tester.element(find.byType(AudioPlayerScreen))).pop();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  for (final size in [const Size(390, 844), const Size(1280, 720)]) {
    testWidgets(
      'Mini Player preview cancel and fast handoff preserve navigation at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final reduced = ValueNotifier(false);
        addTearDown(reduced.dispose);
        await _pumpAudioScreen(
          tester,
          reduced,
          screen: const MainScreen(),
          track: AudioTrack(
            id: 'interactive-player-dock-track-$size',
            title: 'Audio',
            url: 'https://example.invalid/audio.mp3',
          ),
        );

        final landscape = size.width > size.height;
        final dock = find.byType(AppBottomDock, skipOffstage: false);
        final rail = find.byType(NavigationRail, skipOffstage: false);
        final navigation = landscape ? rail : dock;
        final mini = find.byType(MiniPlayer, skipOffstage: false);
        final launcher = find.byKey(
          const ValueKey('mini-player-upward-launcher'),
        );
        final initialNavigationRect = tester.getRect(navigation);
        final initialMiniRect = tester.getRect(mini);
        final miniState = tester.state(mini);

        final cancelledGesture = await tester.startGesture(
          tester.getCenter(launcher),
        );
        await cancelledGesture.moveBy(const Offset(0, -120));
        await tester.pump();
        await tester.pump();
        expect(
          find.byType(AudioPlayerScreen, skipOffstage: false),
          findsOneWidget,
        );
        await tester.pump(const Duration(milliseconds: 240));
        expect(navigation, findsOneWidget);
        expect(tester.state(mini), same(miniState));
        if (landscape) {
          expect(tester.getRect(rail), initialNavigationRect);
          expect(navigation.hitTestable(), findsNothing);
          expect(tester.getTopLeft(mini).dy, greaterThan(initialMiniRect.top));
        } else {
          expect(tester.getTopLeft(dock).dy, closeTo(size.height, 0.01));
        }
        expect(mini.hitTestable(), findsNothing);

        await cancelledGesture.cancel();
        await tester.pumpAndSettle();
        expect(navigation.hitTestable(), findsOneWidget);
        expect(launcher.hitTestable(), findsOneWidget);
        final restoredNavigationRect = tester.getRect(navigation);
        expect(
          restoredNavigationRect.left,
          closeTo(initialNavigationRect.left, 0.01),
        );
        expect(
          restoredNavigationRect.top,
          closeTo(initialNavigationRect.top, 0.01),
        );
        expect(
          restoredNavigationRect.size.width,
          closeTo(initialNavigationRect.width, 0.01),
        );
        expect(
          restoredNavigationRect.size.height,
          closeTo(initialNavigationRect.height, 0.01),
        );
        final restoredMiniRect = tester.getRect(mini);
        expect(restoredMiniRect.left, closeTo(initialMiniRect.left, 0.01));
        expect(restoredMiniRect.top, closeTo(initialMiniRect.top, 0.01));
        expect(
          restoredMiniRect.size.width,
          closeTo(initialMiniRect.width, 0.01),
        );
        expect(
          restoredMiniRect.size.height,
          closeTo(initialMiniRect.height, 0.01),
        );
        expect(tester.state(mini), same(miniState));

        final gesture = await tester.startGesture(tester.getCenter(launcher));
        await gesture.moveBy(const Offset(0, -600));
        await tester.pump();
        await tester.pump();
        await tester.pump();
        final preview = find.byType(AudioPlayerScreen, skipOffstage: false);
        final previewState = tester.state(preview);
        expect(
          (ModalRoute.of(tester.element(preview))!
                  as AudioPlayerPageRoute<void>)
              .skipInitialTransition,
          isFalse,
        );

        await gesture.up();
        var handedOff = false;
        for (var frame = 0; frame < 30; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          final player = find.byType(AudioPlayerScreen, skipOffstage: false);
          if (player.evaluate().isEmpty) continue;
          final route = ModalRoute.of(tester.element(player));
          if (route is! AudioPlayerPageRoute<void> ||
              !route.skipInitialTransition) {
            continue;
          }
          expect(tester.state(player), same(previewState));
          expect(
            tester
                .getTopLeft(
                  find.byKey(
                    const ValueKey('player-route-vertical-translation'),
                    skipOffstage: false,
                  ),
                )
                .dy,
            closeTo(0, 0.01),
          );
          expect(dock, findsNothing);
          if (landscape) {
            expect(rail, findsOneWidget);
            expect(tester.getRect(rail), initialNavigationRect);
            expect(rail.hitTestable(), findsNothing);
          } else {
            expect(rail, findsNothing);
          }
          handedOff = true;
          break;
        }
        expect(handedOff, isTrue);
        await tester.pumpAndSettle();
        expect(find.byType(AudioPlayerScreen), findsOneWidget);
        expect(dock, findsNothing);
        if (landscape) {
          expect(rail, findsOneWidget);
          expect(tester.getRect(rail), initialNavigationRect);
          expect(rail.hitTestable(), findsNothing);
        } else {
          expect(rail, findsNothing);
        }

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(AudioPlayerScreen), findsNothing);
        expect(navigation.hitTestable(), findsOneWidget);
        expect(launcher.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'interactive preview aborts cleanly when its Mini Player changes',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final reduced = ValueNotifier(false);
      addTearDown(reduced.dispose);
      final tracks = StreamController<AudioTrack?>();
      addTearDown(tracks.close);
      const firstTrack = AudioTrack(
        id: 'preview-track-first',
        title: 'First track',
        url: 'https://example.invalid/first.mp3',
      );
      const secondTrack = AudioTrack(
        id: 'preview-track-second',
        title: 'Second track',
        url: 'https://example.invalid/second.mp3',
      );
      await _pumpAudioScreen(
        tester,
        reduced,
        screen: const MainScreen(),
        track: firstTrack,
        currentTrackStream: tracks.stream,
      );
      tracks.add(firstTrack);
      await tester.pumpAndSettle();

      final launcher = find.byKey(
        const ValueKey('mini-player-upward-launcher'),
      );
      final gesture = await tester.startGesture(tester.getCenter(launcher));
      await gesture.moveBy(const Offset(0, -120));
      await tester.pump();
      await tester.pump();
      expect(
        find.byType(AudioPlayerScreen, skipOffstage: false),
        findsOneWidget,
      );

      tracks.add(secondTrack);
      await tester.pumpAndSettle();
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(find.byType(AudioPlayerScreen, skipOffstage: false), findsNothing);
      expect(find.text('Second track'), findsOneWidget);
      expect(find.byType(NavigationBar).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);

      final removingGesture = await tester.startGesture(
        tester.getCenter(launcher),
      );
      await removingGesture.moveBy(const Offset(0, -120));
      await tester.pump();
      await tester.pump();
      expect(
        find.byType(AudioPlayerScreen, skipOffstage: false),
        findsOneWidget,
      );

      tracks.add(null);
      await tester.pumpAndSettle();
      await removingGesture.cancel();
      await tester.pumpAndSettle();
      expect(find.byType(AudioPlayerScreen, skipOffstage: false), findsNothing);
      expect(find.byType(MiniPlayer, skipOffstage: false), findsNothing);
      expect(find.byType(NavigationBar).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Dock tab switch remains usable after the player closes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final reduced = ValueNotifier(false);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(
      tester,
      reduced,
      screen: const MainScreen(),
      theme: AppTheme.lightTheme(null),
      track: const AudioTrack(
        id: 'player-close-dock-track',
        title: 'Audio',
        url: 'https://example.invalid/audio.mp3',
      ),
    );

    await tester.tap(find.byKey(const ValueKey('mini-player-upward-launcher')));
    await tester.pumpAndSettle();
    final playerContext = tester.element(find.byType(AudioPlayerScreen));
    _pushGlobalAudioDetail(playerContext, 'Player work detail');
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsNothing);
    Navigator.of(playerContext).pop();
    await tester.pumpAndSettle();
    Navigator.of(playerContext).pop();
    await tester.pumpAndSettle();

    final navigation = find.byType(NavigationBar);
    await tester.tap(
      find.descendant(
        of: navigation,
        matching: find.byIcon(Icons.settings_outlined),
      ),
    );
    await tester.pump();
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 20));
      expect(navigation.hitTestable(), findsOneWidget);
      expect(tester.widget<NavigationBar>(navigation).selectedIndex, 3);
    }
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('modal routes block Dock tab changes until dismissed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final reduced = ValueNotifier(true);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced, screen: const MainScreen());

    final navigation = find.byType(NavigationBar);
    final settings = find.descendant(
      of: navigation,
      matching: find.byIcon(Icons.settings_outlined),
    );
    final settingsCenter = tester.getCenter(settings);
    final mainContext = tester.element(find.byType(MainScreen));
    unawaited(
      showDialog<void>(
        context: mainContext,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          content: const Text('Dock blocking modal'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close modal'),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Dock blocking modal'), findsOneWidget);
    expect(navigation.hitTestable(), findsNothing);
    await tester.tapAt(settingsCenter);
    await tester.pumpAndSettle();
    expect(find.text('Dock blocking modal'), findsOneWidget);
    expect(tester.widget<NavigationBar>(navigation).selectedIndex, 0);

    await tester.tap(find.text('Close modal'));
    await tester.pumpAndSettle();
    expect(navigation.hitTestable(), findsOneWidget);
    await tester.tap(settings);
    await tester.pumpAndSettle();
    expect(tester.widget<NavigationBar>(navigation).selectedIndex, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('closing a modal cannot dismiss the detail beneath it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final reduced = ValueNotifier(false);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced, screen: const MainScreen());
    _pushGlobalAudioDetail(
      tester.element(find.byType(WorksScreen)),
      'Retained detail',
    );
    await tester.pumpAndSettle();

    final detailContext = tester.element(find.text('Retained detail'));
    final navigation = find.byType(NavigationBar);
    final dockPoint = tester.getCenter(
      find.descendant(
        of: navigation,
        matching: find.byIcon(Icons.settings_outlined),
      ),
    );
    unawaited(
      showDialog<void>(
        context: detailContext,
        builder: (_) => const AlertDialog(content: Text('Dismissible modal')),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tapAt(dockPoint);
    await tester.pump();
    expect(AppNavigationScope.of(detailContext).popupRoute?.isCurrent, isFalse);
    await tester.tapAt(dockPoint);
    await tester.pumpAndSettle();

    expect(find.text('Dismissible modal'), findsNothing);
    expect(find.text('Retained detail'), findsOneWidget);
    expect(navigation.hitTestable(), findsOneWidget);
    expect(tester.widget<NavigationBar>(navigation).selectedIndex, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('modal routes hide the hovered global volume slider', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final reduced = ValueNotifier(true);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(
      tester,
      reduced,
      screen: const MainScreen(),
      track: const AudioTrack(
        id: 'volume-modal-track',
        title: 'Audio',
        url: 'https://example.invalid/audio.mp3',
      ),
    );

    final volumeControl = find.byType(VolumeControl);
    final volumeCenter = tester.getCenter(volumeControl);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: volumeCenter);
    await mouse.moveTo(volumeCenter);
    await tester.pump();
    final slider = find.descendant(
      of: find.byType(CompositedTransformFollower),
      matching: find.byType(Slider),
    );
    expect(slider.hitTestable(), findsOneWidget);
    await mouse.moveTo(tester.getCenter(slider));
    await tester.pump();

    final mainContext = tester.element(find.byType(MainScreen));
    unawaited(
      showDialog<void>(
        context: mainContext,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          content: const Text('Volume modal'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close modal'),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Volume modal'), findsOneWidget);
    expect(slider, findsNothing);
    expect(slider.hitTestable(), findsNothing);
    await tester.tap(find.text('Close modal'));
    await tester.pumpAndSettle();
    final navigation = find.byType(NavigationBar);
    expect(navigation.hitTestable(), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: navigation,
        matching: find.byIcon(Icons.settings_outlined),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<NavigationBar>(navigation).selectedIndex, 3);

    await mouse.moveTo(Offset.zero);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 101));
    expect(tester.takeException(), isNull);
  });

  for (final reducedMotion in [false, true]) {
    for (final size in [const Size(390, 844), const Size(1000, 600)]) {
      testWidgets(
        'main navigation animates or snaps and retains state ($size, reduced=$reducedMotion)',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final reduced = ValueNotifier(reducedMotion);
          addTearDown(reduced.dispose);
          await _pumpAudioScreen(tester, reduced, screen: const MainScreen());
          final audioState = tester.state(find.byType(AudioScreen));
          final start = tester.getRect(find.byType(AudioScreen));
          final navigation = size.width > size.height
              ? find.byType(NavigationRail)
              : find.byType(NavigationBar);
          await tester.tap(
            find.descendant(
              of: navigation,
              matching: find.byIcon(Icons.settings_outlined),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          final settingsCards = find.descendant(
            of: find.byType(SettingsScreen),
            matching: find.byType(SettingsSectionList),
          );
          if (reducedMotion) {
            expect(
              tester.getRect(find.byType(SettingsScreen)).left,
              closeTo(start.left, .1),
            );
          }
          expect(settingsCards, reducedMotion ? findsWidgets : findsNothing);
          final pages = tester
              .widget<PageView>(find.byKey(const ValueKey('main-tab-pages')))
              .controller!;
          if (reducedMotion) {
            expect(pages.page, 3);
          } else {
            expect(pages.page, inExclusiveRange(0, 3));
          }
          await tester.pumpAndSettle();
          expect(settingsCards, findsWidgets);
          final settingsState = tester.state(find.byType(SettingsScreen));
          expect(
            tester.getRect(find.byType(SettingsScreen)).left,
            closeTo(start.left, .1),
          );
          await tester.tap(
            find.descendant(
              of: navigation,
              matching: find.byIcon(Icons.library_music_outlined),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.state(find.byType(AudioScreen)), same(audioState));
          await tester.tap(
            find.descendant(
              of: navigation,
              matching: find.byIcon(Icons.settings_outlined),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          expect(
            tester.state(find.byType(SettingsScreen, skipOffstage: false)),
            same(settingsState),
          );
          await tester.pumpAndSettle();
          expect(settingsCards, findsWidgets);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  for (final size in [const Size(390, 844), const Size(1000, 600)]) {
    testWidgets('main navigation retains Audio state at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final reduced = ValueNotifier(true);
      addTearDown(reduced.dispose);
      await _pumpAudioScreen(tester, reduced, screen: const MainScreen());
      final container = ProviderScope.containerOf(
        tester.element(find.byType(AudioScreen)),
      );
      final navigation = size.width > size.height
          ? find.byType(NavigationRail)
          : find.byType(NavigationBar);
      if (size.width > size.height) {
        expect(
          tester.widget<NavigationRail>(navigation).destinations.length,
          4,
        );
      } else {
        expect(
          tester
              .widget<NavigationBar>(navigation)
              .destinations
              .map((item) => (item as NavigationDestination).label),
          ['Audio', 'Comics', 'Videos', 'Settings'],
        );
      }
      final scroll = tester
          .widget<CustomScrollView>(
            find.descendant(
              of: find.byType(WorksScreen),
              matching: find.byType(CustomScrollView),
            ),
          )
          .controller!;
      scroll.jumpTo(400);
      await tester.pumpAndSettle();
      final offset = scroll.offset;
      _advancedSearch(tester);
      await tester.pumpAndSettle();
      expect(find.byType(GlobalAudioPlayerWrapper), findsOneWidget);
      expect(navigation.hitTestable(), findsOneWidget);
      expect(
        size.width > size.height
            ? find.byType(NavigationBar)
            : find.byType(NavigationRail),
        findsNothing,
      );
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(scroll.offset, offset);
      scroll.jumpTo(0);
      await tester.pumpAndSettle();
      _requestAudioPage(tester, 'history');
      await tester.pumpAndSettle();
      final history = tester.state(find.byType(HistoryScreen));
      final refresh = container.read(settingsCacheRefreshTriggerProvider);
      await tester.tap(
        find.descendant(
          of: navigation,
          matching: find.byIcon(Icons.settings_outlined),
        ),
      );
      await tester.pumpAndSettle();
      expect(container.read(settingsCacheRefreshTriggerProvider), refresh + 1);
      await tester.tap(
        find.descendant(
          of: navigation,
          matching: find.byIcon(Icons.library_music_outlined),
        ),
      );
      await tester.pumpAndSettle();
      expect(_pages(tester).page!.round(), 2);
      expect(tester.state(find.byType(HistoryScreen)), same(history));
      expect(tester.takeException(), isNull);
    });
  }

  for (final subtitles in [false, true]) {
    testWidgets(
      'local search tools remain usable at 320px, subtitles=$subtitles',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final reduced = ValueNotifier(true);
        addTearDown(reduced.dispose);
        final screen = subtitles
            ? const SubtitleLibraryScreen()
            : const LocalDownloadsScreen();
        await _pumpAudioScreen(
          tester,
          reduced,
          screen: screen,
          settle: !subtitles,
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        final tooltip = subtitles
            ? 'Search subtitles...'
            : 'Search downloaded works...';
        await tester.tap(find.byTooltip(tooltip));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(TextField), findsOneWidget);
        await tester.enterText(find.byType(TextField), 'test');
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
        expect(find.byTooltip('Search online works'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('audio destinations slide in and retain visited content', (
    tester,
  ) async {
    final reduced = ValueNotifier(false);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AudioScreen)),
    );
    (container.read(historyProvider.notifier) as _History).populate();
    (container.read(myReviewsProvider.notifier) as _Reviews).populate();
    _requestAudioPage(tester, 'history');
    await tester.pump();
    expect(_pages(tester).page, lessThan(2));
    expect(_library(tester).title, 'History');
    expect(find.text('History 0'), findsNothing);
    expect(find.text('Marked 0', skipOffstage: false), findsNothing);
    await tester.pumpAndSettle();
    expect(_pages(tester).page, 2);
    expect(find.text('History 0'), findsOneWidget);
    final history = tester.state(find.byType(HistoryScreen));
    await tester.pump(const Duration(milliseconds: 100));
    expect(_pages(tester).page, 2);
    _requestAudioPage(tester, 'onlineMarks');
    await tester.pump();
    expect(_pages(tester).page, greaterThan(1));
    await tester.pumpAndSettle();
    expect(find.text('Marked 0'), findsOneWidget);
    _requestAudioPage(tester, 'history');
    await tester.pumpAndSettle();
    expect(_pages(tester).page, 2);
    expect(tester.state(find.byType(HistoryScreen)), same(history));
    expect(tester.takeException(), isNull);
  });

  testWidgets('rapid sidebar selections only build the final new page', (
    tester,
  ) async {
    final reduced = ValueNotifier(false);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AudioScreen)),
    );
    (container.read(historyProvider.notifier) as _History).populate();
    (container.read(myReviewsProvider.notifier) as _Reviews).populate();
    _requestAudioPage(tester, 'onlineMarks');
    _requestAudioPage(tester, 'history');
    await tester.pump();
    expect(_pages(tester).page, lessThan(2));
    expect(_library(tester).title, 'History');
    expect(find.text('History 0'), findsNothing);
    expect(find.text('Marked 0', skipOffstage: false), findsNothing);
    await tester.pumpAndSettle();
    expect(_pages(tester).page, 2);
    expect(find.text('History 0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('distant Audio selections only initialize the chosen library', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('my_tabs_show_playlists', true);
    await prefs.setBool('my_tabs_show_subtitle_library', true);
    final reduced = ValueNotifier(false);
    addTearDown(reduced.dispose);
    await _pumpAudioScreen(tester, reduced);
    _requestAudioPage(tester, 'subtitleLibrary');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.byType(SubtitleLibraryScreen), findsOneWidget);
    expect(find.byType(HistoryScreen, skipOffstage: false), findsNothing);
    expect(find.byType(PlaylistsScreen, skipOffstage: false), findsNothing);
    expect(
      find.byType(LocalDownloadsScreen, skipOffstage: false),
      findsNothing,
    );
    final library = tester.state(find.byType(SubtitleLibraryScreen));
    _requestAudioPage(tester, 'home');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    _requestAudioPage(tester, 'subtitleLibrary');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(tester.state(find.byType(SubtitleLibraryScreen)), same(library));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  for (final size in [const Size(390, 844), const Size(1000, 600)]) {
    testWidgets('main destinations slide and keep lazy state ($size)', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final reduced = ValueNotifier(false);
      addTearDown(reduced.dispose);
      await _pumpAudioScreen(tester, reduced, screen: const MainScreen());
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MainScreen)),
      );
      expect(container.exists(videoClientProvider), isFalse);
      expect(container.exists(videoLibraryProvider), isFalse);
      expect(container.exists(videoDownloadsProvider), isFalse);
      final pagesFinder = find.byKey(const ValueKey('main-tab-pages'));
      final pages = tester.widget<PageView>(pagesFinder).controller!;
      final navigation = size.width > size.height
          ? find.byType(NavigationRail)
          : find.byType(NavigationBar);
      void select(int index) {
        if (size.width > size.height) {
          tester.widget<NavigationRail>(navigation).onDestinationSelected!(
            index,
          );
        } else {
          tester.widget<NavigationBar>(navigation).onDestinationSelected!(
            index,
          );
        }
      }

      final audioState = tester.state(find.byType(AudioScreen));
      select(3);
      await tester.pump();
      expect(pages.page, lessThan(3));
      expect(find.byType(SettingsSectionList), findsNothing);
      expect(find.byType(ComicScreen, skipOffstage: false), findsNothing);
      expect(find.byType(VideoScreen, skipOffstage: false), findsNothing);
      await tester.pumpAndSettle();
      expect(pages.page, 3);
      expect(find.byType(SettingsSectionList), findsWidgets);
      await tester.drag(pagesFinder, const Offset(600, 0));
      await tester.pumpAndSettle();
      expect(pages.page, 3);
      select(0);
      await tester.pump();
      expect(pages.page, greaterThan(0));
      await tester.pumpAndSettle();
      expect(pages.page, 0);
      expect(tester.state(find.byType(AudioScreen)), same(audioState));
      expect(container.exists(videoClientProvider), isFalse);
      expect(container.exists(videoLibraryProvider), isFalse);
      expect(container.exists(videoDownloadsProvider), isFalse);
      expect(tester.takeException(), isNull);
    });
  }
}
