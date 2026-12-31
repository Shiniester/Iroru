import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide LocalHistoryEntry;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:iroru/l10n/app_localizations.dart';
import 'package:iroru/src/models/audio_slice.dart';
import 'package:iroru/src/models/audio_track.dart';
import 'package:iroru/src/models/download_task_change.dart';
import 'package:iroru/src/models/download_task.dart';
import 'package:iroru/src/models/lyric/lyric_line.dart';
import 'package:iroru/src/models/work.dart';
import 'package:iroru/src/providers/audio_provider.dart';
import 'package:iroru/src/providers/auth_provider.dart';
import 'package:iroru/src/providers/download_provider.dart';
import 'package:iroru/src/providers/local_favorites_provider.dart';
import 'package:iroru/src/providers/lyric_provider.dart';
import 'package:iroru/src/providers/update_provider.dart';
import 'package:iroru/src/services/audio_player_service.dart';
import 'package:iroru/src/services/downloaded_file_state_scanner.dart';
import 'package:iroru/src/services/kikoeru_api_service.dart'
    show KikoeruApiService;
import 'package:iroru/src/services/local_history_database.dart';
import 'package:iroru/src/services/storage_service.dart';
import 'package:iroru/src/utils/audio_source_headers.dart';
import 'package:iroru/src/utils/file_tree_utils.dart';
import 'package:iroru/src/videos/ui/file_video_playback_screen.dart';
import 'package:iroru/src/videos/ui/video_playback_panel.dart';
import 'package:iroru/src/videos/video_library.dart';
import 'package:iroru/src/videos/video_models.dart';
import 'package:iroru/src/videos/video_player_platform.dart';
import 'package:iroru/src/videos/video_providers.dart';
import 'package:iroru/src/widgets/app_navigation_scope.dart';
import 'package:iroru/src/widgets/app_navigation_shell.dart';
import 'package:iroru/src/widgets/app_bottom_dock_transition.dart';
import 'package:iroru/src/widgets/file_explorer_widget.dart';
import 'package:iroru/src/widgets/mini_player.dart';
import 'package:iroru/src/widgets/offline_file_explorer_widget.dart';
import 'package:iroru/src/widgets/local_favorite_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'local_history_database_fake.dart';
import '../helpers/fake_local_favorites_database.dart';

const _audioTrack = AudioTrack(
  id: 'background-audio',
  title: 'Background audio',
  url: 'https://example.invalid/audio.mp3',
);

class _TestAuth extends StateNotifier<AuthState> implements AuthNotifier {
  _TestAuth([super.state = const AuthState()]);

  void setHost(String host) => state = state.copyWith(host: host);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _OnlineVideoTreeApi extends KikoeruApiService {
  _OnlineVideoTreeApi(this.files);

  final List<dynamic> files;

  @override
  Future<List<dynamic>> getWorkTracks(
    int workId, {
    bool forceRefresh = false,
  }) async => files;
}

class _EmptyDownloadRepository extends Fake implements DownloadTaskRepository {
  _EmptyDownloadRepository([this.task]);

  final DownloadTask? task;

  @override
  Stream<DownloadTaskChange> get taskChangesStream => const Stream.empty();

  @override
  DownloadTask? taskById(String taskId) => task?.id == taskId ? task : null;
}

class _GatedVideoLibrary extends VideoLibrary {
  _GatedVideoLibrary({required SharedPreferences preferences})
    : super(
        preferences: preferences,
        historyDatabase: FakeLocalHistoryDatabase(),
      );

  final _ready = Completer<void>();

  void completeInitialization() => _ready.complete();

  @override
  Future<void> initialize() async {
    await _ready.future;
    await super.initialize();
  }
}

class _TrackingVideoLibrary extends VideoLibrary {
  _TrackingVideoLibrary({
    required super.preferences,
    required super.historyDatabase,
  });

  int positionForCount = 0;
  int savePositionCount = 0;

  @override
  Duration positionFor(String videoId) {
    positionForCount++;
    return super.positionFor(videoId);
  }

  @override
  Future<void> savePosition(
    String videoId,
    Duration position, {
    Map<String, Object?> details = const {},
    DateTime? playedAt,
  }) {
    savePositionCount++;
    return super.savePosition(
      videoId,
      position,
      details: details,
      playedAt: playedAt,
    );
  }
}

class _PlaybackSession implements VideoPlaybackSession {
  final ValueNotifier<VideoPlaybackSnapshot> _snapshot = ValueNotifier(
    const VideoPlaybackSnapshot(),
  );
  VideoStream? lastStream;
  bool failNextLoad = false;
  int loadStreamCount = 0;
  int loadFileCount = 0;
  int playCount = 0;
  int pauseCount = 0;
  int disposeCount = 0;
  String? lastFilePath;
  Completer<void>? nextStreamLoad;
  final streamPositions = <Duration>[];
  final filePositions = <Duration>[];

  void reportPlaybackError() {
    _snapshot.value = _snapshot.value.copyWith(
      error: 'controlled playback failure',
    );
  }

  @override
  ValueListenable<VideoPlaybackSnapshot> get snapshot => _snapshot;

  @override
  Widget buildSurface({required double aspectRatio}) =>
      const ColoredBox(color: Colors.black);

  @override
  Future<void> loadStream(
    VideoStream stream, {
    required Duration position,
    required double volume,
  }) async {
    loadStreamCount++;
    lastStream = stream;
    streamPositions.add(position);
    final gate = nextStreamLoad;
    nextStreamLoad = null;
    if (gate != null) {
      _snapshot.value = _snapshot.value.copyWith(
        position: Duration.zero,
        playing: false,
      );
      await gate.future;
    }
    if (failNextLoad) {
      failNextLoad = false;
      throw StateError('controlled load failure');
    }
    _snapshot.value = _snapshot.value.copyWith(
      position: position,
      buffering: false,
      clearError: true,
    );
  }

  @override
  Future<void> loadFile(
    String path, {
    required Duration position,
    required double volume,
  }) async {
    loadFileCount++;
    lastFilePath = path;
    filePositions.add(position);
    _snapshot.value = _snapshot.value.copyWith(
      position: position,
      buffering: false,
      clearError: true,
    );
  }

  @override
  Future<void> play() async {
    playCount++;
    _snapshot.value = _snapshot.value.copyWith(playing: true);
  }

  @override
  Future<void> pause() async {
    pauseCount++;
    _snapshot.value = _snapshot.value.copyWith(playing: false);
  }

  @override
  Future<void> seek(Duration position) async {
    _snapshot.value = _snapshot.value.copyWith(position: position);
  }

  @override
  Future<void> setRate(double rate) async {
    _snapshot.value = _snapshot.value.copyWith(rate: rate);
  }

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> selectAudioTrack(String id) async {}

  @override
  Future<void> selectSubtitleTrack(String id) async {}

  @override
  Future<void> dispose() async {
    disposeCount++;
    _snapshot.dispose();
  }
}

class _TabHost extends StatelessWidget {
  const _TabHost({
    required this.navigation,
    required this.openWorkVideo,
    required this.openCatalogVideo,
  });

  final AppNavigationController navigation;
  final ValueChanged<BuildContext> openWorkVideo;
  final ValueChanged<BuildContext> openCatalogVideo;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: navigation,
    builder: (context, _) => IndexedStack(
      index: navigation.selectedIndex,
      children: [
        for (var index = 0; index < appTabCount; index++)
          Navigator(
            key: navigation.tabNavigatorKey(index),
            observers: [navigation.tabObserver(index)],
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (context) => switch (index) {
                appAudioTabIndex => _TabHome(
                  buttonText: 'Open work video',
                  onPressed: () => openWorkVideo(context),
                ),
                appVideoTabIndex => _TabHome(
                  buttonText: 'Open catalog video',
                  onPressed: () => openCatalogVideo(context),
                ),
                _ => Scaffold(body: Center(child: Text('Tab $index'))),
              },
            ),
          ),
      ],
    ),
  );
}

class _TabHome extends StatelessWidget {
  const _TabHome({required this.buttonText, required this.onPressed});

  final String buttonText;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: TextButton(onPressed: onPressed, child: Text(buttonText)),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  testWidgets(
    'work video playback stays on audio stack, restores platform ownership, and uses manual fullscreen',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final previousHitTestWarning =
          WidgetController.hitTestWarningShouldBeFatal;
      WidgetController.hitTestWarningShouldBeFatal = true;
      try {
        tester.view
          ..physicalSize = const Size(640, 360)
          ..devicePixelRatio = 1
          ..padding = const FakeViewPadding(top: 24, bottom: 24)
          ..viewPadding = const FakeViewPadding(top: 24, bottom: 24);
        addTearDown(tester.view.reset);
        SharedPreferences.setMockInitialValues({
          'video_player_v1_auto_fullscreen': true,
        });

        const mediaChannel = MethodChannel('test/work-video-platform');
        const pipChannel = MethodChannel('test/work-video-pip');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final platformCalls = <String>[];
        messenger.setMockMethodCallHandler(mediaChannel, (call) async {
          platformCalls.add(call.method);
          if (call.method == 'initialize') {
            return {'brightness': false, 'pictureInPicture': false};
          }
          return null;
        });
        messenger.setMockMethodCallHandler(pipChannel, (_) async => null);
        messenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (_) async => null,
        );
        addTearDown(() {
          messenger.setMockMethodCallHandler(mediaChannel, null);
          messenger.setMockMethodCallHandler(pipChannel, null);
          messenger.setMockMethodCallHandler(SystemChannels.platform, null);
        });

        final preferences = await SharedPreferences.getInstance();
        await StorageService.initCritical(preferences: preferences);
        final library = _GatedVideoLibrary(preferences: preferences);
        final navigation = AppNavigationController();
        addTearDown(navigation.dispose);
        final workSession = _PlaybackSession()..failNextLoad = true;
        final catalogSession = _PlaybackSession();
        final textScale = ValueNotifier(1.0);
        addTearDown(textScale.dispose);
        final workPlatform = VideoPlayerPlatform(
          channel: mediaChannel,
          pictureInPictureChannel: pipChannel,
          platform: TargetPlatform.android,
        );
        final catalogPlatform = VideoPlayerPlatform(
          channel: mediaChannel,
          pictureInPictureChannel: pipChannel,
          platform: TargetPlatform.android,
        );
        final accountHeaders = {
          'Cookie': 'controlled-account-cookie',
          'X-Test-Auth': 'controlled-header',
        };
        final workStream = VideoStream(
          label: 'clip.mp4',
          url: 'https://server.test/api/media/clip.mp4',
          headers: sourceAwareMediaHeaders(42, accountHeaders: accountHeaders),
        );
        final workPlaylist = [
          for (var index = 0; index < 32; index++)
            (
              file: {'type': 'video', 'title': 'clip-$index.mp4'},
              parentPath: 'Disc 1',
            ),
          (file: {'type': 'video', 'title': 'clip.mp4'}, parentPath: 'Disc 1'),
        ];
        const catalogStream = VideoStream(
          label: 'catalog.mp4',
          url: 'https://catalog.test/video.mp4',
        );
        final s = await S.delegate.load(const Locale('en'));
        final favoritesDatabase = FakeLocalFavoritesDatabase();
        final workVideoId = workVideoPlaybackId(
          sourceIdentity: workVideoSourceIdentity(
            workId: 42,
            host: 'https://server.test/kikoeru',
          ),
          workId: 42,
          fileIdentity: 'Disc 1/clip.mp4',
        );

        Widget workPage() => FileVideoPlaybackScreen(
          videoId: workVideoId,
          fileName: 'clip.mp4',
          folderPath: 'Disc 1',
          fileIdentity: 'Disc 1/clip.mp4',
          streams: [workStream],
          siblingVideos: workPlaylist,
          sessionFactory: () => workSession,
          platform: workPlatform,
        );
        void openWorkVideo(BuildContext context) {
          unawaited(pushBottomDockRoute(context, builder: (_) => workPage()));
        }

        void openCatalogVideo(BuildContext context) {
          unawaited(
            Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => Scaffold(
                  appBar: AppBar(title: const Text('Catalog video')),
                  body: VideoPlaybackPanel(
                    videoId: 'catalog-video',
                    library: library,
                    title: 'Catalog video',
                    autoPlayOnStart: true,
                    streams: const [catalogStream],
                    sessionFactory: () => catalogSession,
                    platform: catalogPlatform,
                  ),
                ),
              ),
            ),
          );
        }

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith((ref) => _TestAuth()),
              videoLibraryProvider.overrideWith((ref) => library),
              localFavoritesDatabaseProvider.overrideWithValue(
                favoritesDatabase,
              ),
              currentTrackProvider.overrideWith(
                (ref) => Stream.value(_audioTrack),
              ),
              positionProvider.overrideWith(
                (ref) => Stream.value(const Duration(seconds: 30)),
              ),
              durationProvider.overrideWith(
                (ref) => Stream.value(const Duration(minutes: 4)),
              ),
              playerStateProvider.overrideWith(
                (ref) => Stream.value(PlayerState(true, ProcessingState.ready)),
              ),
              queueProvider.overrideWith((ref) => Stream.value([_audioTrack])),
              manualSkipAvailabilityProvider.overrideWith(
                (ref) => Stream.value(ManualSkipAvailability.unavailable),
              ),
              audioSliceStateProvider.overrideWith(
                (ref) => const Stream<AudioSliceState>.empty(),
              ),
              isTrackLoadingProvider.overrideWith((ref) => Stream.value(false)),
              lyricAutoLoaderProvider.overrideWith((ref) {}),
              lyricControllerProvider.overrideWith(
                (ref) => LyricController(
                  ref,
                  initialState: LyricState(
                    lyrics: [
                      LyricLine(
                        startTime: Duration.zero,
                        endTime: const Duration(minutes: 1),
                        text: 'Current subtitle line',
                      ),
                    ],
                  ),
                ),
              ),
              showUpdateRedDotProvider.overrideWith((ref) => false),
            ],
            child: MaterialApp(
              locale: const Locale('en'),
              supportedLocales: S.supportedLocales,
              localizationsDelegates: S.localizationsDelegates,
              navigatorObservers: [navigation],
              builder: (context, child) => ValueListenableBuilder<double>(
                valueListenable: textScale,
                child: child,
                builder: (context, scale, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(scale)),
                  child: AppNavigationShell(
                    controller: navigation,
                    child: child!,
                  ),
                ),
              ),
              home: _TabHost(
                navigation: navigation,
                openWorkVideo: openWorkVideo,
                openCatalogVideo: openCatalogVideo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open work video'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        final workScreen = find.byType(FileVideoPlaybackScreen);
        expect(
          find.descendant(
            of: workScreen,
            matching: find.byType(CircularProgressIndicator),
          ),
          findsOneWidget,
        );
        library.completeInitialization();
        await tester.pumpAndSettle();
        expect(find.text(s.videoPlaybackFailed), findsOneWidget);
        expect(find.text(s.videoOpenSource), findsNothing);
        expect(workSession.loadStreamCount, 1);

        final localFavorite = tester.widget<LocalFavoriteButton>(
          find.byType(LocalFavoriteButton),
        );
        expect(localFavorite.item.id, workVideoId);
        expect(localFavorite.item.details['sourceKey'], 'work');
        expect(localFavorite.item.details.containsKey('streams'), isFalse);
        await tester.tap(find.byTooltip(s.addLocalFavorite));
        await tester.pumpAndSettle();
        final savedFavorite = (await favoritesDatabase.list(
          LocalFavoriteType.video,
        )).single;
        expect(savedFavorite.id, workVideoId);
        expect(savedFavorite.details['fileIdentity'], 'Disc 1/clip.mp4');
        expect(savedFavorite.details.containsKey('streams'), isFalse);
        expect(savedFavorite.details.containsKey('url'), isFalse);

        tester
            .widget<IconButton>(
              find.ancestor(
                of: find.byTooltip(s.retry),
                matching: find.byType(IconButton),
              ),
            )
            .onPressed!
            .call();
        await tester.pumpAndSettle();
        await tester.pumpAndSettle();
        expect(workSession.loadStreamCount, 2);
        expect(workSession.playCount, 1);
        expect(workSession.lastStream?.headers, accountHeaders);
        expect(find.text('clip.mp4'), findsNWidgets(2));
        expect(find.byType(MiniPlayer), findsOneWidget);
        expect(tester.getSize(find.byType(MiniPlayer)).height, 88);
        expect(find.byType(AppBar), findsOneWidget);
        final fullscreenControl = find.byTooltip(s.videoFullscreen);
        final playerRect = tester.getRect(find.byType(VideoPlaybackPanel));
        expect(playerRect.width, greaterThanOrEqualTo(320));
        expect(playerRect.height, greaterThanOrEqualTo(120));
        expect(find.byTooltip(s.videoFullscreen), findsOneWidget);
        final fullscreenRect = tester.getRect(fullscreenControl);
        expect(
          fullscreenRect.left >= playerRect.left &&
              fullscreenRect.top >= playerRect.top &&
              fullscreenRect.right <= playerRect.right &&
              fullscreenRect.bottom <= playerRect.bottom,
          isTrue,
        );
        final selectedPlaylistItem = find.byKey(
          const ValueKey('work-video-playlist-Disc 1/clip.mp4'),
        );
        expect(selectedPlaylistItem, findsOneWidget);
        expect(tester.widget<ListTile>(selectedPlaylistItem).selected, isTrue);
        final playlistViewport = tester.getRect(
          find.byKey(const ValueKey('work-video-playlist-scroll-view')),
        );
        final playlistItemRect = tester.getRect(selectedPlaylistItem);
        final miniPlayerRect = tester.getRect(find.byType(MiniPlayer));
        final fixedHeaderRect = tester.getRect(
          find.byKey(const ValueKey('work-video-playlist-pinned-header')),
        );
        expect(
          playlistItemRect.top,
          greaterThanOrEqualTo(playlistViewport.top),
        );
        expect(
          playlistItemRect.bottom,
          lessThanOrEqualTo(playlistViewport.bottom),
        );
        expect(playlistItemRect.bottom, lessThanOrEqualTo(miniPlayerRect.top));
        expect(playlistItemRect.top, greaterThanOrEqualTo(playerRect.bottom));
        expect(
          playlistItemRect.top,
          greaterThanOrEqualTo(fixedHeaderRect.bottom),
        );
        expect(playlistItemRect.height, greaterThanOrEqualTo(44));
        await tester.tap(selectedPlaylistItem);
        await tester.pumpAndSettle();
        expect(workSession.loadStreamCount, 2);

        await tester.tap(fullscreenControl);
        await tester.pumpAndSettle();
        expect(find.byType(AppBar), findsNothing);
        expect(
          find.byKey(const ValueKey('work-video-screen-safe-area')),
          findsNothing,
        );
        expect(workSession.loadStreamCount, 2);
        expect(workSession.disposeCount, 0);

        await tester.tap(find.byTooltip(s.videoFullscreen));
        await tester.pumpAndSettle();
        expect(find.byType(AppBar), findsOneWidget);
        expect(
          find.byKey(const ValueKey('work-video-screen-safe-area')),
          findsOneWidget,
        );

        textScale.value = 2;
        await tester.pumpAndSettle();
        final scaledPlayer = find.byType(VideoPlaybackPanel);
        final scaledPlayerRect = tester.getRect(scaledPlayer);
        expect(scaledPlayerRect.width, greaterThanOrEqualTo(320));
        final scaledMiniPlayerRect = tester.getRect(find.byType(MiniPlayer));
        final scaledFullscreen = find.byTooltip(s.videoFullscreen);
        expect(scaledFullscreen, findsOneWidget);
        final selectedAfterScaling = find.byKey(
          const ValueKey('work-video-playlist-Disc 1/clip.mp4'),
        );
        expect(scaledMiniPlayerRect.height, greaterThan(miniPlayerRect.height));
        expect(
          find
              .byKey(const ValueKey('mini-player-upward-launcher'))
              .hitTestable(),
          findsOneWidget,
        );
        expect(scaledFullscreen.hitTestable(), findsOneWidget);
        final selectedRectAfterScaling = tester.getRect(selectedAfterScaling);
        final pinnedHeaderAfterScaling = tester.getRect(
          find.byKey(const ValueKey('work-video-playlist-pinned-header')),
        );
        final playlistViewportAfterScaling = tester.getRect(
          find.byKey(const ValueKey('work-video-playlist-scroll-view')),
        );
        expect(
          scaledPlayerRect.height,
          greaterThanOrEqualTo(
            (playlistViewportAfterScaling.height -
                    selectedRectAfterScaling.height)
                .clamp(0.0, 120.0),
          ),
        );
        expect(
          selectedRectAfterScaling.top,
          greaterThanOrEqualTo(pinnedHeaderAfterScaling.bottom),
        );
        expect(
          selectedRectAfterScaling.bottom,
          lessThanOrEqualTo(playlistViewportAfterScaling.bottom),
        );
        expect(
          selectedRectAfterScaling.bottom,
          lessThanOrEqualTo(scaledMiniPlayerRect.top),
        );
        expect(selectedRectAfterScaling.height, greaterThanOrEqualTo(44));
        await tester.tap(selectedAfterScaling);
        await tester.pumpAndSettle();
        expect(workSession.loadStreamCount, 2);
        await tester.tap(scaledFullscreen);
        await tester.pumpAndSettle();
        expect(find.byType(AppBar), findsNothing);
        await tester.tap(find.byTooltip(s.videoFullscreen));
        await tester.pumpAndSettle();
        expect(find.byType(AppBar), findsOneWidget);

        await preferences.setBool('video_player_v1_auto_fullscreen', false);
        await tester.tap(
          find.descendant(
            of: find.byType(NavigationRail),
            matching: find.byIcon(Icons.video_library_outlined),
          ),
        );
        await tester.pumpAndSettle();
        expect(workSession.pauseCount, greaterThan(0));
        expect(workSession.disposeCount, 0);
        expect(
          find.byType(FileVideoPlaybackScreen, skipOffstage: false),
          findsOneWidget,
        );

        await tester.tap(find.text('Open catalog video'));
        await tester.pumpAndSettle();
        expect(catalogSession.playCount, 1);
        expect(
          platformCalls.where((call) => call == 'initialize'),
          hasLength(2),
        );

        await tester.tap(
          find.descendant(
            of: find.byType(NavigationRail),
            matching: find.byIcon(Icons.library_music_outlined),
          ),
        );
        await tester.pumpAndSettle();
        for (
          var frame = 0;
          frame < 20 &&
              platformCalls.where((call) => call == 'initialize').length < 3;
          frame++
        ) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(
          platformCalls.where((call) => call == 'initialize'),
          hasLength(3),
        );
        expect(catalogSession.pauseCount, greaterThan(0));
        expect(workSession.disposeCount, 0);
        expect(find.byType(FileVideoPlaybackScreen), findsOneWidget);

        await tester.tap(
          find.descendant(
            of: find.byType(NavigationRail),
            matching: find.byIcon(Icons.video_library_outlined),
          ),
        );
        await tester.pumpAndSettle();
        for (
          var frame = 0;
          frame < 20 &&
              platformCalls.where((call) => call == 'initialize').length < 4;
          frame++
        ) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(
          platformCalls.where((call) => call == 'initialize'),
          hasLength(4),
        );
        expect(catalogSession.playCount, 1);
        expect(catalogSession.snapshot.value.playing, isFalse);
        expect(workSession.snapshot.value.playing, isFalse);

        expect(tester.takeException(), isNull);

        await tester.tap(
          find.descendant(
            of: find.byType(NavigationRail),
            matching: find.byIcon(Icons.library_music_outlined),
          ),
        );
        await tester.pumpAndSettle();
        final workPageBackButton = find.descendant(
          of: find.byType(FileVideoPlaybackScreen),
          matching: find.byType(BackButton),
        );
        expect(workPageBackButton, findsOneWidget);
        await tester.tap(workPageBackButton);
        await tester.pumpAndSettle();
        expect(find.text('Open work video'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(workSession.disposeCount, 1);
        expect(catalogSession.disposeCount, 1);
        // Leave the shared platform queue in the real async zone for later tests.
        await tester.runAsync(workPlatform.initialize);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        debugDefaultTargetPlatformOverride = null;
        WidgetController.hitTestWarningShouldBeFatal = previousHitTestWarning;
      }
    },
  );

  test('work video identities preserve server base paths and isolate files', () {
    final sourceA = workVideoSourceIdentity(
      workId: 42,
      host: 'HTTPS://Server.test/ASMR',
    );
    expect(
      workVideoSourceIdentity(workId: 42, host: 'https://server.test/ASMR/'),
      sourceA,
    );
    expect(
      workVideoSourceIdentity(workId: 42, host: 'https://server.test/asmr'),
      isNot(sourceA),
    );
    expect(
      workVideoPlaybackId(
        sourceIdentity: sourceA,
        workId: 42,
        fileIdentity: 'Disc 1/clip.mp4',
      ),
      isNot(
        workVideoPlaybackId(
          sourceIdentity: sourceA,
          workId: 42,
          fileIdentity: 'Disc 2/clip.mp4',
        ),
      ),
    );
    expect(
      workVideoSourceIdentity(
        workId: 42,
        localPath: '/downloads/clip.mp4',
        downloadUrl:
            'https://server.test/ASMR/api/media/download/clip/clip.mp4?token=test',
      ),
      sourceA,
    );
    expect(
      workVideoSourceIdentity(
        workId: 42,
        localPath: '/downloads/clip.mp4',
        downloadUrl: 'https://server.test/ASMR/api/media/stream/clip',
      ),
      sourceA,
    );
    expect(
      workVideoSourceIdentity(
        workId: 42,
        localPath: '/downloads/clip.mp4',
        host: 'https://other.test',
      ),
      'local:/downloads/clip.mp4',
    );
    expect(
      workVideoSourceIdentity(
        workId: -42,
        host: 'https://other.test',
        localPath: '/downloads/clip.mp4',
      ),
      'jp-asmr',
    );
    expect(
      sourceAwareMediaHeaders(
        -42,
        accountHeaders: const {'Cookie': 'must-not-forward'},
      ),
      isNot(contains('Cookie')),
    );
  });

  testWidgets('local work video stays usable with large text and a playlist', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      tester.view
        ..physicalSize = const Size(640, 720)
        ..devicePixelRatio = 1;
      SharedPreferences.setMockInitialValues({});
      const mediaChannel = MethodChannel('test/work-video-local-platform');
      const pipChannel = MethodChannel('test/work-video-local-pip');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(mediaChannel, (call) async {
        if (call.method == 'initialize') {
          return {'brightness': false, 'pictureInPicture': false};
        }
        return null;
      });
      messenger.setMockMethodCallHandler(pipChannel, (_) async => null);
      messenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (_) async => null,
      );
      addTearDown(() {
        messenger.setMockMethodCallHandler(mediaChannel, null);
        messenger.setMockMethodCallHandler(pipChannel, null);
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final library = VideoLibrary(
        preferences: await SharedPreferences.getInstance(),
        historyDatabase: FakeLocalHistoryDatabase(),
      );
      await library.initialize();
      final session = _PlaybackSession();
      final platform = VideoPlayerPlatform(
        channel: mediaChannel,
        pictureInPictureChannel: pipChannel,
        platform: TargetPlatform.android,
      );
      const localPath = r'C:\offline\clip.mp4';

      await tester.pumpWidget(
        ProviderScope(
          overrides: [videoLibraryProvider.overrideWith((ref) => library)],
          child: MaterialApp(
            locale: const Locale('en'),
            supportedLocales: S.supportedLocales,
            localizationsDelegates: S.localizationsDelegates,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: FileVideoPlaybackScreen(
              videoId: 'work:asmr-one:42:Disc%201%2Fclip.mp4',
              fileIdentity: 'clip.mp4',
              fileName: 'clip.mp4',
              folderPath: '',
              localPath: localPath,
              appTabIndex: appVideoTabIndex,
              siblingVideos: const [
                (file: {'type': 'video', 'title': 'clip.mp4'}, parentPath: ''),
              ],
              sessionFactory: () => session,
              platform: platform,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The shared platform queue can contain futures from the previous real zone.
      await tester.runAsync(() async {});
      await tester.pumpAndSettle();
      expect(session.loadFileCount, 1);
      expect(session.lastFilePath, localPath);
      expect(session.loadStreamCount, 0);
      expect(session.playCount, 1);
      expect(find.text('Root'), findsOneWidget);
      final player = find.byType(VideoPlaybackPanel);
      expect(
        tester.widget<VideoPlaybackPanel>(player).appTabIndex,
        appVideoTabIndex,
      );
      expect(tester.getSize(player).width, greaterThanOrEqualTo(320));
      final currentItem = find.byKey(
        const ValueKey('work-video-playlist-clip.mp4'),
      );
      expect(tester.widget<ListTile>(currentItem).selected, isTrue);
      expect(
        tester.getTopLeft(currentItem).dy,
        greaterThanOrEqualTo(
          tester
              .getBottomLeft(
                find.byKey(const ValueKey('work-video-playlist-pinned-header')),
              )
              .dy,
        ),
      );
      final fullscreenControl = find.byKey(
        const ValueKey('video-fullscreen-control'),
      );
      expect(fullscreenControl.hitTestable(), findsOneWidget);
      await tester.tap(fullscreenControl);
      await tester.pumpAndSettle();
      expect(find.byType(AppBar), findsNothing);
      expect(
        find.byKey(const ValueKey('work-video-screen-safe-area')),
        findsNothing,
      );
      expect(fullscreenControl.hitTestable(), findsOneWidget);
      await tester.tap(fullscreenControl);
      await tester.pumpAndSettle();
      expect(find.byType(AppBar), findsOneWidget);
      expect(
        find.byKey(const ValueKey('work-video-screen-safe-area')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      tester.view.reset();
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets(
    'local file mode reuses its session in fullscreen and skips video history',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        tester.view
          ..physicalSize = const Size(640, 720)
          ..devicePixelRatio = 1;
        SharedPreferences.setMockInitialValues({});
        const mediaChannel = MethodChannel('test/file-video-local-platform');
        const pipChannel = MethodChannel('test/file-video-local-pip');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(mediaChannel, (call) async {
          if (call.method == 'initialize') {
            return {'brightness': false, 'pictureInPicture': false};
          }
          return null;
        });
        messenger.setMockMethodCallHandler(pipChannel, (_) async => null);
        messenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (_) async => null,
        );
        addTearDown(() {
          messenger.setMockMethodCallHandler(mediaChannel, null);
          messenger.setMockMethodCallHandler(pipChannel, null);
          messenger.setMockMethodCallHandler(SystemChannels.platform, null);
        });

        final historyDatabase = FakeLocalHistoryDatabase();
        final favoritesDatabase = FakeLocalFavoritesDatabase();
        final s = await S.delegate.load(const Locale('en'));
        final library = _TrackingVideoLibrary(
          preferences: await SharedPreferences.getInstance(),
          historyDatabase: historyDatabase,
        );
        await library.initialize();
        final session = _PlaybackSession();
        var sessionFactoryCount = 0;
        final platform = VideoPlayerPlatform(
          channel: mediaChannel,
          pictureInPictureChannel: pipChannel,
          platform: TargetPlatform.android,
        );
        const localPath = r'C:\offline\local.mp4';

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              videoLibraryProvider.overrideWith((ref) => library),
              localFavoritesDatabaseProvider.overrideWithValue(
                favoritesDatabase,
              ),
            ],
            child: MaterialApp(
              locale: const Locale('en'),
              supportedLocales: S.supportedLocales,
              localizationsDelegates: S.localizationsDelegates,
              home: FileVideoPlaybackScreen.localFile(
                fileName: 'local.mp4',
                localPath: localPath,
                sessionFactory: () {
                  sessionFactoryCount++;
                  return session;
                },
                platform: platform,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.runAsync(() async {});
        await tester.pumpAndSettle();

        expect(sessionFactoryCount, 1);
        expect(session.loadFileCount, 1);
        expect(session.lastFilePath, localPath);
        expect(session.filePositions, [Duration.zero]);
        expect(session.playCount, 1);
        expect(library.positionForCount, 0);
        final player = tester.widget<VideoPlaybackPanel>(
          find.byType(VideoPlaybackPanel),
        );
        expect(player.appTabIndex, appVideoTabIndex);
        expect(find.text('Root'), findsNothing);
        expect(find.text('local.mp4'), findsWidgets);

        await tester.tap(find.byTooltip(s.addLocalFavorite));
        await tester.pumpAndSettle();
        final savedFavorite = (await favoritesDatabase.list(
          LocalFavoriteType.video,
        )).single;
        expect(savedFavorite.id, player.videoId);
        expect(savedFavorite.details['sourceKey'], 'local-file');
        expect(savedFavorite.details['localPath'], localPath);
        expect(savedFavorite.details.containsKey('streams'), isFalse);

        await tester.tap(
          find.byKey(const ValueKey('video-fullscreen-control')),
        );
        await tester.pumpAndSettle();
        expect(sessionFactoryCount, 1);
        expect(session.loadFileCount, 1);

        await session.seek(const Duration(seconds: 17));
        await tester.pump(const Duration(seconds: 5));
        expect(library.savePositionCount, 0);
        expect(
          historyDatabase.entry(LocalHistoryType.video, player.videoId),
          isNull,
        );

        session.reportPlaybackError();
        await tester.pump();
        expect(find.text(s.openLocalVideoFailed), findsOneWidget);
        expect(find.text(s.videoPlaybackFailed), findsNothing);
        expect(find.text(s.videoOpenSource), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(library.savePositionCount, 0);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        tester.view.reset();
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets('work playlist switches in place and saves per-video position', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      tester.view
        ..physicalSize = const Size(640, 720)
        ..devicePixelRatio = 1;
      SharedPreferences.setMockInitialValues({
        'video_player_v1_playback_rate': 1.25,
      });
      const mediaChannel = MethodChannel('test/work-playlist-platform');
      const pipChannel = MethodChannel('test/work-playlist-pip');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(mediaChannel, (call) async {
        if (call.method == 'initialize') {
          return {'brightness': false, 'pictureInPicture': false};
        }
        return null;
      });
      messenger.setMockMethodCallHandler(pipChannel, (_) async => null);
      messenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (_) async => null,
      );
      final preferences = await SharedPreferences.getInstance();
      final historyDatabase = FakeLocalHistoryDatabase();
      final library = VideoLibrary(
        preferences: preferences,
        historyDatabase: historyDatabase,
      );
      await library.initialize();
      final localizations = await S.delegate.load(const Locale('en'));
      const firstPosition = Duration(seconds: 9);
      const secondPosition = Duration(seconds: 12);
      await library.savePosition('A', firstPosition);
      await library.savePosition('B', secondPosition);
      final session = _PlaybackSession();
      final platform = VideoPlayerPlatform(
        channel: mediaChannel,
        pictureInPictureChannel: pipChannel,
        platform: TargetPlatform.android,
      );
      final entries = [
        for (final name in ['A', 'B'])
          (file: {'type': 'video', 'title': '$name.mp4'}, parentPath: 'Disc 1'),
      ];
      WorkVideoPlaybackSource sourceFor(String name) => WorkVideoPlaybackSource(
        videoId: name,
        fileIdentity: 'Disc 1/$name.mp4',
        fileName: '$name.mp4',
        folderPath: 'Disc 1',
        streams: [
          VideoStream(label: name, url: 'https://server.test/$name.mp4'),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [videoLibraryProvider.overrideWith((ref) => library)],
          child: MaterialApp(
            locale: const Locale('en'),
            supportedLocales: S.supportedLocales,
            localizationsDelegates: S.localizationsDelegates,
            home: FileVideoPlaybackScreen(
              videoId: 'A',
              fileIdentity: 'Disc 1/A.mp4',
              fileName: 'A.mp4',
              folderPath: 'Disc 1',
              streams: sourceFor('A').streams,
              siblingVideos: entries,
              resolveSibling: (context, video) async =>
                  sourceFor(FileTreeUtils.titleOf(video.file).split('.').first),
              sessionFactory: () => session,
              platform: platform,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(session.loadStreamCount, 1);
      expect(session.streamPositions, [firstPosition]);
      expect(session.playCount, 1);
      expect(session.snapshot.value.rate, 1.25);
      await tester.tap(find.byTooltip(localizations.playbackSpeed));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(PopupMenuItem<double>, '2.0X'));
      await tester.pumpAndSettle();
      expect(session.snapshot.value.rate, 2);
      final currentItem = find.byKey(
        const ValueKey('work-video-playlist-Disc 1/A.mp4'),
      );
      expect(tester.widget<ListTile>(currentItem).selected, isTrue);
      await tester.tap(currentItem);
      await tester.pumpAndSettle();
      expect(session.loadStreamCount, 1);
      expect(session.playCount, 1);
      expect(session.snapshot.value.playing, isTrue);

      await session.seek(const Duration(seconds: 25));
      await tester.pump();
      final secondItem = find.byKey(
        const ValueKey('work-video-playlist-Disc 1/B.mp4'),
      );
      final secondItemTop = tester.getTopLeft(secondItem).dy;
      final loadGate = Completer<void>();
      session.nextStreamLoad = loadGate;
      session.failNextLoad = true;
      await tester.tap(secondItem);
      await tester.pump();
      await tester.pump();
      expect(session.loadStreamCount, 2);
      expect(session.snapshot.value.position, Duration.zero);
      await tester.pump(const Duration(seconds: 5));
      expect(library.positionFor('A'), const Duration(seconds: 25));
      loadGate.complete();
      await tester.pumpAndSettle();
      expect(find.text(localizations.videoPlaybackFailed), findsOneWidget);
      expect(library.positionFor('B'), secondPosition);
      await tester.tap(find.byTooltip(localizations.retry));
      await tester.pumpAndSettle();
      await tester.pumpAndSettle();

      expect(tester.getTopLeft(secondItem).dy, secondItemTop);
      expect(session.loadStreamCount, 3);
      expect(session.streamPositions.last, secondPosition);
      expect(session.lastStream?.label, 'B');
      expect(session.snapshot.value.rate, 1.25);
      expect(library.positionFor('A'), const Duration(seconds: 25));
      expect(session.playCount, 2);
      expect(tester.widget<ListTile>(secondItem).selected, isTrue);

      await session.seek(const Duration(seconds: 19));
      await tester.pump();
      await tester.tap(secondItem);
      await tester.pumpAndSettle();
      expect(session.loadStreamCount, 3);
      expect(session.playCount, 2);

      await tester.tap(
        find.byKey(const ValueKey('work-video-playlist-Disc 1/A.mp4')),
      );
      await tester.pumpAndSettle();
      expect(session.loadStreamCount, 4);
      expect(session.lastStream?.label, 'A');
      expect(session.snapshot.value.rate, 1.25);
      expect(session.streamPositions.last, const Duration(seconds: 25));
      expect(library.positionFor('B'), const Duration(seconds: 19));
      expect(session.playCount, 3);
      expect(tester.takeException(), isNull);

      await session.seek(const Duration(seconds: 30));
      await tester.pump();
      session.reportPlaybackError();
      await tester.pump();
      final retryGate = Completer<void>();
      session.nextStreamLoad = retryGate;
      session.failNextLoad = true;
      await tester.tap(find.byTooltip(localizations.retry));
      await tester.pump();
      await tester.pump();
      retryGate.complete();
      await tester.pumpAndSettle();
      expect(session.streamPositions.last, const Duration(seconds: 30));
      await tester.pump(const Duration(seconds: 5));
      expect(library.positionFor('A'), const Duration(seconds: 30));
      expect(
        historyDatabase
            .entry(LocalHistoryType.video, 'A')
            ?.details['title'],
        'A.mp4',
      );
      expect(
        historyDatabase
            .entry(LocalHistoryType.video, 'B')
            ?.details['title'],
        'B.mp4',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(library.positionFor('A'), const Duration(seconds: 30));
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        ..setMockMethodCallHandler(
          const MethodChannel('test/work-playlist-platform'),
          null,
        )
        ..setMockMethodCallHandler(
          const MethodChannel('test/work-playlist-pip'),
          null,
        )
        ..setMockMethodCallHandler(SystemChannels.platform, null);
      tester.view.reset();
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('playlist keeps the last selection and ignores stale errors', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      SharedPreferences.setMockInitialValues({});
      const mediaChannel = MethodChannel('test/work-playlist-race-platform');
      const pipChannel = MethodChannel('test/work-playlist-race-pip');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(mediaChannel, (call) async {
        if (call.method == 'initialize') {
          return {'brightness': false, 'pictureInPicture': false};
        }
        return null;
      });
      messenger.setMockMethodCallHandler(pipChannel, (_) async => null);
      messenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (_) async => null,
      );
      final preferences = await SharedPreferences.getInstance();
      final library = VideoLibrary(
        preferences: preferences,
        historyDatabase: FakeLocalHistoryDatabase(),
      );
      await library.initialize();
      final session = _PlaybackSession();
      final platform = VideoPlayerPlatform(
        channel: mediaChannel,
        pictureInPictureChannel: pipChannel,
        platform: TargetPlatform.android,
      );
      final entries = [
        for (final name in ['A', 'B', 'C'])
          (file: {'type': 'video', 'title': '$name.mp4'}, parentPath: 'Disc 1'),
      ];
      final pendingB = Completer<WorkVideoPlaybackSource?>();
      final pendingC = Completer<WorkVideoPlaybackSource?>();
      WorkVideoPlaybackSource sourceFor(String name) => WorkVideoPlaybackSource(
        videoId: name,
        fileIdentity: 'Disc 1/$name.mp4',
        fileName: '$name.mp4',
        folderPath: 'Disc 1',
        streams: [
          VideoStream(label: name, url: 'https://server.test/$name.mp4'),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [videoLibraryProvider.overrideWith((ref) => library)],
          child: MaterialApp(
            locale: const Locale('en'),
            supportedLocales: S.supportedLocales,
            localizationsDelegates: S.localizationsDelegates,
            home: FileVideoPlaybackScreen(
              videoId: 'A',
              fileIdentity: 'Disc 1/A.mp4',
              fileName: 'A.mp4',
              folderPath: 'Disc 1',
              streams: sourceFor('A').streams,
              siblingVideos: entries,
              resolveSibling: (context, video) =>
                  switch (FileTreeUtils.titleOf(video.file)) {
                    'B.mp4' => pendingB.future,
                    'C.mp4' => pendingC.future,
                    _ => Future.value(sourceFor('A')),
                  },
              sessionFactory: () => session,
              platform: platform,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey('work-video-playlist-Disc 1/B.mp4')),
      );
      await tester.pump();
      final cItem = find.byKey(
        const ValueKey('work-video-playlist-Disc 1/C.mp4'),
      );
      await tester.scrollUntilVisible(
        cItem,
        64,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('work-video-playlist-scroll-view')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(cItem);
      await tester.pump();
      pendingC.complete(sourceFor('C'));
      await tester.pumpAndSettle();
      pendingB.completeError(
        const WorkVideoPlaybackResolutionError('stale failure'),
      );
      await tester.pumpAndSettle();

      final current = find.byKey(
        const ValueKey('work-video-playlist-Disc 1/C.mp4'),
      );
      expect(tester.widget<ListTile>(current).selected, isTrue);
      expect(session.loadStreamCount, 2);
      expect(session.lastStream?.label, 'C');
      expect(find.text('stale failure'), findsNothing);
      expect(tester.takeException(), isNull);

      final pendingA = Completer<WorkVideoPlaybackSource?>();
      // Rebuild the page with a resolver that remains pending after disposal.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [videoLibraryProvider.overrideWith((ref) => library)],
          child: MaterialApp(
            locale: const Locale('en'),
            supportedLocales: S.supportedLocales,
            localizationsDelegates: S.localizationsDelegates,
            home: FileVideoPlaybackScreen(
              videoId: 'C',
              fileIdentity: 'Disc 1/C.mp4',
              fileName: 'C.mp4',
              folderPath: 'Disc 1',
              streams: sourceFor('C').streams,
              siblingVideos: entries,
              resolveSibling: (_, _) => pendingA.future,
              sessionFactory: () => _PlaybackSession(),
              platform: platform,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final aItem = find.byKey(
        const ValueKey('work-video-playlist-Disc 1/A.mp4'),
      );
      await tester.drag(
        find.byKey(const ValueKey('work-video-playlist-scroll-view')),
        const Offset(0, 256),
      );
      await tester.pumpAndSettle();
      await tester.tap(aItem);
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      pendingA.complete(sourceFor('A'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger
        ..setMockMethodCallHandler(
          const MethodChannel('test/work-playlist-race-platform'),
          null,
        )
        ..setMockMethodCallHandler(
          const MethodChannel('test/work-playlist-race-pip'),
          null,
        )
        ..setMockMethodCallHandler(SystemChannels.platform, null);
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets(
    'route pop invalidates a pending playlist selection immediately',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        SharedPreferences.setMockInitialValues({});
        const mediaChannel = MethodChannel('test/work-playlist-pop-platform');
        const pipChannel = MethodChannel('test/work-playlist-pop-pip');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(mediaChannel, (call) async {
          if (call.method == 'initialize') {
            return {'brightness': false, 'pictureInPicture': false};
          }
          return null;
        });
        messenger.setMockMethodCallHandler(pipChannel, (_) async => null);
        messenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (_) async => null,
        );
        final library = VideoLibrary(
          preferences: await SharedPreferences.getInstance(),
          historyDatabase: FakeLocalHistoryDatabase(),
        );
        await library.initialize();
        final session = _PlaybackSession();
        final platform = VideoPlayerPlatform(
          channel: mediaChannel,
          pictureInPictureChannel: pipChannel,
          platform: TargetPlatform.android,
        );
        final pendingB = Completer<WorkVideoPlaybackSource?>();
        final entries = [
          for (final name in ['A', 'B'])
            (
              file: {'type': 'video', 'title': '$name.mp4'},
              parentPath: 'Disc 1',
            ),
        ];
        WorkVideoPlaybackSource sourceFor(String name) =>
            WorkVideoPlaybackSource(
              videoId: name,
              fileIdentity: 'Disc 1/$name.mp4',
              fileName: '$name.mp4',
              folderPath: 'Disc 1',
              streams: [
                VideoStream(label: name, url: 'https://server.test/$name.mp4'),
              ],
            );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [videoLibraryProvider.overrideWith((ref) => library)],
            child: MaterialApp(
              locale: const Locale('en'),
              supportedLocales: S.supportedLocales,
              localizationsDelegates: S.localizationsDelegates,
              home: Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    key: const ValueKey('open-work-playlist-route'),
                    onPressed: () => unawaited(
                      Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => FileVideoPlaybackScreen(
                            videoId: 'A',
                            fileIdentity: 'Disc 1/A.mp4',
                            fileName: 'A.mp4',
                            folderPath: 'Disc 1',
                            streams: sourceFor('A').streams,
                            siblingVideos: entries,
                            resolveSibling: (_, _) => pendingB.future,
                            sessionFactory: () => session,
                            platform: platform,
                          ),
                        ),
                      ),
                    ),
                    child: const Text('Open work video'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(
          find.byKey(const ValueKey('open-work-playlist-route')),
        );
        await tester.pumpAndSettle();
        expect(session.loadStreamCount, 1);

        await tester.tap(
          find.byKey(const ValueKey('work-video-playlist-Disc 1/B.mp4')),
        );
        await tester.pump();
        final screen = find.byType(FileVideoPlaybackScreen);
        Navigator.of(tester.element(screen)).pop();
        await tester.pump();
        expect(screen, findsOneWidget);
        pendingB.complete(sourceFor('B'));
        await tester.pump();
        expect(session.loadStreamCount, 1);
        await tester.pump(const Duration(milliseconds: 100));
        expect(session.loadStreamCount, 1);
        await tester.pumpAndSettle();
        expect(screen, findsNothing);
        expect(session.loadStreamCount, 1);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger
          ..setMockMethodCallHandler(
            const MethodChannel('test/work-playlist-pop-platform'),
            null,
          )
          ..setMockMethodCallHandler(
            const MethodChannel('test/work-playlist-pop-pip'),
            null,
          )
          ..setMockMethodCallHandler(SystemChannels.platform, null);
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  for (final downloadStatus in [
    DownloadStatus.completed,
    DownloadStatus.paused,
    null,
  ]) {
    testWidgets(
      'offline video resumes after switching servers ($downloadStatus)',
      (tester) async {
        final directory = Directory.systemTemp.createTempSync(
          'kikoflu-offline-video-',
        );
        addTearDown(() => directory.deleteSync(recursive: true));
        final workDirectory = Directory(p.join(directory.path, 'audio', '42'));
        final videoFile = File(p.join(workDirectory.path, 'Disc 1', 'clip.mp4'))
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(const [0]);
        final nextVideoFile = File(
          p.join(workDirectory.path, 'Disc 1', 'next.mkv'),
        )..writeAsBytesSync(const [0]);
        final nestedVideoFile =
            File(p.join(workDirectory.path, 'Disc 1', 'Sub', 'nested.avi'))
              ..parent.createSync(recursive: true)
              ..writeAsBytesSync(const [0]);
        SharedPreferences.setMockInitialValues({
          StorageService.customDownloadPathKey: directory.path,
        });
        final preferences = await SharedPreferences.getInstance();
        await StorageService.initCritical(preferences: preferences);
        final library = _GatedVideoLibrary(preferences: preferences);
        final tree = [
          {
            'type': 'folder',
            'title': 'Disc 1',
            'children': [
              {'type': 'video', 'title': 'clip.mp4', 'hash': 'clip-hash'},
              {'type': 'video', 'title': 'next.mkv', 'hash': 'next-hash'},
              {
                'type': 'folder',
                'title': 'Sub',
                'children': [
                  {
                    'type': 'video',
                    'title': 'nested.avi',
                    'hash': 'nested-hash',
                  },
                ],
              },
            ],
          },
        ];
        final task = DownloadTask(
          id: DownloadTask.createId(
            workId: 42,
            hash: 'clip-hash',
            fileName: 'Disc 1/clip.mp4',
          ),
          workId: 42,
          workTitle: 'Offline work',
          fileName: 'Disc 1/clip.mp4',
          downloadUrl:
              'https://first.test/api/media/download/clip-hash/clip.mp4',
          hash: 'clip-hash',
          status: DownloadStatus.completed,
          createdAt: DateTime(2024),
        );
        var onlineUsesLocal = false;
        final container = ProviderContainer(
          overrides: [
            kikoeruApiServiceProvider.overrideWithValue(
              _OnlineVideoTreeApi(tree),
            ),
            authProvider.overrideWith(
              (ref) => _TestAuth(
                const AuthState(
                  host: 'https://first.test',
                  token: 'test-token',
                ),
              ),
            ),
            downloadServiceProvider.overrideWithValue(
              _EmptyDownloadRepository(
                downloadStatus == null
                    ? null
                    : task.copyWith(status: downloadStatus),
              ),
            ),
            downloadedFileStateScannerProvider.overrideWithValue(
              DownloadedFileStateScanner(
                resolveDownloadedPath: (_, __) async =>
                    onlineUsesLocal ? videoFile.path : null,
                downloadRootPath: () async => directory.path,
                fileExists: (path) async =>
                    onlineUsesLocal && File(path).existsSync(),
              ),
            ),
            videoLibraryProvider.overrideWith((ref) => library),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: const Locale('en'),
              supportedLocales: S.supportedLocales,
              localizationsDelegates: S.localizationsDelegates,
              home: Scaffold(
                body: CustomScrollView(
                  slivers: [
                    OfflineFileExplorerWidget(
                      work: const Work(id: 42, title: 'Offline work'),
                      fileTree: tree,
                      localWorkDirPath: workDirectory.path,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        final videoTab = find.byKey(const ValueKey('work-resource-videos-tab'));
        for (
          var frame = 0;
          frame < 200 && videoTab.evaluate().isEmpty;
          frame++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        expect(videoFile.existsSync(), isTrue);
        expect(videoTab, findsOneWidget);
        await tester.tap(videoTab);
        await tester.pumpAndSettle();
        final videoRow = find.byKey(
          const ValueKey('work-video-Disc 1/clip.mp4'),
        );
        expect(videoRow, findsOneWidget);
        await tester.tap(videoRow);
        final screen = find.byType(FileVideoPlaybackScreen);
        for (var frame = 0; frame < 100 && screen.evaluate().isEmpty; frame++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        await tester.pump(const Duration(milliseconds: 350));
        expect(screen, findsOneWidget);
        expect(
          find.descendant(
            of: screen,
            matching: find.byType(CircularProgressIndicator),
          ),
          findsOneWidget,
        );
        final playbackPage = tester.widget<FileVideoPlaybackScreen>(screen);
        expect(playbackPage.folderPath, 'Disc 1');
        expect(playbackPage.localPath, videoFile.path);
        expect(nextVideoFile.existsSync(), isTrue);
        expect(nestedVideoFile.existsSync(), isTrue);
        expect(
          playbackPage.siblingVideos.map(
            (video) => FileTreeUtils.itemPath(video.parentPath, video.file),
          ),
          ['Disc 1/clip.mp4', 'Disc 1/next.mkv'],
        );
        if (downloadStatus != DownloadStatus.completed) {
          expect(
            playbackPage.videoId,
            workVideoPlaybackId(
              sourceIdentity: 'local:${videoFile.path}',
              workId: 42,
              fileIdentity: 'Disc 1/clip.mp4',
            ),
          );
        }
        final positions = VideoLibrary(
          preferences: preferences,
          historyDatabase: FakeLocalHistoryDatabase(),
        );
        addTearDown(positions.dispose);
        const savedPosition = Duration(seconds: 42);
        await positions.savePosition(playbackPage.videoId, savedPosition);

        Navigator.of(tester.element(screen)).pop();
        await tester.pumpAndSettle();
        (container.read(authProvider.notifier) as _TestAuth).setHost(
          'https://second.test',
        );
        await tester.tap(videoRow);
        for (var frame = 0; frame < 100 && screen.evaluate().isEmpty; frame++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        await tester.pump(const Duration(milliseconds: 350));
        final reopenedPage = tester.widget<FileVideoPlaybackScreen>(screen);
        expect(positions.positionFor(reopenedPage.videoId), savedPosition);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        (container.read(authProvider.notifier) as _TestAuth).setHost(
          'https://first.test',
        );
        for (final useLocal in [
          if (downloadStatus == DownloadStatus.completed) false,
          true,
        ]) {
          onlineUsesLocal = useLocal;
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: const MaterialApp(
                locale: Locale('en'),
                supportedLocales: S.supportedLocales,
                localizationsDelegates: S.localizationsDelegates,
                home: Scaffold(
                  body: CustomScrollView(
                    slivers: [
                      FileExplorerWidget(
                        work: Work(id: 42, title: 'Online work'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          for (
            var frame = 0;
            frame < 200 && videoTab.evaluate().isEmpty;
            frame++
          ) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await tester.pump();
          }
          expect(videoTab, findsOneWidget);
          await tester.tap(videoTab);
          await tester.pumpAndSettle();
          await tester.tap(videoRow);
          for (
            var frame = 0;
            frame < 100 && screen.evaluate().isEmpty;
            frame++
          ) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await tester.pump();
          }
          await tester.pump(const Duration(milliseconds: 350));
          final onlinePage = tester.widget<FileVideoPlaybackScreen>(screen);
          expect(onlinePage.localPath, useLocal ? videoFile.path : isNull);
          expect(positions.positionFor(onlinePage.videoId), savedPosition);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        }
      },
    );
  }

  testWidgets('online video entry resolves to a work stream', (tester) async {
    SharedPreferences.setMockInitialValues({
      'server_cookie': 'controlled-cookie',
    });
    final preferences = await SharedPreferences.getInstance();
    await StorageService.initCritical(preferences: preferences);
    final library = _GatedVideoLibrary(preferences: preferences);
    const host = 'https://server.test/kikoeru';
    const token = 'controlled-token';
    final container = ProviderContainer(
      overrides: [
        kikoeruApiServiceProvider.overrideWithValue(
          _OnlineVideoTreeApi([
            {'type': 'video', 'title': 'clip.mp4', 'hash': 'clip-hash'},
            {'type': 'video', 'title': 'next.mkv', 'hash': 'next-hash'},
            {
              'type': 'folder',
              'title': 'Disc 1',
              'children': [
                {'type': 'video', 'title': 'nested.avi', 'hash': 'nested-hash'},
              ],
            },
          ]),
        ),
        authProvider.overrideWith(
          (ref) => _TestAuth(const AuthState(host: host, token: token)),
        ),
        downloadServiceProvider.overrideWithValue(_EmptyDownloadRepository()),
        downloadedFileStateScannerProvider.overrideWithValue(
          DownloadedFileStateScanner(
            resolveDownloadedPath: (_, __) async => null,
            downloadRootPath: () async => '/downloads',
            fileExists: (_) async => false,
          ),
        ),
        videoLibraryProvider.overrideWith((ref) => library),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('en'),
          supportedLocales: S.supportedLocales,
          localizationsDelegates: S.localizationsDelegates,
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                FileExplorerWidget(work: Work(id: 42, title: 'Online work')),
              ],
            ),
          ),
        ),
      ),
    );

    final videoTab = find.byKey(const ValueKey('work-resource-videos-tab'));
    for (var frame = 0; frame < 200 && videoTab.evaluate().isEmpty; frame++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(videoTab, findsOneWidget);
    await tester.tap(videoTab);
    await tester.pumpAndSettle();
    final videoRow = find.byKey(const ValueKey('work-video-clip.mp4'));
    expect(videoRow, findsOneWidget);
    await tester.tap(videoRow);

    final screen = find.byType(FileVideoPlaybackScreen);
    for (var frame = 0; frame < 100 && screen.evaluate().isEmpty; frame++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 350));
    expect(screen, findsOneWidget);
    final playbackPage = tester.widget<FileVideoPlaybackScreen>(screen);
    expect(playbackPage.fileName, 'clip.mp4');
    expect(playbackPage.folderPath, '');
    expect(playbackPage.localPath, isNull);
    expect(
      playbackPage.siblingVideos.map(
        (video) => FileTreeUtils.itemPath(video.parentPath, video.file),
      ),
      ['clip.mp4', 'next.mkv'],
    );
    expect(playbackPage.streams, hasLength(1));
    expect(
      playbackPage.streams.single.url,
      '$host/api/media/stream/clip-hash?token=$token',
    );
    expect(playbackPage.streams.single.headers, {
      'Cookie': 'controlled-cookie',
    });
    expect(
      playbackPage.videoId,
      workVideoPlaybackId(
        sourceIdentity: workVideoSourceIdentity(workId: 42, host: host),
        workId: 42,
        fileIdentity: 'clip.mp4',
      ),
    );

    Navigator.of(tester.element(screen)).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.byKey(const ValueKey('work-resource-files-tab')));
    await tester.pumpAndSettle();
    final resourceVideo = find.text('clip.mp4');
    expect(resourceVideo, findsOneWidget);
    await tester.tap(resourceVideo);
    for (var frame = 0; frame < 100 && screen.evaluate().isEmpty; frame++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 350));
    expect(screen, findsOneWidget);
    expect(
      tester.widget<FileVideoPlaybackScreen>(screen).videoId,
      playbackPage.videoId,
    );
    expect(
      tester
          .widget<FileVideoPlaybackScreen>(screen)
          .siblingVideos
          .map((video) => FileTreeUtils.itemPath(video.parentPath, video.file)),
      ['clip.mp4', 'next.mkv'],
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
