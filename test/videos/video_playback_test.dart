import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide LocalHistoryEntry;
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:just_audio/just_audio.dart' show PlayerState, ProcessingState;
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:iroru/l10n/app_localizations.dart';
import 'package:iroru/src/models/audio_track.dart';
import 'package:iroru/src/models/work.dart';
import 'package:iroru/src/providers/audio_provider.dart';
import 'package:iroru/src/providers/auth_provider.dart';
import 'package:iroru/src/providers/lyric_provider.dart';
import 'package:iroru/src/providers/local_favorites_provider.dart';
import 'package:iroru/src/services/audio_player_service.dart';
import 'package:iroru/src/services/local_history_database.dart';
import 'package:iroru/src/services/remote_asset_cache.dart';
import 'package:iroru/src/services/storage_service.dart';
import 'package:iroru/src/utils/theme.dart';
import 'package:iroru/src/videos/jable_client.dart';
import 'package:iroru/src/videos/missav_client.dart';
import 'package:iroru/src/videos/ui/jable_account_screen.dart';
import 'package:iroru/src/videos/ui/video_account_screen.dart';
import 'package:iroru/src/videos/ui/video_details_screen.dart';
import 'package:iroru/src/videos/ui/video_playback_panel.dart';
import 'package:iroru/src/videos/ui/video_playback_settings_screen.dart';
import 'package:iroru/src/videos/video_download_task.dart';
import 'package:iroru/src/videos/video_downloads.dart';
import 'package:iroru/src/videos/video_library.dart';
import 'package:iroru/src/videos/video_models.dart';
import 'package:iroru/src/videos/video_playback_settings.dart';
import 'package:iroru/src/videos/video_player_platform.dart';
import 'package:iroru/src/videos/video_super_resolution.dart';
import 'package:iroru/src/videos/video_sleep_timer.dart';
import 'package:iroru/src/videos/video_providers.dart';
import 'package:iroru/src/screens/main_screen.dart';
import 'package:iroru/src/videos/ui/video_screen.dart';
import 'package:iroru/src/widgets/app_bottom_dock_transition.dart';
import 'package:iroru/src/widgets/app_navigation_scope.dart';
import 'package:iroru/src/widgets/app_navigation_shell.dart';
import 'package:iroru/src/widgets/responsive_dialog.dart';
import 'package:iroru/src/widgets/work_detail/work_title_header.dart';
import 'package:iroru/src/widgets/work_detail/work_metadata_sections.dart';
import '../helpers/fake_local_favorites_database.dart';

import '../support/linux_golden_file_comparator.dart';
import 'local_history_database_fake.dart';

final _testPlaybackSessions = <_FakePlaybackSession>[];

void _testPlayerWidget(
  String description,
  Future<void> Function(WidgetTester) body,
) {
  testWidgets(description, (tester) async {
    final initialSessionCount = _testPlaybackSessions.length;
    try {
      await body(tester);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      for (final session in _testPlaybackSessions.skip(initialSessionCount)) {
        if (session.attached && !session.disposed.isCompleted) {
          await session.disposed.future.timeout(const Duration(seconds: 5));
        }
      }
      await tester.pump();
      _testPlaybackSessions.removeRange(
        initialSessionCount,
        _testPlaybackSessions.length,
      );
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

Future<void> _pumpRouteTransition(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final defaultGoldenFileComparator = goldenFileComparator;
  const videoPlayerChannel = MethodChannel(
    'com.meteor.kikoeruflutter/video_player',
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUpAll(() {
    if (Platform.isLinux) {
      goldenFileComparator = LinuxTolerantGoldenFileComparator(
        Uri.parse('test/videos/video_playback_test.dart'),
      );
    }
    messenger.setMockMethodCallHandler(videoPlayerChannel, (call) {
      if (call.method == 'initialize') {
        return SynchronousFuture<Object?>({
          'brightness': false,
          'pictureInPicture': false,
        });
      }
      return SynchronousFuture<Object?>(null);
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) {
      return SynchronousFuture<Object?>(null);
    });
  });
  tearDownAll(() {
    goldenFileComparator = defaultGoldenFileComparator;
    messenger.setMockMethodCallHandler(videoPlayerChannel, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });

  _testPlayerWidget(
    'local video favorite is independent from the source favorite',
    (tester) async {
      const video = VideoItem(
        id: 'abc123-missav',
        title: 'ABC123 Fixture video',
        pageUrl: 'https://missav.ai/cn/abc123-missav',
      );
      final client = _TestMissavClient(_details())
        ..detailsForVideo = (video) =>
            VideoDetails(video: video, streams: _details().streams);
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);
      final favoritesDatabase = FakeLocalFavoritesDatabase();
      final session = _FakePlaybackSession();
      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _testVideoDetailsScreen(video: video, sessionFactory: () => session),
          localFavoritesDatabase: favoritesDatabase,
        ),
      );
      await tester.pumpAndSettle();

      final s = await S.delegate.load(const Locale('en'));
      expect(find.byTooltip(s.addLocalFavorite), findsOneWidget);
      expect(find.byTooltip(s.videoFavorites), findsOneWidget);
      await tester.tap(find.byTooltip(s.addLocalFavorite));
      await tester.pumpAndSettle();

      expect(
        await favoritesDatabase.contains(
          LocalFavoriteType.video,
          video.localFavoriteId,
        ),
        isTrue,
      );
      final saved = (await favoritesDatabase.list(
        LocalFavoriteType.video,
      )).single;
      expect(saved.details['title'], video.title);
      expect(saved.details['storageKey'], video.storageKey);
      expect(client.videoFavoriteChanges, isEmpty);
    },
  );

  _testPlayerWidget(
    'video details find another source, switch back, and keep the return stack',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const missavVideo = VideoItem(
        id: 'abc123-missav',
        title: 'ABC123 MissAV title',
        pageUrl: 'https://missav.ai/cn/abc123-missav',
      );
      const jableVideo = VideoItem(
        id: 'jable-123',
        sourceKey: 'jable',
        title: 'ABC-123 Jable title',
        pageUrl: 'https://jable.tv/videos/jable-123',
      );
      final targetDownload = VideoDownloadTask(
        id: jableVideo.storageKey,
        video: jableVideo,
        quality: '720p',
        isHls: true,
        status: VideoDownloadStatus.queued,
      );
      final client =
          _TestMissavClient(
              VideoDetails(video: missavVideo, streams: _details().streams),
            )
            ..detailsForVideo = (video) =>
                VideoDetails(video: video, streams: _details().streams);
      final jableClient = _TestPlaybackJableClient()
        ..searchPage = const VideoCatalogPage(
          title: 'Search results',
          url: 'https://jable.tv/search/abc-123',
          videos: [jableVideo],
        );
      final library = await _testLibrary();
      final favoritesDatabase = FakeLocalFavoritesDatabase();
      final downloads = _TestVideoDownloads(
        client: client,
        library: library,
        task: targetDownload,
      );
      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _videoDetailsLauncher(
            video: missavVideo,
            sessionFactory: () => _FakePlaybackSession(),
          ),
          jableClient: jableClient,
          localFavoritesDatabase: favoritesDatabase,
        ),
      );
      await tester.tap(find.text('Open video'));
      await tester.pumpAndSettle();

      final s = await S.delegate.load(const Locale('en'));
      final sourceMenu = find.byTooltip(s.switchVideoSource);
      expect(sourceMenu.hitTestable(), findsOneWidget);
      await tester.tap(find.byTooltip(s.addLocalFavorite));
      await tester.pumpAndSettle();
      expect(
        await favoritesDatabase.contains(
          LocalFavoriteType.video,
          missavVideo.localFavoriteId,
        ),
        isTrue,
      );
      await _selectVideoSource(tester, s, 'jable');

      final jableScreen = tester.widget<VideoDetailsScreen>(
        find.byType(VideoDetailsScreen),
      );
      expect(jableScreen.video.storageKey, jableVideo.storageKey);
      expect(jableScreen.alternateVideo?.storageKey, missavVideo.storageKey);
      expect(jableScreen.downloadedTask, same(targetDownload));
      expect(jableClient.searchQueries, ['ABC123']);
      expect(jableClient.searchLanguageTag, 'en');
      expect(find.byTooltip(s.removeLocalFavorite), findsOneWidget);
      expect(
        ProviderScope.containerOf(
          tester.element(find.byType(VideoDetailsScreen)),
        ).read(videoSelectedSourceProvider),
        'missav',
      );

      await tester.tap(find.byTooltip(s.removeLocalFavorite));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(s.addLocalFavorite));
      await tester.pumpAndSettle();
      final saved = (await favoritesDatabase.list(
        LocalFavoriteType.video,
      )).single;
      final alternateDetails =
          saved.details['alternateVideo'] as Map<String, Object?>;
      expect(saved.id, missavVideo.localFavoriteId);
      expect(alternateDetails['sourceKey'], 'missav');
      expect(alternateDetails['pageUrl'], missavVideo.pageUrl);

      client.setLocale('ja');
      await _selectVideoSource(tester, s, 'missav');
      final missavScreen = tester.widget<VideoDetailsScreen>(
        find.byType(VideoDetailsScreen),
      );
      expect(client.detailsLanguageTag, 'en');
      expect(missavScreen.video.storageKey, missavVideo.storageKey);
      expect(missavScreen.alternateVideo?.storageKey, jableVideo.storageKey);
      expect(jableClient.searchQueries, ['ABC123']);
      expect(find.byTooltip(s.removeLocalFavorite), findsOneWidget);
      await tester.tap(find.byTooltip(s.removeLocalFavorite));
      await tester.pumpAndSettle();
      expect(
        await favoritesDatabase.contains(
          LocalFavoriteType.video,
          missavVideo.localFavoriteId,
        ),
        isFalse,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Open video'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  _testPlayerWidget(
    'a saved alternate opens without a search when the original details fail',
    (tester) async {
      const alternate = VideoItem(
        sourceKey: 'jable',
        id: 'dvd-1',
        title: 'DVD-1 Alternate',
        pageUrl: 'https://jable.tv/videos/dvd-1/',
      );
      final client = _TestMissavClient(
        _details(),
        initializeError: const MissavException('Unavailable'),
      );
      final library = await _testLibrary();
      final jable = _TestPlaybackJableClient();
      await tester.pumpWidget(
        _app(
          client,
          library,
          _TestVideoDownloads(client: client, library: library),
          _videoDetailsLauncher(
            sessionFactory: () => _FakePlaybackSession(),
            alternateVideo: alternate,
          ),
          jableClient: jable,
        ),
      );
      await tester.tap(find.text('Open video'));
      await tester.pumpAndSettle();
      final s = await S.delegate.load(const Locale('en'));
      expect(find.text(s.videoLoadFailed), findsOneWidget);
      await _selectVideoSource(tester, s, 'jable');
      expect(jable.searchQueries, isEmpty);
      expect(jable.requestedVideo, same(alternate));
      expect(find.text(s.videoLoadFailed), findsNothing);
    },
  );

  for (final verified in [true, false]) {
    _testPlayerWidget(
      'video source verification retries only after approval ($verified)',
      (tester) async {
        const url = 'https://jable.tv/search/DVD-1/';
        const target = VideoItem(
          sourceKey: 'jable',
          id: 'dvd-1',
          title: 'DVD-1 Jable',
          pageUrl: 'https://jable.tv/videos/dvd-1/',
        );
        final client = _TestMissavClient(_details());
        final library = await _testLibrary();
        final jable = _TestPlaybackJableClient()
          ..searchError = const JableVerificationRequiredException(
            sourceUrl: url,
          )
          ..searchPage = const VideoCatalogPage(
            title: 'Search',
            url: url,
            videos: [target],
          );
        final urls = <String>[];
        await tester.pumpWidget(
          _app(
            client,
            library,
            _TestVideoDownloads(client: client, library: library),
            _videoDetailsLauncher(sessionFactory: () => _FakePlaybackSession()),
            jableClient: jable,
            jableVerificationResult: verified,
            jableVerificationUrls: urls,
          ),
        );
        await tester.tap(find.text('Open video'));
        await tester.pumpAndSettle();
        final s = await S.delegate.load(const Locale('en'));
        await _selectVideoSource(tester, s, 'jable');
        expect(urls, [url]);
        expect(jable.searchQueries, ['DVD-1', if (verified) 'DVD-1']);
        final screen = tester.widget<VideoDetailsScreen>(
          find.byType(VideoDetailsScreen),
        );
        expect(screen.video.sourceKey, verified ? 'jable' : 'missav');
        expect(find.text(s.workSourceNotFound('Jable')), findsNothing);
        expect(find.text(s.workSourceLoadFailed('Jable')), findsNothing);
      },
    );
  }

  for (final throws in [false, true]) {
    _testPlayerWidget(
      'video source lookup failure keeps the current detail (throws=$throws)',
      (tester) async {
        const video = VideoItem(
          id: 'abc-123-missav',
          title: 'ABC-123 MissAV title',
          pageUrl: 'https://missav.ai/cn/abc-123-missav',
        );
        final client =
            _TestMissavClient(
                VideoDetails(video: video, streams: _details().streams),
              )
              ..detailsForVideo = (video) =>
                  VideoDetails(video: video, streams: _details().streams);
        final jableClient = _TestPlaybackJableClient();
        if (throws) {
          jableClient.searchError = StateError('lookup failed');
        }
        final library = await _testLibrary();
        final downloads = _TestVideoDownloads(client: client, library: library);
        await tester.pumpWidget(
          _app(
            client,
            library,
            downloads,
            _videoDetailsLauncher(
              video: video,
              sessionFactory: () => _FakePlaybackSession(),
            ),
            jableClient: jableClient,
          ),
        );
        await tester.tap(find.text('Open video'));
        await tester.pumpAndSettle();

        final s = await S.delegate.load(const Locale('en'));
        await _selectVideoSource(tester, s, 'jable');
        expect(
          tester
              .widget<VideoDetailsScreen>(find.byType(VideoDetailsScreen))
              .video,
          same(video),
        );
        expect(
          find.text(
            throws
                ? s.workSourceLoadFailed('Jable')
                : s.workSourceNotFound('Jable'),
          ),
          findsOneWidget,
        );
        expect(
          ProviderScope.containerOf(
            tester.element(find.byType(VideoDetailsScreen)),
          ).read(videoSelectedSourceProvider),
          'missav',
        );
      },
    );
  }

  _testPlayerWidget(
    'iOS offers external subtitles without unsupported shaders',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final session = _FakeAdvancedPlaybackSession();
      await _pumpStandalonePlayer(tester, session);
      await _openSettings(tester);
      final s = await S.delegate.load(const Locale('en'));
      await _ensureMoreMenuItemVisible(tester, find.text(s.loadSubtitle));
      expect(find.text(s.loadSubtitle), findsOneWidget);
      expect(find.text(s.videoPlayerSuperResolution), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  _testPlayerWidget(
    'new video clears transient subtitle and super resolution state',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      var videoId = 'source-a';
      late StateSetter updateVideo;
      final session = _FakeAdvancedPlaybackSession();
      final library = await _testLibrary();

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: S.supportedLocales,
          localizationsDelegates: S.localizationsDelegates,
          home: StatefulBuilder(
            builder: (context, setState) {
              updateVideo = setState;
              return Scaffold(
                body: VideoPlaybackPanel(
                  key: const ValueKey('transient-settings-player'),
                  videoId: videoId,
                  library: library,
                  streams: _details().streams,
                  savePositionOnSourceChange: true,
                  sessionFactory: () => session,
                  platform: _TestVideoPlayerPlatform(),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = await S.delegate.load(const Locale('en'));
      await _chooseSetting(tester, '${l10n.playbackSpeed}: 2.0X');
      await _openSettings(tester);
      final superResolution = find.byTooltip(l10n.videoPlayerSuperResolution);
      await _ensureMoreMenuItemVisible(tester, superResolution);
      await tester.tap(superResolution);
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(
          CheckedPopupMenuItem<VideoSuperResolution>,
          l10n.videoPlayerSuperResolutionQuality,
        ),
      );
      await tester.pump();
      await _closeSettings(tester);
      await session.loadExternalSubtitle('/fixture.srt', title: 'Fixture');

      await _chooseSetting(tester, '${l10n.videoQuality}: 720p');
      expect(session.clearExternalSubtitleCount, 0);
      expect(session.externalSubtitlePath, '/fixture.srt');
      expect(session.superResolutionModes.last, VideoSuperResolution.quality);
      expect(session.snapshot.value.rate, 2);

      updateVideo(() => videoId = 'source-b');
      await tester.pumpAndSettle();

      expect(session.clearExternalSubtitleCount, 1);
      expect(session.externalSubtitlePath, isNull);
      expect(session.superResolutionModes.last, VideoSuperResolution.off);
      expect(session.snapshot.value.rate, 1);
      expect(tester.takeException(), isNull);
    },
  );

  _testPlayerWidget(
    'MissAV fetches details during entry before opening media',
    (tester) async {
      final client = _TestMissavClient(_details())..readyDetails = _details();
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);
      final session = _FakePlaybackSession();
      var sessionCreations = 0;

      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _videoDetailsLauncher(
            sessionFactory: () {
              sessionCreations++;
              return session;
            },
          ),
        ),
      );

      await tester.tap(find.text('Open video'));
      await tester.pump();
      await tester.pump();
      final route = ModalRoute.of(
        tester.element(find.byType(VideoDetailsScreen, skipOffstage: false)),
      )!;
      await tester.pump(route.transitionDuration * 0.5);
      expect(route.animation!.status, AnimationStatus.forward);
      expect(client.detailsCalls, 1);
      expect(sessionCreations, 0);
      expect(session.loadStreamCount, 0);

      await tester.pumpAndSettle();
      expect(client.detailsCalls, 1);
      expect(sessionCreations, 1);
      expect(session.loadStreamCount, 1);
    },
  );

  for (final outcome in ['ready', 'failed', 'popped']) {
    _testPlayerWidget(
      'MissAV prepares one player while online details are pending ($outcome)',
      (tester) async {
        final client = _TestMissavClient(_details())
          ..detailsCompleter = Completer<VideoDetails>();
        final library = await _testLibrary();
        final downloads = _TestVideoDownloads(client: client, library: library);
        final session = _FakePlaybackSession();
        var sessionCreations = 0;

        await tester.pumpWidget(
          _app(
            client,
            library,
            downloads,
            _videoDetailsLauncher(
              sessionFactory: () {
                sessionCreations++;
                return session;
              },
            ),
          ),
        );
        await tester.tap(find.text('Open video'));
        await tester.pump();
        await tester.pump();
        final route = ModalRoute.of(
          tester.element(find.byType(VideoDetailsScreen, skipOffstage: false)),
        )!;
        await tester.pump(route.transitionDuration * 0.5);
        expect(route.animation!.status, AnimationStatus.forward);
        expect(client.detailsCalls, 1);
        expect(sessionCreations, 0);

        await tester.pump(route.transitionDuration);
        await tester.pump();
        expect(route.animation!.status, AnimationStatus.completed);
        expect(sessionCreations, 1);
        expect(session.loadStreamCount, 0);

        switch (outcome) {
          case 'ready':
            client.detailsCompleter!.complete(_details());
          case 'failed':
            client.detailsCompleter!.completeError(
              const MissavException('Details failed'),
            );
          case 'popped':
            route.navigator!.pop();
            await tester.pump();
            expect(client.lastDetailsToken!.isCancelled, isTrue);
            expect(session.disposeCount, 1);
            client.detailsCompleter!.complete(_details());
        }
        await tester.pumpAndSettle();

        expect(sessionCreations, 1);
        expect(session.loadStreamCount, outcome == 'ready' ? 1 : 0);
        expect(session.disposeCount, outcome == 'ready' ? 0 : 1);
      },
    );
  }

  for (final supplementFails in [false, true]) {
    for (final covered in [false, true]) {
      _testPlayerWidget(
        'detail preview keeps one player across supplemental result (failure=$supplementFails, covered=$covered)',
        (tester) async {
          final completed = _details(isFavorite: true);
          final preview = VideoDetails(
            video: completed.video,
            sourceId: completed.sourceId,
            streams: completed.streams,
          );
          final client = _TestMissavClient(completed)
            ..readyDetails = preview
            ..detailsCompleter = Completer<VideoDetails>();
          final library = await _testLibrary();
          final downloads = _TestVideoDownloads(
            client: client,
            library: library,
          );
          final session = _FakePlaybackSession();
          var creations = 0;
          await tester.pumpWidget(
            _app(
              client,
              library,
              downloads,
              _testVideoDetailsScreen(
                video: _video(),
                sessionFactory: () {
                  creations++;
                  return session;
                },
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byType(VideoPlaybackPanel), findsOneWidget);
          expect(session.loadStreamCount, 1);
          expect(creations, 1);
          expect(client.detailsCalls, 1);
          final pendingFavorite = tester.widget<IconButton>(
            find.ancestor(
              of: find.byIcon(Icons.bookmark_outline),
              matching: find.byType(IconButton),
            ),
          );
          expect(pendingFavorite.onPressed, isNull);

          final navigator = Navigator.of(
            tester.element(find.byType(VideoDetailsScreen)),
          );
          if (covered) {
            unawaited(
              navigator.push(
                MaterialPageRoute<void>(
                  builder: (_) => const Scaffold(body: Text('Source catalog')),
                ),
              ),
            );
            await tester.pumpAndSettle();
          }
          client.switchAccount(isFavorite: true);
          if (supplementFails) {
            client.detailsCompleter!.completeError(
              const MissavException('Account request failed.'),
            );
          } else {
            client.detailsCompleter!.complete(completed);
          }
          await tester.pumpAndSettle();
          if (covered) {
            navigator.pop();
            await tester.pumpAndSettle();
          }
          expect(find.byType(VideoPlaybackPanel), findsOneWidget);
          expect(session.loadStreamCount, 1);
          expect(creations, 1);
          expect(client.detailsCalls, 1);
          expect(
            find.byIcon(
              supplementFails ? Icons.bookmark_outline : Icons.bookmark,
            ),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          if (supplementFails) {
            final s = await S.delegate.load(const Locale('en'));
            expect(find.text(s.loadFailed), findsOneWidget);
            expect(find.text(s.retry), findsOneWidget);
          }
        },
      );
    }
  }

  for (final supplementFails in [false, true]) {
    _testPlayerWidget(
      'supplement retry preserves playback and quality (failure=$supplementFails)',
      (tester) async {
        final preview = _details();
        final client = _TestMissavClient(preview)
          ..readyDetails = preview
          ..detailsCompleter = Completer<VideoDetails>()
          ..supplementCompleter = Completer<VideoDetails>();
        final library = await _testLibrary();
        final downloads = _TestVideoDownloads(client: client, library: library);
        final session = _FakePlaybackSession();
        await tester.pumpWidget(
          _app(
            client,
            library,
            downloads,
            _testVideoDetailsScreen(
              video: _video(),
              sessionFactory: () => session,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final s = await S.delegate.load(const Locale('en'));
        await _chooseSetting(tester, '${s.videoQuality}: 720p');
        await _closeSettings(tester);
        await tester.tap(find.byTooltip(s.videoPlay));
        await tester.pump();
        await session.seek(const Duration(seconds: 44));
        final loads = session.loadStreamCount;
        client.detailsCompleter!.completeError(
          const MissavException('Account request failed.'),
        );
        await tester.pumpAndSettle();
        client.detailsCompleter = null;
        client.readyDetails = null;
        client.detailsResult = VideoDetails(
          video: preview.video,
          streams: preview.streams
              .map(
                (stream) => VideoStream(label: stream.label, url: stream.url),
              )
              .toList(),
        );
        await tester.ensureVisible(find.text(s.retry));
        await tester.tap(find.text(s.retry));
        await tester.pumpAndSettle();
        expect(client.detailsCalls, 1);
        expect(client.supplementCalls, 1);
        expect(session.loadStreamCount, loads);
        expect(session.lastStreamUrl, 'https://cdn.example/video-720.m3u8');
        expect(session.snapshot.value.position, const Duration(seconds: 44));
        expect(session.snapshot.value.playing, isTrue);

        if (supplementFails) {
          client.supplementCompleter!.completeError(
            const MissavException('Account request still failed.'),
          );
        } else {
          client.switchAccount(isFavorite: true);
          client.supplementCompleter!.complete(
            VideoDetails(
              video: preview.video,
              sourceId: preview.sourceId,
              streams: preview.streams,
              isFavorite: true,
            ),
          );
        }
        await tester.pumpAndSettle();
        expect(session.loadStreamCount, loads);
        expect(session.lastStreamUrl, 'https://cdn.example/video-720.m3u8');
        expect(session.snapshot.value.position, const Duration(seconds: 44));
        expect(session.snapshot.value.playing, isTrue);
        expect(client.detailsCalls, 1);
        expect(
          find.text(s.loadFailed),
          supplementFails ? findsOneWidget : findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  _testPlayerWidget('MissAV cancels details when popped during entry', (
    tester,
  ) async {
    final client = _TestMissavClient(_details())
      ..detailsCompleter = Completer<VideoDetails>();
    final library = await _testLibrary();
    final downloads = _TestVideoDownloads(client: client, library: library);
    final session = _FakePlaybackSession();
    var sessionCreations = 0;

    await tester.pumpWidget(
      _app(
        client,
        library,
        downloads,
        _videoDetailsLauncher(
          sessionFactory: () {
            sessionCreations++;
            return session;
          },
        ),
      ),
    );
    await tester.tap(find.text('Open video'));
    await tester.pump();
    await tester.pump();
    final route = ModalRoute.of(
      tester.element(find.byType(VideoDetailsScreen, skipOffstage: false)),
    )!;
    await tester.pump(route.transitionDuration * 0.5);
    expect(route.animation!.status, AnimationStatus.forward);
    expect(client.detailsCalls, 1);
    expect(sessionCreations, 0);
    expect(client.lastDetailsToken, isNotNull);
    expect(client.lastDetailsToken!.isCancelled, isFalse);

    route.navigator!.pop();
    await tester.pump();
    expect(client.lastDetailsToken!.isCancelled, isTrue);
    client.detailsCompleter!.complete(_details());
    await tester.pumpAndSettle();

    expect(sessionCreations, 0);
    expect(find.byType(VideoPlaybackPanel), findsNothing);
    expect(find.byType(VideoDetailsScreen), findsNothing);
  });

  for (final detailsFail in [false, true]) {
    _testPlayerWidget(
      'completed download during entry wins over online details '
      '(failure=$detailsFail)',
      (tester) async {
        final client = _TestMissavClient(_details())
          ..detailsCompleter = Completer<VideoDetails>();
        final library = await _testLibrary();
        final downloads = _TestVideoDownloads(
          client: client,
          library: library,
          task: VideoDownloadTask(
            id: 'dvd-1',
            video: _video(),
            quality: 'Auto',
            isHls: true,
            status: VideoDownloadStatus.downloading,
            localPath: '/offline/video/index.m3u8',
          ),
        );
        final session = _FakePlaybackSession();

        await tester.pumpWidget(
          _app(
            client,
            library,
            downloads,
            _videoDetailsLauncher(sessionFactory: () => session),
          ),
        );
        await tester.tap(find.text('Open video'));
        await tester.pump();
        await tester.pump();
        expect(client.detailsCalls, 1);

        downloads.completeDownload();
        await tester.pump();
        if (detailsFail) {
          client.detailsCompleter!.completeError(
            const MissavException('Online details failed.'),
          );
        } else {
          client.detailsCompleter!.complete(_details());
        }
        await tester.pumpAndSettle();

        expect(session.loadFileCount, 1);
        expect(session.loadStreamCount, 0);
        expect(session.localPath, downloads.task!.localPath);
        expect(find.byType(VideoPlaybackPanel), findsOneWidget);
      },
    );
  }

  _testPlayerWidget(
    'detail route pop pauses before completion and retains its surface',
    (tester) async {
      final client = _TestMissavClient(_details());
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);
      final session = _FakePlaybackSession();

      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _videoDetailsLauncher(sessionFactory: () => session),
        ),
      );
      await tester.tap(find.text('Open video'));
      await tester.pumpAndSettle();
      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoPlay));
      await tester.pump();
      expect(session.snapshot.value.playing, isTrue);

      final detailContext = tester.element(find.byType(VideoDetailsScreen));
      final navigator = Navigator.of(detailContext);
      final route = ModalRoute.of(detailContext)!;
      final playbackLayout = find.byKey(
        const ValueKey('video-playback-layout'),
      );
      var routeCompleted = false;
      unawaited(route.completed.then((_) => routeCompleted = true));

      navigator.userGestureInProgressNotifier.value = true;
      await tester.pump();
      expect(session.pauseCount, 0);
      expect(session.snapshot.value.playing, isTrue);
      navigator.userGestureInProgressNotifier.value = false;
      await tester.pump();
      expect(session.pauseCount, 0);
      expect(session.snapshot.value.playing, isTrue);

      await tester.tap(find.byTooltip(l10n.videoFullscreen));
      await tester.pumpAndSettle();
      expect(session.pauseCount, 0);
      expect(session.snapshot.value.playing, isTrue);
      expect(session.loadStreamCount, 1);
      expect(session.surfaceMountCount, 1);
      expect(session.surfaceDisposeCount, 0);
      expect(ModalRoute.of(tester.element(playbackLayout)), same(route));
      expect(route.isCurrent, isTrue);
      expect(
        find.byKey(const ValueKey('video-fullscreen-placeholder')),
        findsNothing,
      );
      await tester.tap(find.byTooltip(l10n.videoFullscreen));
      await tester.pumpAndSettle();
      expect(session.pauseCount, 0);
      expect(session.snapshot.value.playing, isTrue);
      expect(session.loadStreamCount, 1);
      expect(session.surfaceMountCount, 1);
      expect(session.surfaceDisposeCount, 0);
      expect(ModalRoute.of(tester.element(playbackLayout)), same(route));
      expect(route.isCurrent, isTrue);

      navigator.pop();
      await tester.pump();
      expect(session.pauseCount, greaterThan(0));
      expect(session.snapshot.value.playing, isFalse);
      expect(routeCompleted, isFalse);
      expect(session.disposeCount, 0);
      expect(find.byKey(const ValueKey('fake-video-surface')), findsOneWidget);

      await tester.pumpAndSettle();
      expect(routeCompleted, isTrue);
    },
  );

  _testPlayerWidget(
    'covered video session cannot overwrite newer same-video progress',
    (tester) async {
      const stalePosition = Duration(seconds: 10);
      const currentPosition = Duration(seconds: 60);
      final library = await _testLibrary();
      final oldSession = _PauseGatedPlaybackSession();
      final pauseGate = Completer<void>();
      oldSession.nextPauseCompleter = pauseGate;
      final middleSession = _FakePlaybackSession();
      final currentSession = _FakePlaybackSession();

      Widget page(
        String routeId,
        String videoId,
        _FakePlaybackSession session,
      ) => Scaffold(
        body: VideoPlaybackPanel(
          key: ValueKey('player-$routeId'),
          videoId: videoId,
          library: library,
          streams: _details().streams,
          initialPosition: library.positionFor(videoId),
          savePositionOnSourceChange: true,
          sessionFactory: () => session,
          platform: _TestVideoPlayerPlatform(),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: S.supportedLocales,
          localizationsDelegates: S.localizationsDelegates,
          home: page('a-old', 'A', oldSession),
        ),
      );
      await tester.pumpAndSettle();
      oldSession.emitSnapshot(position: stalePosition, playing: true);
      final navigator = Navigator.of(
        tester.element(find.byKey(const ValueKey('player-a-old'))),
      );

      unawaited(
        navigator.push<void>(
          MaterialPageRoute<void>(
            builder: (_) => page('b', 'B', middleSession),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(oldSession.nextPauseCompleter, isNull);

      unawaited(
        navigator.push<void>(
          MaterialPageRoute<void>(
            builder: (_) => page('a-current', 'A', currentSession),
          ),
        ),
      );
      await tester.pumpAndSettle();
      currentSession.emitSnapshot(position: currentPosition, playing: true);
      await tester.pump(const Duration(seconds: 6));
      expect(library.positionFor('A'), currentPosition);

      pauseGate.complete();
      await tester.pumpAndSettle();
      expect(library.positionFor('A'), currentPosition);

      navigator.pop();
      await tester.pumpAndSettle();
      expect(library.positionFor('A'), currentPosition);
      await tester.pump(const Duration(seconds: 6));
      expect(library.positionFor('A'), currentPosition);

      navigator.pop();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 6));
      expect(library.positionFor('A'), currentPosition);

      const explicitSeekPosition = Duration(seconds: 90);
      final slider = tester.widget<Slider>(
        find.byKey(const ValueKey('video-position-slider')),
      );
      slider.onChanged!(explicitSeekPosition.inMilliseconds.toDouble());
      slider.onChangeEnd!(explicitSeekPosition.inMilliseconds.toDouble());
      await tester.pump();
      oldSession.emitSnapshot(position: explicitSeekPosition);
      await tester.pump();
      await tester.pump(const Duration(seconds: 6));
      expect(library.positionFor('A'), explicitSeekPosition);

      navigator.pop();
      await tester.pumpAndSettle();
      expect(library.positionFor('A'), explicitSeekPosition);
      expect(tester.takeException(), isNull);
    },
  );

  _testPlayerWidget(
    'shared navigation stays interactive inline and hides only during video fullscreen',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final client = _TestMissavClient(_details());
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);
      final session = _FakePlaybackSession();
      final navigation = AppNavigationController();
      addTearDown(navigation.dispose);
      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _testVideoDetailsScreen(
            video: _video(),
            sessionFactory: () => session,
          ),
          appNavigationController: navigation,
        ),
      );
      await tester.pumpAndSettle();

      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoPlay));
      await tester.pump();
      for (final size in const [Size(400, 800), Size(1200, 800)]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        final isLandscape = size.width > size.height;
        final navigationWidget = find.byType(
          isLandscape ? NavigationRail : NavigationBar,
        );
        expect(navigation.navigationVisible, isTrue);
        expect(navigationWidget, findsOneWidget);

        await tester.tap(
          find.descendant(
            of: navigationWidget,
            matching: find.byIcon(Icons.video_library_outlined),
          ),
        );
        await tester.pumpAndSettle();
        expect(navigation.selectedIndex, 2);
        await tester.tap(
          find.descendant(
            of: navigationWidget,
            matching: find.byIcon(Icons.library_music_outlined),
          ),
        );
        await tester.pumpAndSettle();
        expect(navigation.selectedIndex, 0);

        expect(session.snapshot.value.playing, isFalse);
        expect(navigationWidget, findsOneWidget);

        await tester.tap(find.byTooltip(l10n.videoPlay));
        await tester.pumpAndSettle();
        expect(session.snapshot.value.playing, isTrue);
        await tester.tap(
          find.byKey(const ValueKey('video-fullscreen-control')),
        );
        await tester.pumpAndSettle();
        expect(session.snapshot.value.playing, isTrue);
        expect(navigation.navigationVisible, isFalse);
        expect(navigation.selectedIndex, 0);
        expect(navigationWidget, findsNothing);
        expect(
          tester.getRect(find.byKey(const ValueKey('video-playback-layout'))),
          Rect.fromLTWH(0, 0, size.width, size.height),
        );

        await tester.tap(
          find.byKey(const ValueKey('video-fullscreen-control')),
        );
        await tester.pumpAndSettle();
        expect(session.snapshot.value.playing, isTrue);
        expect(navigation.navigationVisible, isTrue);
        expect(navigationWidget, findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    },
  );

  _testPlayerWidget(
    'video tab switch saves and pauses playback even while iOS PiP is active',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final client = _TestMissavClient(_details());
      final library = await _testLibrary();
      await StorageService.initCritical(
        preferences: await SharedPreferences.getInstance(),
      );
      final downloads = _TestVideoDownloads(client: client, library: library);
      final session = _FakePlaybackSession();
      final platform = _FakeDesktopPiPPlatform(
        platform: TargetPlatform.iOS,
        initiallyInPip: false,
      );
      final navigation = AppNavigationController();
      addTearDown(navigation.dispose);

      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          const MainScreen(),
          appNavigationController: navigation,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final navBar = find.byType(NavigationBar);
      await tester.tap(
        find.descendant(
          of: navBar,
          matching: find.byIcon(Icons.video_library_outlined),
        ),
      );
      await _pumpRouteTransition(tester);
      unawaited(
        pushWorkDetailRoute(
          tester.element(find.byType(VideoScreen)),
          builder: (_) => _testVideoDetailsScreen(
            video: _video(),
            sessionFactory: () => session,
            platform: platform,
          ),
        ),
      );
      await _pumpRouteTransition(tester);
      expect(navigation.tabNavigator(appVideoTabIndex)!.canPop(), isTrue);
      for (
        var frame = 0;
        (client.detailsCalls == 0 || session.loadStreamCount == 0) &&
            frame < 40;
        frame++
      ) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(client.detailsCalls, 1);
      expect(session.loadStreamCount, 1);

      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoPlay));
      await _pumpRouteTransition(tester);
      expect(session.snapshot.value.playing, isTrue);
      await session.seek(const Duration(seconds: 37));
      platform.startPictureInPicture();
      await _pumpRouteTransition(tester);
      expect(session.snapshot.value.playing, isTrue);

      await tester.tap(
        find.descendant(
          of: navBar,
          matching: find.byIcon(Icons.library_music_outlined),
        ),
      );
      await _pumpRouteTransition(tester);
      for (
        var i = 0;
        i < 20 && library.positionFor('dvd-1') != const Duration(seconds: 37);
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(session.snapshot.value.playing, isFalse);
      expect(library.positionFor('dvd-1'), const Duration(seconds: 37));

      await tester.tap(
        find.descendant(
          of: navBar,
          matching: find.byIcon(Icons.video_library_outlined),
        ),
      );
      await _pumpRouteTransition(tester);
      expect(find.byType(VideoDetailsScreen), findsOneWidget);
      expect(session.snapshot.value.playing, isFalse);
      await platform.exitPictureInPicture();
      await tester.pump();
      await tester.tap(find.byTooltip(l10n.videoPlay));
      await _pumpRouteTransition(tester);
      expect(session.snapshot.value.playing, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  _testPlayerWidget(
    'leaving Video pauses iOS PiP when a root player route covers tabs',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final client = _TestMissavClient(_details());
      final library = await _testLibrary();
      await StorageService.initCritical(
        preferences: await SharedPreferences.getInstance(),
      );
      final downloads = _TestVideoDownloads(client: client, library: library);
      final session = _FakePlaybackSession();
      final platform = _FakeDesktopPiPPlatform(
        platform: TargetPlatform.iOS,
        initiallyInPip: false,
      );
      final navigation = AppNavigationController();
      addTearDown(navigation.dispose);

      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          const MainScreen(),
          appNavigationController: navigation,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final navBar = find.byType(NavigationBar);
      await tester.tap(
        find.descendant(
          of: navBar,
          matching: find.byIcon(Icons.video_library_outlined),
        ),
      );
      await _pumpRouteTransition(tester);
      unawaited(
        pushWorkDetailRoute(
          tester.element(find.byType(VideoScreen)),
          builder: (_) => _testVideoDetailsScreen(
            video: _video(),
            sessionFactory: () => session,
            platform: platform,
          ),
        ),
      );
      await _pumpRouteTransition(tester);
      for (
        var frame = 0;
        (client.detailsCalls == 0 || session.loadStreamCount == 0) &&
            frame < 40;
        frame++
      ) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(client.detailsCalls, 1);
      expect(session.loadStreamCount, 1);

      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoPlay));
      await _pumpRouteTransition(tester);
      platform.startPictureInPicture();
      await _pumpRouteTransition(tester);
      expect(session.snapshot.value.playing, isTrue);

      final videoNavigator = navigation.tabNavigator(appVideoTabIndex)!;
      final videoDetailsRoute = ModalRoute.of(
        tester.element(find.byType(VideoDetailsScreen)),
      )!;
      expect(videoDetailsRoute.navigator, same(videoNavigator));
      final rootNavigator = AppNavigationScope.navigatorOf(
        tester.element(find.byType(VideoDetailsScreen)),
      );
      final rootRoute = MaterialPageRoute<void>(
        settings: appImmersiveRouteSettings,
        builder: (_) => const Scaffold(body: Text('Full audio player')),
      );
      var rootRouteCompleted = false;
      unawaited(rootRoute.completed.then((_) => rootRouteCompleted = true));
      expect(rootNavigator, isNot(same(videoNavigator)));
      unawaited(rootNavigator.push<void>(rootRoute));
      await tester.pump();
      expect(rootNavigator.canPop(), isTrue);
      expect(rootRoute.animation?.status, AnimationStatus.forward);
      expect(navigation.rootRouteCoversTabs, isTrue);
      expect(session.snapshot.value.playing, isTrue);

      navigation.selectTab(appAudioTabIndex);
      navigation
          .tabNavigator(appAudioTabIndex)!
          .push<void>(
            MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('Audio work details')),
            ),
          );
      rootNavigator.popUntil((route) => route.isFirst);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(rootNavigator.canPop(), isFalse);
      expect(rootRoute.isActive, isFalse);
      expect(
        rootRouteCompleted,
        isTrue,
        reason: 'route animation status=${rootRoute.animation?.status}',
      );
      expect(navigation.rootRouteCoversTabs, isFalse);
      expect(find.byType(NavigationBar).hitTestable(), findsOneWidget);
      expect(find.text('Audio work details'), findsOneWidget);
      expect(session.snapshot.value.playing, isFalse);

      await tester.tap(
        find.descendant(
          of: navBar,
          matching: find.byIcon(Icons.video_library_outlined),
        ),
      );
      await _pumpRouteTransition(tester);
      expect(find.byType(VideoDetailsScreen), findsOneWidget);
      expect(session.snapshot.value.playing, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  _testPlayerWidget(
    'Android PiP exit pops its root route and preserves the Video tab detail',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final client = _TestMissavClient(_details());
      final library = await _testLibrary();
      await StorageService.initCritical(
        preferences: await SharedPreferences.getInstance(),
      );
      final downloads = _TestVideoDownloads(client: client, library: library);
      final session = _FakePlaybackSession();
      final platform = _FakeDesktopPiPPlatform(
        platform: TargetPlatform.android,
        initiallyInPip: false,
      );
      final navigation = AppNavigationController();
      addTearDown(navigation.dispose);

      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          const MainScreen(),
          appNavigationController: navigation,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final navBar = find.byType(NavigationBar);
      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(
        find.descendant(
          of: navBar,
          matching: find.byIcon(Icons.video_library_outlined),
        ),
      );
      await _pumpRouteTransition(tester);
      unawaited(
        pushWorkDetailRoute(
          tester.element(find.byType(VideoScreen)),
          builder: (_) => _testVideoDetailsScreen(
            video: _video(),
            sessionFactory: () => session,
            platform: platform,
          ),
        ),
      );
      await _pumpRouteTransition(tester);
      for (
        var frame = 0;
        (client.detailsCalls == 0 || session.loadStreamCount == 0) &&
            frame < 40;
        frame++
      ) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(client.detailsCalls, 1);
      expect(session.loadStreamCount, 1);
      await tester.tap(find.byTooltip(l10n.videoPlay));
      await _pumpRouteTransition(tester);

      platform.startPictureInPicture();
      await _pumpRouteTransition(tester);
      expect(session.snapshot.value.playing, isTrue);
      expect(find.byType(VideoDetailsScreen), findsNothing);
      expect(
        find.byType(VideoDetailsScreen, skipOffstage: false),
        findsOneWidget,
      );

      await platform.exitPictureInPicture();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(VideoDetailsScreen), findsOneWidget);
      expect(navigation.rootRouteCoversTabs, isFalse);
      expect(session.snapshot.value.playing, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  _testPlayerWidget(
    'Video tab fullscreen updates the Shell from its child Navigator',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final client = _TestMissavClient(_details());
      final library = await _testLibrary();
      await StorageService.initCritical(
        preferences: await SharedPreferences.getInstance(),
      );
      final downloads = _TestVideoDownloads(client: client, library: library);
      final session = _FakePlaybackSession();
      final navigation = AppNavigationController();
      addTearDown(navigation.dispose);

      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          const MainScreen(),
          appNavigationController: navigation,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final navBar = find.byType(NavigationBar);
      await tester.tap(
        find.descendant(
          of: navBar,
          matching: find.byIcon(Icons.video_library_outlined),
        ),
      );
      await _pumpRouteTransition(tester);
      unawaited(
        pushWorkDetailRoute(
          tester.element(find.byType(VideoScreen)),
          builder: (_) => _testVideoDetailsScreen(
            video: _video(),
            sessionFactory: () => session,
            platform: _TestVideoPlayerPlatform(),
          ),
        ),
      );
      await _pumpRouteTransition(tester);
      for (
        var frame = 0;
        (client.detailsCalls == 0 || session.loadStreamCount == 0) &&
            frame < 40;
        frame++
      ) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(client.detailsCalls, 1);
      expect(session.loadStreamCount, 1);

      final detailRoute = ModalRoute.of(
        tester.element(find.byType(VideoDetailsScreen)),
      )!;
      expect(
        detailRoute.navigator,
        same(navigation.tabNavigator(appVideoTabIndex)),
      );
      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoPlay));
      await _pumpRouteTransition(tester);
      expect(session.snapshot.value.playing, isTrue);
      expect(navigation.navigationVisible, isTrue);

      await tester.tap(find.byKey(const ValueKey('video-fullscreen-control')));
      await _pumpRouteTransition(tester);
      expect(navigation.rootRouteCoversTabs, isFalse);
      expect(navigation.navigationVisible, isFalse);
      expect(navigation.fullscreenTransition, isNotNull);
      expect(navBar.hitTestable(), findsNothing);
      expect(session.snapshot.value.playing, isTrue);

      await tester.tap(find.byKey(const ValueKey('video-fullscreen-control')));
      await _pumpRouteTransition(tester);
      await tester.pump();
      expect(navigation.navigationVisible, isTrue);
      expect(navBar.hitTestable(), findsOneWidget);
      expect(session.snapshot.value.playing, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  _testPlayerWidget(
    'video menus keep the Video tab visible and apply selections',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final client = _TestMissavClient(_details());
      final library = await _testLibrary();
      await StorageService.initCritical(
        preferences: await SharedPreferences.getInstance(),
      );
      final downloads = _TestVideoDownloads(client: client, library: library);
      final session = _FakePlaybackSession();
      final navigation = AppNavigationController();
      addTearDown(navigation.dispose);

      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          const MainScreen(),
          appNavigationController: navigation,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byIcon(Icons.settings_outlined).first);
      await _pumpRouteTransition(tester);
      await tester.pump();
      await tester.tap(find.byIcon(Icons.video_library_outlined).first);
      await _pumpRouteTransition(tester);
      unawaited(
        pushWorkDetailRoute(
          tester.element(find.byType(VideoScreen)),
          builder: (_) => _testVideoDetailsScreen(
            video: _video(),
            sessionFactory: () => session,
            platform: _TestVideoPlayerPlatform(),
          ),
        ),
      );
      await _pumpRouteTransition(tester);
      for (var frame = 0; session.loadStreamCount == 0 && frame < 40; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(session.loadStreamCount, 1);

      final l10n = await S.delegate.load(const Locale('en'));
      final tabs = tester.widget<PageView>(
        find.byKey(const ValueKey('main-tab-pages')),
      );
      final settingsScreen = find.byKey(
        const PageStorageKey('settings_screen'),
      );
      expect(tabs.controller!.page, closeTo(appVideoTabIndex, .01));
      expect(settingsScreen.hitTestable(), findsNothing);

      Future<void> choose(Finder button, Finder option) async {
        await tester.tap(button);
        for (var frame = 0; frame < 30; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(tabs.controller!.page, closeTo(appVideoTabIndex, .01));
        expect(settingsScreen.hitTestable(), findsNothing);
        expect(option.hitTestable(), findsOneWidget);
        await tester.tap(option);
        await _pumpRouteTransition(tester);
        await tester.pump();
      }

      await choose(find.byTooltip(l10n.playbackSpeed), find.text('2.0X'));
      expect(session.snapshot.value.rate, 2);

      await tester.tap(find.byKey(const ValueKey('video-fullscreen-control')));
      await _pumpRouteTransition(tester);
      expect(navigation.navigationVisible, isFalse);
      tester.view.physicalSize = const Size(844, 390);
      await _pumpRouteTransition(tester);
      await tester.pump();
      session.emitSnapshot(
        subtitleTracks: const [
          VideoPlaybackTrack(id: 'auto', label: 'Automatic'),
          VideoPlaybackTrack(id: 'subtitle-en', label: 'English'),
        ],
      );
      await tester.pump();

      await choose(
        find.byTooltip(l10n.videoPlayerAspectRatio),
        find.text(l10n.videoPlayerFitCover),
      );
      expect(
        (await SharedPreferences.getInstance()).getInt('video_player_v1_fit'),
        VideoPlayerFit.cover.index,
      );
      await tester.tap(find.byTooltip(l10n.playbackSpeed));
      await _pumpRouteTransition(tester);
      await tester.binding.handlePopRoute();
      await _pumpRouteTransition(tester);
      await tester.pump();
      expect(navigation.navigationVisible, isFalse);
      expect(tabs.controller!.page, closeTo(appVideoTabIndex, .01));
      await choose(find.byTooltip(l10n.playbackSpeed), find.text('1.5X'));
      expect(session.snapshot.value.rate, 1.5);
      await choose(
        find.byKey(const ValueKey('video-subtitle-menu')),
        find.text('${l10n.videoPlayerSubtitleTrack}: English'),
      );
      expect(session.selectedSubtitleTrack, 'subtitle-en');
      await choose(find.byTooltip(l10n.videoQuality), find.text('720p'));
      expect(session.lastStreamUrl, 'https://cdn.example/video-720.m3u8');
      expect(find.byType(VideoDetailsScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final (initialId, loadedId, loadedTitle, before, after) in [
    (
      'abc-123-uncensored-leak',
      'abc-123',
      'ABC-123 Loaded title',
      'ABC-123',
      'ABC-123',
    ),
    ('abc-123', 'source-entry', 'Loaded title', 'ABC-123', 'ABC-123'),
    ('source-entry', 'source-entry', 'ABC-123 Loaded title', '', 'ABC-123'),
    ('source-entry', 'source-entry', 'Loaded title', '', 'Loaded title'),
  ]) {
    _testPlayerWidget('video detail toolbar for $initialId and $loadedTitle', (
      tester,
    ) async {
      final initial = VideoItem(
        id: initialId,
        title: 'Listing title',
        pageUrl: 'https://missav.ai/cn/$initialId',
      );
      final details = VideoDetails(
        video: VideoItem(
          id: loadedId,
          title: loadedTitle,
          pageUrl: initial.pageUrl,
        ),
        streams: _details().streams,
      );
      final client = _TestMissavClient(details)
        ..detailsCompleter = Completer<VideoDetails>();
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);
      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _testVideoDetailsScreen(
            video: initial,
            sessionFactory: () => _FakePlaybackSession(),
          ),
        ),
      );
      await tester.pump();
      final appBar = find.byType(AppBar);
      expect(
        find.descendant(of: appBar, matching: find.text(before)),
        findsOneWidget,
      );

      client.detailsCompleter!.complete(details);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: appBar, matching: find.text(after)),
        findsOneWidget,
      );
      expect(
        find.byWidgetPredicate(
          (widget) => widget is WorkTitleHeader && widget.title == loadedTitle,
        ),
        findsOneWidget,
      );
      if (after != loadedTitle) {
        expect(
          find.descendant(of: appBar, matching: find.text(loadedTitle)),
          findsNothing,
        );
      }
    });
  }

  _testPlayerWidget('video detail toolbar shows the title after load failure', (
    tester,
  ) async {
    const video = VideoItem(
      id: 'source-entry',
      title: 'Listing title',
      pageUrl: 'https://missav.ai/cn/source-entry',
    );
    final client = _TestMissavClient(_details())
      ..detailsCompleter = Completer<VideoDetails>();
    final library = await _testLibrary();
    final downloads = _TestVideoDownloads(client: client, library: library);
    await tester.pumpWidget(
      _app(
        client,
        library,
        downloads,
        _testVideoDetailsScreen(
          video: video,
          sessionFactory: () => _FakePlaybackSession(),
        ),
      ),
    );
    for (var frame = 0; frame < 30 && client.detailsCalls == 0; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(client.detailsCalls, 1);
    client.detailsCompleter!.completeError(const MissavException('Failed'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text(video.title),
      ),
      findsOneWidget,
    );
    final l10n = await S.delegate.load(const Locale('en'));
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byTooltip(l10n.addLocalFavorite),
      ),
      findsOneWidget,
    );
    expect(find.text(l10n.videoOpenSource), findsOneWidget);
    final star = find.ancestor(
      of: find.byTooltip(l10n.addLocalFavorite),
      matching: find.byType(IconButton),
    );
    expect(tester.widget<IconButton>(star).onPressed, isNull);
    client.detailsCompleter = null;
    await tester.tap(find.text(l10n.retry));
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(star).onPressed, isNotNull);
    expect(find.byTooltip(l10n.switchVideoSource), findsOneWidget);
  });

  _testPlayerWidget(
    'local star stays in place while the title and source link load',
    (tester) async {
      final details = _details();
      final client = _TestMissavClient(details)
        ..detailsCompleter = Completer<VideoDetails>();
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);
      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _testVideoDetailsScreen(
            video: _video(),
            sessionFactory: () => _FakePlaybackSession(),
          ),
        ),
      );
      for (var frame = 0; frame < 30 && client.detailsCalls == 0; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      final l10n = await S.delegate.load(const Locale('en'));
      final appBar = find.byType(AppBar);
      final star = find.descendant(
        of: appBar,
        matching: find.byTooltip(l10n.addLocalFavorite),
      );
      final position = tester.getCenter(star);
      expect(find.byTooltip(l10n.videoOpenSource), findsNothing);

      client.detailsCompleter!.complete(details);
      await tester.pumpAndSettle();
      expect(tester.getCenter(star), position);
      final header = find.byType(WorkTitleHeader);
      final sourceAction = find.descendant(
        of: header,
        matching: find.byTooltip(l10n.videoOpenSource),
      );
      expect(sourceAction, findsOneWidget);
      expect(
        find.descendant(
          of: appBar,
          matching: find.byTooltip(l10n.videoOpenSource),
        ),
        findsNothing,
      );
      await tester.ensureVisible(sourceAction);
      await tester.pumpAndSettle();
      expect(sourceAction.hitTestable(), findsOneWidget);
    },
  );

  for (final size in [const Size(320, 640), const Size(1200, 800)]) {
    _testPlayerWidget('video detail title and actions stay ordered at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final client = _TestMissavClient(_details());
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);
      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _videoDetailsLauncher(sessionFactory: () => _FakePlaybackSession()),
          theme: ThemeData(appBarTheme: const AppBarTheme(centerTitle: true)),
        ),
      );
      await tester.tap(find.text('Open video'));
      await tester.pumpAndSettle();

      final appBar = find.byType(AppBar);
      final title = find.descendant(of: appBar, matching: find.text('DVD-1'));
      final titleStyle = DefaultTextStyle.of(
        tester.element(title),
      ).style.merge(tester.widget<Text>(title).style);
      expect(titleStyle.fontSize, 18);
      expect(titleStyle.fontWeight, FontWeight.bold);
      expect(
        find.descendant(of: appBar, matching: find.byType(BackButton)),
        findsOneWidget,
      );
      expect(tester.getTopLeft(title).dx, closeTo(kToolbarHeight + 4, 0.1));
      final l10n = await S.delegate.load(const Locale('en'));
      final actions = <Finder>[
        for (final label in [
          l10n.download,
          l10n.videoAddToPlaylist,
          l10n.videoFavorites,
          l10n.addLocalFavorite,
        ])
          find.descendant(of: appBar, matching: find.byTooltip(label)),
      ];
      for (final action in actions) {
        final button = find.ancestor(
          of: action,
          matching: find.byType(IconButton),
        );
        expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
        final icon = find.descendant(of: button, matching: find.byType(Icon));
        expect(tester.getSize(icon), const Size(24, 24));
      }
      for (var index = 1; index < actions.length; index++) {
        expect(
          tester.getCenter(actions[index]).dx -
              tester.getCenter(actions[index - 1]).dx,
          closeTo(40, 0.1),
        );
      }
      final header = find.byType(WorkTitleHeader);
      final sourceAction = find.descendant(
        of: header,
        matching: find.byTooltip(l10n.videoOpenSource),
      );
      expect(sourceAction, findsOneWidget);
      expect(
        find.descendant(
          of: appBar,
          matching: find.byTooltip(l10n.videoOpenSource),
        ),
        findsNothing,
      );
      await tester.ensureVisible(sourceAction);
      await tester.pumpAndSettle();
      expect(sourceAction.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  _testPlayerWidget('portrait detail tags scroll above shared navigation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const genre = VideoLink(
      label: 'Last genre',
      url: 'https://missav.ai/cn/genres/last',
      kind: VideoLinkKind.category,
    );
    final client = _TestMissavClient(
      _details(
        metadata: {'Fixture info': List.filled(50, 'Detail line').join('\n')},
        tags: const [genre],
      ),
    );
    final library = await _testLibrary();
    final downloads = _TestVideoDownloads(client: client, library: library);
    final navigation = AppNavigationController();
    addTearDown(navigation.dispose);
    await tester.pumpWidget(
      _app(
        client,
        library,
        downloads,
        _testVideoDetailsScreen(
          video: _video(),
          sessionFactory: () => _FakePlaybackSession(),
        ),
        appNavigationController: navigation,
      ),
    );
    await tester.pumpAndSettle();

    final tag = find.text(genre.label);
    await tester.scrollUntilVisible(
      tag,
      500,
      scrollable: find
          .descendant(
            of: find.byKey(
              const PageStorageKey('video-details-portrait-dvd-1'),
            ),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(tag.hitTestable(), findsOneWidget);
    expect(
      tester.getBottomLeft(tag).dy,
      lessThanOrEqualTo(tester.getTopLeft(find.byType(NavigationBar)).dy),
    );
    expect(tester.takeException(), isNull);
  });

  for (final theme in [AppTheme.lightTheme(null), AppTheme.darkTheme(null)]) {
    _testPlayerWidget('landscape detail scrolling keeps the app bar color', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final client = _TestMissavClient(
        _details(
          metadata: {
            'Fixture info': List.filled(100, 'Detail line').join('\n'),
          },
        ),
      );
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);
      final session = _FakePlaybackSession();
      await tester.pumpWidget(
        RepaintBoundary(
          key: const ValueKey('video-details-paint'),
          child: _app(
            client,
            library,
            downloads,
            _testVideoDetailsScreen(
              video: _video(),
              sessionFactory: () => session,
            ),
            theme: theme,
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<int> appBarPixel() async => (await tester.runAsync(() async {
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('video-details-paint')),
        );
        final image = await boundary.toImage();
        final data = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        final pixel = data.getUint32((20 * image.width + 600) * 4);
        image.dispose();
        return pixel;
      }))!;

      final before = await appBarPixel();
      final info = find.byKey(
        const PageStorageKey<String>('video-details-landscape-dvd-1'),
      );
      await tester.drag(info, const Offset(0, -300));
      await tester.pumpAndSettle();
      final position = tester
          .state<ScrollableState>(
            find.descendant(of: info, matching: find.byType(Scrollable)),
          )
          .position;
      expect(position.pixels, greaterThan(0));
      expect(await appBarPixel(), before);
    });
  }

  _testPlayerWidget(
    'video details keep a centered 40:60 landscape layout and restore its scroll after fullscreen',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const playbackPosition = Duration(seconds: 45);
      final client = _TestMissavClient(
        _details(
          metadata: {
            'Fixture info': List.filled(100, 'Detail line').join('\n'),
          },
        ),
      );
      final library = await _testLibrary(position: playbackPosition);
      final downloads = _TestVideoDownloads(client: client, library: library);
      final session = _FakeAdvancedPlaybackSession();
      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _testVideoDetailsScreen(
            video: _video(),
            sessionFactory: () => session,
          ),
        ),
      );
      await tester.pumpAndSettle();

      const infoKey = PageStorageKey<String>('video-details-landscape-dvd-1');
      final infoPane = find.byKey(infoKey);
      expect(infoPane, findsOneWidget);
      final infoRect = tester.getRect(infoPane);
      expect(infoRect.left, closeTo(480, .1));
      expect(infoRect.right, closeTo(1200, .1));
      final layout = find.byKey(const ValueKey('video-playback-layout'));
      final playerRect = tester.getRect(layout);
      expect(playerRect.left, closeTo(0, .1));
      expect(playerRect.right, closeTo(480, .1));
      expect(playerRect.center.dx, closeTo(240, .1));

      final infoScrollable = find.descendant(
        of: infoPane,
        matching: find.byType(Scrollable),
      );
      final infoPosition = tester
          .state<ScrollableState>(infoScrollable.first)
          .position;
      expect(infoPosition.maxScrollExtent, greaterThan(300));
      infoPosition.jumpTo(300);
      await tester.pumpAndSettle();
      final infoOffset = infoPosition.pixels;
      final playerRectBeforeFullscreen = tester.getRect(layout);

      await session.pause();
      await session.seek(playbackPosition);
      final pauseCount = session.pauseCount;
      final route = ModalRoute.of(tester.element(layout))!;
      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoFullscreen));
      await tester.pumpAndSettle();

      expect(route.isCurrent, isTrue);
      expect(infoPane, findsNothing);
      expect(find.byType(AppBar), findsNothing);
      expect(
        find.byKey(const ValueKey('video-fullscreen-placeholder')),
        findsNothing,
      );
      expect(session.loadStreamCount, 1);
      expect(session.surfaceMountCount, 1);
      expect(session.surfaceDisposeCount, 0);
      expect(session.snapshot.value.playing, isFalse);
      expect(session.snapshot.value.position, playbackPosition);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(route.isCurrent, isTrue);
      expect(infoPane, findsOneWidget);
      expect(tester.getRect(infoPane).left, closeTo(480, .1));
      final restoredScrollable = find.descendant(
        of: infoPane,
        matching: find.byType(Scrollable),
      );
      expect(
        tester.state<ScrollableState>(restoredScrollable.first).position.pixels,
        closeTo(infoOffset, .1),
      );
      expect(tester.getRect(layout), playerRectBeforeFullscreen);
      expect(session.pauseCount, pauseCount);
      expect(session.loadStreamCount, 1);
      expect(session.surfaceMountCount, 1);
      expect(session.surfaceDisposeCount, 0);
      expect(session.snapshot.value.playing, isFalse);
      expect(session.snapshot.value.position, playbackPosition);
      expect(tester.takeException(), isNull);
    },
  );

  _testPlayerWidget(
    'fullscreen exit reveals portrait details on the first portrait frame',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final orientationRestore = Completer<void>();
      var restoreRequested = false;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) {
        if (call.method == 'SystemChrome.setPreferredOrientations' &&
            (call.arguments as List).isEmpty) {
          restoreRequested = true;
          return orientationRestore.future.then<Object?>((_) => null);
        }
        return SynchronousFuture<Object?>(null);
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (_) => SynchronousFuture<Object?>(null),
        );
      });
      final client = _TestMissavClient(_details());
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);
      final platform = _TestVideoPlayerPlatform()
        ..windowOrientation = Orientation.portrait;
      final session = _FakePlaybackSession();
      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _testVideoDetailsScreen(
            video: _video(),
            sessionFactory: () => session,
            platform: platform,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoFullscreen));
      await tester.pumpAndSettle();
      final layout = find.byKey(const ValueKey('video-playback-layout'));
      expect(
        find.byKey(const PageStorageKey('video-details-portrait-dvd-1')),
        findsNothing,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      for (var frame = 0; !restoreRequested && frame < 10; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(restoreRequested, isTrue);
      tester.view.physicalSize = const Size(800, 1200);
      await tester.pump();
      final detailsVisibleOnPortraitFrame = find
          .byKey(const PageStorageKey('video-details-portrait-dvd-1'))
          .evaluate()
          .isNotEmpty;
      final playerHeightOnPortraitFrame = tester.getRect(layout).height;
      final detailsRoute = ModalRoute.of(
        tester.element(find.byType(VideoDetailsScreen)),
      )!;
      await tester.binding.handlePopRoute();
      await tester.pump();
      final detailsRouteStayedCurrent = detailsRoute.isCurrent;
      await tester.tap(find.byKey(const ValueKey('video-fullscreen-control')));
      await tester.pump(const Duration(milliseconds: 16));
      final statusBarChangesAfterReentry = List.of(
        platform.fullscreenStatusBarChanges,
      );

      orientationRestore.complete();
      await tester.pumpAndSettle();
      expect(detailsVisibleOnPortraitFrame, isTrue);
      expect(playerHeightOnPortraitFrame, lessThan(800));
      expect(detailsRouteStayedCurrent, isTrue);
      expect(statusBarChangesAfterReentry, [true]);
      expect(session.surfaceMountCount, 1);
      expect(session.surfaceDisposeCount, 0);
      expect(tester.takeException(), isNull);
    },
  );

  _testPlayerWidget(
    'system back pops a paused detail route after an early fullscreen reveal',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final orientationRestore = Completer<void>();
      var restoreRequested = false;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) {
        if (call.method == 'SystemChrome.setPreferredOrientations' &&
            (call.arguments as List).isEmpty) {
          restoreRequested = true;
          return orientationRestore.future.then<Object?>((_) => null);
        }
        return SynchronousFuture<Object?>(null);
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (_) => SynchronousFuture<Object?>(null),
        );
      });
      final client = _TestMissavClient(_details());
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);
      final session = _FakePlaybackSession();
      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _videoDetailsLauncher(sessionFactory: () => session),
        ),
      );
      await tester.tap(find.text('Open video'));
      await tester.pumpAndSettle();

      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoFullscreen));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      for (var frame = 0; !restoreRequested && frame < 10; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(restoreRequested, isTrue);
      tester.view.physicalSize = const Size(800, 1200);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const PageStorageKey('video-details-portrait-dvd-1')),
        findsOneWidget,
      );
      expect(session.snapshot.value.playing, isFalse);

      orientationRestore.complete();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.text('Open video'), findsOneWidget);
      expect(find.byType(VideoDetailsScreen), findsNothing);
      expect(session.surfaceDisposeCount, 1);
      expect(tester.takeException(), isNull);
    },
  );

  _testPlayerWidget(
    'portrait Android tablet fullscreen requests both landscape orientations',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final orientationRequests = <List<String>>[];
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) {
        if (call.method == 'SystemChrome.setPreferredOrientations') {
          orientationRequests.add(List<String>.from(call.arguments as List));
        }
        return SynchronousFuture<Object?>(null);
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (_) => SynchronousFuture<Object?>(null),
        );
      });
      final client = _TestMissavClient(_details());
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);
      final session = _FakePlaybackSession();
      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _testVideoDetailsScreen(
            video: _video(),
            sessionFactory: () => session,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoFullscreen));
      await tester.pumpAndSettle();
      expect(orientationRequests, [
        [
          DeviceOrientation.landscapeLeft.toString(),
          DeviceOrientation.landscapeRight.toString(),
        ],
      ]);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(orientationRequests, [
        [
          DeviceOrientation.landscapeLeft.toString(),
          DeviceOrientation.landscapeRight.toString(),
        ],
        [],
      ]);
      expect(session.surfaceMountCount, 1);
      expect(session.surfaceDisposeCount, 0);
      expect(tester.takeException(), isNull);
    },
  );

  _testPlayerWidget(
    'portrait fullscreen waits for the restored landscape before showing details',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final orientationRestore = Completer<void>();
      var restoreRequested = false;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) {
        if (call.method == 'SystemChrome.setPreferredOrientations' &&
            (call.arguments as List).isEmpty) {
          restoreRequested = true;
          return orientationRestore.future.then<Object?>((_) => null);
        }
        return SynchronousFuture<Object?>(null);
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (_) => SynchronousFuture<Object?>(null),
        );
      });
      final client = _TestMissavClient(_details());
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);
      final platform = _TestVideoPlayerPlatform()
        ..windowOrientation = Orientation.landscape;
      final session = _FakePlaybackSession();
      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _testVideoDetailsScreen(
            video: _video(),
            sessionFactory: () => session,
            platform: platform,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoFullscreen));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      for (var frame = 0; !restoreRequested && frame < 10; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(restoreRequested, isTrue);
      final portraitDetailsKey = find.byKey(
        const PageStorageKey('video-details-portrait-dvd-1'),
      );
      final portraitDetailsStayedHidden = portraitDetailsKey.evaluate().isEmpty;

      orientationRestore.complete();
      for (var frame = 0; frame < 3; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      tester.view.physicalSize = const Size(1200, 800);
      await tester.pump();
      final landscapeDetailsVisibleOnTargetFrame = find
          .byKey(const PageStorageKey('video-details-landscape-dvd-1'))
          .evaluate()
          .isNotEmpty;
      await tester.pumpAndSettle();

      expect(portraitDetailsStayedHidden, isTrue);
      expect(landscapeDetailsVisibleOnTargetFrame, isTrue);
      expect(session.surfaceMountCount, 1);
      expect(session.surfaceDisposeCount, 0);
      expect(tester.takeException(), isNull);
    },
  );

  for (final withAudio in [false, true]) {
    _testPlayerWidget(
      'landscape fullscreen entry expands continuously with audio=$withAudio',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        tester.view.physicalSize = const Size(1200, 800);
        tester.view.devicePixelRatio = 1;
        const safeInsets = FakeViewPadding(
          top: 24,
          left: 20,
          right: 20,
          bottom: 16,
        );
        tester.view.padding = safeInsets;
        tester.view.viewPadding = safeInsets;
        addTearDown(tester.view.reset);
        final client = _TestMissavClient(_details());
        final library = await _testLibrary();
        if (withAudio) {
          await StorageService.initCritical(
            preferences: await SharedPreferences.getInstance(),
          );
        }
        final downloads = _TestVideoDownloads(client: client, library: library);
        final platform = _TestVideoPlayerPlatform()
          ..windowOrientation = Orientation.landscape;
        final session = _FakePlaybackSession();
        final navigation = AppNavigationController();
        addTearDown(navigation.dispose);
        await tester.pumpWidget(
          _app(
            client,
            library,
            downloads,
            _testVideoDetailsScreen(
              video: _video(),
              sessionFactory: () => session,
              platform: platform,
            ),
            audioTrack: withAudio
                ? const AudioTrack(
                    id: 'fullscreen-entry-audio',
                    title: 'Audio playing alongside video',
                    url: 'https://example.invalid/audio.mp3',
                  )
                : null,
            appNavigationController: navigation,
          ),
        );
        await tester.pumpAndSettle();

        final layout = find.byKey(const ValueKey('video-playback-layout'));
        final infoPane = find.byKey(
          const PageStorageKey<String>('video-details-landscape-dvd-1'),
        );
        final miniPlayer = find.byKey(
          const ValueKey('mini-player-dismissible'),
        );
        final miniPlayerClip = find
            .ancestor(of: miniPlayer, matching: find.byType(ClipRect))
            .first;
        final inlineRect = tester.getRect(layout);
        final inlineInfoSize = tester.getSize(infoPane);
        final transitionInfoSizes = <Size>{};
        final miniPlayerHeight = withAudio
            ? tester.getRect(miniPlayerClip).height
            : 0.0;
        final initialPosition = session.snapshot.value.position;
        final initialPlaying = session.snapshot.value.playing;
        final initialLoads = session.loadStreamCount;
        final l10n = await S.delegate.load(const Locale('en'));
        await tester.tap(find.byTooltip(l10n.videoFullscreen));
        await tester.pump();
        final firstFrameRect = tester.getRect(layout);
        expect((firstFrameRect.left - inlineRect.left).abs(), lessThan(.1));
        expect((firstFrameRect.top - inlineRect.top).abs(), lessThan(.1));
        expect((firstFrameRect.width - inlineRect.width).abs(), lessThan(.1));
        expect((firstFrameRect.height - inlineRect.height).abs(), lessThan(.1));
        expect(navigation.navigationVisible, isFalse);
        expect(find.byType(NavigationRail), findsOneWidget);
        expect(find.byType(NavigationRail).hitTestable(), findsNothing);
        final surfaceBuildsAtAnimationStart = session.surfaceBuildCount;
        final transitionRebuildCounts = <Key, int>{
          const ValueKey('video-controls'): 0,
          const ValueKey('video-position-slider'): 0,
          const ValueKey('video-fullscreen-control'): 0,
        };
        final previousRebuildCallback = debugOnRebuildDirtyWidget;
        debugOnRebuildDirtyWidget = (element, builtOnce) {
          final key = element.widget.key;
          if (key != null && transitionRebuildCounts.containsKey(key)) {
            transitionRebuildCounts.update(key, (count) => count + 1);
          }
          previousRebuildCallback?.call(element, builtOnce);
        };
        addTearDown(() => debugOnRebuildDirtyWidget = previousRebuildCallback);

        Rect? firstFullscreenFrame;
        var sawIntermediatePlayer = false;
        var sawRetreatingDetails = false;
        var sawIntermediateMiniPlayerHeight = false;
        for (var frame = 0; frame < 20; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          final rect = tester.getRect(layout);
          if (find.byType(AppBar).evaluate().isEmpty) {
            firstFullscreenFrame ??= rect;
          }
          if (rect.width > inlineRect.width + 1 && rect.width < 1199) {
            sawIntermediatePlayer = true;
            if (infoPane.evaluate().isNotEmpty) {
              transitionInfoSizes.add(tester.getSize(infoPane));
              final infoLeft = tester.getRect(infoPane).left;
              sawRetreatingDetails |= infoLeft > 480 && infoLeft < 1200;
            }
            if (withAudio) {
              expect(miniPlayer, findsOneWidget);
              final height = tester.getRect(miniPlayerClip).height;
              sawIntermediateMiniPlayerHeight |=
                  height > 0 && height < miniPlayerHeight;
            }
            final stack = find.ancestor(
              of: find.byType(VideoPlaybackPanel),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is Stack && widget.clipBehavior == Clip.hardEdge,
              ),
            );
            expect(
              rect.bottom,
              lessThanOrEqualTo(tester.getRect(stack.first).bottom + .1),
            );
          }
        }
        await tester.pumpAndSettle();
        debugOnRebuildDirtyWidget = previousRebuildCallback;

        expect(sawIntermediatePlayer, isTrue);
        expect(sawRetreatingDetails, isTrue);
        expect(transitionInfoSizes, {inlineInfoSize});
        if (withAudio) expect(sawIntermediateMiniPlayerHeight, isTrue);
        expect(
          session.surfaceBuildCount - surfaceBuildsAtAnimationStart,
          lessThanOrEqualTo(1),
        );
        expect(
          transitionRebuildCounts[const ValueKey('video-controls')],
          lessThanOrEqualTo(2),
        );
        expect(
          transitionRebuildCounts[const ValueKey('video-position-slider')],
          lessThanOrEqualTo(2),
        );
        expect(
          transitionRebuildCounts[const ValueKey('video-fullscreen-control')],
          lessThanOrEqualTo(2),
        );
        expect(firstFullscreenFrame, isNotNull);
        expect(
          (firstFullscreenFrame!.left - inlineRect.left).abs(),
          lessThan(14),
        );
        expect(
          (firstFullscreenFrame.top - inlineRect.top).abs(),
          lessThan(kToolbarHeight / 4),
        );
        expect(tester.getRect(layout), const Rect.fromLTWH(0, 0, 1200, 800));
        expect(infoPane, findsNothing);
        expect(miniPlayer, findsNothing);
        expect(navigation.navigationVisible, isFalse);
        expect(find.byType(NavigationRail), findsNothing);
        expect(find.byType(AppBar), findsNothing);
        expect(session.surfaceMountCount, 1);
        expect(session.surfaceDisposeCount, 0);
        expect(session.loadStreamCount, initialLoads);
        expect(session.snapshot.value.position, initialPosition);
        expect(session.snapshot.value.playing, initialPlaying);
        expect(tester.takeException(), isNull);
      },
    );
  }

  _testPlayerWidget(
    'landscape fullscreen exit animates the player while the details pane enters',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const genre = VideoLink(
        label: 'Clickable genre',
        url: 'https://missav.ai/cn/genres/clickable-genre',
        kind: VideoLinkKind.category,
      );
      final client = _TestMissavClient(
        _details(
          metadata: {'Fixture info': List.filled(50, 'Detail line').join('\n')},
          tags: const [genre],
        ),
      );
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);
      final platform = _TestVideoPlayerPlatform()
        ..windowOrientation = Orientation.landscape;
      final session = _FakePlaybackSession();
      final navigation = AppNavigationController();
      addTearDown(navigation.dispose);
      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _testVideoDetailsScreen(
            video: _video(),
            sessionFactory: () => session,
            platform: platform,
          ),
          appNavigationController: navigation,
        ),
      );
      await tester.pumpAndSettle();

      const infoKey = PageStorageKey<String>('video-details-landscape-dvd-1');
      final infoPane = find.byKey(infoKey);
      final layout = find.byKey(const ValueKey('video-playback-layout'));
      final inlineRect = tester.getRect(layout);
      final inlineInfoLeft = tester.getRect(infoPane).left;
      final inlineInfoSize = tester.getSize(infoPane);
      final transitionInfoSizes = <Size>{};
      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoFullscreen));
      await tester.pumpAndSettle();
      expect(infoPane, findsNothing);
      expect(tester.getRect(layout).width, closeTo(1200, .1));
      final fullscreenPlayerTop = tester.getRect(layout).top;

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      final surfaceBuildsAtAnimationStart = session.surfaceBuildCount;
      final transitionRebuildCounts = <Key, int>{
        const ValueKey('video-controls'): 0,
        const ValueKey('video-position-slider'): 0,
        const ValueKey('video-fullscreen-control'): 0,
      };
      final previousRebuildCallback = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        final key = element.widget.key;
        if (key != null && transitionRebuildCounts.containsKey(key)) {
          transitionRebuildCounts.update(key, (count) => count + 1);
        }
        previousRebuildCallback?.call(element, builtOnce);
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previousRebuildCallback);
      var sawIntermediatePlayerSize = false;
      var sawDetailsBesideShrinkingPlayer = false;
      double? firstDetailsFramePlayerTop;
      for (var frame = 0; frame < 9; frame++) {
        await tester.pump(const Duration(milliseconds: 40));
        final playerRect = tester.getRect(layout);
        if (firstDetailsFramePlayerTop == null &&
            infoPane.evaluate().isNotEmpty) {
          firstDetailsFramePlayerTop = playerRect.top;
        }
        if (playerRect.width > 500 && playerRect.width < 1100) {
          sawIntermediatePlayerSize = true;
        }
        if (infoPane.evaluate().isNotEmpty &&
            tester.getRect(infoPane).left < 1200 &&
            playerRect.width > 500) {
          transitionInfoSizes.add(tester.getSize(infoPane));
          sawDetailsBesideShrinkingPlayer = true;
        }
      }
      await tester.pumpAndSettle();
      debugOnRebuildDirtyWidget = previousRebuildCallback;

      expect(sawIntermediatePlayerSize, isTrue);
      expect(sawDetailsBesideShrinkingPlayer, isTrue);
      expect(transitionInfoSizes, {inlineInfoSize});
      expect(
        session.surfaceBuildCount - surfaceBuildsAtAnimationStart,
        lessThanOrEqualTo(2),
      );
      expect(
        transitionRebuildCounts[const ValueKey('video-controls')],
        lessThanOrEqualTo(2),
      );
      expect(
        transitionRebuildCounts[const ValueKey('video-position-slider')],
        lessThanOrEqualTo(2),
      );
      expect(
        transitionRebuildCounts[const ValueKey('video-fullscreen-control')],
        lessThanOrEqualTo(2),
      );
      expect(firstDetailsFramePlayerTop, isNotNull);
      expect(
        (firstDetailsFramePlayerTop! - fullscreenPlayerTop).abs(),
        lessThan(40),
      );
      expect(tester.getRect(layout).width, closeTo(inlineRect.width, .1));
      expect(tester.getRect(infoPane).left, closeTo(inlineInfoLeft, .1));
      expect(session.surfaceMountCount, 1);
      expect(session.surfaceDisposeCount, 0);

      await tester.tap(find.byTooltip(l10n.videoFullscreen));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      for (var frame = 0; frame < 8 && infoPane.evaluate().isEmpty; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      tester.view.physicalSize = const Size(800, 1200);
      await tester.pump();
      tester.view.physicalSize = const Size(1200, 800);
      await tester.pumpAndSettle();

      expect(infoPane, findsOneWidget);
      final infoScrollable = find.descendant(
        of: infoPane,
        matching: find.byType(Scrollable),
      );
      final infoPosition = tester
          .state<ScrollableState>(infoScrollable.first)
          .position;
      await tester.drag(infoPane, const Offset(0, -160));
      await tester.pumpAndSettle();
      expect(infoPosition.pixels, greaterThan(0));
      expect(infoPosition.maxScrollExtent, greaterThan(0));
      unawaited(
        infoPosition.animateTo(
          infoPosition.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.ease,
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(genre.label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(genre.label));
      await tester.pumpAndSettle();
      expect(client.browsedUrls, [genre.url]);
      expect(tester.takeException(), isNull);
    },
  );

  for (final viaPortrait in [false, true]) {
    _testPlayerWidget(
      'landscape fullscreen refreshes the details viewport after resize with rotation=$viaPortrait',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        tester.view.physicalSize = const Size(1200, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final client = _TestMissavClient(_details());
        final library = await _testLibrary();
        final downloads = _TestVideoDownloads(client: client, library: library);
        final session = _FakePlaybackSession();
        final platform = _TestVideoPlayerPlatform()
          ..windowOrientation = Orientation.landscape;
        final navigation = AppNavigationController();
        addTearDown(navigation.dispose);
        await tester.pumpWidget(
          _app(
            client,
            library,
            downloads,
            _testVideoDetailsScreen(
              video: _video(),
              sessionFactory: () => session,
              platform: platform,
            ),
            appNavigationController: navigation,
          ),
        );
        await tester.pumpAndSettle();

        final infoPane = find.byKey(
          const PageStorageKey<String>('video-details-landscape-dvd-1'),
        );
        final inlineInfoSize = tester.getSize(infoPane);
        final l10n = await S.delegate.load(const Locale('en'));
        await tester.tap(find.byTooltip(l10n.videoFullscreen));
        await tester.pumpAndSettle();
        if (viaPortrait) {
          tester.view.physicalSize = const Size(800, 1200);
          await tester.pumpAndSettle();
        }
        tester.view.physicalSize = const Size(1400, 800);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        final resizedInfoSize = tester.getSize(infoPane);
        expect(resizedInfoSize.width, closeTo(inlineInfoSize.width + 120, .1));
        expect(resizedInfoSize.height, inlineInfoSize.height);
        await tester.tap(find.byTooltip(l10n.videoFullscreen));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.getSize(infoPane), resizedInfoSize);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(tester.getSize(infoPane), resizedInfoSize);
        expect(session.surfaceMountCount, 1);
        expect(session.surfaceDisposeCount, 0);
        expect(session.loadStreamCount, 1);
        expect(tester.takeException(), isNull);
      },
    );
  }

  _testPlayerWidget(
    'landscape fullscreen exit stays visible while the audio mini player returns',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final client = _TestMissavClient(_details());
      final library = await _testLibrary();
      await StorageService.initCritical(
        preferences: await SharedPreferences.getInstance(),
      );
      final downloads = _TestVideoDownloads(client: client, library: library);
      final platform = _TestVideoPlayerPlatform()
        ..windowOrientation = Orientation.landscape;
      final session = _FakePlaybackSession();
      final navigation = AppNavigationController();
      addTearDown(navigation.dispose);
      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _testVideoDetailsScreen(
            video: _video(),
            sessionFactory: () => session,
            platform: platform,
          ),
          audioTrack: const AudioTrack(
            id: 'fullscreen-audio',
            title: 'Audio playing alongside video',
            url: 'https://example.invalid/audio.mp3',
          ),
          appNavigationController: navigation,
        ),
      );
      await tester.pumpAndSettle();
      final miniPlayer = find.byKey(const ValueKey('mini-player-dismissible'));
      expect(miniPlayer, findsOneWidget);
      final miniPlayerClip = find
          .ancestor(of: miniPlayer, matching: find.byType(ClipRect))
          .first;
      final layout = find.byKey(const ValueKey('video-playback-layout'));
      final inlineRect = tester.getRect(layout);
      final inlineMiniPlayerHeight = tester.getRect(miniPlayerClip).height;
      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoFullscreen));
      await tester.pumpAndSettle();
      expect(miniPlayer, findsNothing);
      expect(navigation.navigationVisible, isFalse);
      final fullscreenRect = tester.getRect(layout);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(tester.getRect(layout), fullscreenRect);
      var clippedFrames = 0;
      var sawIntermediateMiniPlayerHeight = false;
      for (var frame = 0; frame < 24; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (miniPlayer.evaluate().isNotEmpty) {
          final height = tester.getRect(miniPlayerClip).height;
          sawIntermediateMiniPlayerHeight |=
              height > 0 && height < inlineMiniPlayerHeight;
        }
        final stack = find.ancestor(
          of: find.byType(VideoPlaybackPanel),
          matching: find.byWidgetPredicate(
            (widget) => widget is Stack && widget.clipBehavior == Clip.hardEdge,
          ),
        );
        if (tester.getRect(layout).bottom >
            tester.getRect(stack.first).bottom + .1) {
          clippedFrames++;
        }
      }
      await tester.pumpAndSettle();

      expect(clippedFrames, 0);
      expect(sawIntermediateMiniPlayerHeight, isTrue);
      expect(miniPlayer, findsOneWidget);
      expect(tester.getRect(layout), inlineRect);
      expect(navigation.navigationVisible, isTrue);
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(session.surfaceMountCount, 1);
      expect(session.surfaceDisposeCount, 0);
      expect(tester.takeException(), isNull);
    },
  );

  _testPlayerWidget(
    'landscape fullscreen transitions skip motion when animations are disabled',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final client = _TestMissavClient(_details());
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);
      final platform = _TestVideoPlayerPlatform()
        ..windowOrientation = Orientation.landscape;
      final session = _FakePlaybackSession();
      final navigation = AppNavigationController();
      addTearDown(navigation.dispose);
      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          MediaQuery(
            data: MediaQueryData.fromView(
              tester.view,
            ).copyWith(disableAnimations: true),
            child: _testVideoDetailsScreen(
              video: _video(),
              sessionFactory: () => session,
              platform: platform,
            ),
          ),
          appNavigationController: navigation,
        ),
      );
      await tester.pumpAndSettle();

      final infoPane = find.byKey(
        const PageStorageKey<String>('video-details-landscape-dvd-1'),
      );
      final layout = find.byKey(const ValueKey('video-playback-layout'));
      final l10n = await S.delegate.load(const Locale('en'));
      final inlineRect = tester.getRect(layout);
      final inlineInfoLeft = tester.getRect(infoPane).left;
      await tester.tap(find.byTooltip(l10n.videoFullscreen));
      for (
        var frame = 0;
        frame < 10 && find.byType(AppBar).evaluate().isNotEmpty;
        frame++
      ) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(find.byType(AppBar), findsNothing);
      expect(navigation.navigationVisible, isFalse);
      expect(tester.getRect(layout).width, closeTo(1200, .1));
      expect(infoPane, findsNothing);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      for (var frame = 0; frame < 10 && infoPane.evaluate().isEmpty; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      expect(infoPane, findsOneWidget);
      expect(navigation.navigationVisible, isTrue);
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(tester.getRect(layout).width, closeTo(inlineRect.width, .1));
      expect(tester.getRect(infoPane).left, closeTo(inlineInfoLeft, .1));
      expect(session.surfaceMountCount, 1);
      expect(session.surfaceDisposeCount, 0);
      expect(tester.takeException(), isNull);
    },
  );

  _testPlayerWidget(
    'detail pop during pending quality load prevents resume and retains surface',
    (tester) async {
      final client = _TestMissavClient(_details());
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);
      final session = _FakePlaybackSession();

      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _videoDetailsLauncher(sessionFactory: () => session),
        ),
      );
      await tester.tap(find.text('Open video'));
      await tester.pump();
      for (
        var frame = 0;
        (client.detailsCalls == 0 || session.loadStreamCount == 0) &&
            frame < 60;
        frame++
      ) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(client.detailsCalls, 1);
      expect(session.loadStreamCount, 1);
      for (
        var frame = 0;
        find
                .byKey(const ValueKey('video-playback-loading'))
                .evaluate()
                .isNotEmpty &&
            frame < 60;
        frame++
      ) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(
        find.byKey(const ValueKey('video-playback-loading')),
        findsNothing,
      );

      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoPlay));
      await tester.pump();
      expect(session.playCount, 1);
      expect(session.snapshot.value.playing, isTrue);

      final loading = Completer<void>();
      session.nextLoadCompleter = loading;
      await _chooseSetting(tester, '${l10n.videoQuality}: 720p');
      expect(session.loadStreamCount, 2);
      expect(session.snapshot.value.playing, isTrue);

      final detailContext = tester.element(find.byType(VideoDetailsScreen));
      final navigator = Navigator.of(detailContext);
      final route = ModalRoute.of(detailContext)!;
      var routeCompleted = false;
      unawaited(route.completed.then((_) => routeCompleted = true));

      navigator.pop();
      await tester.pump();
      await tester.pump();
      expect(session.pauseCount, greaterThan(0));
      expect(session.snapshot.value.playing, isFalse);
      expect(routeCompleted, isFalse);
      expect(session.disposeCount, 0);
      expect(find.byKey(const ValueKey('fake-video-surface')), findsOneWidget);

      loading.complete();
      await tester.pump(const Duration(milliseconds: 16));
      expect(session.playCount, 1);
      expect(session.snapshot.value.playing, isFalse);
      expect(routeCompleted, isFalse);
      expect(session.disposeCount, 0);
      expect(find.byKey(const ValueKey('fake-video-surface')), findsOneWidget);

      await tester.pumpAndSettle();
      expect(routeCompleted, isTrue);
      expect(find.byType(VideoPlaybackPanel), findsNothing);
      await session.disposed.future;
      expect(session.disposeCount, 1);
    },
  );

  _testPlayerWidget('unplayed video seeks do not create history', (
    tester,
  ) async {
    final library = await _testLibrary();
    final session = _FakePlaybackSession();
    await _pumpStandalonePlayer(tester, session, configuredLibrary: library);
    final slider = tester.widget<Slider>(
      find.byKey(const ValueKey('video-position-slider')),
    );
    slider.onChanged!(42000);
    slider.onChangeEnd!(42000);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();

    expect(library.historyEntries, isEmpty);
  });

  for (final recovers in [false, true]) {
    _testPlayerWidget(
      'initial buffering creates history only after playback starts (recovers=$recovers)',
      (tester) async {
        final library = await _testLibrary();
        final session = _FakePlaybackSession();
        await _pumpStandalonePlayer(
          tester,
          session,
          configuredLibrary: library,
        );
        session.emitSnapshot(playing: true, buffering: true);
        await tester.pump(const Duration(seconds: 5));
        await tester.pump();
        expect(library.historyEntries, isEmpty);

        if (recovers) {
          session.emitSnapshot(
            position: const Duration(seconds: 12),
            buffering: false,
          );
          session.emitError('Fixture playback failure');
          await tester.pump(const Duration(seconds: 5));
          await tester.pump();
          expect(library.positionFor('dvd-1'), const Duration(seconds: 12));
          expect(library.historyEntries, hasLength(1));
        } else {
          session.emitError('Fixture startup failure');
          await tester.pump(const Duration(seconds: 5));
          await tester.pump();
          expect(library.historyEntries, isEmpty);
        }

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        if (recovers) {
          expect(library.positionFor('dvd-1'), const Duration(seconds: 12));
        } else {
          expect(library.historyEntries, isEmpty);
        }
      },
    );
  }

  _testPlayerWidget(
    'paused seeks and lifecycle saves preserve the last playback time',
    (tester) async {
      final library = await _testLibrary();
      final oldPlayedAt = DateTime.fromMillisecondsSinceEpoch(0);
      await library.savePosition(
        'dvd-1',
        const Duration(seconds: 12),
        playedAt: oldPlayedAt,
      );
      final session = _FakePlaybackSession();
      await _pumpStandalonePlayer(
        tester,
        session,
        configuredLibrary: library,
        initialPosition: const Duration(seconds: 12),
      );

      Future<void> seekTo(double milliseconds) async {
        final slider = tester.widget<Slider>(
          find.byKey(const ValueKey('video-position-slider')),
        );
        slider.onChanged!(milliseconds);
        slider.onChangeEnd!(milliseconds);
        await tester.pump(const Duration(seconds: 5));
        await tester.pump();
      }

      await seekTo(42000);
      expect(library.positionFor('dvd-1'), const Duration(seconds: 42));
      expect(library.historyEntries.single.updatedAt, oldPlayedAt);

      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoPlay));
      await tester.pump();
      final beforePause = DateTime.now();
      await tester.tap(find.byTooltip(l10n.pause));
      await tester.pump();
      final afterPause = DateTime.now();
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      final pausedAt = library.historyEntries.single.updatedAt;
      expect(pausedAt.isBefore(beforePause), isFalse);
      expect(pausedAt.isAfter(afterPause), isFalse);
      expect(pausedAt.isAfter(oldPlayedAt), isTrue);
      expect(library.positionFor('dvd-1'), const Duration(seconds: 42));

      await seekTo(65000);
      expect(library.positionFor('dvd-1'), const Duration(seconds: 65));
      expect(library.historyEntries.single.updatedAt, pausedAt);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(session.snapshot.value.playing, isFalse);
      expect(library.historyEntries.single.updatedAt, pausedAt);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(library.positionFor('dvd-1'), const Duration(seconds: 65));
      expect(library.historyEntries.single.updatedAt, pausedAt);
    },
  );

  _testPlayerWidget(
    'stationary buffering and UI refreshes preserve the last playback time',
    (tester) async {
      final library = await _testLibrary();
      final session = _FakePlaybackSession();
      await _pumpStandalonePlayer(tester, session, configuredLibrary: library);
      session.emitSnapshot(
        position: const Duration(seconds: 12),
        playing: true,
      );
      session.emitSnapshot(buffering: true);
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      final playedAt = library.historyEntries.single.updatedAt;

      session.emitSnapshot(
        duration: const Duration(minutes: 4),
        bufferPosition: const Duration(seconds: 40),
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      expect(library.historyEntries.single.details['durationMs'], 240000);
      expect(library.historyEntries.single.updatedAt, playedAt);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(library.historyEntries.single.updatedAt, playedAt);
    },
  );

  _testPlayerWidget('video playback starts paused and keeps its own volume', (
    tester,
  ) async {
    final client = _TestMissavClient(_details());
    final library = await _testLibrary(
      volume: 37,
      position: const Duration(seconds: 12),
    );
    final downloads = _TestVideoDownloads(client: client, library: library);
    final session = _FakePlaybackSession();

    await tester.pumpWidget(
      _app(
        client,
        library,
        downloads,
        _testVideoDetailsScreen(video: _video(), sessionFactory: () => session),
      ),
    );
    await tester.pumpAndSettle();

    expect(session.loadStreamCount, 1);
    expect(session.lastPosition, const Duration(seconds: 12));
    expect(session.lastVolume, 37);
    expect(session.playCount, 0);
    final l10n = await S.delegate.load(const Locale('en'));
    await _openSettings(tester);
    final volumeSlider = tester.widget<Slider>(
      find.byKey(const ValueKey('video-volume-slider')),
    );
    expect(volumeSlider.value, 37);

    volumeSlider.onChanged!(62);
    volumeSlider.onChangeEnd!(62);
    await tester.pumpAndSettle();
    expect(session.lastVolume, 62);
    expect(library.volume, 62);

    await _closeSettings(tester);
    await _chooseSetting(tester, '${l10n.playbackSpeed}: 1.5×');
    expect(session.lastRate, 1.5);

    await _chooseSetting(tester, '${l10n.videoQuality}: 720p');
    expect(session.loadStreamCount, 2);
    expect(session.lastPosition, const Duration(seconds: 12));

    await tester.tap(find.byTooltip(l10n.videoPlay));
    await tester.pump();
    expect(session.playCount, 1);

    await tester.tap(find.byTooltip(l10n.videoFullscreen));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('fake-video-surface')), findsOneWidget);
    expect(session.loadStreamCount, 2);
    expect(session.playCount, 1);

    await tester.tap(find.byTooltip(l10n.videoFullscreen));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('fake-video-surface')), findsOneWidget);
  });

  _testPlayerWidget(
    'paused details player keeps compact controls on its surface',
    (tester) async {
      await _loadPlayerScreenshotFonts();
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final client = _TestMissavClient(_details());
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);
      final session = _FakePlaybackSession();
      final detailsScreen = _testVideoDetailsScreen(
        video: _video(),
        sessionFactory: () => session,
      );
      final lightTheme = ThemeData(useMaterial3: true, fontFamily: 'Roboto');

      await tester.pumpWidget(
        _app(client, library, downloads, detailsScreen, theme: lightTheme),
      );
      await tester.pumpAndSettle();

      final layout = find.byKey(const ValueKey('video-playback-layout'));
      final layoutRect = tester.getRect(layout);
      final controlsRect = tester.getRect(
        find.byKey(const ValueKey('video-controls')),
      );
      final backRect = tester.getRect(
        find.byKey(const ValueKey('video-player-back')),
      );
      final sliderRect = tester.getRect(
        find.byKey(const ValueKey('video-position-slider')),
      );
      expect(session.playCount, 0);
      expect(layoutRect.size, const Size(400, 225));
      expect(controlsRect.top, greaterThanOrEqualTo(layoutRect.top));
      expect(controlsRect.left, greaterThanOrEqualTo(layoutRect.left));
      expect(controlsRect.right, lessThanOrEqualTo(layoutRect.right));
      expect(controlsRect.bottom, lessThanOrEqualTo(layoutRect.bottom));
      expect(controlsRect.height, lessThanOrEqualTo(112));
      expect(backRect.left, layoutRect.left);
      expect(backRect.top, layoutRect.top + 12);
      expect(sliderRect.left, layoutRect.left + 20);
      expect(sliderRect.right, layoutRect.right - 20);
      expect(find.byKey(const ValueKey('video-volume-slider')), findsNothing);

      await expectLater(
        layout,
        matchesGoldenFile(
          Platform.isLinux
              ? 'goldens/linux/video_playback_compact_paused.png'
              : 'goldens/video_playback_compact_paused.png',
        ),
      );

      expect(
        tester
            .getSize(find.byKey(const ValueKey('video-position-slider')))
            .height,
        50,
      );
      await tester.tapAt(Offset(sliderRect.left + 10, sliderRect.center.dy));
      await tester.pumpAndSettle();
      expect(session.lastPosition, greaterThan(Duration.zero));
      expect(session.lastPosition, lessThan(const Duration(seconds: 10)));
      await tester.tapAt(Offset(sliderRect.right - 10, sliderRect.center.dy));
      await tester.pumpAndSettle();
      expect(session.lastPosition, greaterThan(const Duration(seconds: 170)));
      expect(session.lastPosition, lessThan(const Duration(minutes: 3)));

      tester.view.physicalSize = const Size(1200, 800);
      await tester.pumpAndSettle();
      expect(tester.getSize(layout), const Size(480, 270));
      final expandedSliderRect = tester.getRect(
        find.byKey(const ValueKey('video-position-slider')),
      );
      expect(expandedSliderRect.left, 20);
      expect(expandedSliderRect.right, 460);
      tester.view.physicalSize = const Size(400, 800);
      await tester.pumpAndSettle();

      final darkTheme = lightTheme.copyWith(brightness: Brightness.dark);
      await tester.pumpWidget(
        _app(client, library, downloads, detailsScreen, theme: darkTheme),
      );
      await tester.pumpAndSettle();
      final sliderTheme = tester.widget<SliderTheme>(
        find
            .ancestor(
              of: find.byKey(const ValueKey('video-position-slider')),
              matching: find.byType(SliderTheme),
            )
            .first,
      );
      expect(sliderTheme.data.activeTrackColor, darkTheme.colorScheme.primary);

      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          detailsScreen,
          theme: darkTheme,
          textScale: 2,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .getSize(find.byKey(const ValueKey('video-position-slider')))
            .height,
        32,
      );

      await _tapGestureSurface(
        tester,
        find.byKey(const ValueKey('video-gesture-surface')),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        tester
            .widget<AnimatedOpacity>(
              find.byKey(const ValueKey('video-controls')),
            )
            .opacity,
        0,
      );
    },
  );

  _testPlayerWidget('detail more menu uses the space below the inline video', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 16);
    addTearDown(tester.view.reset);
    final client = _TestMissavClient(
      _details(
        metadata: {'Fixture info': List.filled(30, 'Detail line').join('\n')},
      ),
    );
    final library = await _testLibrary();
    final downloads = _TestVideoDownloads(client: client, library: library);
    final session = _FakeAdvancedPlaybackSession();
    await tester.pumpWidget(
      _app(
        client,
        library,
        downloads,
        _testVideoDetailsScreen(video: _video(), sessionFactory: () => session),
      ),
    );
    await tester.pumpAndSettle();
    final layout = find.byKey(const ValueKey('video-playback-layout'));
    await _openSettings(tester);
    final sheet = _responsiveSheet();
    expect(
      tester.getRect(sheet).top,
      closeTo(tester.getRect(layout).bottom, .1),
    );
    expect(
      tester.getSize(sheet).height,
      greaterThan(tester.getSize(layout).height),
    );
    expect(tester.getRect(sheet).bottom, closeTo(800, .1));

    tester.view.physicalSize = const Size(500, 900);
    await tester.pumpAndSettle();
    expect(
      tester.getRect(sheet).top,
      closeTo(tester.getRect(layout).bottom, .1),
    );
    expect(tester.getRect(sheet).bottom, closeTo(900, .1));
    await _closeSettings(tester);
    const detailsListKey = PageStorageKey<String>(
      'video-details-portrait-dvd-1',
    );
    final detailsList = find.byKey(detailsListKey);
    final detailsScrollable = find
        .descendant(of: detailsList, matching: find.byType(Scrollable))
        .first;
    tester.state<ScrollableState>(detailsScrollable).position.jumpTo(20);
    await tester.pumpAndSettle();
    await _openSettings(tester);
    expect(
      tester.getRect(sheet).top,
      closeTo(tester.getRect(layout).bottom, .1),
    );
    expect(tester.takeException(), isNull);
  });

  for (final textScale in [0.8, 2.0]) {
    _testPlayerWidget(
      'more menu fits with tall video at text scale $textScale',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(700, 800);
        tester.view.padding = const FakeViewPadding(top: 24, bottom: 16);
        addTearDown(tester.view.reset);
        final client = _TestMissavClient(_details());
        final library = await _testLibrary();
        await (await SharedPreferences.getInstance()).setBool(
          'video_player_v1_vertical_expand',
          true,
        );
        final downloads = _TestVideoDownloads(client: client, library: library);
        final session = _FakeAdvancedPlaybackSession(sourceAspectRatio: 9 / 16);
        await tester.pumpWidget(
          _app(
            client,
            library,
            downloads,
            _testVideoDetailsScreen(
              video: _video(),
              sessionFactory: () => session,
            ),
            textScale: textScale,
          ),
        );
        await tester.pumpAndSettle();
        final layout = find.byKey(const ValueKey('video-playback-layout'));
        expect(tester.getRect(layout).bottom, greaterThan(780));
        await _openSettings(tester);
        final sheet = _responsiveSheet();
        expect(tester.getRect(sheet).height, greaterThan(400));
        expect(
          find.descendant(of: sheet, matching: find.text('More')).hitTestable(),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('video-volume-slider')).hitTestable(),
          findsOneWidget,
        );
        final s = await S.delegate.load(const Locale('en'));
        await _ensureMoreMenuItemVisible(
          tester,
          find.text(s.videoPlayerSettings),
        );
        expect(find.text(s.videoPlayerSettings).hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  _testPlayerWidget(
    'more menu stays below inline video and adapts to landscape and fullscreen',
    (tester) async {
      final session = _FakePlaybackSession();
      await _pumpStandalonePlayer(tester, session);
      final layout = find.byKey(const ValueKey('video-playback-layout'));
      final l10n = await S.delegate.load(const Locale('en'));

      await _openSettings(tester);
      final sheet = _responsiveSheet();
      final portraitViewportHeight = tester.getSize(layout).height;
      expect(
        tester.getRect(sheet).top,
        closeTo(tester.getRect(layout).bottom, .1),
      );
      expect(tester.getRect(sheet).height, greaterThan(portraitViewportHeight));
      expect(tester.getRect(sheet).bottom, closeTo(800, .1));

      tester.view.physicalSize = const Size(1200, 800);
      await tester.pumpAndSettle();
      final landscapeViewportHeight = tester.getSize(layout).height;
      expect(landscapeViewportHeight, greaterThan(portraitViewportHeight));
      expect(tester.getRect(sheet).height, greaterThan(portraitViewportHeight));
      expect(tester.getRect(sheet).height, lessThanOrEqualTo(800));
      expect(tester.getRect(sheet).right, closeTo(1200, .1));

      tester.view.physicalSize = const Size(400, 800);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(sheet).top,
        closeTo(tester.getRect(layout).bottom, .1),
      );
      expect(tester.getRect(sheet).bottom, closeTo(800, .1));

      await _closeSettings(tester);
      await tester.tap(find.byTooltip(l10n.videoFullscreen));
      await tester.pumpAndSettle();
      expect(tester.getRect(layout).height, 800);
      await _openSettings(tester);
      final fullscreenSheetRect = tester.getRect(sheet);
      expect(fullscreenSheetRect.top, greaterThanOrEqualTo(0));
      expect(fullscreenSheetRect.bottom, closeTo(800, .1));
      expect(fullscreenSheetRect.height, lessThanOrEqualTo(800));
    },
  );

  for (final size in [const Size(400, 800), const Size(1200, 800)]) {
    _testPlayerWidget('more menu keeps its compact header fixed at $size', (
      tester,
    ) async {
      tester.view.padding = const FakeViewPadding(top: 24);
      addTearDown(tester.view.resetPadding);
      await _pumpStandalonePlayer(
        tester,
        _FakePlaybackSession(),
        width: size.width,
        height: size.height,
      );
      await _openSettings(tester);
      final sheet = _responsiveSheet();
      final header = find.descendant(
        of: sheet,
        matching: find.byType(BottomSheetHeader),
      );
      final initialHeaderRect = tester.getRect(header);
      expect(
        initialHeaderRect.top - tester.getRect(sheet).top,
        closeTo(size.width > size.height ? 24 : 0, .1),
      );
      expect(
        find.descendant(of: header, matching: find.text('More')),
        findsOneWidget,
      );
      final s = await S.delegate.load(const Locale('en'));
      await _ensureMoreMenuItemVisible(
        tester,
        find.text(s.videoPlayerSettings),
      );
      expect(tester.getRect(header), initialHeaderRect);
      expect(find.text(s.videoPlayerSettings).hitTestable(), findsOneWidget);
    });
  }

  _testPlayerWidget('paused and buffering playback controls can be hidden', (
    tester,
  ) async {
    final session = _FakePlaybackSession();
    await _pumpStandalonePlayer(tester, session);
    final surface = find.byKey(const ValueKey('video-gesture-surface'));
    final controls = find.byKey(const ValueKey('video-controls'));
    final l10n = await S.delegate.load(const Locale('en'));

    await _tapGestureSurface(tester, surface);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.widget<AnimatedOpacity>(controls).opacity, 0);
    await _tapGestureSurface(tester, surface);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.widget<AnimatedOpacity>(controls).opacity, 1);

    await tester.tap(find.byTooltip(l10n.videoPlay));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.widget<AnimatedOpacity>(controls).opacity, 0);

    session.emitSnapshot(buffering: true);
    await tester.pump();
    expect(
      find.byKey(const ValueKey('video-playback-loading')),
      findsOneWidget,
    );
    expect(tester.widget<AnimatedOpacity>(controls).opacity, 0);

    await _tapGestureSurface(tester, surface);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.widget<AnimatedOpacity>(controls).opacity, 1);
    await _tapGestureSurface(tester, surface);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.widget<AnimatedOpacity>(controls).opacity, 0);
  });

  _testPlayerWidget(
    'buffered position is shown on the playback progress rail',
    (tester) async {
      final session = _FakePlaybackSession();
      await _pumpStandalonePlayer(tester, session);

      session.emitSnapshot(bufferPosition: const Duration(seconds: 60));
      await tester.pump();

      final slider = tester.widget<Slider>(
        find.byKey(const ValueKey('video-position-slider')),
      );
      expect(slider.secondaryTrackValue, 60000);
      expect(tester.takeException(), isNull);
    },
  );

  _testPlayerWidget(
    'fullscreen controls and progress span 20:9 video side bars',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(1200, 540);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final session = _FakeAdvancedPlaybackSession();
      final platform = _TestVideoPlayerPlatform();
      await _pumpStandalonePlayer(
        tester,
        session,
        width: 1200,
        height: 540,
        platform: platform,
        bounded: true,
      );
      final inlineFrame = find.byKey(const ValueKey('video-playback-layout'));
      expect(tester.getRect(inlineFrame).width, 1200);
      expect(tester.getRect(inlineFrame).height, 540);
      await tester.tap(find.byKey(const ValueKey('video-fullscreen-control')));
      await tester.pumpAndSettle();

      final frame = find.byKey(const ValueKey('video-playback-layout'));
      final frameRect = tester.getRect(frame);
      final videoRect = tester.getRect(
        find.byKey(const ValueKey('fake-video-surface')),
      );
      final backRect = tester.getRect(
        find.byKey(const ValueKey('video-player-back')),
      );
      final moreRect = tester.getRect(
        find.byKey(const ValueKey('video-player-more-menu')),
      );
      final sliderRect = tester.getRect(
        find.byKey(const ValueKey('video-position-slider')),
      );
      expect(frameRect.left, 0);
      expect(frameRect.width, 1200);
      expect(frameRect.height, 540);
      expect(videoRect.width / videoRect.height, closeTo(16 / 9, .001));
      expect(videoRect.left, greaterThan(frameRect.left));
      expect(videoRect.right, lessThan(frameRect.right));
      expect(backRect.left, lessThan(videoRect.left));
      expect(moreRect.right, greaterThan(videoRect.right));
      expect(sliderRect.left, lessThan(videoRect.left));
      expect(sliderRect.right, greaterThan(videoRect.right));

      final gradient = find.byWidgetPredicate(
        (widget) =>
            widget is DecoratedBox &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).gradient is LinearGradient,
      );
      expect(gradient, findsOneWidget);
      expect(tester.getRect(gradient), frameRect);

      final s = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(s.videoPlayerAspectRatio));
      await tester.pumpAndSettle();
      await tester.tap(find.text(s.videoPlayerFitFourThree));
      await tester.pumpAndSettle();
      final forcedVideoRect = tester.getRect(
        find.byKey(const ValueKey('fake-video-surface')),
      );
      expect(
        forcedVideoRect.width / forcedVideoRect.height,
        closeTo(4 / 3, .001),
      );
      expect(tester.getRect(frame).width, 1200);
      expect(tester.getRect(frame).height, 540);

      await _tapGestureSurface(
        tester,
        find.byKey(const ValueKey('video-gesture-surface')),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 200));
      final progress = tester.getRect(find.byType(LinearProgressIndicator));
      expect(progress.left, frameRect.left);
      expect(progress.right, frameRect.right);
      expect(progress.bottom, frameRect.bottom);
      expect(platform.fullscreenStatusBarChanges, [true]);
      expect(tester.takeException(), isNull);
    },
  );

  _testPlayerWidget(
    'fullscreen canvas fills the frame while controls avoid cutout and navigation insets',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(1000, 600);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(
        left: 40,
        top: 28,
        right: 24,
        bottom: 22,
      );
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPadding);
      final session = _FakePlaybackSession();
      final platform = _TestVideoPlayerPlatform();
      await _pumpStandalonePlayer(
        tester,
        session,
        width: 1000,
        height: 600,
        platform: platform,
      );
      final s = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byKey(const ValueKey('video-fullscreen-control')));
      await tester.pumpAndSettle();

      expect(platform.fullscreenStatusBarChanges, [true]);
      final layout = find.byKey(const ValueKey('video-playback-layout'));
      final layoutRect = tester.getRect(layout);
      expect(layoutRect.left, 0);
      expect(layoutRect.width, 1000);
      final gradient = find.byWidgetPredicate(
        (widget) =>
            widget is DecoratedBox &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).gradient is LinearGradient,
      );
      expect(gradient, findsOneWidget);
      expect(tester.getRect(gradient), layoutRect);

      final backRect = tester.getRect(
        find.byKey(const ValueKey('video-player-back')),
      );
      final sliderRect = tester.getRect(
        find.byKey(const ValueKey('video-position-slider')),
      );
      final playRect = tester.getRect(find.byTooltip(s.videoPlay));
      expect(backRect.left, greaterThanOrEqualTo(40));
      expect(backRect.top, greaterThanOrEqualTo(layoutRect.top + 28 + 12));
      expect(sliderRect.left, greaterThanOrEqualTo(60));
      expect(sliderRect.right, lessThanOrEqualTo(956));
      expect(playRect.bottom, lessThanOrEqualTo(layoutRect.bottom - 22 - 12));

      await _tapGestureSurface(
        tester,
        find.byKey(const ValueKey('video-gesture-surface')),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 200));
      expect(session.playCount, 0);
      expect(session.snapshot.value.duration, greaterThan(Duration.zero));
      expect(
        tester
            .widget<AnimatedOpacity>(
              find.byKey(const ValueKey('video-controls')),
            )
            .opacity,
        0,
      );
      expect(platform.fullscreenStatusBarChanges, [true]);
      final progress = find.byType(LinearProgressIndicator);
      expect(progress, findsOneWidget);
      final progressRect = tester.getRect(progress);
      expect(progressRect.left, layoutRect.left);
      expect(progressRect.right, layoutRect.right);
      expect(progressRect.bottom, lessThanOrEqualTo(layoutRect.bottom - 22));

      await _tapGestureSurface(
        tester,
        find.byKey(const ValueKey('video-gesture-surface')),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 200));

      await tester.tap(find.byKey(const ValueKey('video-player-more-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(s.videoPlayerLockControls));
      await tester.pumpAndSettle();
      final unlockRect = tester.getRect(
        find.byTooltip(s.videoPlayerUnlockControls),
      );
      expect(unlockRect.left, greaterThanOrEqualTo(40));
      expect(unlockRect.top, greaterThanOrEqualTo(layoutRect.top + 28));
      expect(unlockRect.right, lessThanOrEqualTo(1000 - 24));

      await tester.tap(find.byTooltip(s.videoPlayerUnlockControls));
      await tester.pumpAndSettle();
      expect(platform.fullscreenStatusBarChanges, [true]);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(platform.fullscreenStatusBarChanges, [true, false]);
      expect(
        find.byKey(const ValueKey('video-fullscreen-placeholder')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final exit in [
    'keyboard',
    'button',
    'system back',
    'completion',
    'home',
  ]) {
    _testPlayerWidget(
      'mobile fullscreen stays covered until orientation restore completes: $exit',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final restored = Completer<void>();
        var restoreRequested = false;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (call) {
          if (call.method == 'SystemChrome.setPreferredOrientations' &&
              (call.arguments as List).isEmpty) {
            restoreRequested = true;
            return restored.future.then<Object?>((_) => null);
          }
          return SynchronousFuture<Object?>(null);
        });
        addTearDown(() {
          messenger.setMockMethodCallHandler(
            SystemChannels.platform,
            (_) => SynchronousFuture<Object?>(null),
          );
        });
        final session = _FakePlaybackSession();
        if (exit == 'home') {
          final client = _TestMissavClient(_details());
          final library = await _testLibrary();
          final downloads = _TestVideoDownloads(
            client: client,
            library: library,
          );
          await tester.pumpWidget(
            _app(
              client,
              library,
              downloads,
              Builder(
                builder: (context) => Scaffold(
                  body: Column(
                    children: [
                      const Text('Player test root'),
                      TextButton(
                        onPressed: () => unawaited(
                          pushWorkDetailRoute(
                            context,
                            builder: (_) => _testVideoDetailsScreen(
                              video: _video(),
                              sessionFactory: () => session,
                            ),
                          ),
                        ),
                        child: const Text('Open video'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('Open video'));
          await tester.pumpAndSettle();
        } else {
          await _pumpStandalonePlayer(tester, session);
        }
        final layout = find.byKey(const ValueKey('video-playback-layout'));
        final fullscreenRoute = ModalRoute.of(tester.element(layout))!;
        await tester.tap(
          find.byKey(const ValueKey('video-fullscreen-control')),
        );
        await tester.pumpAndSettle();
        switch (exit) {
          case 'keyboard':
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          case 'button':
            await tester.tap(
              find.byKey(const ValueKey('video-fullscreen-control')),
            );
          case 'system back':
            await tester.binding.handlePopRoute();
          case 'completion':
            session.complete();
          case 'home':
            await tester.tap(find.byKey(const ValueKey('video-player-home')));
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        try {
          expect(restoreRequested, isTrue);
          expect(fullscreenRoute.isCurrent, isTrue);
          expect(layout, findsOneWidget);
          expect(
            find.byKey(const ValueKey('video-fullscreen-placeholder')),
            findsNothing,
          );
        } finally {
          restored.complete();
          await tester.pumpAndSettle();
        }
        if (exit == 'home') {
          expect(find.text('Player test root'), findsOneWidget);
          expect(find.byType(VideoPlaybackPanel), findsNothing);
        } else {
          expect(fullscreenRoute.isCurrent, isTrue);
          expect(layout, findsOneWidget);
        }
      },
    );
  }

  for (final rotates in [true, false]) {
    _testPlayerWidget(
      'fullscreen exit waits for window metrics after platform acknowledgement: rotates=$rotates',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final session = _FakePlaybackSession();
        final platform = _TestVideoPlayerPlatform()
          ..windowOrientation = rotates
              ? Orientation.portrait
              : Orientation.landscape;
        await _pumpStandalonePlayer(
          tester,
          session,
          platform: platform,
          bounded: true,
        );
        await tester.tap(
          find.byKey(const ValueKey('video-fullscreen-control')),
        );
        await tester.pumpAndSettle();
        tester.view.physicalSize = const Size(800, 400);
        await tester.pump();
        final route = ModalRoute.of(
          tester.element(find.byKey(const ValueKey('video-playback-layout'))),
        )!;

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        if (rotates) {
          expect(route.isCurrent, isTrue);
          expect(
            find.byKey(const ValueKey('video-playback-layout')),
            findsOneWidget,
          );
          await tester.pump(const Duration(seconds: 1));
          expect(route.isCurrent, isTrue);
          tester.view.physicalSize = const Size(400, 800);
          await tester.pumpAndSettle();
        }
        expect(route.isCurrent, isTrue);
        expect(
          find.byKey(const ValueKey('video-playback-layout')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  _testPlayerWidget(
    'disposing while waiting for orientation releases the exit',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final session = _FakePlaybackSession();
      final platform = _TestVideoPlayerPlatform()
        ..windowOrientation = Orientation.portrait;
      await _pumpStandalonePlayer(
        tester,
        session,
        platform: platform,
        bounded: true,
      );
      await tester.tap(find.byKey(const ValueKey('video-fullscreen-control')));
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(800, 400);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('video-playback-layout')),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(session.disposed.isCompleted, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  for (final pendingStage in ['status bar', 'orientation']) {
    _testPlayerWidget(
      'disposing during fullscreen entry while waiting for $pendingStage restores system state',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final orientationChanges = <List<Object?>>[];
        final orientationReady = Completer<void>();
        messenger.setMockMethodCallHandler(SystemChannels.platform, (call) {
          if (call.method == 'SystemChrome.setPreferredOrientations') {
            final requested = List<Object?>.from(call.arguments as List);
            orientationChanges.add(requested);
            if (pendingStage == 'orientation' && requested.isNotEmpty) {
              return orientationReady.future.then<Object?>((_) => null);
            }
          }
          return SynchronousFuture<Object?>(null);
        });
        addTearDown(() {
          messenger.setMockMethodCallHandler(
            SystemChannels.platform,
            (_) => SynchronousFuture<Object?>(null),
          );
        });
        final statusBarReady = Completer<void>();
        final session = _FakePlaybackSession();
        final platform = _TestVideoPlayerPlatform()
          ..fullscreenStatusBarCompleter = pendingStage == 'status bar'
              ? statusBarReady
              : null;
        await _pumpStandalonePlayer(
          tester,
          session,
          platform: platform,
          bounded: true,
        );

        late final List<bool> barChangesBeforeDispose;
        late final List<List<Object?>> orientationChangesBeforeDispose;
        try {
          await tester.tap(
            find.byKey(const ValueKey('video-fullscreen-control')),
          );
          await tester.pumpAndSettle();
          barChangesBeforeDispose = List<bool>.from(
            platform.fullscreenStatusBarChanges,
          );
          orientationChangesBeforeDispose = [
            for (final changes in orientationChanges)
              List<Object?>.from(changes),
          ];
        } finally {
          try {
            await tester.pumpWidget(const SizedBox.shrink());
          } finally {
            if (pendingStage == 'status bar' && !statusBarReady.isCompleted) {
              statusBarReady.complete();
            }
            if (pendingStage == 'orientation' &&
                !orientationReady.isCompleted) {
              orientationReady.complete();
            }
          }
        }
        await tester.pumpAndSettle();

        expect(barChangesBeforeDispose, [true]);
        if (pendingStage == 'status bar') {
          expect(orientationChangesBeforeDispose, isEmpty);
          expect(orientationChanges, isEmpty);
        } else {
          expect(orientationChangesBeforeDispose, isNotEmpty);
          expect(orientationChangesBeforeDispose.last, isNotEmpty);
          expect(orientationChanges.first, isNotEmpty);
          expect(orientationChanges.last, isEmpty);
        }
        expect(platform.fullscreenStatusBarChanges, [true, false]);
        expect(session.disposed.isCompleted, isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  }

  _testPlayerWidget(
    'auto next handles completion received during fullscreen entry',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final library = await _testLibrary();
      await (await SharedPreferences.getInstance()).setInt(
        'video_player_v1_repeat_mode',
        VideoPlayerRepeatMode.related.index,
      );
      final statusBarReady = Completer<void>();
      final platform = _TestVideoPlayerPlatform()
        ..fullscreenStatusBarCompleter = statusBarReady;
      final session = _FakePlaybackSession();
      var nextCalls = 0;

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: S.supportedLocales,
          localizationsDelegates: S.localizationsDelegates,
          home: Scaffold(
            body: VideoPlaybackPanel(
              videoId: 'dvd-1',
              library: library,
              streams: _details().streams,
              sessionFactory: () => session,
              platform: platform,
              onPlayNextRelated: () async {
                nextCalls++;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('video-fullscreen-control')));
      await tester.pumpAndSettle();
      expect(platform.fullscreenStatusBarChanges, [true]);

      session.complete();
      await tester.pump();
      expect(nextCalls, 0);

      statusBarReady.complete();
      await tester.pumpAndSettle();

      expect(nextCalls, 1);
      expect(platform.fullscreenStatusBarChanges, [true, false]);
      expect(tester.takeException(), isNull);
    },
  );

  for (final exit in ['escape', 'system back']) {
    _testPlayerWidget('fullscreen $exit unlocks controls before exiting', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final session = _FakePlaybackSession();
      await _pumpStandalonePlayer(tester, session, bounded: true);
      final layout = find.byKey(const ValueKey('video-playback-layout'));
      final popScope = find.byType(PopScope<void>);
      final l10n = await S.delegate.load(const Locale('en'));

      await tester.tap(find.byTooltip(l10n.videoFullscreen));
      await tester.pumpAndSettle();
      expect(tester.widget<PopScope<void>>(popScope).canPop, isFalse);
      await _openSettings(tester);
      await tester.tap(find.text(l10n.videoPlayerLockControls));
      await tester.pumpAndSettle();
      expect(find.byTooltip(l10n.videoPlayerUnlockControls), findsOneWidget);

      if (exit == 'escape') {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      } else {
        await tester.binding.handlePopRoute();
      }
      await tester.pumpAndSettle();

      expect(tester.widget<PopScope<void>>(popScope).canPop, isFalse);
      expect(find.byTooltip(l10n.videoPlayerUnlockControls), findsNothing);
      expect(find.byKey(const ValueKey('fake-video-surface')), findsOneWidget);
      expect(session.surfaceMountCount, 1);
      expect(session.surfaceDisposeCount, 0);

      if (exit == 'escape') {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      } else {
        await tester.binding.handlePopRoute();
      }
      await tester.pumpAndSettle();

      expect(tester.widget<PopScope<void>>(popScope).canPop, isTrue);
      expect(layout, findsOneWidget);
      expect(session.surfaceMountCount, 1);
      expect(session.surfaceDisposeCount, 0);
      expect(tester.takeException(), isNull);
    });
  }

  for (final reduceMotion in [false, true]) {
    _testPlayerWidget(
      'audio track expansion animates with reduced motion=$reduceMotion',
      (tester) async {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            FakeAccessibilityFeatures(disableAnimations: reduceMotion);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        final session = _FakePlaybackSession();
        await _pumpStandalonePlayer(tester, session);
        session.emitSnapshot(
          audioTracks: const [
            VideoPlaybackTrack(id: 'audio-en', label: 'English'),
            VideoPlaybackTrack(id: 'audio-ja', label: 'Japanese'),
          ],
          selectedAudioTrackId: 'audio-en',
        );
        await tester.pump();
        await _openSettings(tester);
        final s = await S.delegate.load(const Locale('en'));
        final entry = find.widgetWithText(ListTile, s.videoPlayerAudioTrack);
        final followingOption = find.widgetWithText(
          SwitchListTile,
          s.videoPlayerRepeatSingle,
        );
        double optionTop() => tester.getTopLeft(followingOption).dy;
        final collapsedTop = optionTop();

        await tester.tap(entry);
        await tester.pump();
        await tester.pump(
          reduceMotion ? Duration.zero : const Duration(milliseconds: 80),
        );
        final expandingTop = optionTop();
        await tester.pumpAndSettle();
        final expandedTop = optionTop();
        expect(expandedTop, greaterThan(collapsedTop));
        if (reduceMotion) {
          expect(expandingTop, closeTo(expandedTop, .1));
        } else {
          expect(expandingTop, greaterThan(collapsedTop));
          expect(expandingTop, lessThan(expandedTop));
        }

        await tester.tap(entry);
        await tester.pump();
        await tester.pump(
          reduceMotion ? Duration.zero : const Duration(milliseconds: 80),
        );
        final collapsingTop = optionTop();
        await tester.pumpAndSettle();
        expect(optionTop(), closeTo(collapsedTop, .1));
        if (reduceMotion) {
          expect(collapsingTop, closeTo(collapsedTop, .1));
        } else {
          expect(collapsingTop, greaterThan(collapsedTop));
          expect(collapsingTop, lessThan(expandedTop));
        }

        await tester.tap(entry);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tap(entry);
        await tester.pumpAndSettle();
        expect(optionTop(), closeTo(collapsedTop, .1));
        expect(find.byType(RadioGroup<String>), findsNothing);
        expect(_responsiveSheet(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  _testPlayerWidget(
    'playback settings keep quality, audio, subtitle and rate actions',
    (tester) async {
      final session = _FakePlaybackSession();
      await _pumpStandalonePlayer(tester, session);
      session.emitSnapshot(
        audioTracks: const [
          VideoPlaybackTrack(id: 'audio-en', label: 'English'),
          VideoPlaybackTrack(id: 'audio-ja', label: 'Japanese'),
        ],
        selectedAudioTrackId: 'audio-en',
        subtitleTracks: const [
          VideoPlaybackTrack(id: 'subtitle-en', label: 'English'),
        ],
      );
      await tester.pump();
      final l10n = await S.delegate.load(const Locale('en'));

      await _openSettings(tester);
      expect(find.text(l10n.videoPlayerAudioTrack), findsOneWidget);
      expect(find.text('English'), findsOneWidget);
      expect(find.byType(RadioGroup<String>), findsNothing);

      await tester.tap(find.text(l10n.videoPlayerAudioTrack));
      await tester.pumpAndSettle();
      final japaneseOption = find.widgetWithText(
        RadioListTile<String>,
        'Japanese',
      );
      await _ensureMoreMenuItemVisible(tester, japaneseOption);
      expect(
        tester
            .widget<RadioGroup<String>>(find.byType(RadioGroup<String>))
            .groupValue,
        'audio-en',
      );
      await tester.tap(japaneseOption);
      await tester.pumpAndSettle();
      expect(session.selectedAudioTrack, 'audio-ja');
      expect(_responsiveSheet(), findsOneWidget);
      expect(find.byType(RadioGroup<String>), findsNothing);

      await _ensureMoreMenuItemVisible(
        tester,
        find.text(l10n.videoPlayerAudioTrack),
      );
      expect(find.text('Japanese'), findsOneWidget);
      await tester.tap(find.text(l10n.videoPlayerAudioTrack));
      await tester.pumpAndSettle();
      await _ensureMoreMenuItemVisible(tester, japaneseOption);
      expect(
        tester
            .widget<RadioGroup<String>>(find.byType(RadioGroup<String>))
            .groupValue,
        'audio-ja',
      );
      await _closeSettings(tester);
      await _chooseSetting(
        tester,
        '${l10n.videoPlayerSubtitleTrack}: ${l10n.noSubtitle}',
      );
      expect(session.selectedSubtitleTrack, 'no');
      expect(
        (await SharedPreferences.getInstance()).getBool(
          'video_player_v1_subtitles_enabled',
        ),
        isFalse,
      );
      await _chooseSetting(tester, '${l10n.videoPlayerSubtitleTrack}: English');
      expect(session.selectedSubtitleTrack, 'subtitle-en');
      expect(
        (await SharedPreferences.getInstance()).getBool(
          'video_player_v1_subtitles_enabled',
        ),
        isTrue,
      );
      await _chooseSetting(tester, '${l10n.videoQuality}: 720p');
      expect(session.loadStreamCount, 2);
      await _chooseSetting(tester, '${l10n.playbackSpeed}: 1.25×');
      expect(session.lastRate, 1.25);
      expect(
        (await SharedPreferences.getInstance()).getDouble(
          'video_player_v1_playback_rate',
        ),
        isNull,
      );
      await _chooseSetting(tester, '${l10n.videoQuality}: Auto');
      expect(session.lastRate, 1.25);
    },
  );

  _testPlayerWidget(
    'double tap toggles playback and controls hide and return',
    (tester) async {
      final session = _FakePlaybackSession();
      await _pumpStandalonePlayer(tester, session);
      final surface = find.byKey(const ValueKey('video-gesture-surface'));

      await _doubleTap(tester, surface);
      await tester.pumpAndSettle();
      expect(session.playCount, 1);

      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        tester
            .widget<AnimatedOpacity>(
              find.byKey(const ValueKey('video-controls')),
            )
            .opacity,
        0,
      );

      final rect = tester.getRect(surface);
      await tester.dragFrom(
        Offset(rect.center.dx, rect.top + 60),
        Offset(rect.width * .1, 0),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        tester
            .widget<AnimatedOpacity>(
              find.byKey(const ValueKey('video-controls')),
            )
            .opacity,
        1,
      );
      expect(
        tester
            .widget<Slider>(find.byKey(const ValueKey('video-position-slider')))
            .value,
        9000,
      );

      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        tester
            .widget<AnimatedOpacity>(
              find.byKey(const ValueKey('video-controls')),
            )
            .opacity,
        0,
      );

      await _tapGestureSurface(tester, surface);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        tester
            .widget<AnimatedOpacity>(
              find.byKey(const ValueKey('video-controls')),
            )
            .opacity,
        1,
      );

      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 200));
      final center = tester.getCenter(surface);
      await tester.sendEventToBinding(PointerHoverEvent(position: center));
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        tester
            .widget<AnimatedOpacity>(
              find.byKey(const ValueKey('video-controls')),
            )
            .opacity,
        1,
      );

      await _doubleTap(tester, surface);
      await tester.pumpAndSettle();
      expect(session.pauseCount, 1);
      expect(
        tester
            .widget<AnimatedOpacity>(
              find.byKey(const ValueKey('video-controls')),
            )
            .opacity,
        1,
      );
    },
  );

  _testPlayerWidget(
    'player title menu opens settings without pausing playback',
    (tester) async {
      final session = _FakePlaybackSession();
      await _pumpStandalonePlayer(tester, session);
      final l10n = await S.delegate.load(const Locale('en'));

      expect(find.text('Fixture video'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('video-player-more-menu')));
      await tester.pumpAndSettle();
      await _ensureMoreMenuItemVisible(
        tester,
        find.text(l10n.videoPlayerSettings),
      );
      await tester.tap(find.text(l10n.videoPlayerSettings));
      await tester.pumpAndSettle();

      final backgroundSetting = find.text(l10n.videoPlayerBackgroundPlayback);
      await tester.scrollUntilVisible(
        backgroundSetting,
        240,
        scrollable: find.byType(Scrollable).last,
      );
      expect(backgroundSetting, findsOneWidget);
      expect(session.pauseCount, 0);
      final backgroundSwitch = find.ancestor(
        of: backgroundSetting,
        matching: find.byType(SwitchListTile),
      );
      expect(tester.widget<SwitchListTile>(backgroundSwitch).value, isFalse);
      await tester.tap(backgroundSetting);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(backgroundSwitch).value, isTrue);
      expect(session.pauseCount, 0);
      expect(tester.takeException(), isNull);
    },
  );

  _testPlayerWidget(
    'playback more menu opens the sleep timer after it closes',
    (tester) async {
      final timer = VideoSleepTimer.shared;
      timer.cancel();
      addTearDown(timer.cancel);
      final session = _FakePlaybackSession();
      await _pumpStandalonePlayer(tester, session);
      final l10n = await S.delegate.load(const Locale('en'));

      await _openSettings(tester);
      final sleepTimerOption = find.text(l10n.videoPlayerSleepTimer);
      await _ensureMoreMenuItemVisible(tester, sleepTimerOption);
      await tester.tap(sleepTimerOption);
      await tester.pumpAndSettle();

      final fifteenMinutes = find.text(l10n.videoPlayerTimerMinutes(15));
      expect(fifteenMinutes, findsOneWidget);
      await tester.tap(fifteenMinutes);
      await tester.pumpAndSettle();
      expect(timer.isActive, isTrue);
      expect(session.pauseCount, 0);

      await tester.tap(find.byTooltip(l10n.close));
      await tester.pumpAndSettle();
      expect(timer.isActive, isTrue);
      expect(tester.takeException(), isNull);
      timer.cancel();
    },
  );

  _testPlayerWidget(
    'system back exits desktop PiP and restores inline playback',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      SharedPreferences.setMockInitialValues({});
      final session = _FakePlaybackSession();
      final platform = _FakeDesktopPiPPlatform();

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: S.supportedLocales,
          localizationsDelegates: S.localizationsDelegates,
          home: Scaffold(
            body: VideoPlaybackPanel(
              videoId: 'dvd-1',
              library: await _testLibrary(),
              streams: _details().streams,
              sessionFactory: () => session,
              platform: platform,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(platform.pictureInPicture.value, isTrue);
      expect(
        find.byTooltip(
          (await S.delegate.load(
            const Locale('en'),
          )).videoPlayerPictureInPicture,
        ),
        findsOneWidget,
      );

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(platform.exitCount, 1);
      expect(platform.pictureInPicture.value, isFalse);
      expect(
        find.byKey(const ValueKey('video-playback-layout')),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  _testPlayerWidget(
    'desktop PiP restores the fullscreen window state after returning',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      SharedPreferences.setMockInitialValues({});
      final session = _FakePlaybackSession();
      final platform = _FakeDesktopPiPPlatform(initiallyInPip: false);

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: S.supportedLocales,
          localizationsDelegates: S.localizationsDelegates,
          home: Scaffold(
            body: VideoPlaybackPanel(
              videoId: 'dvd-1',
              library: await _testLibrary(),
              streams: _details().streams,
              sessionFactory: () => session,
              platform: platform,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoFullscreen));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('fake-video-surface')), findsOneWidget);
      expect(platform.nativeFullscreen, isTrue);

      platform.startPictureInPicture();
      await tester.pumpAndSettle();
      expect(
        find.byKey(
          const ValueKey('video-pip-placeholder'),
          skipOffstage: false,
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('fake-video-surface'), skipOffstage: false),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('fake-video-surface')), findsOneWidget);

      await platform.exitPictureInPicture();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('video-pip-placeholder')), findsNothing);
      expect(find.byKey(const ValueKey('fake-video-surface')), findsOneWidget);
      expect(platform.nativeFullscreen, isTrue);
      expect(platform.nativeFullscreenChanges, [true]);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(platform.nativeFullscreen, isFalse);
      expect(platform.nativeFullscreenChanges, [true, false]);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  _testPlayerWidget('desktop P toggles PiP entry and exit', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final session = _FakeAdvancedPlaybackSession();
    final platform = _ToggleDesktopPiPPlatform();
    await _pumpStandalonePlayer(
      tester,
      session,
      platform: platform,
      width: 800,
      height: 600,
    );

    final surface = find.byKey(const ValueKey('video-gesture-surface'));
    await tester.tapAt(tester.getCenter(surface));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.pumpAndSettle();
    expect(platform.pictureInPicture.value, isTrue);
    expect(
      find.byKey(const ValueKey('video-pip-placeholder'), skipOffstage: false),
      findsOneWidget,
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.pumpAndSettle();
    expect(platform.exitCount, 1);
    expect(platform.pictureInPicture.value, isFalse);
    expect(find.byKey(const ValueKey('video-pip-placeholder')), findsNothing);

    await tester.tap(
      find.byTooltip(
        (await S.delegate.load(const Locale('en'))).videoFullscreen,
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.pump();
    expect(platform.pictureInPicture.value, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  _testPlayerWidget(
    'Android auto PiP survives inactive hidden paused ordering',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      SharedPreferences.setMockInitialValues({
        'video_player_v1_auto_pip': true,
      });
      final library = VideoLibrary(
        preferences: await SharedPreferences.getInstance(),
        historyDatabase: FakeLocalHistoryDatabase(),
      );
      await library.initialize();
      final session = _FakeAdvancedPlaybackSession();
      final enterGate = Completer<bool>();
      final platform = _DelayedAndroidPiPPlatform()..nextEnter = enterGate;
      await _pumpStandalonePlayer(
        tester,
        session,
        platform: platform,
        configuredLibrary: library,
      );
      expect(platform.autoPictureInPictureEnabled, isTrue);

      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoPlay));
      await tester.pumpAndSettle();
      try {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pump();
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        await tester.pump();
        expect(session.pauseCount, 0);

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        expect(platform.enterCalls, 1);
        expect(session.pauseCount, 0);
        enterGate.complete(true);
        await tester.pumpAndSettle();

        expect(platform.pictureInPicture.value, isTrue);
        expect(session.snapshot.value.playing, isTrue);
        expect(tester.takeException(), isNull);
      } finally {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
      }
    },
  );

  _testPlayerWidget(
    'failed Android auto PiP still pauses background playback',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      SharedPreferences.setMockInitialValues({
        'video_player_v1_auto_pip': true,
      });
      final library = VideoLibrary(
        preferences: await SharedPreferences.getInstance(),
        historyDatabase: FakeLocalHistoryDatabase(),
      );
      await library.initialize();
      final session = _FakeAdvancedPlaybackSession();
      final enterGate = Completer<bool>();
      final platform = _DelayedAndroidPiPPlatform()..nextEnter = enterGate;
      await _pumpStandalonePlayer(
        tester,
        session,
        platform: platform,
        configuredLibrary: library,
      );
      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoPlay));
      await tester.pumpAndSettle();

      try {
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        expect(platform.enterCalls, 1);
        enterGate.complete(false);
        await tester.pumpAndSettle();

        expect(session.pauseCount, 1);
        expect(session.snapshot.value.playing, isFalse);
        expect(tester.takeException(), isNull);
      } finally {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
      }
    },
  );

  _testPlayerWidget(
    'manual pause remains in effect while Android PiP entry is pending',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      SharedPreferences.setMockInitialValues({
        'video_player_v1_auto_pip': true,
      });
      final library = VideoLibrary(
        preferences: await SharedPreferences.getInstance(),
        historyDatabase: FakeLocalHistoryDatabase(),
      );
      await library.initialize();
      final session = _FakeAdvancedPlaybackSession();
      final enterGate = Completer<bool>();
      final platform = _DelayedAndroidPiPPlatform()..nextEnter = enterGate;
      await _pumpStandalonePlayer(
        tester,
        session,
        platform: platform,
        configuredLibrary: library,
      );
      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoPlay));
      await tester.pumpAndSettle();

      try {
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        expect(platform.enterCalls, 1);
        await tester.tap(find.byTooltip(l10n.pause));
        await tester.pump();
        expect(session.snapshot.value.playing, isFalse);

        enterGate.complete(true);
        await tester.pumpAndSettle();
        expect(session.snapshot.value.playing, isFalse);
        expect(session.playCount, 1);
        expect(session.pauseCount, 1);
        expect(tester.takeException(), isNull);
      } finally {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
      }
    },
  );

  _testPlayerWidget('more menu height survives desktop PiP and resize', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final session = _FakeAdvancedPlaybackSession();
    final platform = _FakeDesktopPiPPlatform(initiallyInPip: false);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: S.supportedLocales,
        localizationsDelegates: S.localizationsDelegates,
        home: Scaffold(
          body: ListView(
            children: [
              VideoPlaybackPanel(
                videoId: 'dvd-1',
                library: await _testLibrary(),
                streams: _details().streams,
                sessionFactory: () => session,
                platform: platform,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _openSettings(tester);

    final layout = find.byKey(const ValueKey('video-playback-layout'));
    final sheet = _responsiveSheet();
    final portraitViewportHeight = tester.getSize(layout).height;
    expect(
      tester.getRect(sheet).top,
      closeTo(tester.getRect(layout).bottom, .1),
    );

    platform.startPictureInPicture();
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(1200, 800);
    await tester.pumpAndSettle();
    await platform.exitPictureInPicture();
    await tester.pumpAndSettle();

    final landscapeViewportHeight = tester.getSize(layout).height;
    expect(landscapeViewportHeight, greaterThan(portraitViewportHeight));
    expect(
      find.byKey(const ValueKey('responsive-sheet-surface')),
      findsOneWidget,
    );
    expect(tester.getRect(sheet).height, lessThanOrEqualTo(800));
    expect(tester.getRect(sheet).right, closeTo(1200, .1));
    expect(tester.getRect(sheet).height, greaterThan(portraitViewportHeight));
    expect(tester.takeException(), isNull);
  });

  _testPlayerWidget(
    'Android PiP replaces details with the same video surface',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      SharedPreferences.setMockInitialValues({});
      final session = _FakePlaybackSession();
      final platform = _FakeDesktopPiPPlatform(
        platform: TargetPlatform.android,
      );
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: S.supportedLocales,
          localizationsDelegates: S.localizationsDelegates,
          home: Scaffold(
            appBar: AppBar(title: const Text('Details header')),
            body: ListView(
              children: [
                const Text('Details content'),
                VideoPlaybackPanel(
                  videoId: 'dvd-1',
                  library: await _testLibrary(),
                  streams: _details().streams,
                  sessionFactory: () => session,
                  platform: platform,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Details header'), findsNothing);
      expect(find.text('Details content'), findsNothing);
      expect(find.byKey(const ValueKey('fake-video-surface')), findsOneWidget);
      expect(
        find.byTooltip(
          (await S.delegate.load(
            const Locale('en'),
          )).videoPlayerPictureInPicture,
        ),
        findsNothing,
      );

      await tester.binding.setSurfaceSize(const Size(44, 140));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await platform.exitPictureInPicture();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.binding.setSurfaceSize(null);
      await tester.pumpAndSettle();

      expect(find.text('Details header'), findsOneWidget);
      expect(find.text('Details content'), findsOneWidget);
      expect(find.byKey(const ValueKey('fake-video-surface')), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  _testPlayerWidget(
    'retry keeps the resume position after a source resets to zero',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final session = _FakePlaybackSession()..resetPositionOnError = true;
      final library = await _testLibrary(position: const Duration(seconds: 60));
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: S.supportedLocales,
          localizationsDelegates: S.localizationsDelegates,
          home: Scaffold(
            body: VideoPlaybackPanel(
              videoId: 'dvd-1',
              library: library,
              streams: _details().streams,
              initialPosition: const Duration(seconds: 60),
              sessionFactory: () => session,
              platform: _TestVideoPlayerPlatform(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(session.snapshot.value.position, const Duration(seconds: 60));

      final l10n = await S.delegate.load(const Locale('en'));
      session.nextLoadError = StateError('Stream changed position');
      await _chooseSetting(tester, '${l10n.videoQuality}: 720p');
      expect(session.requestedPositions.last, const Duration(seconds: 60));
      expect(session.snapshot.value.position, Duration.zero);

      await tester.tap(find.byTooltip(l10n.retry));
      await tester.pumpAndSettle();
      expect(session.requestedPositions.last, const Duration(seconds: 60));
      expect(session.snapshot.value.position, const Duration(seconds: 60));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  _testPlayerWidget(
    'confirmed paused seek replaces an unconfirmed resume position',
    (tester) async {
      final library = await _testLibrary(position: const Duration(seconds: 60));
      final playedAt = library.historyEntries.single.updatedAt;
      final session = _FakePlaybackSession()
        ..nextLoadPosition = const Duration(milliseconds: 59900);
      await _pumpStandalonePlayer(
        tester,
        session,
        configuredLibrary: library,
        initialPosition: const Duration(seconds: 60),
      );
      expect(
        session.snapshot.value.position,
        const Duration(milliseconds: 59900),
      );
      final slider = tester.widget<Slider>(
        find.byKey(const ValueKey('video-position-slider')),
      );
      slider.onChanged!(10000);
      slider.onChangeEnd!(10000);
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();

      expect(session.snapshot.value.playing, isFalse);
      expect(library.positionFor('dvd-1'), const Duration(seconds: 10));
      expect(library.historyEntries.single.updatedAt, playedAt);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(library.positionFor('dvd-1'), const Duration(seconds: 10));
      expect(library.historyEntries.single.updatedAt, playedAt);
    },
  );

  _testPlayerWidget('failed quality remains selectable for playback recovery', (
    tester,
  ) async {
    final session = _FakePlaybackSession();
    await _pumpStandalonePlayer(
      tester,
      session,
      streams: const [
        VideoStream(label: 'Auto', url: 'https://cdn.example/auto.m3u8'),
        VideoStream(label: '720p', url: 'https://cdn.example/720.m3u8'),
        VideoStream(label: '1080p', url: 'https://cdn.example/1080.m3u8'),
      ],
    );
    final l10n = await S.delegate.load(const Locale('en'));

    await _chooseSetting(tester, '${l10n.videoQuality}: 720p');
    await _closeSettings(tester);
    expect(session.lastStreamUrl, 'https://cdn.example/720.m3u8');

    await tester.tap(find.byTooltip(l10n.videoPlay));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('video-player-more-menu')), findsNothing);
    session.emitError('720p failed');
    await tester.pump();
    expect(find.text(l10n.videoPlaybackFailed), findsOneWidget);
    expect(
      find.byKey(const ValueKey('video-player-more-menu')),
      findsOneWidget,
    );

    await _chooseSetting(tester, '${l10n.videoQuality}: 1080p');
    session.emitSnapshot(buffering: false);
    await tester.pump();
    await _closeSettings(tester);

    expect(session.lastStreamUrl, 'https://cdn.example/1080.m3u8');
    expect(find.text(l10n.videoPlaybackFailed), findsNothing);
    expect(tester.takeException(), isNull);
  });

  _testPlayerWidget('compact inline player keeps controls and retry at 224px', (
    tester,
  ) async {
    final session = _FakePlaybackSession();
    await _pumpStandalonePlayer(
      tester,
      session,
      width: 560,
      height: 350,
      bounded: true,
      playerSize: const Size(224, 126),
    );
    final l10n = await S.delegate.load(const Locale('en'));

    expect(
      tester.getSize(find.byKey(const ValueKey('video-gesture-surface'))),
      const Size(224, 126),
    );
    expect(find.byTooltip(l10n.videoPlay), findsOneWidget);
    expect(tester.takeException(), isNull);

    session.emitError('inline playback failed');
    await tester.pump();
    expect(find.byTooltip(l10n.retry), findsOneWidget);
    await tester.ensureVisible(find.byTooltip(l10n.retry));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(l10n.retry));
    session.emitSnapshot(buffering: false);
    await tester.pump();
    await tester.pumpAndSettle();

    expect(session.loadStreamCount, 2);
    expect(find.text(l10n.videoPlaybackFailed), findsNothing);
    expect(tester.takeException(), isNull);
  });

  _testPlayerWidget(
    'compact player updates controls at 128px and fits 80px transition bounds',
    (tester) async {
      tester.view.physicalSize = const Size(560, 350);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var playerSize = const Size(224, 126);
      late StateSetter updatePlayerSize;
      final session = _FakePlaybackSession();
      final library = await _testLibrary();
      final player = VideoPlaybackPanel(
        key: const ValueKey('compact-transition-player'),
        videoId: 'compact-transition',
        library: library,
        title: 'Compact transition video',
        streams: _details().streams,
        sessionFactory: () => session,
        platform: _TestVideoPlayerPlatform(),
      );
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: S.supportedLocales,
          localizationsDelegates: S.localizationsDelegates,
          theme: ThemeData(useMaterial3: true),
          home: StatefulBuilder(
            builder: (context, setState) {
              updatePlayerSize = setState;
              return Scaffold(
                body: Center(
                  child: SizedBox.fromSize(size: playerSize, child: player),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = await S.delegate.load(const Locale('en'));
      final surface = find.byKey(const ValueKey('video-gesture-surface'));
      final home = find.byKey(const ValueKey('video-player-home'));
      expect(tester.getSize(surface), const Size(224, 126));
      expect(home, findsOneWidget);
      updatePlayerSize(() => playerSize = const Size(128, 72));
      await tester.pumpAndSettle();
      expect(tester.getSize(surface), const Size(128, 72));
      expect(home, findsNothing);
      expect(
        find.byKey(const ValueKey('video-player-more-menu')),
        findsOneWidget,
      );
      expect(find.byTooltip(l10n.videoPlay), findsOneWidget);
      expect(tester.takeException(), isNull);

      session.emitError('compact playback failed');
      await tester.pump();
      final retry = find.byTooltip(l10n.retry);
      expect(retry, findsOneWidget);
      await tester.ensureVisible(retry);
      await tester.pumpAndSettle();
      await tester.tap(retry);
      session.emitSnapshot(buffering: false);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text(l10n.videoPlaybackFailed), findsNothing);
      expect(tester.takeException(), isNull);

      updatePlayerSize(() => playerSize = const Size(80, 45));
      await tester.pumpAndSettle();
      expect(tester.getSize(surface), const Size(80, 45));
      expect(tester.takeException(), isNull);
      updatePlayerSize(() => playerSize = const Size(224, 126));
      await tester.pumpAndSettle();
      expect(home, findsOneWidget);
      expect(session.loadStreamCount, 2);
      expect(tester.takeException(), isNull);
    },
  );

  _testPlayerWidget(
    'pausing during a delayed stream switch cancels its resume',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final session = _FakePlaybackSession();
      await _pumpStandalonePlayer(tester, session);
      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoPlay));
      await tester.pumpAndSettle();

      final load = Completer<void>();
      session.nextLoadCompleter = load;
      await _chooseSetting(tester, '${l10n.videoQuality}: 720p');
      expect(session.loadStreamCount, 2);

      await tester.tap(find.byTooltip(l10n.pause));
      await tester.pump();
      expect(session.snapshot.value.playing, isFalse);
      load.complete();
      await tester.pumpAndSettle();

      expect(session.playCount, 1);
      expect(session.snapshot.value.playing, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  _testPlayerWidget('paused delayed autoplay does not open fullscreen', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'video_player_v1_auto_play': true,
      'video_player_v1_auto_fullscreen': true,
    });
    final session = _FakePlaybackSession();
    final load = Completer<void>();
    session.nextLoadCompleter = load;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: S.supportedLocales,
        localizationsDelegates: S.localizationsDelegates,
        home: Scaffold(
          body: VideoPlaybackPanel(
            videoId: 'dvd-1',
            library: await _testLibrary(),
            streams: _details().streams,
            sessionFactory: () => session,
            platform: _TestVideoPlayerPlatform(),
          ),
        ),
      ),
    );
    for (var frame = 0; session.loadStreamCount == 0 && frame < 10; frame++) {
      await tester.pump();
    }
    expect(session.loadStreamCount, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(session.pauseCount, greaterThan(0));
    load.complete();
    await tester.pumpAndSettle();

    expect(session.playCount, 0);
    expect(
      find.byKey(const ValueKey('video-fullscreen-placeholder')),
      findsNothing,
    );
    expect(
      Navigator.of(
        tester.element(find.byKey(const ValueKey('fake-video-surface'))),
      ).canPop(),
      isFalse,
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  _testPlayerWidget(
    'returning to a player applies subtitles changed on another page',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      SharedPreferences.setMockInitialValues({});
      final session = _FakePlaybackSession()
        ..emitSnapshot(
          subtitleTracks: const [
            VideoPlaybackTrack(id: 'en', label: 'English'),
          ],
        );
      final library = await _testLibrary();
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: S.supportedLocales,
          localizationsDelegates: S.localizationsDelegates,
          home: Scaffold(
            body: VideoPlaybackPanel(
              videoId: 'dvd-1',
              library: library,
              streams: _details().streams,
              sessionFactory: () => session,
              platform: _TestVideoPlayerPlatform(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(session.selectedSubtitleTrack, 'auto');

      final panelContext = tester.element(find.byType(VideoPlaybackPanel));
      unawaited(
        Navigator.of(panelContext).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const VideoPlaybackSettingsRoute(
              platformFactory: _TestVideoPlayerPlatform.new,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final l10n = await S.delegate.load(const Locale('en'));
      final subtitlesSetting = find.ancestor(
        of: find.text(l10n.videoPlayerSubtitleTrack),
        matching: find.byType(SwitchListTile),
      );
      await tester.scrollUntilVisible(
        find.text(l10n.videoPlayerSubtitleTrack),
        240,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(subtitlesSetting);
      await tester.pumpAndSettle();
      expect(
        (await SharedPreferences.getInstance()).getBool(
          'video_player_v1_subtitles_enabled',
        ),
        isFalse,
      );

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(session.selectedSubtitleTrack, 'no');
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  _testPlayerWidget(
    'controls stay visible during volume and popup interaction',
    (tester) async {
      final session = _FakePlaybackSession();
      await _pumpStandalonePlayer(tester, session);
      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoPlay));
      await tester.pumpAndSettle();

      await _openSettings(tester);
      final volumeSlider = find.byKey(const ValueKey('video-volume-slider'));
      final volumeRect = tester.getRect(volumeSlider);
      final previousVolume = session.lastVolume;
      final volumeGesture = await tester.startGesture(
        Offset(volumeRect.left + volumeRect.width * .75, volumeRect.center.dy),
        kind: PointerDeviceKind.touch,
      );
      await volumeGesture.moveBy(Offset(-volumeRect.width * .1, 0));
      await tester.pump();
      expect(session.lastVolume, isNot(previousVolume));
      expect(tester.widget<Slider>(volumeSlider).value, isNot(previousVolume));
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        tester
            .widget<AnimatedOpacity>(
              find.byKey(const ValueKey('video-controls')),
            )
            .opacity,
        1,
      );

      await volumeGesture.up();
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        tester
            .widget<AnimatedOpacity>(
              find.byKey(const ValueKey('video-controls')),
            )
            .opacity,
        1,
      );

      final surfaceRect = tester.getRect(
        find.byKey(const ValueKey('video-gesture-surface')),
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        tester
            .widget<AnimatedOpacity>(
              find.byKey(const ValueKey('video-controls')),
            )
            .opacity,
        0,
      );
      await tester.tapAt(Offset(surfaceRect.center.dx, surfaceRect.top + 60));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 200));
      await _openSettings(tester);
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        tester
            .widget<AnimatedOpacity>(
              find.byKey(const ValueKey('video-controls')),
            )
            .opacity,
        1,
      );

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        tester
            .widget<AnimatedOpacity>(
              find.byKey(const ValueKey('video-controls')),
            )
            .opacity,
        0,
      );
    },
  );

  for (final view in [
    (width: 400.0, height: 800.0, fullscreen: false),
    (width: 1200.0, height: 720.0, fullscreen: true),
  ]) {
    _testPlayerWidget(
      'seek feedback follows surface and slider drags (fullscreen=${view.fullscreen})',
      (tester) async {
        final session = _FakePlaybackSession();
        await _pumpStandalonePlayer(
          tester,
          session,
          width: view.width,
          height: view.height,
        );
        if (view.fullscreen) {
          final l10n = await S.delegate.load(const Locale('en'));
          await tester.tap(find.byTooltip(l10n.videoFullscreen));
          await tester.pumpAndSettle();
        }
        session.emitSnapshot(position: const Duration(minutes: 1));
        await tester.pump();

        final surface = find.byKey(const ValueKey('video-gesture-surface'));
        final rect = tester.getRect(surface);
        final slider = find.byKey(const ValueKey('video-position-slider'));
        Finder preview() {
          final seconds = tester.widget<Slider>(slider).value ~/ 1000;
          final minutesText = (seconds ~/ 60).toString().padLeft(2, '0');
          final secondsText = (seconds % 60).toString().padLeft(2, '0');
          return find.text('$minutesText:$secondsText / 03:00');
        }

        final drag = await tester.startGesture(
          Offset(rect.left + rect.width * .4, rect.top + rect.height * .45),
        );
        await drag.moveBy(Offset(rect.width * .1, 0));
        await drag.moveBy(Offset(rect.width * .1, 0));
        await tester.pump();
        expect(tester.widget<Slider>(slider).value, greaterThan(60000));
        expect(preview(), findsOneWidget);
        final previewCenter = tester.getCenter(preview());
        expect(previewCenter.dx, closeTo(rect.center.dx, 1));
        expect(previewCenter.dy, greaterThan(rect.top + rect.height * .3));
        expect(previewCenter.dy, lessThan(rect.top + rect.height * .37));

        await tester.pump(const Duration(seconds: 1));
        expect(preview(), findsOneWidget);
        await drag.moveBy(Offset(-rect.width * .4, 0));
        await tester.pump();
        expect(tester.widget<Slider>(slider).value, lessThan(60000));
        expect(preview(), findsOneWidget);
        await drag.cancel();
        await tester.pump();
        expect(find.textContaining(' / 03:00'), findsNothing);
        expect(session.seekCount, 0);

        final sliderRect = tester.getRect(slider);
        final sliderDrag = await tester.startGesture(
          Offset(sliderRect.left + sliderRect.width * .4, sliderRect.center.dy),
        );
        await sliderDrag.moveBy(Offset(sliderRect.width * .2, 0));
        await tester.pump();
        expect(preview(), findsOneWidget);
        await sliderDrag.cancel();
        await tester.pump();
        expect(find.textContaining(' / 03:00'), findsNothing);
        expect(session.seekCount, 0);

        final committed = await tester.startGesture(
          Offset(rect.left + rect.width * .4, rect.top + rect.height * .45),
        );
        await committed.moveBy(Offset(rect.width * .1, 0));
        await committed.moveBy(Offset(rect.width * .1, 0));
        await tester.pump();
        expect(preview(), findsOneWidget);
        await committed.up();
        await tester.pump();
        expect(find.textContaining(' / 03:00'), findsNothing);
        expect(session.seekCount, 1);
        expect(tester.takeException(), isNull);
      },
    );
  }

  _testPlayerWidget(
    'double-tap feedback marks its side and other feedback stays centered',
    (tester) async {
      final session = _FakePlaybackSession();
      await _pumpStandalonePlayer(tester, session, doubleTapSeekSeconds: 15);
      final l10n = await S.delegate.load(const Locale('en'));
      final semantics = tester.ensureSemantics();
      session.emitSnapshot(position: const Duration(minutes: 1), playing: true);
      await tester.pump();
      final surface = find.byKey(const ValueKey('video-gesture-surface'));
      final rect = tester.getRect(surface);
      await tester.pump(const Duration(seconds: 4));
      expect(
        tester
            .widget<AnimatedOpacity>(
              find.byKey(const ValueKey('video-controls')),
            )
            .opacity,
        0,
      );

      Future<void> doubleTapAt(double x) async {
        final point = Offset(
          rect.left + rect.width * x,
          rect.top + rect.height * .45,
        );
        await tester.tapAt(point);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tapAt(point);
        await tester.pump();
      }

      await doubleTapAt(.8);
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byIcon(Icons.fast_forward), findsOneWidget);
      expect(find.text(l10n.preloadOptionSeconds(15)), findsOneWidget);
      expect(
        tester.getCenter(find.byIcon(Icons.fast_forward)).dx,
        greaterThan(rect.left + rect.width * 2 / 3),
      );
      final forwardGradientWidget = tester.widget<DecoratedBox>(
        find.byKey(const ValueKey('video-double-tap-feedback-gradient')),
      );
      final forwardGradient = forwardGradientWidget.decoration as BoxDecoration;
      final forwardLinearGradient = forwardGradient.gradient! as LinearGradient;
      expect(forwardLinearGradient.begin, Alignment.centerLeft);
      expect(forwardLinearGradient.end, Alignment.centerRight);
      expect(forwardLinearGradient.colors, [
        const Color(0x00767676),
        const Color(0x88767676),
      ]);
      expect(
        tester
            .getRect(
              find.byKey(const ValueKey('video-double-tap-feedback-gradient')),
            )
            .left,
        closeTo(rect.left + rect.width * 2 / 3, 1),
      );
      expect(
        tester
            .getSemantics(
              find.byKey(const ValueKey('video-double-tap-feedback-semantics')),
            )
            .label,
        '+${l10n.preloadOptionSeconds(15)}',
      );
      final forwardIconRect = tester.getRect(find.byIcon(Icons.fast_forward));
      final forwardSecondsRect = tester.getRect(
        find.text(l10n.preloadOptionSeconds(15)),
      );
      expect(forwardIconRect.center.dy, lessThan(forwardSecondsRect.center.dy));
      expect(
        (forwardIconRect.top + forwardSecondsRect.bottom) / 2,
        closeTo(rect.center.dy, 20),
      );

      final drag = await tester.startGesture(
        Offset(rect.center.dx, rect.top + rect.height * .45),
      );
      await drag.moveBy(Offset(rect.width * .1, 0));
      await drag.moveBy(Offset(rect.width * .1, 0));
      await tester.pump();
      expect(find.byIcon(Icons.fast_forward), findsNothing);
      expect(find.text(l10n.preloadOptionSeconds(15)), findsNothing);
      expect(find.textContaining(' / 03:00'), findsOneWidget);
      final previewCenter = tester.getCenter(find.textContaining(' / 03:00'));
      expect(previewCenter.dx, closeTo(rect.center.dx, 1));
      expect(previewCenter.dy, greaterThan(rect.top + rect.height * .3));
      expect(previewCenter.dy, lessThan(rect.top + rect.height * .37));
      await drag.cancel();
      await tester.pump();
      expect(find.text(l10n.preloadOptionSeconds(15)), findsNothing);

      await tester.pump(const Duration(milliseconds: 901));
      expect(find.byIcon(Icons.fast_forward), findsNothing);
      await doubleTapAt(.2);
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byIcon(Icons.fast_rewind), findsOneWidget);
      expect(find.text(l10n.preloadOptionSeconds(15)), findsOneWidget);
      expect(
        tester.getCenter(find.byIcon(Icons.fast_rewind)).dx,
        lessThan(rect.left + rect.width / 3),
      );
      final backwardGradientWidget = tester.widget<DecoratedBox>(
        find.byKey(const ValueKey('video-double-tap-feedback-gradient')),
      );
      final backwardGradient =
          backwardGradientWidget.decoration as BoxDecoration;
      final backwardLinearGradient =
          backwardGradient.gradient! as LinearGradient;
      expect(backwardLinearGradient.begin, Alignment.centerRight);
      expect(backwardLinearGradient.end, Alignment.centerLeft);
      expect(backwardLinearGradient.colors, [
        const Color(0x00767676),
        const Color(0x88767676),
      ]);
      expect(
        tester
            .getRect(
              find.byKey(const ValueKey('video-double-tap-feedback-gradient')),
            )
            .right,
        closeTo(rect.left + rect.width / 3, 1),
      );
      expect(
        tester
            .getSemantics(
              find.byKey(const ValueKey('video-double-tap-feedback-semantics')),
            )
            .label,
        '−${l10n.preloadOptionSeconds(15)}',
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.pump();
      expect(find.byIcon(Icons.fast_rewind), findsNothing);
      final volume = find.textContaining('${l10n.volume}:');
      expect(volume, findsOneWidget);
      final genericFeedbackCenter = tester.getCenter(volume);
      expect(genericFeedbackCenter.dx, closeTo(rect.center.dx, 1));
      expect(
        genericFeedbackCenter.dy,
        greaterThan(rect.top + rect.height * .3),
      );
      expect(genericFeedbackCenter.dy, lessThan(rect.top + rect.height * .37));

      final brightnessDrag = await tester.startGesture(
        Offset(rect.left + rect.width * .15, rect.top + rect.height * .45),
      );
      await brightnessDrag.moveBy(Offset(0, rect.height * .1));
      await brightnessDrag.moveBy(Offset(0, rect.height * .1));
      await tester.pump();
      final brightness = find.textContaining('${l10n.videoPlayerBrightness}:');
      expect(brightness, findsOneWidget);
      expect(tester.getCenter(brightness), genericFeedbackCenter);
      await brightnessDrag.up();
      await tester.pump(const Duration(milliseconds: 901));
      expect(brightness, findsNothing);
      semantics.dispose();
    },
  );

  for (final backwards in [false, true]) {
    _testPlayerWidget(
      'slider keeps the dragged position until playback confirms the seek (backwards=$backwards)',
      (tester) async {
        final session = _DelayedSeekPlaybackSession();
        await _pumpStandalonePlayer(tester, session);
        final oldPosition = Duration(seconds: backwards ? 150 : 20);
        session.emitSnapshot(position: oldPosition);
        await tester.pump();
        final sliderFinder = find.byKey(
          const ValueKey('video-position-slider'),
        );
        final rect = tester.getRect(sliderFinder);
        final gesture = await tester.startGesture(
          Offset(
            rect.left + rect.width * (backwards ? .75 : .25),
            rect.center.dy,
          ),
          kind: PointerDeviceKind.touch,
        );
        await gesture.moveTo(
          Offset(
            rect.left + rect.width * (backwards ? .25 : .75),
            rect.center.dy,
          ),
        );
        await tester.pump();
        final preview = tester.widget<Slider>(sliderFinder).value;
        expect(preview, backwards ? lessThan(50000) : greaterThan(100000));

        session.emitSnapshot(
          position: oldPosition + const Duration(seconds: 1),
        );
        await tester.pump();
        expect(tester.widget<Slider>(sliderFinder).value, preview);
        expect(session.seekCount, 0);

        await gesture.up();
        await tester.pump();
        expect(session.seekCount, 1);
        expect(tester.widget<Slider>(sliderFinder).value, preview);

        session.emitSnapshot(
          position: oldPosition + const Duration(seconds: 2),
        );
        await tester.pump();
        expect(tester.widget<Slider>(sliderFinder).value, preview);

        session.emitSnapshot(position: session.lastPosition);
        await tester.pump();
        session.emitSnapshot(
          position: session.lastPosition + const Duration(seconds: 1),
        );
        await tester.pump();
        expect(tester.widget<Slider>(sliderFinder).value, preview + 1000);
      },
    );
  }

  for (final backwards in [false, true]) {
    _testPlayerWidget(
      'short slider seek ignores old playback snapshots (backwards=$backwards)',
      (tester) async {
        final session = _DelayedSeekPlaybackSession();
        await _pumpStandalonePlayer(tester, session);
        session.emitSnapshot(position: const Duration(seconds: 20));
        await tester.pump();
        final sliderFinder = find.byKey(
          const ValueKey('video-position-slider'),
        );
        final targetMs = backwards ? 19200.0 : 20800.0;
        final slider = tester.widget<Slider>(sliderFinder);
        slider.onChanged!(targetMs);
        slider.onChangeEnd!(targetMs);
        await tester.pump();

        session.emitSnapshot(bufferPosition: const Duration(seconds: 50));
        await tester.pump();
        expect(tester.widget<Slider>(sliderFinder).value, targetMs);
        session.emitSnapshot(position: const Duration(milliseconds: 20100));
        await tester.pump();
        expect(tester.widget<Slider>(sliderFinder).value, targetMs);

        final confirmed = Duration(milliseconds: targetMs.toInt() + 20);
        session.emitSnapshot(position: confirmed);
        await tester.pump();
        expect(
          tester.widget<Slider>(sliderFinder).value,
          confirmed.inMilliseconds,
        );
        session.emitSnapshot(position: confirmed + const Duration(seconds: 1));
        await tester.pump();
        expect(
          tester.widget<Slider>(sliderFinder).value,
          confirmed.inMilliseconds + 1000,
        );
      },
    );
  }

  _testPlayerWidget(
    'source switch continues when the outgoing history write fails',
    (tester) async {
      final history = _FailOnceVideoHistoryDatabase();
      final library = await _testLibrary(historyDatabase: history);
      final session = _FakePlaybackSession();
      final platform = _TestVideoPlayerPlatform();
      Future<void> load(String videoId) => tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: S.supportedLocales,
          localizationsDelegates: S.localizationsDelegates,
          home: Scaffold(
            body: VideoPlaybackPanel(
              videoId: videoId,
              library: library,
              streams: _details().streams,
              savePositionOnSourceChange: true,
              sessionFactory: () => session,
              platform: platform,
            ),
          ),
        ),
      );

      await load('A');
      await tester.pumpAndSettle();
      const position = Duration(seconds: 42);
      session.emitSnapshot(position: position, playing: true);
      await load('B');
      await tester.pumpAndSettle();
      expect(session.loadStreamCount, 2);
      expect(library.hasHistory('A'), isFalse);
      final failedPlayedAt = history.failedEntry!.updatedAt;

      session.emitSnapshot(position: const Duration(seconds: 9), playing: true);
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      expect(library.positionFor('A'), position);
      expect(library.positionFor('B'), const Duration(seconds: 9));
      expect(
        history.entry(LocalHistoryType.video, 'A')?.updatedAt,
        failedPlayedAt,
      );
    },
  );

  _testPlayerWidget(
    'source switches keep playback times isolated from paused resume positions',
    (tester) async {
      final library = await _testLibrary();
      final previousBTime = DateTime(2026, 1, 1, 20, 15);
      await library.savePosition(
        'B',
        const Duration(seconds: 7),
        playedAt: previousBTime,
      );
      final session = _FakePlaybackSession();
      final platform = _TestVideoPlayerPlatform();
      Future<void> load(String videoId) => tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: S.supportedLocales,
          localizationsDelegates: S.localizationsDelegates,
          home: Scaffold(
            body: VideoPlaybackPanel(
              videoId: videoId,
              library: library,
              streams: _details().streams,
              savePositionOnSourceChange: true,
              sessionFactory: () => session,
              platform: platform,
            ),
          ),
        ),
      );

      await load('A');
      await tester.pumpAndSettle();
      session.emitSnapshot(
        position: const Duration(seconds: 42),
        playing: true,
      );
      await load('B');
      await tester.pumpAndSettle();
      final playedAtA = library.historyEntries
          .singleWhere((entry) => entry.id == 'A')
          .updatedAt;
      final slider = tester.widget<Slider>(
        find.byKey(const ValueKey('video-position-slider')),
      );
      slider.onChanged!(19000);
      slider.onChangeEnd!(19000);
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      await load('C');
      await tester.pumpAndSettle();

      expect(library.positionFor('A'), const Duration(seconds: 42));
      expect(library.positionFor('B'), const Duration(seconds: 19));
      expect(
        library.historyEntries
            .singleWhere((entry) => entry.id == 'B')
            .updatedAt,
        previousBTime,
      );
      expect(
        library.historyEntries
            .singleWhere((entry) => entry.id == 'A')
            .updatedAt,
        playedAtA,
      );
      expect(library.hasHistory('C'), isFalse);
    },
  );

  _testPlayerWidget(
    'source switches save pending seeks for their video across rapid changes',
    (tester) async {
      const initialA = Duration(seconds: 4);
      const initialB = Duration(seconds: 7);
      const initialC = Duration(seconds: 13);
      const seekA = Duration(seconds: 25);
      const seekB = Duration(seconds: 31);
      const seekAWhileReloading = Duration(seconds: 41);
      final historyDatabase = FakeLocalHistoryDatabase();
      final library = await _testLibrary(historyDatabase: historyDatabase);
      await library.savePosition('A', initialA);
      await library.savePosition('B', initialB);
      await library.savePosition('C', initialC);
      final session = _DelayedSeekPlaybackSession();
      final platform = _TestVideoPlayerPlatform();

      Future<void> pumpSource(
        String videoId, {
        String? title,
        List<VideoStream>? streams,
        bool settle = true,
      }) async {
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en'),
            supportedLocales: S.supportedLocales,
            localizationsDelegates: S.localizationsDelegates,
            theme: ThemeData(useMaterial3: true),
            home: Scaffold(
              body: VideoPlaybackPanel(
                key: const ValueKey('source-switch-player'),
                videoId: videoId,
                library: library,
                historyDetails: {
                  'title': title ?? 'Video $videoId',
                  'cover': 'https://covers.example/$videoId.jpg',
                },
                streams: streams ?? _details().streams,
                initialPosition: videoId == 'A' ? initialA : Duration.zero,
                savePositionOnSourceChange: true,
                sessionFactory: () => session,
                platform: platform,
              ),
            ),
          ),
        );
        if (settle) {
          await tester.pumpAndSettle();
        } else {
          await tester.pump();
        }
      }

      await pumpSource('A');
      session.emitSnapshot(
        position: const Duration(seconds: 20),
        duration: const Duration(minutes: 1, seconds: 1),
      );
      await tester.pump();
      final sliderFinder = find.byKey(const ValueKey('video-position-slider'));
      var slider = tester.widget<Slider>(sliderFinder);
      slider.onChanged!(seekA.inMilliseconds.toDouble());
      slider.onChangeEnd!(seekA.inMilliseconds.toDouble());
      await tester.pump();
      expect(session.seekCount, 1);
      expect(session.snapshot.value.position, const Duration(seconds: 20));

      await pumpSource('B');
      expect(library.positionFor('A'), seekA);
      expect(
        historyDatabase
            .entry(LocalHistoryType.video, 'A')
            ?.details['durationMs'],
        61000,
      );
      expect(session.requestedPositions.last, initialB);
      slider = tester.widget<Slider>(sliderFinder);
      slider.onChanged!(seekB.inMilliseconds.toDouble());
      slider.onChangeEnd!(seekB.inMilliseconds.toDouble());
      await tester.pump();
      expect(session.seekCount, 2);
      expect(session.snapshot.value.position, initialB);

      await pumpSource('A');
      expect(library.positionFor('B'), seekB);
      expect(session.requestedPositions.last, seekA);

      final reloadGate = Completer<void>();
      session.nextLoadCompleter = reloadGate;
      await pumpSource(
        'A',
        streams: [
          ..._details().streams,
          const VideoStream(
            label: '1080p',
            url: 'https://cdn.example/video-1080.m3u8',
          ),
        ],
        settle: false,
      );
      expect(session.loadStreamCount, 4);
      session.emitSnapshot(position: seekA);
      await tester.pump();
      slider = tester.widget<Slider>(sliderFinder);
      slider.onChanged!(seekAWhileReloading.inMilliseconds.toDouble());
      slider.onChangeEnd!(seekAWhileReloading.inMilliseconds.toDouble());
      await tester.pump();
      expect(session.seekCount, 3);
      expect(session.snapshot.value.position, seekA);

      await pumpSource('B', settle: false);
      await pumpSource('B', title: 'Updated video B', settle: false);
      await tester.pump(const Duration(seconds: 5));
      expect(
        historyDatabase.entry(LocalHistoryType.video, 'A')?.details['title'],
        'Video A',
      );
      await pumpSource('C', settle: false);
      reloadGate.complete();
      await tester.pumpAndSettle();

      expect(session.loadStreamCount, 5);
      expect(library.positionFor('A'), seekAWhileReloading);
      expect(library.positionFor('B'), seekB);
      expect(session.requestedPositions.last, initialC);
      expect(
        historyDatabase.entry(LocalHistoryType.video, 'A')?.details['title'],
        'Video A',
      );
      expect(
        historyDatabase.entry(LocalHistoryType.video, 'B')?.details['title'],
        'Video B',
      );
    },
  );

  _testPlayerWidget('switching streams cancels stale media preparation', (
    tester,
  ) async {
    final library = await _testLibrary();
    final session = _FakePlaybackSession();
    final platform = _TestVideoPlayerPlatform();
    final firstPreparation = Completer<VideoStream>();
    RemoteAssetCancellation? firstCancellation;
    var prepareCalls = 0;

    Future<VideoStream> prepare(
      VideoStream stream,
      RemoteAssetCancellation cancellation,
    ) {
      prepareCalls++;
      if (prepareCalls == 1) {
        firstCancellation = cancellation;
        return firstPreparation.future;
      }
      return Future.value(stream);
    }

    Widget panel(List<VideoStream> streams) => MaterialApp(
      locale: const Locale('en'),
      supportedLocales: S.supportedLocales,
      localizationsDelegates: S.localizationsDelegates,
      home: Scaffold(
        body: VideoPlaybackPanel(
          key: const ValueKey('stale-preparation-player'),
          videoId: 'stale-preparation',
          library: library,
          streams: streams,
          autoPlayOnStart: true,
          sessionFactory: () => session,
          platform: platform,
          prepareStream: prepare,
        ),
      ),
    );

    await tester.pumpWidget(
      panel(const [VideoStream(label: 'A', url: 'https://cdn.example/a.m3u8')]),
    );
    for (var frame = 0; frame < 10 && prepareCalls == 0; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(prepareCalls, 1);
    expect(firstCancellation!.isCancelled, isFalse);

    await tester.pumpWidget(
      panel(const [VideoStream(label: 'B', url: 'https://cdn.example/b.m3u8')]),
    );
    await tester.pump();
    expect(firstCancellation!.isCancelled, isTrue);

    firstPreparation.complete(
      const VideoStream(label: 'A', url: 'https://cdn.example/a.m3u8'),
    );
    await tester.pumpAndSettle();

    expect(prepareCalls, 2);
    expect(session.loadStreamCount, 1);
    expect(session.lastStreamUrl, 'https://cdn.example/b.m3u8');
    expect(session.playCount, 1);
  });

  _testPlayerWidget(
    'automatic playback does not wait for picture-in-picture preparation',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final library = await _testLibrary();
      await (await SharedPreferences.getInstance()).setBool(
        'video_player_v1_auto_pip',
        true,
      );
      final session = _FakeAdvancedPlaybackSession();
      final platform = _GatedAutoPiPPlatform();

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: S.supportedLocales,
          localizationsDelegates: S.localizationsDelegates,
          home: Scaffold(
            body: VideoPlaybackPanel(
              videoId: 'auto-pip',
              library: library,
              streams: _details().streams,
              autoPlayOnStart: true,
              sessionFactory: () => session,
              platform: platform,
            ),
          ),
        ),
      );
      for (var frame = 0; frame < 20 && session.playCount == 0; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      expect(session.playCount, 1);
      expect(platform.autoPipCalls, greaterThanOrEqualTo(1));
      expect(platform.lastEnabled, isTrue);
      expect(platform.autoPictureInPictureEnabled, isFalse);

      platform.autoPipGate.complete();
      await tester.pumpAndSettle();
      expect(platform.autoPictureInPictureEnabled, isTrue);
    },
  );

  _testPlayerWidget(
    'quality switch keeps the pending seek target before snapshot feedback',
    (tester) async {
      final seekGate = Completer<void>();
      final session = _DelayedSeekPlaybackSession()
        ..nextSeekCompleter = seekGate;
      await _pumpStandalonePlayer(
        tester,
        session,
        initialPosition: const Duration(seconds: 20),
      );
      final slider = tester.widget<Slider>(
        find.byKey(const ValueKey('video-position-slider')),
      );
      slider.onChanged!(120000);
      slider.onChangeEnd!(120000);
      await tester.pump();
      expect(session.snapshot.value.position, const Duration(seconds: 20));

      final l10n = await S.delegate.load(const Locale('en'));
      await _chooseSetting(tester, '${l10n.videoQuality}: 720p');

      expect(session.requestedPositions.last, const Duration(seconds: 120));
      seekGate.complete();
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  _testPlayerWidget(
    'parallel pause save keeps the pending outgoing seek position',
    (tester) async {
      const initialA = Duration(seconds: 4);
      const initialB = Duration(seconds: 7);
      const oldSnapshot = Duration(seconds: 20);
      const target = Duration(seconds: 25);
      final library = await _testLibrary();
      await library.savePosition('A', initialA);
      await library.savePosition('B', initialB);
      final session = _PauseGatedPlaybackSession();
      final platform = _TestVideoPlayerPlatform();
      var videoId = 'A';
      late StateSetter updateVideo;

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: S.supportedLocales,
          localizationsDelegates: S.localizationsDelegates,
          theme: ThemeData(useMaterial3: true),
          home: StatefulBuilder(
            builder: (context, setState) {
              updateVideo = setState;
              return Scaffold(
                body: VideoPlaybackPanel(
                  videoId: videoId,
                  library: library,
                  streams: _details().streams,
                  initialPosition: videoId == 'A' ? initialA : Duration.zero,
                  savePositionOnSourceChange: true,
                  sessionFactory: () => session,
                  platform: platform,
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      session.emitSnapshot(position: oldSnapshot);
      await tester.pump();
      final sliderFinder = find.byKey(const ValueKey('video-position-slider'));
      final slider = tester.widget<Slider>(sliderFinder);
      slider.onChanged!(target.inMilliseconds.toDouble());
      slider.onChangeEnd!(target.inMilliseconds.toDouble());
      await tester.pump();
      expect(session.seekCount, 1);
      expect(session.snapshot.value.position, oldSnapshot);

      final sourcePauseGate = Completer<void>();
      session.nextPauseCompleter = sourcePauseGate;
      var lifecyclePaused = false;
      try {
        updateVideo(() => videoId = 'B');
        await tester.pump();
        expect(session.nextPauseCompleter, isNull);

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        lifecyclePaused = true;
        for (
          var frame = 0;
          library.positionFor('A') != target && frame < 10;
          frame++
        ) {
          await tester.pump();
        }
        expect(library.positionFor('A'), target);
      } finally {
        if (!sourcePauseGate.isCompleted) sourcePauseGate.complete();
        if (lifecyclePaused) {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          await tester.pump();
        }
      }

      await tester.pumpAndSettle();
      expect(session.requestedPositions.last, initialB);
    },
  );

  for (final input in ['keyboard', 'double tap', 'surface swipe']) {
    _testPlayerWidget('relative $input seek starts from the pending target', (
      tester,
    ) async {
      final session = _DelayedSeekPlaybackSession();
      await _pumpStandalonePlayer(tester, session);
      final surface = find.byKey(const ValueKey('video-gesture-surface'));
      final rect = tester.getRect(surface);
      await tester.tapAt(Offset(rect.center.dx, rect.top + 10));
      await tester.pump(const Duration(milliseconds: 400));
      session.emitSnapshot(position: const Duration(seconds: 20));
      await tester.pump();
      final sliderFinder = find.byKey(const ValueKey('video-position-slider'));
      final slider = tester.widget<Slider>(sliderFinder);
      slider.onChanged!(120000);
      slider.onChangeEnd!(120000);
      await tester.pump();

      for (var step = 1; step <= 2; step++) {
        switch (input) {
          case 'keyboard':
            await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
          case 'double tap':
            final point = Offset(rect.left + rect.width * .8, rect.top + 60);
            await tester.tapAt(point);
            await tester.pump(const Duration(milliseconds: 50));
            await tester.tapAt(point);
            await tester.pump(const Duration(milliseconds: 350));
          case 'surface swipe':
            await tester.dragFrom(
              Offset(rect.center.dx, rect.top + 60),
              Offset(rect.width * .1, 0),
            );
        }
        await tester.pump();
        final expected = Duration(
          seconds: 120 + step * (input == 'surface swipe' ? 9 : 10),
        );
        expect(session.lastPosition, expected);
        expect(session.seekCount, step + 1);
        expect(
          tester.widget<Slider>(sliderFinder).value,
          expected.inMilliseconds,
        );
        session.emitSnapshot(position: const Duration(seconds: 21));
        await tester.pump();
      }
    });
  }

  _testPlayerWidget('unconfirmed seek returns to playback after timeout', (
    tester,
  ) async {
    final session = _DelayedSeekPlaybackSession();
    await _pumpStandalonePlayer(tester, session);
    final sliderFinder = find.byKey(const ValueKey('video-position-slider'));
    final slider = tester.widget<Slider>(sliderFinder);
    slider.onChanged!(120000);
    slider.onChangeEnd!(120000);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.widget<Slider>(sliderFinder).value, 120000);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<Slider>(sliderFinder).value, 0);
    session.emitSnapshot(position: const Duration(seconds: 4));
    await tester.pump();
    expect(tester.widget<Slider>(sliderFinder).value, 4000);
  });

  _testPlayerWidget('new slider drag survives the previous seek timeout', (
    tester,
  ) async {
    final session = _DelayedSeekPlaybackSession();
    await _pumpStandalonePlayer(tester, session);
    final sliderFinder = find.byKey(const ValueKey('video-position-slider'));
    var slider = tester.widget<Slider>(sliderFinder);
    slider.onChanged!(120000);
    slider.onChangeEnd!(120000);
    await tester.pump(const Duration(seconds: 2));

    slider = tester.widget<Slider>(sliderFinder);
    slider.onChanged!(60000);
    await tester.pump(const Duration(seconds: 2));
    session.emitSnapshot(position: const Duration(seconds: 120));
    await tester.pump();
    expect(tester.widget<Slider>(sliderFinder).value, 60000);
    expect(session.seekCount, 1);

    tester.widget<Slider>(sliderFinder).onChangeEnd!(60000);
    await tester.pump();
    expect(session.seekCount, 2);
    expect(tester.widget<Slider>(sliderFinder).value, 60000);
    session.emitSnapshot(position: const Duration(seconds: 60));
    await tester.pump();
    session.emitSnapshot(position: const Duration(seconds: 61));
    await tester.pump();
    expect(tester.widget<Slider>(sliderFinder).value, 61000);
  });

  _testPlayerWidget(
    'failed seek can retry without retaining the target position',
    (tester) async {
      final seek = Completer<void>();
      final session = _DelayedSeekPlaybackSession()..nextSeekCompleter = seek;
      await _pumpStandalonePlayer(tester, session);
      final sliderFinder = find.byKey(const ValueKey('video-position-slider'));
      final slider = tester.widget<Slider>(sliderFinder);
      slider.onChanged!(120000);
      slider.onChangeEnd!(120000);
      await tester.pump();
      seek.completeError(StateError('Fixture seek error'));
      await tester.pumpAndSettle();
      final l10n = await S.delegate.load(const Locale('en'));
      expect(find.text(l10n.videoPlaybackFailed), findsOneWidget);
      await tester.tap(find.byTooltip(l10n.retry));
      await tester.pumpAndSettle();
      expect(tester.widget<Slider>(sliderFinder).value, 0);
    },
  );

  _testPlayerWidget(
    'unconfirmed slider seek survives taps and fullscreen changes',
    (tester) async {
      final session = _DelayedSeekPlaybackSession();
      await _pumpStandalonePlayer(tester, session);
      final sliderFinder = find.byKey(const ValueKey('video-position-slider'));
      final slider = tester.widget<Slider>(sliderFinder);
      slider.onChanged!(120000);
      slider.onChangeEnd!(120000);
      await tester.pump();

      await _tapGestureSurface(
        tester,
        find.byKey(const ValueKey('video-gesture-surface')),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.widget<Slider>(sliderFinder).value, 120000);
      await _tapGestureSurface(
        tester,
        find.byKey(const ValueKey('video-gesture-surface')),
      );
      await tester.pump(const Duration(milliseconds: 400));

      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoFullscreen));
      await tester.pumpAndSettle();
      expect(tester.widget<Slider>(sliderFinder).value, 120000);
      await tester.tap(find.byTooltip(l10n.videoFullscreen));
      await tester.pumpAndSettle();
      expect(tester.widget<Slider>(sliderFinder).value, 120000);

      session.emitSnapshot(position: const Duration(seconds: 120));
      await tester.pump();
      session.emitSnapshot(position: const Duration(seconds: 121));
      await tester.pump();
      expect(tester.widget<Slider>(sliderFinder).value, 121000);
      expect(session.surfaceMountCount, 1);
      expect(session.seekCount, 1);
    },
  );

  _testPlayerWidget(
    'surface and slider seek once on release and clamp to duration',
    (tester) async {
      final session = _FakePlaybackSession();
      await _pumpStandalonePlayer(tester, session);
      final surface = find.byKey(const ValueKey('video-gesture-surface'));
      final rect = tester.getRect(surface);

      await tester.dragFrom(
        Offset(rect.left + rect.width * .1, rect.top + 60),
        Offset(rect.width * .1, 0),
      );
      await tester.pump();
      expect(session.seekCount, 1);
      expect(session.lastPosition, const Duration(seconds: 9));

      await tester.dragFrom(
        Offset(rect.left + rect.width * .7, rect.top + 60),
        Offset(rect.width * .1, 0),
      );
      await tester.pump();
      expect(session.seekCount, 2);
      expect(session.lastPosition, const Duration(seconds: 18));

      await tester.dragFrom(
        Offset(rect.left + rect.width * .5, rect.top + 60),
        Offset(rect.width * 2, 0),
      );
      await tester.pump();
      expect(session.seekCount, 3);
      expect(session.lastPosition, const Duration(minutes: 3));

      final cancelled = await tester.startGesture(
        Offset(rect.left + rect.width * .4, rect.top + 60),
        kind: PointerDeviceKind.touch,
      );
      await cancelled.moveTo(
        Offset(rect.left + rect.width * .6, rect.top + 60),
      );
      await cancelled.cancel();
      await tester.pump();
      expect(session.seekCount, 3);

      final sliderFinder = find.byKey(const ValueKey('video-position-slider'));
      final sliderRect = tester.getRect(sliderFinder);
      final cancelledSlider = await tester.startGesture(
        Offset(sliderRect.left + sliderRect.width * .25, sliderRect.center.dy),
        kind: PointerDeviceKind.touch,
      );
      await cancelledSlider.moveTo(
        Offset(sliderRect.left + sliderRect.width * .75, sliderRect.center.dy),
      );
      await tester.pump();
      await cancelledSlider.cancel();
      await tester.pump();
      expect(session.seekCount, 3);
      expect(session.lastPosition, const Duration(minutes: 3));

      var slider = tester.widget<Slider>(sliderFinder);
      slider.onChanged!(123000);
      await tester.pump();
      expect(session.seekCount, 3);
      expect(
        tester
            .widget<Slider>(find.byKey(const ValueKey('video-position-slider')))
            .value,
        123000,
      );

      slider = tester.widget<Slider>(
        find.byKey(const ValueKey('video-position-slider')),
      );
      slider.onChangeEnd!(123000);
      await tester.pump();
      expect(session.seekCount, 4);
      expect(session.lastPosition, const Duration(seconds: 123));
      await tester.pump(const Duration(milliseconds: 400));
    },
  );

  for (final view in [
    (fullscreen: false, width: 400.0, height: 800.0),
    (fullscreen: false, width: 400.0, height: 225.0),
    (fullscreen: true, width: 1000.0, height: 600.0),
  ]) {
    _testPlayerWidget('long-press speed feedback matches seek feedback '
        '(fullscreen=${view.fullscreen}, size=${view.width}×${view.height})', (
      tester,
    ) async {
      final session = _FakePlaybackSession();
      await _pumpStandalonePlayer(
        tester,
        session,
        width: view.width,
        height: view.height,
      );
      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoPlay));
      await tester.pumpAndSettle();
      if (view.fullscreen) {
        await tester.tap(
          find.byKey(const ValueKey('video-fullscreen-control')),
        );
        await tester.pumpAndSettle();
      }

      final surface = find.byKey(const ValueKey('video-gesture-surface'));
      final surfaceRect = tester.getRect(surface);
      await tester.tapAt(Offset(surfaceRect.center.dx, surfaceRect.top + 10));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();

      Finder background(Finder label) =>
          find.ancestor(of: label, matching: find.byType(DecoratedBox)).first;
      final seekLabel = find.text('-10s');
      final seekRect = tester.getRect(background(seekLabel));
      final seekTextHeight = tester.getSize(seekLabel).height;
      final seekFontSize =
          tester.widget<Text>(seekLabel).style?.fontSize ??
          DefaultTextStyle.of(tester.element(seekLabel)).style.fontSize;

      final longPress = await tester.startGesture(
        Offset(
          surfaceRect.center.dx,
          surfaceRect.top + surfaceRect.height * .25,
        ),
        kind: PointerDeviceKind.touch,
      );
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 120));
      final speedLabel = find.text(l10n.videoPlayerLongPressSpeed);
      final speedRect = tester.getRect(background(speedLabel));
      final speedTextHeight = tester.getSize(speedLabel).height;
      final speedFontSize =
          tester.widget<Text>(speedLabel).style?.fontSize ??
          DefaultTextStyle.of(tester.element(speedLabel)).style.fontSize;
      expect(
        (speedRect.top - surfaceRect.top) /
            (surfaceRect.height - speedRect.height),
        closeTo(
          (seekRect.top - surfaceRect.top) /
              (surfaceRect.height - seekRect.height),
          0.001,
        ),
      );
      expect(
        speedRect.height - speedTextHeight,
        closeTo(seekRect.height - seekTextHeight, 0.1),
      );
      expect(speedFontSize, seekFontSize);
      if (view.fullscreen || view.width > view.height) {
        expect(
          speedRect.top,
          greaterThan(tester.getBottomLeft(find.text('Fixture video')).dy),
        );
      }
      await longPress.up();
      await tester.pump();
      expect(find.text(l10n.videoPlayerLongPressSpeed), findsNothing);
    });
  }

  _testPlayerWidget(
    'long press restores the selected rate after cancel and background',
    (tester) async {
      final session = _FakePlaybackSession();
      await _pumpStandalonePlayer(tester, session);
      final l10n = await S.delegate.load(const Locale('en'));

      final surface = find.byKey(const ValueKey('video-gesture-surface'));
      final surfaceRect = tester.getRect(surface);
      final center = Offset(
        surfaceRect.center.dx,
        surfaceRect.top + surfaceRect.height * .25,
      );
      final paused = await tester.startGesture(
        center,
        kind: PointerDeviceKind.touch,
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text(l10n.videoPlayerLongPressSpeed), findsNothing);
      expect(session.lastRate, 1);
      await paused.cancel();
      await tester.pump();

      await tester.tap(find.byTooltip(l10n.videoPlay));
      await tester.pumpAndSettle();
      await _chooseSetting(tester, '${l10n.playbackSpeed}: 1.5×');
      expect(session.lastRate, 1.5);

      final delayedRate = Completer<void>();
      session.nextRateCompleter = delayedRate;
      final cancelled = await tester.startGesture(
        center,
        kind: PointerDeviceKind.touch,
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(session.rateChanges, [1.5]);
      expect(find.text(l10n.videoPlayerLongPressSpeed), findsOneWidget);
      expect(find.text('3.0×'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(l10n.videoPlayerLongPressSpeed), findsOneWidget);
      expect(find.text('3.0×'), findsOneWidget);
      await cancelled.cancel();
      await tester.pump();
      expect(find.text(l10n.videoPlayerLongPressSpeed), findsNothing);
      delayedRate.complete();
      await tester.pumpAndSettle();
      expect(session.rateChanges, [1.5, 3, 1.5]);
      expect(session.lastRate, 1.5);

      final backgrounded = await tester.startGesture(
        center,
        kind: PointerDeviceKind.touch,
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(session.lastRate, 3);
      expect(find.text(l10n.videoPlayerLongPressSpeed), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();
      expect(session.lastRate, 1.5);
      expect(find.text(l10n.videoPlayerLongPressSpeed), findsNothing);
      await backgrounded.cancel();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      await tester.tap(find.byTooltip(l10n.videoPlay));
      await tester.pumpAndSettle();
      final fullscreenDuringLongPress = await tester.startGesture(
        center,
        kind: PointerDeviceKind.touch,
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(session.lastRate, 3);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.pumpAndSettle();
      final videoSurface = find.byKey(const ValueKey('fake-video-surface'));
      expect(Navigator.of(tester.element(videoSurface)).canPop(), isFalse);

      await fullscreenDuringLongPress.up();
      await tester.pumpAndSettle();
      expect(session.lastRate, 1.5);
      expect(session.snapshot.value.playing, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(Navigator.of(tester.element(videoSurface)).canPop(), isFalse);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text(l10n.videoPlayerLongPressSpeed), findsOneWidget);
      expect(find.text('3.0×'), findsOneWidget);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(session.lastRate, 2);
      expect(find.text('2.0×'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(l10n.videoPlayerLongPressSpeed), findsOneWidget);
      expect(find.text('2.0×'), findsOneWidget);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.text(l10n.videoPlayerLongPressSpeed), findsNothing);
      expect(session.lastRate, 1.5);

      await _openSettings(tester);
      final playerSettings = find.text(l10n.videoPlayerSettings);
      await _ensureMoreMenuItemVisible(tester, playerSettings);
      await tester.tap(playerSettings);
      await tester.pumpAndSettle();
      final dynamicSpeed = find.text(l10n.videoPlayerDynamicLongPressSpeed);
      await tester.scrollUntilVisible(
        dynamicSpeed,
        240,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(
        find.ancestor(of: dynamicSpeed, matching: find.byType(SwitchListTile)),
      );
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await _chooseSetting(tester, '${l10n.playbackSpeed}: 1.75×');
      expect(session.lastRate, 1.75);

      final dynamicRateGesture = await tester.startGesture(
        center,
        kind: PointerDeviceKind.touch,
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('3.5×'), findsOneWidget);
      await dynamicRateGesture.up();
      await tester.pumpAndSettle();
      expect(find.text(l10n.videoPlayerLongPressSpeed), findsNothing);
      expect(session.lastRate, 1.75);
    },
  );

  _testPlayerWidget(
    'removing the player during long press restores the selected rate',
    (tester) async {
      final session = _FakePlaybackSession();
      await _pumpStandalonePlayer(tester, session);
      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoPlay));
      await tester.pumpAndSettle();

      final surface = find.byKey(const ValueKey('video-gesture-surface'));
      final rect = tester.getRect(surface);
      final gesture = await tester.startGesture(
        Offset(rect.center.dx, rect.center.dy),
        kind: PointerDeviceKind.touch,
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(session.lastRate, 3);
      expect(find.text(l10n.videoPlayerLongPressSpeed), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await session.disposed.future.timeout(const Duration(seconds: 5));
      await tester.pump();
      expect(session.lastRate, 1);
      expect(tester.takeException(), isNull);
      await gesture.cancel();
    },
  );

  for (final viewCase in [
    (fullscreen: false, bottomInset: 0.0),
    (fullscreen: true, bottomInset: 24.0),
    (fullscreen: true, bottomInset: 34.0),
  ]) {
    _testPlayerWidget(
      'two-finger pinch zoom can be restored to the original view '
      '(fullscreen=${viewCase.fullscreen}, bottomInset=${viewCase.bottomInset})',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        tester.view.padding = FakeViewPadding(bottom: viewCase.bottomInset);
        addTearDown(tester.view.resetPadding);
        final session = _FakePlaybackSession();
        await _pumpStandalonePlayer(
          tester,
          session,
          width: viewCase.fullscreen ? 1000 : 400,
          height: viewCase.fullscreen ? 600 : 800,
        );
        if (viewCase.fullscreen) {
          await tester.tap(
            find.byKey(const ValueKey('video-fullscreen-control')),
          );
          await tester.pumpAndSettle();
        }
        final videoSurface = find.byKey(const ValueKey('fake-video-surface'));
        final rect = tester.getRect(videoSurface);
        final first = await tester.startGesture(
          Offset(rect.left + rect.width * .35, rect.center.dy),
          pointer: 41,
          kind: PointerDeviceKind.touch,
        );
        final second = await tester.startGesture(
          Offset(rect.left + rect.width * .65, rect.center.dy),
          pointer: 42,
          kind: PointerDeviceKind.touch,
        );
        await first.moveBy(Offset(-rect.width * .15, 0));
        await second.moveBy(Offset(rect.width * .15, 0));
        await tester.pump();
        expect(
          tester
              .widget<Transform>(
                find.byKey(const ValueKey('video-surface-transform')),
              )
              .transform
              .getMaxScaleOnAxis(),
          greaterThan(1),
        );

        await first.up();
        await second.up();
        await tester.pump();
        final positionBeforeRestore = session.lastPosition;
        await tester.tap(find.byKey(const ValueKey('video-restore-screen')));
        await tester.pump();
        expect(
          tester
              .widget<Transform>(
                find.byKey(const ValueKey('video-surface-transform')),
              )
              .transform
              .getMaxScaleOnAxis(),
          1,
        );
        expect(session.lastPosition, positionBeforeRestore);
        expect(tester.takeException(), isNull);
      },
    );
  }

  _testPlayerWidget('pinch pan clamps to the inline viewport bounds', (
    tester,
  ) async {
    final session = _FakePlaybackSession();
    await _pumpStandalonePlayer(
      tester,
      session,
      width: 560,
      height: 350,
      bounded: true,
      playerSize: const Size(224, 126),
    );
    final surface = find.byKey(const ValueKey('video-gesture-surface'));
    final rect = tester.getRect(surface);
    final first = await tester.startGesture(
      Offset(rect.left + rect.width * .25, rect.center.dy),
      pointer: 51,
      kind: PointerDeviceKind.touch,
    );
    final second = await tester.startGesture(
      Offset(rect.left + rect.width * .75, rect.center.dy),
      pointer: 52,
      kind: PointerDeviceKind.touch,
    );
    await first.moveBy(Offset(-rect.width * .25, 0));
    await second.moveBy(Offset(rect.width * .25, 0));
    await tester.pump();
    await first.moveBy(const Offset(300, 0));
    await second.moveBy(const Offset(300, 0));
    await tester.pump();

    final translatedSurface = find.byWidgetPredicate(
      (widget) =>
          widget is Transform &&
          widget.transform.getTranslation().x.abs() > 0.1,
    );
    expect(translatedSurface, findsOneWidget);
    final offset = tester
        .widget<Transform>(translatedSurface)
        .transform
        .getTranslation()
        .x;
    expect(offset.abs(), closeTo(112, .1));
    expect(tester.takeException(), isNull);
  });

  _testPlayerWidget(
    'focused keyboard controls seek and preserve one fullscreen surface',
    (tester) async {
      final session = _FakePlaybackSession();
      await _pumpStandalonePlayer(tester, session, width: 320);
      expect(tester.takeException(), isNull);

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      expect(session.playCount, 0);

      final surface = find.byKey(const ValueKey('video-gesture-surface'));
      final videoSurface = find.byKey(const ValueKey('fake-video-surface'));
      final surfaceRect = tester.getRect(surface);
      expect(Navigator.of(tester.element(videoSurface)).canPop(), isFalse);
      await tester.tapAt(Offset(surfaceRect.center.dx, surfaceRect.top + 10));
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(session.playCount, 1);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(session.seekCount, 1);
      expect(session.lastPosition, const Duration(seconds: 10));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      expect(session.lastVolume, 90);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      expect(session.lastVolume, 100);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 199));
      expect(session.lastRate, 1);
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();
      expect(session.lastRate, 3);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(session.lastRate, 1);
      expect(session.seekCount, 1);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(session.lastRate, 2);

      final keyFHandled = await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.pumpAndSettle();
      expect(keyFHandled, isTrue);
      expect(
        find.byKey(const ValueKey('video-fullscreen-placeholder')),
        findsNothing,
      );
      expect(videoSurface, findsOneWidget);
      expect(Navigator.of(tester.element(videoSurface)).canPop(), isFalse);
      expect(tester.takeException(), isNull);
      final playerFocus = tester
          .widget<Focus>(find.byKey(const ValueKey('video-player-focus')))
          .focusNode!;
      expect(playerFocus.hasFocus, isTrue);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        tester
            .widget<AnimatedOpacity>(
              find.byKey(const ValueKey('video-controls')),
            )
            .opacity,
        0,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('video-fullscreen-placeholder')),
        findsNothing,
      );
      expect(videoSurface, findsOneWidget);
      expect(Navigator.of(tester.element(videoSurface)).canPop(), isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  _testPlayerWidget(
    'fullscreen control uses native fullscreen on primary and app fullscreen on secondary tap',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      SharedPreferences.setMockInitialValues({});
      final session = _FakePlaybackSession();
      final platform = _FakeDesktopPiPPlatform(initiallyInPip: false);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: S.supportedLocales,
          localizationsDelegates: S.localizationsDelegates,
          home: Scaffold(
            body: VideoPlaybackPanel(
              videoId: 'dvd-1',
              library: await _testLibrary(),
              streams: _details().streams,
              sessionFactory: () => session,
              platform: platform,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final fullscreenControl = find.byKey(
        const ValueKey('video-fullscreen-control'),
      );
      await tester.tap(fullscreenControl);
      await tester.pumpAndSettle();
      expect(platform.nativeFullscreenChanges, [true]);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(platform.nativeFullscreenChanges, [true, false]);

      await tester.tapAt(
        tester.getCenter(fullscreenControl),
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      expect(platform.nativeFullscreenChanges, [true, false]);
      expect(Navigator.of(tester.element(fullscreenControl)).canPop(), isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(platform.nativeFullscreenChanges, [true, false]);
      expect(tester.takeException(), isNull);
    },
  );

  _testPlayerWidget(
    'repeated fullscreen entry waits for one native transition',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      final session = _FakePlaybackSession();
      final transition = Completer<void>();
      final platform = _FakeDesktopPiPPlatform(initiallyInPip: false)
        ..nextFullscreenCompleter = transition;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: S.supportedLocales,
          localizationsDelegates: S.localizationsDelegates,
          home: Scaffold(
            body: VideoPlaybackPanel(
              videoId: 'dvd-1',
              library: await _testLibrary(),
              streams: _details().streams,
              sessionFactory: () => session,
              platform: platform,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final control = find.byKey(const ValueKey('video-fullscreen-control'));
      await tester.tap(control);
      await tester.pump();
      await tester.tap(control);
      await tester.pump();
      transition.complete();
      await tester.pumpAndSettle();

      expect(platform.nativeFullscreenChanges, [true]);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      final surface = find.byKey(const ValueKey('fake-video-surface'));
      expect(surface, findsOneWidget);
      expect(Navigator.of(tester.element(surface)).canPop(), isFalse);
      expect(platform.nativeFullscreenChanges, [true, false]);
      expect(tester.takeException(), isNull);
    },
  );

  _testPlayerWidget(
    'fit modes preserve the source ratio until a ratio is forced',
    (tester) async {
      final session = _FakeAdvancedPlaybackSession(sourceAspectRatio: 4 / 3);
      await _pumpStandalonePlayer(tester, session, width: 600);
      final s = await S.delegate.load(const Locale('en'));
      final surface = find.byKey(const ValueKey('fake-video-surface'));
      final viewport = find.byKey(const ValueKey('video-playback-layout'));
      Rect surfaceBounds() => Rect.fromPoints(
        tester.getTopLeft(surface),
        tester.getBottomRight(surface),
      );

      expect(
        surfaceBounds().width / surfaceBounds().height,
        closeTo(4 / 3, .001),
      );
      expect(surfaceBounds().width, lessThan(tester.getSize(viewport).width));
      for (final (label, ratio) in [
        (s.videoPlayerFitCover, 4 / 3),
        (s.videoPlayerFitWidth, 4 / 3),
        (s.videoPlayerFitHeight, 4 / 3),
        (s.videoPlayerFitFourThree, 4 / 3),
        (s.videoPlayerFitSixteenNine, 16 / 9),
        (s.videoPlayerFitContain, 4 / 3),
      ]) {
        await tester.tap(find.byTooltip(s.videoPlayerAspectRatio));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        final bounds = surfaceBounds();
        expect(
          bounds.width / bounds.height,
          closeTo(ratio, .001),
          reason: label,
        );
        if (label == s.videoPlayerFitCover) {
          expect(bounds.height, greaterThan(tester.getSize(viewport).height));
        }
      }
    },
  );

  _testPlayerWidget(
    'fullscreen volume control updates while playback is paused',
    (tester) async {
      final client = _TestMissavClient(_details());
      final library = await _testLibrary(volume: 37);
      final downloads = _TestVideoDownloads(client: client, library: library);
      final session = _FakePlaybackSession();

      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _testVideoDetailsScreen(
            video: _video(),
            sessionFactory: () => session,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(session.playCount, 0);

      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoFullscreen));
      await tester.pumpAndSettle();
      await _openSettings(tester);
      final volumeSlider = tester.widget<Slider>(
        find.byKey(const ValueKey('video-volume-slider')),
      );
      volumeSlider.onChanged!(68);
      volumeSlider.onChangeEnd!(68);
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<Slider>(find.byKey(const ValueKey('video-volume-slider')))
            .value,
        68,
      );
      expect(session.lastVolume, 68);
      expect(library.volume, 68);
      expect(session.playCount, 0);
    },
  );

  _testPlayerWidget(
    'fullscreen quality loading and errors remain visible paused',
    (tester) async {
      final client = _TestMissavClient(_details());
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);
      final session = _FakePlaybackSession();
      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _testVideoDetailsScreen(
            video: _video(),
            sessionFactory: () => session,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoFullscreen));
      await tester.pumpAndSettle();

      final loading = Completer<void>();
      session.nextLoadCompleter = loading;
      await _chooseSetting(tester, '${l10n.videoQuality}: 720p');
      expect(session.loadStreamCount, 2);
      expect(session.lastStreamUrl, 'https://cdn.example/video-720.m3u8');
      await tester.pump();
      expect(
        find.byKey(const ValueKey('video-playback-loading')),
        findsOneWidget,
      );
      loading.complete();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('video-playback-loading')),
        findsNothing,
      );

      session.nextLoadError = StateError('Fixture stream error');
      await _chooseSetting(tester, '${l10n.videoQuality}: Auto');
      expect(find.text(l10n.videoPlaybackFailed), findsOneWidget);
      expect(
        find.byKey(const ValueKey('video-playback-loading')),
        findsNothing,
      );
      expect(session.playCount, 0);
    },
  );

  _testPlayerWidget('player errors replace loading while an open is pending', (
    tester,
  ) async {
    final client = _TestMissavClient(_details());
    final library = await _testLibrary();
    final downloads = _TestVideoDownloads(client: client, library: library);
    final session = _FakePlaybackSession();
    await tester.pumpWidget(
      _app(
        client,
        library,
        downloads,
        _testVideoDetailsScreen(video: _video(), sessionFactory: () => session),
      ),
    );
    await tester.pumpAndSettle();

    final l10n = await S.delegate.load(const Locale('en'));
    final opening = Completer<void>();
    session.nextLoadCompleter = opening;
    await _chooseSetting(tester, '${l10n.videoQuality}: 720p');
    await tester.pump();
    expect(
      find.byKey(const ValueKey('video-playback-loading')),
      findsOneWidget,
    );

    session.emitError('The media relay returned HTTP 502.');
    await tester.pump();
    expect(find.text(l10n.videoPlaybackFailed), findsOneWidget);
    expect(find.byKey(const ValueKey('video-playback-loading')), findsNothing);

    opening.complete();
    await tester.pump();
  });

  _testPlayerWidget(
    'a media challenge shows verification while the generic playback error remains',
    (tester) async {
      final client = _TestMissavClient(_details());
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);
      final session = _FakePlaybackSession();
      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _testVideoDetailsScreen(
            video: _video(),
            sessionFactory: () => session,
          ),
        ),
      );
      await tester.pumpAndSettle();
      session.emitError('The media relay returned HTTP 502.');
      await tester.pump();
      final l10n = await S.delegate.load(const Locale('en'));
      expect(find.text(l10n.videoVerifyAccess), findsNothing);
      client.reportMediaVerification(Uri.parse(_video().pageUrl));
      await tester.pump();
      expect(find.text(l10n.videoVerifyAccess), findsOneWidget);
    },
  );

  _testPlayerWidget(
    'playback retries transfer errors and offers verification on confirmation',
    (tester) async {
      final client = _TestMissavClient(_details());
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);
      final session = _FakePlaybackSession();

      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _testVideoDetailsScreen(
            video: _video(),
            sessionFactory: () => session,
          ),
        ),
      );
      await tester.pumpAndSettle();
      session.emitError('The media relay returned HTTP 502.');
      await tester.pump();

      final l10n = await S.delegate.load(const Locale('en'));
      expect(find.text(l10n.videoPlaybackFailed), findsOneWidget);
      expect(find.text(l10n.videoVerifyAccess), findsNothing);

      client.mediaError = MissavVerificationRequiredException(
        sourceUrl: _video().pageUrl,
      );
      await tester.tap(find.byTooltip(l10n.retry));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.videoVerifyAccess).last);
      await tester.pumpAndSettle();

      expect(find.text(l10n.videoVerificationHelp), findsOneWidget);
    },
  );

  _testPlayerWidget('Jable detail login retries after sign-in', (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      'iroru.jable_verified_session':
          '{"cookie":"member=test","userAgent":"Test"}',
    });
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    var signedIn = false;
    var detailRequests = 0;
    final dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            final String body;
            if (request.uri.path == '/my/favourites/videos/') {
              body = signedIn
                  ? '<div id="list_videos_my_favourite_videos"></div>'
                  : '<form><input type="password"></form>';
            } else {
              expect(request.uri.path, '/videos/private/');
              detailRequests++;
              body = signedIn
                  ? '''
                    <div class="video-info"><div class="info-header"></div></div>
                    <script>var hlsUrl = "https://cdn.example/clip.m3u8";</script>
                  '''
                  : '<form><input type="password"></form>';
            }
            handler.resolve(
              Response(requestOptions: request, statusCode: 200, data: body),
            );
          },
        ),
      );
    addTearDown(() => dio.close(force: true));
    final missav = _TestMissavClient(_details());
    final library = await _testLibrary();
    final session = _FakePlaybackSession();
    const video = VideoItem(
      id: 'private',
      title: 'Private video',
      sourceKey: 'jable',
      pageUrl: 'https://jable.tv/videos/private/',
    );
    await tester.pumpWidget(
      _app(
        missav,
        library,
        _TestVideoDownloads(client: missav, library: library),
        _testVideoDetailsScreen(video: video, sessionFactory: () => session),
        jableClient: JableClient(dio: dio),
      ),
    );
    await tester.pumpAndSettle();

    final s = await S.delegate.load(const Locale('en'));
    expect(find.text(s.permissionRequired(s.login)), findsOneWidget);
    final accountButton = find.widgetWithText(
      OutlinedButton,
      s.videoJableAccount,
    );
    expect(accountButton, findsOneWidget);
    await tester.tap(accountButton);
    await tester.pumpAndSettle();
    expect(find.byType(JableAccountScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(detailRequests, 1);
    expect(find.text(s.permissionRequired(s.login)), findsOneWidget);

    signedIn = true;
    await tester.tap(accountButton);
    await tester.pumpAndSettle();
    expect(find.text(s.videoJableSignedIn), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(detailRequests, 2);
    expect(find.byType(VideoPlaybackPanel), findsOneWidget);
    expect(session.loadStreamCount, 1);
  });

  _testPlayerWidget(
    'Jable details use the video source while MissAV remains selected',
    (tester) async {
      final missav = _TestMissavClient(_details());
      final jable = _TestPlaybackJableClient();
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: missav, library: library);
      final session = _FakePlaybackSession();
      const video = VideoItem(
        id: 'jable-native-id',
        sourceKey: 'jable',
        title: 'Jable card title',
        pageUrl: 'https://jable.tv/videos/jable-native-id/',
        releaseDate: '2025-01-02',
      );

      await tester.pumpWidget(
        _app(
          missav,
          library,
          downloads,
          _testVideoDetailsScreen(video: video, sessionFactory: () => session),
          jableClient: jable,
        ),
      );
      await tester.pumpAndSettle();

      expect(jable.detailsCalls, 1);
      expect(jable.requestedVideo?.storageKey, 'jable:jable-native-id');
      expect(missav.detailsCalls, 0);
      expect(find.text('Jable card title'), findsAtLeastNWidgets(1));
      final s = await S.delegate.load(const Locale('en'));
      expect(
        find.text('${s.releaseDateInfo}: 2025-01-02', findRichText: true),
        findsOneWidget,
      );
      await tester.tap(find.byIcon(Icons.bookmark_outline));
      await tester.pumpAndSettle();
      expect(find.text(s.videoJableLoginRequired), findsOneWidget);
      expect(find.text(s.videoLoginRequired), findsNothing);
      expect(missav.videoFavoriteChanges, isEmpty);
      await tester.tap(find.text(s.login));
      await tester.pumpAndSettle();
      expect(find.text(s.videoJableAccount), findsOneWidget);
      expect(find.text(s.videoJableLoginRequired), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  _testPlayerWidget(
    'Jable details add and remove a source favorite without moving playback',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({
        'iroru.jable_verified_session':
            '{"cookie":"member=test","userAgent":"Test"}',
      });
      addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
      final actions = <String>[];
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              final uri = request.uri;
              expect(uri.host, 'jable.tv');
              final action = uri.queryParameters['action'];
              final String body;
              if (action != null) {
                actions.add(action);
                expect(uri.queryParameters['video_id'], '42');
                body = '{"status":"success"}';
              } else if (uri.path.startsWith('/my/favourites/')) {
                body = '<div id="list_videos_my_favourite_videos"></div>';
              } else {
                body = '''
              <section class="video-info"><button class="btn-action fav"
                data-fav-video-id="42" data-fav-type="0"></button></section>
              <script>var hlsUrl = "https://cdn.example/clip.m3u8";</script>
            ''';
              }
              handler.resolve(
                Response(requestOptions: request, statusCode: 200, data: body),
              );
            },
          ),
        );
      addTearDown(() => dio.close(force: true));
      final missav = _TestMissavClient(_details());
      final library = await _testLibrary();
      final session = _FakePlaybackSession();
      const video = VideoItem(
        id: 'sample',
        title: 'Sample',
        sourceKey: 'jable',
        pageUrl: 'https://jable.tv/videos/sample/',
      );
      await tester.pumpWidget(
        _app(
          missav,
          library,
          _TestVideoDownloads(client: missav, library: library),
          _testVideoDetailsScreen(video: video, sessionFactory: () => session),
          jableClient: JableClient(dio: dio),
        ),
      );
      await tester.pumpAndSettle();
      final loadsBefore = session.loadStreamCount;
      await tester.tap(find.byIcon(Icons.bookmark_outline));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.bookmark));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.bookmark_outline), findsOneWidget);
      expect(actions, ['add_to_favourites', 'delete_from_favourites']);
      expect(session.loadStreamCount, loadsBefore);
      expect(missav.videoFavoriteChanges, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final verificationSucceeds in [false, true]) {
    _testPlayerWidget(
      'Jable detail favorite after verification succeeds=$verificationSucceeds',
      (tester) async {
        FlutterSecureStorage.setMockInitialValues({
          'iroru.jable_verified_session':
              '{"cookie":"member=test","userAgent":"Test"}',
        });
        addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
        final requests = <String>[];
        final appliedActions = <String>[];
        final dio = Dio()
          ..interceptors.add(
            InterceptorsWrapper(
              onRequest: (request, handler) {
                final uri = request.uri;
                expect(uri.host, 'jable.tv');
                final action = uri.queryParameters['action'];
                final String body;
                if (action != null) {
                  requests.add(action);
                  expect(uri.queryParameters['video_id'], '42');
                  if (requests.length == 1) {
                    body = '<html><title>Just a moment...</title></html>';
                  } else {
                    appliedActions.add(action);
                    body = '{"status":"success"}';
                  }
                } else if (uri.path.startsWith('/my/favourites/')) {
                  body = '<div id="list_videos_my_favourite_videos"></div>';
                } else {
                  body = '''
              <section class="video-info"><button class="btn-action fav"
                data-fav-video-id="42" data-fav-type="0"></button></section>
              <script>var hlsUrl = "https://cdn.example/clip.m3u8";</script>
            ''';
                }
                handler.resolve(
                  Response(
                    requestOptions: request,
                    statusCode: 200,
                    data: body,
                  ),
                );
              },
            ),
          );
        addTearDown(() => dio.close(force: true));
        final missav = _TestMissavClient(_details());
        final library = await _testLibrary();
        final session = _FakePlaybackSession();
        final verificationUrls = <String>[];
        const video = VideoItem(
          id: 'sample',
          title: 'Sample',
          sourceKey: 'jable',
          pageUrl: 'https://jable.tv/videos/sample/',
        );

        await tester.pumpWidget(
          _app(
            missav,
            library,
            _TestVideoDownloads(client: missav, library: library),
            _testVideoDetailsScreen(
              video: video,
              sessionFactory: () => session,
            ),
            jableClient: JableClient(dio: dio),
            jableVerificationResult: verificationSucceeds,
            jableVerificationUrls: verificationUrls,
          ),
        );
        await tester.pumpAndSettle();
        final loadsBefore = session.loadStreamCount;

        await tester.tap(find.byIcon(Icons.bookmark_outline));
        await tester.pumpAndSettle();

        expect(verificationUrls, [video.pageUrl]);
        expect(
          requests,
          verificationSucceeds
              ? ['add_to_favourites', 'add_to_favourites']
              : ['add_to_favourites'],
        );
        expect(
          appliedActions,
          verificationSucceeds ? ['add_to_favourites'] : isEmpty,
        );
        expect(
          find.byIcon(
            verificationSucceeds ? Icons.bookmark : Icons.bookmark_outline,
          ),
          findsOneWidget,
        );
        expect(session.loadStreamCount, loadsBefore);
        expect(missav.videoFavoriteChanges, isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  _testPlayerWidget(
    'fullscreen playback recovery stays usable on a narrow screen',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final library = await _testLibrary();
      final session = _FakePlaybackSession();
      final navigatorKey = GlobalKey<NavigatorState>();
      var callbackSawFullscreenRoute = true;

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          locale: const Locale('en'),
          supportedLocales: S.supportedLocales,
          localizationsDelegates: S.localizationsDelegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: Scaffold(
            body: VideoPlaybackPanel(
              videoId: 'dvd-1',
              title: 'Fixture video',
              library: library,
              streams: _details().streams,
              sessionFactory: () => session,
              platform: _TestVideoPlayerPlatform(),
              onVerifyAccess: () async {
                callbackSawFullscreenRoute = navigatorKey.currentState!
                    .canPop();
              },
              onOpenSource: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoFullscreen));
      await tester.pumpAndSettle();
      session.nextLoadError = StateError('Fixture stream error');
      await _chooseSetting(tester, '${l10n.videoQuality}: 720p');
      await tester.pumpAndSettle();

      expect(find.text(l10n.videoPlaybackFailed), findsOneWidget);
      expect(find.byTooltip(l10n.videoFullscreen), findsOneWidget);
      final verifyAccess = find.text(l10n.videoVerifyAccess);
      final verifyRect = tester.getRect(verifyAccess);
      expect(verifyRect.left, greaterThanOrEqualTo(0));
      expect(verifyRect.right, lessThanOrEqualTo(360));
      expect(verifyRect.top, greaterThanOrEqualTo(0));
      expect(verifyRect.bottom, lessThanOrEqualTo(800));

      await tester.tap(verifyAccess);
      await tester.pumpAndSettle();

      expect(callbackSawFullscreenRoute, isFalse);
      expect(
        find.byKey(const ValueKey('video-fullscreen-placeholder')),
        findsNothing,
      );
      expect(find.text(l10n.videoVerifyAccess), findsOneWidget);
    },
  );

  for (final failFirstRequest in [false, true]) {
    _testPlayerWidget(
      'favorite blocks overlapping submissions and allows retry (failure=$failFirstRequest)',
      (tester) async {
        final response = Completer<void>();
        final client = _TestMissavClient(_details(), loggedIn: true)
          ..favoriteResponse = response.future;
        final library = await _testLibrary();
        final downloads = _TestVideoDownloads(client: client, library: library);
        final session = _FakePlaybackSession();
        await tester.pumpWidget(
          _app(
            client,
            library,
            downloads,
            _testVideoDetailsScreen(
              video: _video(),
              sessionFactory: () => session,
            ),
          ),
        );
        await tester.pumpAndSettle();
        try {
          final favorite = find.byIcon(Icons.bookmark_outline);
          await tester.tap(favorite);
          await tester.pump();
          final button = tester.widget<IconButton>(
            find.ancestor(of: favorite, matching: find.byType(IconButton)),
          );
          expect(button.onPressed, isNull);
          await tester.tap(favorite);
          await tester.pump();
          expect(client.videoFavoriteChanges, [true]);

          if (failFirstRequest) {
            response.completeError(StateError('Source unavailable'));
            await tester.pumpAndSettle();
            final l10n = await S.delegate.load(const Locale('en'));
            await tester.tap(find.text(l10n.cancel));
          } else {
            response.complete();
          }
          await tester.pumpAndSettle();
          final icon = failFirstRequest
              ? Icons.bookmark_outline
              : Icons.bookmark;
          expect(find.byIcon(icon), findsOneWidget);
          client.favoriteResponse = null;
          await tester.tap(find.byIcon(icon));
          await tester.pumpAndSettle();
          expect(client.videoFavoriteChanges, [true, failFirstRequest]);
          expect(
            find.byIcon(
              failFirstRequest ? Icons.bookmark : Icons.bookmark_outline,
            ),
            findsOneWidget,
          );
        } finally {
          if (!response.isCompleted) response.complete();
          await tester.pumpAndSettle();
        }
      },
    );
  }

  for (final loginFromFavorite in [true, false]) {
    _testPlayerWidget(
      'mirror details use the account after login (favorite=$loginFromFavorite)',
      (tester) async {
        const video = VideoItem(
          id: 'dvd-1',
          title: 'Mirror video',
          pageUrl: 'https://www.missav05.com/cn/dvd-1',
        );
        final anonymous = VideoDetails(
          video: video,
          sourceId: 'source-id',
          streams: _details().streams,
        );
        final client = _TestMissavClient(anonymous)
          ..playlists = const [
            VideoLink(
              label: 'Fixture playlist',
              url: 'https://missav.ai/cn/playlists',
              kind: VideoLinkKind.playlist,
              sourceKey: 'playlist-key',
              isAdded: false,
            ),
          ];
        final library = await _testLibrary();
        final downloads = _TestVideoDownloads(client: client, library: library);
        final session = _FakePlaybackSession();
        await tester.pumpWidget(
          _app(
            client,
            library,
            downloads,
            _testVideoDetailsScreen(
              video: video,
              sessionFactory: () => session,
            ),
            completeMissavWebLogin: true,
          ),
        );
        await tester.pumpAndSettle();
        final s = await S.delegate.load(const Locale('en'));
        final favorite = find.byTooltip(s.videoFavorites);
        final playlists = find.byTooltip(s.videoAddToPlaylist);
        await tester.tap(loginFromFavorite ? favorite : playlists);
        await tester.pumpAndSettle();
        await tester.tap(find.text(s.login));
        await tester.pumpAndSettle();
        expect(find.byType(VideoAccountScreen), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
        await tester.tap(find.text(s.login));
        await tester.pumpAndSettle();
        expect(find.text('Account B'), findsOneWidget);
        Navigator.of(tester.element(find.text('Account B'))).pop();
        await tester.pumpAndSettle();

        await tester.tap(favorite);
        await tester.pumpAndSettle();
        expect(client.videoFavoriteChanges, [true]);
        await tester.tap(playlists);
        await tester.pumpAndSettle();
        await tester.tap(find.byType(CheckboxListTile));
        await tester.pumpAndSettle();
        expect(client.addedPlaylists, ['playlist-key']);
        expect(session.loadStreamCount, 1);
      },
    );
  }

  _testPlayerWidget('first MissAV favorite restores the saved account', (
    tester,
  ) async {
    final restore = Completer<void>();
    final save = Completer<void>();
    final client = _TestMissavClient(_details())
      ..favoriteResponse = save.future;
    client.accountRestore = () async {
      await restore.future;
      client.switchAccount(isFavorite: false);
      return true;
    };
    final library = await _testLibrary();
    final downloads = _TestVideoDownloads(client: client, library: library);
    await tester.pumpWidget(
      _app(
        client,
        library,
        downloads,
        _testVideoDetailsScreen(
          video: _video(),
          sessionFactory: _FakePlaybackSession.new,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.bookmark_outline));
    await tester.pump();
    expect(client.videoFavoriteChanges, isEmpty);
    restore.complete();
    await tester.pump();

    expect(client.videoFavoriteChanges, [true]);
    expect(client.detailsCalls, 1);
    client.detailsResult = _details(isFavorite: true);
    save.complete();
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.bookmark), findsOneWidget);
    final strings = await S.delegate.load(const Locale('en'));
    expect(find.text(strings.videoLoginRequired), findsNothing);
  });

  for (final favorite in [true, false]) {
    final action = favorite ? 'favorite' : 'playlist';
    _testPlayerWidget('failed MissAV $action restore opens account recovery', (
      tester,
    ) async {
      const challengeUrl = 'https://missav.ai/en/saved';
      final challengeRequests = <String>[];
      var restoreAttempts = 0;
      final client = _TestMissavClient(_details())..savedSession = true;
      client.accountRestore = () async {
        restoreAttempts++;
        if (favorite) {
          if (restoreAttempts == 1) {
            throw const MissavException('Restore unavailable.');
          }
          client.switchAccount(isFavorite: false);
          return true;
        }
        throw const MissavVerificationRequiredException(
          sourceUrl: challengeUrl,
        );
      };
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);
      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _testVideoDetailsScreen(
            video: _video(),
            sessionFactory: _FakePlaybackSession.new,
          ),
          missavAccountVerificationUrls: challengeRequests,
        ),
      );
      await tester.pumpAndSettle();
      final strings = await S.delegate.load(const Locale('en'));

      await tester.tap(
        find.byTooltip(
          favorite ? strings.videoFavorites : strings.videoAddToPlaylist,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(VideoAccountScreen), findsOneWidget);
      expect(restoreAttempts, 1);
      expect(find.text(strings.videoSourceUnavailable), findsNothing);
      expect(find.text(strings.login), findsOneWidget);
      expect(find.text(strings.videoLoginRequired), findsNothing);
      expect(client.videoFavoriteChanges, isEmpty);
      expect(client.playlistsCalls, 0);

      if (favorite) {
        expect(find.text(strings.videoVerifyAccess), findsNothing);
        await tester.ensureVisible(find.text(strings.retry));
        await tester.tap(find.text(strings.retry));
        await tester.pumpAndSettle();
        expect(find.text('Account B'), findsOneWidget);
        expect(restoreAttempts, 2);
        expect(challengeRequests, isEmpty);
      } else {
        expect(find.text(strings.videoVerificationRequired), findsOneWidget);
        await tester.ensureVisible(find.text(strings.videoVerifyAccess));
        await tester.tap(find.text(strings.videoVerifyAccess));
        await tester.pumpAndSettle();
        expect(challengeRequests, [challengeUrl]);
      }
    });
  }

  for (final favorite in [true, false]) {
    final action = favorite ? 'favorite' : 'unfavorite';
    _testPlayerWidget(
      'failed MissAV actor $action restore opens account recovery',
      (tester) async {
        const challengeUrl = 'https://missav.ai/en/actress/fixture';
        const actor = VideoLink(
          label: 'Fixture actor',
          url: challengeUrl,
          kind: VideoLinkKind.actor,
        );
        final details = VideoDetails(
          video: _video(actors: const [actor]),
          streams: _details().streams,
        );
        var restoreAttempts = 0;
        final client = _TestMissavClient(details)
          ..accountRestore = () async {
            restoreAttempts++;
            throw const MissavVerificationRequiredException(
              sourceUrl: challengeUrl,
            );
          };
        final library = await _testLibrary();
        final downloads = _TestVideoDownloads(client: client, library: library);
        await tester.pumpWidget(
          _app(
            client,
            library,
            downloads,
            _testVideoDetailsScreen(
              video: _video(),
              sessionFactory: _FakePlaybackSession.new,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final strings = await S.delegate.load(const Locale('en'));

        await tester.ensureVisible(find.byTooltip(actor.label));
        await tester.tap(find.byTooltip(actor.label));
        await tester.pumpAndSettle();
        await tester.tap(
          find.text(
            favorite
                ? strings.videoFavoriteActor
                : strings.videoUnfavoriteActor,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(VideoAccountScreen), findsOneWidget);
        expect(restoreAttempts, 1);
        expect(find.text(strings.videoVerificationRequired), findsOneWidget);
        expect(find.text(strings.videoSourceUnavailable), findsNothing);
        expect(client.actorFavoriteChanges, isEmpty);
      },
    );
  }

  _testPlayerWidget('account change clears and reloads detail favorite state', (
    tester,
  ) async {
    final client = _TestMissavClient(_details());
    final library = await _testLibrary();
    final downloads = _TestVideoDownloads(client: client, library: library);
    final session = _FakePlaybackSession();

    await tester.pumpWidget(
      _app(
        client,
        library,
        downloads,
        _testVideoDetailsScreen(video: _video(), sessionFactory: () => session),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.bookmark_outline), findsOneWidget);

    client.switchAccount(isFavorite: true);
    await tester.pumpAndSettle();

    expect(client.detailsCalls, 2);
    expect(find.byIcon(Icons.bookmark), findsOneWidget);
    final icon = tester.widget<Icon>(find.byIcon(Icons.bookmark));
    expect(
      icon.color,
      Theme.of(tester.element(find.byIcon(Icons.bookmark))).colorScheme.primary,
    );
  });

  _testPlayerWidget('actor favorites wait for account confirmation', (
    tester,
  ) async {
    const actor = VideoLink(
      label: 'Fixture actor',
      url: 'https://missav.ai/cn/actress/fixture',
      kind: VideoLinkKind.actor,
    );
    final details = VideoDetails(
      video: _video(actors: const [actor]),
      streams: _details().streams,
    );
    final client = _TestMissavClient(details)
      ..readyDetails = details
      ..detailsCompleter = Completer<VideoDetails>();
    final library = await _testLibrary();
    final downloads = _TestVideoDownloads(client: client, library: library);
    final session = _FakePlaybackSession();
    await tester.pumpWidget(
      _app(
        client,
        library,
        downloads,
        _testVideoDetailsScreen(video: _video(), sessionFactory: () => session),
      ),
    );
    await tester.pumpAndSettle();
    final s = await S.delegate.load(const Locale('en'));
    await tester.ensureVisible(find.byTooltip(actor.label));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(actor.label));
    await tester.pumpAndSettle();
    for (final label in [s.videoFavoriteActor, s.videoUnfavoriteActor]) {
      final item = tester.widget<PopupMenuItem<String>>(
        find.ancestor(
          of: find.text(label),
          matching: find.byType(PopupMenuItem<String>),
        ),
      );
      expect(item.enabled, isFalse);
    }
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    client.switchAccount(isFavorite: false);
    client.detailsCompleter!.complete(details);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip(actor.label));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(actor.label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(s.videoFavoriteActor));
    await tester.pumpAndSettle();
    expect(client.actorFavoriteChanges, [true]);
    expect(find.text(s.videoLoginRequired), findsNothing);
  });

  _testPlayerWidget(
    'actor menu sends the selected favorite state to the source',
    (tester) async {
      const actor = VideoLink(
        label: 'Fixture actor',
        url: 'https://missav.ai/cn/actress/fixture',
        kind: VideoLinkKind.actor,
      );
      final client = _TestMissavClient(
        VideoDetails(
          video: _video(actors: const [actor]),
          streams: _details().streams,
        ),
        loggedIn: true,
      );
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);
      final session = _FakePlaybackSession();

      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _testVideoDetailsScreen(
            video: _video(),
            sessionFactory: () => session,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final l10n = await S.delegate.load(const Locale('en'));
      await tester.ensureVisible(find.byTooltip('Fixture actor'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Fixture actor'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.videoFavoriteActor));
      await tester.pumpAndSettle();

      expect(client.actorFavoriteChanges, [true]);
    },
  );

  _testPlayerWidget(
    'video metadata groups linked creators before actors and tags',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const pageGenre = VideoLink(
        label: 'Same name',
        url: 'https://missav.ai/cn/genres/same-name',
        kind: VideoLinkKind.category,
      );
      const apiGenre = VideoLink(
        label: 'Same name',
        url: 'https://missav.ai/ja/genres/same-name',
        kind: VideoLinkKind.category,
      );
      const makerLink = VideoLink(
        label: 'Same name',
        url: 'https://missav.ai/cn/makers/same-name',
        kind: VideoLinkKind.studio,
      );
      const shortMakerLink = VideoLink(
        label: 'M',
        url: 'https://missav.ai/cn/makers/m',
        kind: VideoLinkKind.studio,
      );
      const labelLink = VideoLink(
        label: 'Linked label',
        url: 'https://missav.ai/cn/labels/linked-label',
        kind: VideoLinkKind.category,
      );
      const seriesLink = VideoLink(
        label: 'Linked series',
        url: 'https://missav.ai/cn/series/linked-series',
        kind: VideoLinkKind.category,
      );
      const directorLink = VideoLink(
        label: 'Linked director',
        url: 'https://missav.ai/cn/directors/linked-director',
        kind: VideoLinkKind.other,
      );
      const linklessTag = VideoLink(
        label: 'Linkless tag',
        url: '   ',
        kind: VideoLinkKind.tag,
      );
      const linklessActor = VideoLink(
        label: 'Linkless actor',
        url: '',
        kind: VideoLinkKind.actor,
      );
      const actor = VideoLink(
        label: 'Saved actor',
        url: 'https://missav.ai/cn/actresses/saved-actor',
        kind: VideoLinkKind.actor,
      );
      final extraGenres = List.generate(
        8,
        (index) => VideoLink(
          label: 'Tag $index',
          url: 'https://missav.ai/cn/genres/tag-$index',
          kind: VideoLinkKind.tag,
        ),
      );
      final video = VideoItem(
        id: 'metadata-video',
        title: 'Metadata video',
        pageUrl: 'https://missav.ai/cn/metadata-video',
        actors: [actor, linklessActor],
        tags: [
          pageGenre,
          apiGenre,
          shortMakerLink,
          makerLink,
          labelLink,
          seriesLink,
          directorLink,
          linklessTag,
          ...extraGenres,
        ],
        makers: ['Same name', 'Linkless maker'],
        labels: ['Linkless label'],
        series: ['Linkless series'],
        directors: ['Linkless director'],
      );
      final details = VideoDetails(
        video: video,
        metadata: const {
          'Director': 'Raw director',
          'Maker': 'Linkless maker',
          'Genres': 'Linkless tag',
          'Duration': '128 minutes',
        },
        streams: _details().streams,
      );
      final client = _TestMissavClient(details);
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);
      final session = _FakePlaybackSession();

      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _testVideoDetailsScreen(video: video, sessionFactory: () => session),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = await S.delegate.load(const Locale('en'));
      for (final title in [
        l10n.videoDetailCreators,
        l10n.videoDetailActors,
        l10n.tagLabel,
      ]) {
        expect(find.text(title), findsOneWidget);
      }
      expect(find.text(l10n.videoActorFavorites), findsNothing);
      expect(find.text(l10n.videoFilterGenre), findsNothing);
      expect(find.text(l10n.videoCardDirectors), findsNothing);
      expect(find.text('Same name'), findsNWidgets(2));
      expect(
        tester.getTopLeft(find.text(l10n.videoDetailCreators)).dy,
        lessThan(tester.getTopLeft(find.text(l10n.videoDetailActors)).dy),
      );
      expect(
        tester.getTopLeft(find.text(l10n.videoDetailActors)).dy,
        lessThan(tester.getTopLeft(find.text(l10n.tagLabel)).dy),
      );
      expect(find.text('Linked label'), findsOneWidget);
      expect(find.text('Linked series'), findsOneWidget);
      expect(
        tester.getCenter(find.text('Linked label')).dy,
        closeTo(tester.getCenter(find.text('Same name').first).dy, 0.1),
      );
      expect(
        tester.getCenter(find.text('Linked series')).dy,
        closeTo(tester.getCenter(find.text('Same name').first).dy, 0.1),
      );
      for (final label in [
        'Linkless maker',
        'Linkless label',
        'Linkless series',
        'Linkless director',
        'Linkless tag',
        'Linkless actor',
        'Linked director',
      ]) {
        expect(find.text(label), findsNothing, reason: label);
      }
      expect(
        find.text('Director: Raw director', findRichText: true),
        findsNothing,
      );
      expect(
        find.text('Maker: Linkless maker', findRichText: true),
        findsNothing,
      );
      expect(
        find.text('Genres: Linkless tag', findRichText: true),
        findsNothing,
      );
      expect(
        find.text('Duration: 128 minutes', findRichText: true),
        findsOneWidget,
      );
      Rect pillRect(String label) => tester.getRect(
        find
            .ancestor(of: find.text(label), matching: find.byType(Container))
            .first,
      );
      for (final (title, label) in [
        (l10n.videoDetailCreators, 'M'),
        (l10n.videoDetailActors, actor.label),
        (l10n.tagLabel, 'Same name'),
      ]) {
        final heading = tester.getRect(find.text(title));
        final pill = label == 'Same name'
            ? tester.getRect(
                find
                    .ancestor(
                      of: find.text(label).last,
                      matching: find.byType(Container),
                    )
                    .first,
              )
            : pillRect(label);
        expect(pill.left, closeTo(heading.left, .1));
        expect(pill.top - heading.bottom, closeTo(8, .1));
      }
      expect(
        tester.getTopLeft(find.text(l10n.videoDetailActors)).dy -
            pillRect(seriesLink.label).bottom,
        closeTo(16, .1),
      );
      expect(
        tester.getTopLeft(find.text(l10n.tagLabel)).dy -
            pillRect(actor.label).bottom,
        closeTo(16, .1),
      );
      final semantics = tester.ensureSemantics();
      try {
        expect(client.browsedUrls, isEmpty);

        final linkedLabels = find.text('Same name');
        expect(linkedLabels, findsNWidgets(2));
        final colors = Theme.of(tester.element(linkedLabels.first)).colorScheme;
        final genreSurface = find
            .ancestor(of: linkedLabels.last, matching: find.byType(Container))
            .first;
        final makerSurface = find
            .ancestor(of: linkedLabels.first, matching: find.byType(Container))
            .first;
        final makerSize = tester.getSize(makerSurface);
        expect(
          (tester.widget<Container>(genreSurface).decoration! as BoxDecoration)
              .color,
          colors.primaryContainer,
        );
        expect(
          (tester.widget<Container>(makerSurface).decoration! as BoxDecoration)
              .color,
          colors.secondaryContainer,
        );
        for (final (label, background, foreground) in [
          (
            'Linked label',
            colors.secondaryContainer,
            colors.onSecondaryContainer,
          ),
          ('Linked series', colors.errorContainer, colors.onErrorContainer),
        ]) {
          final text = find.text(label);
          final surface = find
              .ancestor(of: text, matching: find.byType(Container))
              .first;
          expect(
            (tester.widget<Container>(surface).decoration! as BoxDecoration)
                .color,
            background,
          );
          expect(tester.widget<Text>(text).style?.color, foreground);
        }
        final linkedControl = find.ancestor(
          of: linkedLabels.last,
          matching: find.byType(InkWell),
        );
        await tester.ensureVisible(linkedLabels.last);
        await tester.pumpAndSettle();
        final actorTarget = tester.getRect(find.byTooltip(actor.label));
        expect(actorTarget, pillRect(actor.label));
        expect(
          tester
              .getSemantics(linkedControl)
              .getSemanticsData()
              .hasAction(SemanticsAction.tap),
          isTrue,
        );
        expect(
          tester
              .getSemantics(linkedControl)
              .getSemanticsData()
              .flagsCollection
              .isButton,
          isTrue,
        );
        final button = find.ancestor(
          of: linkedLabels.last,
          matching: find.byType(TextButton),
        );
        await tester.tapAt(tester.getTopLeft(button) + const Offset(2, 2));
        await tester.pumpAndSettle();
        expect(client.browsedUrls, [pageGenre.url]);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        tester.view.physicalSize = const Size(320, 1600);
        await tester.pumpAndSettle();
        final videoTags = find.ancestor(
          of: find.text(extraGenres.first.label),
          matching: find.byType(Wrap),
        );
        final videoTagsSize = tester.getSize(videoTags);
        final tagRows = extraGenres.map((tag) => pillRect(tag.label)).toList();
        expect(tagRows.last.top, greaterThan(tagRows.first.top));
        for (var index = 1; index < tagRows.length; index++) {
          if (tagRows[index].top > tagRows[index - 1].top) {
            expect(
              tagRows[index].top - tagRows[index - 1].bottom,
              closeTo(4, .1),
            );
          }
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.pumpWidget(
          _app(
            client,
            library,
            downloads,
            Scaffold(
              body: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const WorkCreatorChipsSection(
                      work: Work(
                        id: 1,
                        title: 'Audio reference',
                        name: 'Same name',
                      ),
                    ),
                    WorkTagChipsSection(
                      tags: [
                        const Tag(id: -1, name: 'Same name'),
                        for (var index = 0; index < extraGenres.length; index++)
                          Tag(id: -2 - index, name: extraGenres[index].label),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final audioPill = find
            .ancestor(
              of: find.text('Same name').first,
              matching: find.byType(Container),
            )
            .first;
        expect(tester.getSize(audioPill), makerSize);
        expect(
          tester
              .getSize(
                find.ancestor(
                  of: find.text(extraGenres.first.label),
                  matching: find.byType(Wrap),
                ),
              )
              .height,
          videoTagsSize.height,
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  _testPlayerWidget('details hide groups without linked entries', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const video = VideoItem(
      id: 'unlinked-metadata',
      title: 'No linked metadata',
      pageUrl: 'https://missav.ai/cn/unlinked-metadata',
      makers: ['Name only maker'],
      labels: ['Name only label'],
      series: ['Name only series'],
      actors: [
        VideoLink(label: 'Name only actor', url: '', kind: VideoLinkKind.actor),
      ],
      tags: [
        VideoLink(label: 'Name only tag', url: ' ', kind: VideoLinkKind.tag),
      ],
    );
    final client = _TestMissavClient(
      const VideoDetails(
        video: video,
        metadata: {'Director': 'Name only director', 'Duration': '128 minutes'},
      ),
    );
    final library = await _testLibrary();
    final downloads = _TestVideoDownloads(client: client, library: library);
    final session = _FakePlaybackSession();
    await tester.pumpWidget(
      _app(
        client,
        library,
        downloads,
        _testVideoDetailsScreen(video: video, sessionFactory: () => session),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = await S.delegate.load(const Locale('en'));
    for (final title in [
      l10n.videoDetailCreators,
      l10n.videoDetailActors,
      l10n.tagLabel,
    ]) {
      expect(find.text(title), findsNothing);
    }
    expect(find.textContaining('Name only', findRichText: true), findsNothing);
    expect(
      find.text('Duration: 128 minutes', findRichText: true),
      findsOneWidget,
    );
  });

  for (final size in const [Size(320, 800), Size(1200, 800)]) {
    _testPlayerWidget(
      'video details keep their layout and metadata accessible at ${size.width.toInt()} px',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        const actor = VideoLink(
          label: 'Fixture actor',
          url: 'https://missav.ai/cn/actress/fixture',
          kind: VideoLinkKind.actor,
        );
        const tag = VideoLink(
          label: 'Fixture tag',
          url: 'https://missav.ai/cn/genre/fixture',
          kind: VideoLinkKind.tag,
        );
        const video = VideoItem(
          id: 'layout-video',
          title:
              'A complete video title that wraps across several lines on a narrow screen',
          pageUrl: 'https://missav.ai/cn/layout-video',
          actors: [actor],
          tags: [tag],
        );
        const related = VideoItem(
          id: 'layout-related',
          title: 'Related fixture video',
          pageUrl: 'https://missav.ai/cn/layout-related',
        );
        const description = 'Selectable video description.';
        final details = VideoDetails(
          video: video,
          metadata: const {
            'Source note':
                'A source note long enough to wrap while preserving the complete metadata value',
            'Duration': '128 minutes',
          },
          description: description,
          related: const [related],
          streams: _details().streams,
        );
        final client = _TestMissavClient(details);
        final library = await _testLibrary();
        final downloads = _TestVideoDownloads(client: client, library: library);
        final session = _FakePlaybackSession();

        await tester.pumpWidget(
          _app(
            client,
            library,
            downloads,
            _testVideoDetailsScreen(
              video: video,
              sessionFactory: () => session,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final player = find.byType(VideoPlaybackPanel);
        final isLandscape = size.width > size.height;
        final detailsList = find.byKey(
          PageStorageKey(
            'video-details-${isLandscape ? 'landscape' : 'portrait'}-${video.id}',
          ),
        );
        final detailsScrollable = find
            .descendant(of: detailsList, matching: find.byType(Scrollable))
            .first;
        final listRect = tester.getRect(detailsList);
        final playerRect = tester.getRect(player);
        if (isLandscape) {
          final inlineTop =
              MediaQueryData.fromView(tester.view).viewPadding.top +
              kToolbarHeight;
          final inlineHeight = size.height - inlineTop;
          final paneWidth = size.width * .4;
          final expectedPlayerWidth = paneWidth < inlineHeight * 16 / 9
              ? paneWidth
              : inlineHeight * 16 / 9;
          expect(listRect.left, closeTo(paneWidth, .1));
          expect(listRect.right, closeTo(size.width, .1));
          expect(listRect.top, closeTo(inlineTop, .1));
          expect(
            playerRect.left,
            closeTo((paneWidth - expectedPlayerWidth) / 2, .1),
          );
          expect(
            playerRect.right,
            closeTo((paneWidth + expectedPlayerWidth) / 2, .1),
          );
          expect(playerRect.center.dx, closeTo(paneWidth / 2, .1));
          expect(
            playerRect.top,
            closeTo(
              inlineTop + (inlineHeight - expectedPlayerWidth * 9 / 16) / 2,
              .1,
            ),
          );
          expect(playerRect.height, closeTo(playerRect.width * 9 / 16, .1));
        } else {
          expect(playerRect.left, closeTo(listRect.left, .1));
          expect(playerRect.width, closeTo(listRect.width, .1));
          expect(playerRect.height, closeTo(playerRect.width * 9 / 16, .1));
          expect(playerRect.top, closeTo(listRect.top + 4, .1));
        }

        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.text(video.title),
          ),
          findsOneWidget,
        );
        final informationTitles = find
            .descendant(
              of: detailsList,
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is RichText &&
                    widget.text.toPlainText(includePlaceholders: false) ==
                        video.title,
              ),
            )
            .evaluate()
            .where(
              (element) =>
                  element.findAncestorWidgetOfExactType<VideoPlaybackPanel>() ==
                  null,
            );
        expect(informationTitles, hasLength(1));
        final titleRender =
            informationTitles.single.renderObject! as RenderParagraph;
        expect(titleRender.didExceedMaxLines, isFalse);
        final titleText = find.byWidget(informationTitles.single.widget);
        expect(
          find.descendant(
            of: titleText,
            matching: find.byIcon(Icons.open_in_new),
          ),
          findsOneWidget,
        );
        final titleRect = tester.getRect(titleText);
        final titleRow = tester.getRect(
          find.descendant(
            of: detailsList,
            matching: find.byType(WorkTitleHeader),
          ),
        );
        expect(titleRect.center.dy, closeTo(titleRow.center.dy, .1));
        final sourceNote = find.descendant(
          of: detailsList,
          matching: find.text(
            'Source note: A source note long enough to wrap while preserving the complete metadata value',
            findRichText: true,
          ),
        );
        expect(sourceNote, findsOneWidget);
        final sourceNoteRect = tester.getRect(sourceNote);
        expect(sourceNoteRect.top, closeTo(titleRow.bottom + 8, .1));
        expect(sourceNoteRect.left, closeTo(listRect.left + 16, .1));
        expect(
          find.descendant(
            of: detailsList,
            matching: find.text('Duration: 128 minutes', findRichText: true),
          ),
          findsOneWidget,
        );
        // Start below the player so its fullscreen gesture does not consume the drag.
        await tester.dragFrom(
          Offset(listRect.center.dx, listRect.bottom - 24),
          const Offset(0, -400),
        );
        await tester.pumpAndSettle();
        expect(find.text(description, skipOffstage: false), findsNothing);

        final semantics = tester.ensureSemantics();
        try {
          final actorButton = find.byTooltip(actor.label);
          await tester.scrollUntilVisible(
            actorButton,
            200,
            scrollable: detailsScrollable,
          );
          await tester.pumpAndSettle();
          final actorSemantics = tester
              .getSemantics(actorButton)
              .getSemanticsData();
          expect(actorSemantics.hasAction(SemanticsAction.tap), isTrue);
          await tester.tap(actorButton);
          await tester.pumpAndSettle();
          final l10n = await S.delegate.load(const Locale('en'));
          for (final label in [
            l10n.videoCatalog,
            l10n.videoFavoriteActor,
            l10n.videoUnfavoriteActor,
            l10n.videoOpenSource,
          ]) {
            expect(
              find.ancestor(
                of: find.text(label),
                matching: find.byType(PopupMenuItem<String>),
              ),
              findsOneWidget,
            );
          }
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();

          final tagLabel = find.text(tag.label);
          final tagChip = find.ancestor(
            of: tagLabel,
            matching: find.byType(InkWell),
          );
          await tester.scrollUntilVisible(
            tagChip,
            200,
            scrollable: detailsScrollable,
          );
          await tester.pumpAndSettle();
          final tagSemantics = tester.getSemantics(tagChip).getSemanticsData();
          expect(tagSemantics.hasAction(SemanticsAction.tap), isTrue);
          final colors = Theme.of(tester.element(tagChip)).colorScheme;
          final tagSurface = find
              .ancestor(of: tagLabel, matching: find.byType(Container))
              .first;
          expect(
            (tester.widget<Container>(tagSurface).decoration! as BoxDecoration)
                .color,
            colors.primaryContainer,
          );
          expect(
            tester.widget<Text>(tagLabel).style?.color,
            colors.onPrimaryContainer,
          );
          await tester.scrollUntilVisible(
            find.text(related.title),
            200,
            scrollable: detailsScrollable,
          );
          await tester.pumpAndSettle();
          expect(
            find.descendant(
              of: detailsList,
              matching: find.text(related.title),
            ),
            findsOneWidget,
          );
        } finally {
          semantics.dispose();
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  _testPlayerWidget(
    'video details keep the landscape player below the AppBar in a short window',
    (tester) async {
      tester.view.physicalSize = const Size(2000, 400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final client = _TestMissavClient(_details());
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);
      final session = _FakePlaybackSession();
      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _testVideoDetailsScreen(
            video: _video(),
            sessionFactory: () => session,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final layout = find.byKey(const ValueKey('video-playback-layout'));
      final infoPane = find.byKey(
        const PageStorageKey<String>('video-details-landscape-dvd-1'),
      );
      final playerRect = tester.getRect(layout);
      final infoRect = tester.getRect(infoPane);
      const inlineTop = kToolbarHeight;
      const inlineHeight = 400 - inlineTop;
      const playerWidth = inlineHeight * 16 / 9;

      expect(find.byType(AppBar), findsOneWidget);
      expect(infoRect.top, closeTo(inlineTop, .1));
      expect(infoRect.height, closeTo(inlineHeight, .1));
      expect(playerRect.top, closeTo(inlineTop, .1));
      expect(playerRect.height, closeTo(inlineHeight, .1));
      expect(playerRect.width, closeTo(playerWidth, .1));
      expect(playerRect.bottom, lessThanOrEqualTo(400));
      expect(tester.takeException(), isNull);
    },
  );

  _testPlayerWidget(
    'a new media session reloads the mirror stream for the same account',
    (tester) async {
      const video = VideoItem(
        id: 'dvd-1',
        title: 'Fixture video',
        pageUrl: 'https://www.missav05.com/cn/dvd-1',
      );
      final client = _TestMissavClient(
        VideoDetails(video: video, streams: _details().streams),
        loggedIn: true,
      );
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);
      final session = _FakePlaybackSession();
      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _testVideoDetailsScreen(video: video, sessionFactory: () => session),
        ),
      );
      await tester.pumpAndSettle();
      client.reconnect();
      await tester.pumpAndSettle();
      expect(client.isLoggedIn, isTrue);
      expect(client.detailsCalls, 2);
      expect(session.loadStreamCount, 2);
      expect(session.lastStreamUrl, 'http://127.0.0.1:1235/video.m3u8');
    },
  );

  _testPlayerWidget(
    'covering or backgrounding the detail pauses without resuming',
    (tester) async {
      final client = _TestMissavClient(_details());
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);
      final session = _FakePlaybackSession();
      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _testVideoDetailsScreen(
            video: _video(),
            sessionFactory: () => session,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final navigator = Navigator.of(
        tester.element(find.byType(VideoDetailsScreen)),
      );
      unawaited(
        navigator.push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Cover route')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(session.pauseCount, greaterThan(0));
      navigator.pop();
      await tester.pumpAndSettle();
      expect(session.playCount, 0);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(session.pauseCount, greaterThan(1));
      expect(session.playCount, 0);
    },
  );

  _testPlayerWidget(
    'finishing a download keeps playback until details reopen',
    (tester) async {
      final client = _TestMissavClient(_details());
      final library = await _testLibrary(position: const Duration(seconds: 12));
      final downloads = _TestVideoDownloads(
        client: client,
        library: library,
        task: VideoDownloadTask(
          id: 'dvd-1',
          video: _video(),
          quality: 'Auto',
          isHls: true,
          status: VideoDownloadStatus.downloading,
          localPath: '/offline/video/index.m3u8',
        ),
      );
      var session = _FakePlaybackSession();
      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => _testVideoDetailsScreen(
                      video: _video(),
                      sessionFactory: () => session,
                    ),
                  ),
                ),
                child: const Text('Open video'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open video'));
      await tester.pumpAndSettle();
      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoPlay));
      await tester.pump();
      await session.seek(const Duration(seconds: 44));

      downloads.completeDownload();
      await tester.pumpAndSettle();

      expect(session.loadStreamCount, 1);
      expect(session.loadFileCount, 0);
      expect(session.snapshot.value.position, const Duration(seconds: 44));
      expect(session.snapshot.value.playing, isTrue);
      expect(client.detailsCalls, 1);

      final playerBack = find.byKey(const ValueKey('video-player-back'));
      await tester.ensureVisible(playerBack);
      await tester.tap(playerBack);
      await tester.pumpAndSettle();
      session = _FakePlaybackSession();
      await tester.tap(find.text('Open video'));
      await tester.pumpAndSettle();
      expect(session.loadFileCount, 1);
      expect(session.localPath, downloads.task!.localPath);
      expect(session.loadStreamCount, 0);
      expect(session.lastPosition, const Duration(seconds: 44));
      expect(client.detailsCalls, 1);
    },
  );

  _testPlayerWidget('downloaded details skip online detail loading', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final client = _TestMissavClient(
      _details(),
      initializeError: StateError('Secure storage unavailable'),
    );
    final library = await _testLibrary();
    const actor = VideoLink(
      label: 'Saved actor',
      url: 'https://missav.ai/cn/actresses/saved-actor',
      kind: VideoLinkKind.actor,
    );
    const savedVideo = VideoItem(
      id: 'dvd-1',
      title: 'Saved video',
      pageUrl: 'https://missav.ai/cn/dvd-1',
      actors: [actor],
      tags: [
        VideoLink(
          label: 'Saved genre',
          url: 'https://missav.ai/cn/genres/saved-genre',
          kind: VideoLinkKind.category,
        ),
        VideoLink(
          label: 'Legacy maker',
          url: 'https://missav.ai/cn/makers/legacy-maker',
          kind: VideoLinkKind.studio,
        ),
        VideoLink(
          label: 'Legacy label',
          url: 'https://missav.ai/cn/labels/legacy-label',
          kind: VideoLinkKind.category,
        ),
        VideoLink(
          label: 'Legacy series',
          url: 'https://missav.ai/cn/series/legacy-series',
          kind: VideoLinkKind.category,
        ),
        VideoLink(
          label: 'Legacy director',
          url: 'https://missav.ai/cn/directors/legacy-director',
          kind: VideoLinkKind.other,
        ),
      ],
      makers: ['Legacy maker', 'Linkless maker'],
      labels: ['Linkless label'],
      series: ['Linkless series'],
      directors: ['Linkless director'],
    );
    const task = VideoDownloadTask(
      id: 'dvd-1',
      video: savedVideo,
      quality: 'Auto',
      isHls: true,
      status: VideoDownloadStatus.completed,
      progress: 1,
      localPath: '/offline/video/index.m3u8',
    );
    final downloads = _TestVideoDownloads(
      client: client,
      library: library,
      task: task,
    );
    final session = _FakePlaybackSession();

    await tester.pumpWidget(
      _app(
        client,
        library,
        downloads,
        _testVideoDetailsScreen(
          video: _video(),
          downloadedTask: task,
          sessionFactory: () => session,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(client.detailsCalls, 0);
    expect(client.initializeCalls, 0);
    expect(session.loadFileCount, 1);
    expect(session.localPath, task.localPath);
    expect(session.loadStreamCount, 0);
    final l10n = await S.delegate.load(const Locale('en'));
    expect(find.byTooltip(l10n.switchVideoSource), findsOneWidget);
    for (final title in [
      l10n.videoDetailCreators,
      l10n.videoDetailActors,
      l10n.tagLabel,
    ]) {
      expect(find.text(title), findsOneWidget);
    }
    expect(find.text('Legacy maker'), findsOneWidget);
    for (final label in [
      'Saved genre',
      'Legacy label',
      'Legacy series',
      'Saved actor',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    for (final label in [
      'Linkless maker',
      'Linkless label',
      'Linkless series',
      'Legacy director',
      'Linkless director',
    ]) {
      expect(find.text(label), findsNothing, reason: label);
    }
    expect(
      find.ancestor(
        of: find.text('Legacy maker'),
        matching: find.byType(InkWell),
      ),
      findsOneWidget,
    );

    const movedPath = '/new-downloads/videos/index.m3u8';
    downloads.moveLocalFile(movedPath);
    await tester.pumpAndSettle();
    expect(session.loadFileCount, 2);
    expect(session.localPath, movedPath);
  });

  _testPlayerWidget('offline Jable release date follows locale changes', (
    tester,
  ) async {
    final client = _TestMissavClient(_details());
    final library = await _testLibrary();
    const video = VideoItem(
      id: 'offline-jable',
      sourceKey: 'jable',
      title: 'Offline Jable video',
      pageUrl: 'https://jable.tv/videos/offline-jable/',
      releaseDate: '2025-01-02',
    );
    const task = VideoDownloadTask(
      id: 'jable:offline-jable',
      video: video,
      quality: 'Auto',
      isHls: true,
      status: VideoDownloadStatus.completed,
      progress: 1,
      localPath: '/offline/video/index.m3u8',
    );
    final downloads = _TestVideoDownloads(
      client: client,
      library: library,
      task: task,
    );
    final session = _FakePlaybackSession();

    Widget app(Locale locale) => _app(
      client,
      library,
      downloads,
      _testVideoDetailsScreen(
        video: video,
        downloadedTask: task,
        sessionFactory: () => session,
      ),
      locale: locale,
    );

    final en = await S.delegate.load(const Locale('en'));
    final zh = await S.delegate.load(const Locale('zh'));
    await tester.pumpWidget(app(const Locale('en')));
    await tester.pumpAndSettle();
    final appBar = find.byType(AppBar);
    final titleHeader = find.byType(WorkTitleHeader);
    expect(
      find.descendant(
        of: appBar,
        matching: find.byTooltip(en.addLocalFavorite),
      ),
      findsOneWidget,
    );
    expect(find.byTooltip(en.videoFavorites), findsNothing);
    expect(find.byTooltip(en.switchVideoSource), findsNothing);
    expect(
      find.descendant(
        of: titleHeader,
        matching: find.byTooltip(en.videoOpenSource),
      ),
      findsOneWidget,
    );
    expect(
      find.text('${en.releaseDateInfo}: 2025-01-02', findRichText: true),
      findsOneWidget,
    );

    await tester.pumpWidget(app(const Locale('zh')));
    await tester.pumpAndSettle();
    expect(
      find.text('${zh.releaseDateInfo}: 2025-01-02', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.text('${en.releaseDateInfo}: 2025-01-02', findRichText: true),
      findsNothing,
    );
    expect(session.loadFileCount, 1);
  });

  _testPlayerWidget(
    'downloads wait for metadata returned with the parsed details',
    (tester) async {
      final parsedVideo = VideoItem(
        id: _video().id,
        title: _video().title,
        pageUrl: _video().pageUrl,
        releaseDate: '2025-01-02',
        actors: const [
          VideoLink(
            label: 'Parsed actor',
            url: 'https://missav.ai/cn/actress/parsed',
            kind: VideoLinkKind.actor,
          ),
        ],
        tags: const [
          VideoLink(
            label: 'Parsed tag',
            url: 'https://missav.ai/cn/genre/parsed',
            kind: VideoLinkKind.tag,
          ),
        ],
        hasSubtitles: true,
        isUncensored: true,
      );
      final client =
          _TestMissavClient(
              VideoDetails(video: parsedVideo, streams: _details().streams),
            )
            ..readyDetails = _details()
            ..detailsCompleter = Completer<VideoDetails>();
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);
      final session = _FakePlaybackSession();

      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _testVideoDetailsScreen(
            video: _video(),
            sessionFactory: () => session,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final l10n = await S.delegate.load(const Locale('en'));
      final downloadButton = tester.widget<IconButton>(
        find.byWidgetPredicate(
          (widget) => widget is IconButton && widget.tooltip == l10n.download,
        ),
      );
      expect(downloadButton.onPressed, isNull);
      expect(downloads.lastAddedVideo, isNull);
      client.detailsCompleter!.complete(client.detailsResult);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(l10n.download));
      await tester.pumpAndSettle();

      expect(identical(downloads.lastAddedVideo, parsedVideo), isTrue);
      expect(downloads.lastAddedVideo?.releaseDate, '2025-01-02');
      expect(downloads.lastAddedVideo?.actors.single.label, 'Parsed actor');
      expect(downloads.lastAddedVideo?.tags.single.label, 'Parsed tag');
      expect(downloads.lastAddedVideo?.hasSubtitles, isTrue);
      expect(downloads.lastAddedVideo?.isUncensored, isTrue);
    },
  );

  _testPlayerWidget(
    'detail layout fits 360px and 1280px windows at 1.3 text scale',
    (tester) async {
      final client = _TestMissavClient(
        VideoDetails(
          video: _video(
            actors: const [
              VideoLink(
                label: 'A performer with a long name',
                url: 'https://missav.ai/cn/actress/fixture',
                kind: VideoLinkKind.actor,
              ),
            ],
            tags: const [
              VideoLink(
                label: 'A category with a longer name',
                url: 'https://missav.ai/cn/genre/fixture',
                kind: VideoLinkKind.category,
              ),
            ],
          ),
          description: 'A fixture description that exercises wrapping.',
          metadata: const {'Studio': 'A studio with a longer name'},
          related: [
            for (var index = 0; index < 4; index++)
              VideoItem(
                id: 'related-$index',
                title: 'Related fixture video $index',
                pageUrl: 'https://missav.ai/cn/related-$index',
              ),
          ],
          streams: const [
            VideoStream(label: 'Auto', url: 'https://cdn.example/video.m3u8'),
          ],
        ),
      );
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);
      final session = _FakePlaybackSession();

      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _testVideoDetailsScreen(
            video: _video(),
            sessionFactory: () => session,
          ),
          textScale: 1.3,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      tester.view.physicalSize = const Size(1280, 900);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    },
  );

  _testPlayerWidget('sleep timer completion suppresses related auto next', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'video_player_v1_repeat_mode': VideoPlayerRepeatMode.related.index,
    });
    final library = VideoLibrary(
      preferences: await SharedPreferences.getInstance(),
      historyDatabase: FakeLocalHistoryDatabase(),
    );
    await library.initialize();
    final timer = VideoSleepTimer.shared;
    timer.cancel();
    timer.setAction(VideoSleepTimerAction.pause);
    timer.setFinishCurrentVideo(true);
    final session = _FakePlaybackSession();
    var relatedCalls = 0;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: S.supportedLocales,
        localizationsDelegates: S.localizationsDelegates,
        home: Scaffold(
          body: VideoPlaybackPanel(
            videoId: 'dvd-1',
            library: library,
            streams: _details().streams,
            sessionFactory: () => session,
            platform: _TestVideoPlayerPlatform(),
            onPlayNextRelated: () async {
              relatedCalls++;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = await S.delegate.load(const Locale('en'));
    await tester.tap(find.byTooltip(l10n.videoPlay));
    await tester.pumpAndSettle();

    timer.start(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 2));
    expect(timer.waitingForCompletion, isTrue);
    session.complete();
    await tester.pumpAndSettle();

    expect(relatedCalls, 0);
    expect(session.pauseCount, 1);
    timer.cancel();
    timer.setFinishCurrentVideo(false);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  _testPlayerWidget(
    'finish current sleep timer pauses single loop until pause completes',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      final library = await _testLibrary();
      await (await SharedPreferences.getInstance()).setInt(
        'video_player_v1_repeat_mode',
        VideoPlayerRepeatMode.single.index,
      );
      final timer = VideoSleepTimer.shared;
      timer.cancel();
      timer.setAction(VideoSleepTimerAction.pause);
      timer.setFinishCurrentVideo(false);
      final session = _FakeAdvancedPlaybackSession();
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: S.supportedLocales,
          localizationsDelegates: S.localizationsDelegates,
          home: Scaffold(
            body: VideoPlaybackPanel(
              videoId: 'dvd-1',
              library: library,
              streams: _details().streams,
              sessionFactory: () => session,
              platform: _FakeDesktopPiPPlatform(initiallyInPip: false),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(session.loopModes.last, isTrue);

      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoPlay));
      await tester.pumpAndSettle();
      timer.setFinishCurrentVideo(true);
      timer.start(const Duration(milliseconds: 1));
      await tester.pump(const Duration(milliseconds: 2));
      expect(timer.waitingForCompletion, isTrue);
      expect(session.loopModes.last, isFalse);

      session.complete();
      await tester.pumpAndSettle();
      expect(session.pauseCount, 1);
      expect(timer.actionInProgress, isFalse);
      expect(session.loopModes.last, isTrue);
      timer.cancel();
      timer.setFinishCurrentVideo(false);
      expect(tester.takeException(), isNull);
    },
  );

  for (final fullscreen in [false, true]) {
    _testPlayerWidget(
      'auto next waits for player menus to close with fullscreen=$fullscreen',
      (tester) async {
        final library = await _testLibrary();
        await (await SharedPreferences.getInstance()).setInt(
          'video_player_v1_repeat_mode',
          VideoPlayerRepeatMode.related.index,
        );
        final session = _FakePlaybackSession();
        var nextCalls = 0;
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en'),
            supportedLocales: S.supportedLocales,
            localizationsDelegates: S.localizationsDelegates,
            home: Scaffold(
              body: VideoPlaybackPanel(
                videoId: 'dvd-1',
                library: library,
                streams: _details().streams,
                sessionFactory: () => session,
                platform: _TestVideoPlayerPlatform(),
                onPlayNextRelated: () async {
                  nextCalls++;
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (fullscreen) {
          await tester.tap(
            find.byKey(const ValueKey('video-fullscreen-control')),
          );
          await tester.pumpAndSettle();
        }
        await _openSettings(tester);
        session.complete();
        await tester.pumpAndSettle();
        expect(nextCalls, 0);

        final s = await S.delegate.load(const Locale('en'));
        await _ensureMoreMenuItemVisible(
          tester,
          find.text(s.videoPlayerSettings),
        );
        await tester.tap(find.text(s.videoPlayerSettings));
        await tester.pumpAndSettle();
        expect(find.byType(VideoPlaybackSettingsScreen), findsOneWidget);
        expect(nextCalls, 0);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(nextCalls, 1);
        session.emitSnapshot(buffering: false);
        await tester.pumpAndSettle();
        expect(nextCalls, 1);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final target in [
    TargetPlatform.windows,
    TargetPlatform.android,
    TargetPlatform.iOS,
  ]) {
    _testPlayerWidget(
      'auto next waits for picture-in-picture to close on $target',
      (tester) async {
        debugDefaultTargetPlatformOverride = target;
        final library = await _testLibrary();
        await (await SharedPreferences.getInstance()).setInt(
          'video_player_v1_repeat_mode',
          VideoPlayerRepeatMode.related.index,
        );
        final session = _FakePlaybackSession();
        final platform = _FakeDesktopPiPPlatform(
          platform: target,
          initiallyInPip: false,
        );
        var nextCalls = 0;
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en'),
            supportedLocales: S.supportedLocales,
            localizationsDelegates: S.localizationsDelegates,
            home: Scaffold(
              body: VideoPlaybackPanel(
                videoId: 'dvd-1',
                library: library,
                streams: _details().streams,
                sessionFactory: () => session,
                platform: platform,
                onPlayNextRelated: () async {
                  nextCalls++;
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        platform.startPictureInPicture();
        await tester.pumpAndSettle();
        session.complete();
        await tester.pumpAndSettle();
        expect(nextCalls, 0);

        await platform.exitPictureInPicture();
        await tester.pumpAndSettle();
        expect(nextCalls, 1);
        expect(tester.takeException(), isNull);
      },
    );
  }

  _testPlayerWidget('auto next replaces completed detail routes', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    const first = VideoItem(
      id: 'first',
      title: 'First video',
      pageUrl: 'https://missav.ai/cn/first',
    );
    const second = VideoItem(
      id: 'second',
      title: 'Second video',
      pageUrl: 'https://missav.ai/cn/second',
    );
    const third = VideoItem(
      id: 'third',
      title: 'Third video',
      pageUrl: 'https://missav.ai/cn/third',
    );
    final client = _TestMissavClient(_details())
      ..detailsForVideo = (video) => VideoDetails(
        video: video,
        streams: _details().streams,
        related: switch (video.id) {
          'first' => const [second],
          'second' => const [third],
          _ => const [],
        },
      );
    final library = await _testLibrary();
    await (await SharedPreferences.getInstance()).setInt(
      'video_player_v1_repeat_mode',
      VideoPlayerRepeatMode.related.index,
    );
    final downloads = _TestVideoDownloads(client: client, library: library);
    final sessions = <_FakePlaybackSession>[];

    await tester.pumpWidget(
      _app(
        client,
        library,
        downloads,
        _testVideoDetailsScreen(
          video: first,
          sessionFactory: () {
            final session = _FakePlaybackSession();
            sessions.add(session);
            return session;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(sessions, hasLength(1));

    sessions[0].complete();
    await tester.pumpAndSettle();
    expect(find.byType(VideoDetailsScreen), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Second video'),
      ),
      findsOneWidget,
    );
    expect(sessions, hasLength(2));
    expect(sessions[0].disposeCount, 1);

    sessions[1].complete();
    await tester.pumpAndSettle();
    expect(find.byType(VideoDetailsScreen), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Third video'),
      ),
      findsOneWidget,
    );
    expect(sessions, hasLength(3));
    expect(sessions[1].disposeCount, 1);
    expect(sessions[2].disposeCount, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  _testPlayerWidget(
    'playlist dialog uses source membership and updates remotely',
    (tester) async {
      final client = _TestMissavClient(_details(), loggedIn: true)
        ..playlists = [
          const VideoLink(
            label: 'Fixture playlist',
            url: 'https://missav.ai/cn/playlists',
            kind: VideoLinkKind.playlist,
            sourceKey: 'playlist-key',
            isAdded: false,
          ),
        ];
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);
      final session = _FakePlaybackSession();

      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _testVideoDetailsScreen(
            video: _video(),
            sessionFactory: () => session,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoAddToPlaylist));
      await tester.pumpAndSettle();

      expect(client.playlistsCalls, 1);
      expect(find.text('Fixture playlist'), findsOneWidget);
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      expect(client.addedPlaylists, ['playlist-key']);
      expect(tester.takeException(), isNull);
    },
  );

  _testPlayerWidget(
    'late playlist results do not open a dialog over the next video',
    (tester) async {
      const first = VideoItem(
        id: 'playlist-a',
        title: 'Playlist video A',
        pageUrl: 'https://missav.ai/cn/playlist-a',
      );
      const second = VideoItem(
        id: 'playlist-b',
        title: 'Playlist video B',
        pageUrl: 'https://missav.ai/cn/playlist-b',
      );
      final client =
          _TestMissavClient(
              VideoDetails(
                video: first,
                related: const [second],
                streams: _details().streams,
              ),
              loggedIn: true,
            )
            ..detailsForVideo = ((video) =>
                VideoDetails(video: video, streams: _details().streams))
            ..playlistsCompleter = Completer<List<VideoLink>>();
      final library = await _testLibrary();
      final downloads = _TestVideoDownloads(client: client, library: library);

      await tester.pumpWidget(
        _app(
          client,
          library,
          downloads,
          _testVideoDetailsScreen(
            video: first,
            sessionFactory: () => _FakePlaybackSession(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = await S.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.videoAddToPlaylist));
      await tester.pump();
      expect(client.playlistVideoIds, ['playlist-a']);

      unawaited(
        pushWorkDetailRoute(
          tester.element(find.byType(VideoDetailsScreen)),
          builder: (_) => _testVideoDetailsScreen(
            video: second,
            sessionFactory: () => _FakePlaybackSession(),
          ),
        ),
      );
      await _pumpRouteTransition(tester);
      expect(
        tester
            .widget<VideoDetailsScreen>(find.byType(VideoDetailsScreen))
            .video
            .id,
        second.id,
      );

      client.playlistsCompleter!.complete([
        const VideoLink(
          label: 'Late playlist',
          url: 'https://missav.ai/cn/playlists',
          kind: VideoLinkKind.playlist,
          sourceKey: 'late-playlist',
        ),
      ]);
      await tester.pumpAndSettle();

      expect(find.text('Late playlist'), findsNothing);
      expect(find.byType(CheckboxListTile), findsNothing);
      expect(client.addedPlaylists, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}

Widget _videoDetailsLauncher({
  required VideoPlaybackSessionFactory sessionFactory,
  VideoItem? video,
  VideoItem? alternateVideo,
}) => Builder(
  builder: (context) => Scaffold(
    body: TextButton(
      onPressed: () => unawaited(
        pushWorkDetailRoute(
          context,
          builder: (_) => _testVideoDetailsScreen(
            video: video ?? _video(),
            alternateVideo: alternateVideo,
            sessionFactory: sessionFactory,
          ),
        ),
      ),
      child: const Text('Open video'),
    ),
  ),
);

VideoDetailsScreen _testVideoDetailsScreen({
  Key? key,
  required VideoItem video,
  VideoDownloadTask? downloadedTask,
  VideoItem? alternateVideo,
  VideoPlaybackSessionFactory? sessionFactory,
  VideoPlayerPlatform? platform,
  bool autoPlayVideo = false,
}) => VideoDetailsScreen(
  key: key,
  video: video,
  downloadedTask: downloadedTask,
  alternateVideo: alternateVideo,
  sessionFactory: sessionFactory,
  platformFactory: () => platform ?? _TestVideoPlayerPlatform(),
  autoPlayVideo: autoPlayVideo,
);

Future<void> _pumpStandalonePlayer(
  WidgetTester tester,
  _FakePlaybackSession session, {
  double width = 400,
  double height = 800,
  VideoPlayerPlatform? platform,
  bool bounded = false,
  int? doubleTapSeekSeconds,
  Duration initialPosition = Duration.zero,
  List<VideoStream>? streams,
  Size? playerSize,
  VideoLibrary? configuredLibrary,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final playerLibrary = configuredLibrary ?? await _testLibrary();
  if (doubleTapSeekSeconds != null) {
    await (await SharedPreferences.getInstance()).setInt(
      'video_player_v1_double_tap_seek',
      doubleTapSeekSeconds,
    );
  }
  final playerPlatform = platform ?? _TestVideoPlayerPlatform();
  var fullscreen = false;
  final playerKey = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      supportedLocales: S.supportedLocales,
      localizationsDelegates: S.localizationsDelegates,
      theme: ThemeData(useMaterial3: true),
      home: StatefulBuilder(
        builder: (context, setState) => Scaffold(
          body: Builder(
            builder: (context) {
              final player = VideoPlaybackPanel(
                key: playerKey,
                videoId: 'dvd-1',
                library: playerLibrary,
                title: 'Fixture video',
                streams: streams ?? _details().streams,
                initialPosition: initialPosition,
                sessionFactory: () => session,
                platform: playerPlatform,
                onFullscreenChanged: (value) =>
                    setState(() => fullscreen = value),
              );
              if (fullscreen || bounded) {
                return playerSize == null
                    ? player
                    : Center(
                        child: SizedBox.fromSize(
                          size: playerSize,
                          child: player,
                        ),
                      );
              }
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [player],
                ),
              );
            },
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _loadPlayerScreenshotFonts() async {
  final fontsPath =
      '${File(Platform.resolvedExecutable).parent.parent.parent.path}/material_fonts';
  final fonts = Directory(fontsPath).listSync().whereType<File>();
  for (final font in const [
    (family: 'Roboto', fileName: 'roboto-regular.ttf'),
    (family: 'MaterialIcons', fileName: 'materialicons-regular.otf'),
  ]) {
    final bytes = fonts
        .singleWhere(
          (file) => file.uri.pathSegments.last.toLowerCase() == font.fileName,
        )
        .readAsBytesSync();
    await (FontLoader(
      font.family,
    )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
  }
}

Future<void> _openSettings(WidgetTester tester) async {
  if (_responsiveSheet().evaluate().isNotEmpty) return;
  await tester.tap(find.byKey(const ValueKey('video-player-more-menu')));
  await tester.pumpAndSettle();
}

Future<void> _closeSettings(WidgetTester tester) async {
  final sheet = _responsiveSheet();
  if (sheet.evaluate().isEmpty) return;
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
  expect(sheet, findsNothing);
}

Finder _responsiveSheet() =>
    find.byKey(const ValueKey('responsive-sheet-surface'));

Future<void> _ensureMoreMenuItemVisible(
  WidgetTester tester,
  Finder target,
) async {
  final sheet = _responsiveSheet();
  final scrollable = find
      .descendant(of: sheet, matching: find.byType(Scrollable))
      .first;
  final sheetTarget = find.descendant(of: sheet, matching: target);
  tester.state<ScrollableState>(scrollable).position.jumpTo(0);
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    sheetTarget,
    tester.getRect(sheet).height / 3,
    scrollable: scrollable,
  );
  await tester.ensureVisible(sheetTarget);
  await tester.pumpAndSettle();
}

Future<void> _chooseSetting(WidgetTester tester, String label) async {
  final s = await S.delegate.load(const Locale('en'));
  final separator = label.indexOf(': ');
  final value = separator < 0 ? label : label.substring(separator + 2);
  if (label.startsWith('${s.videoQuality}: ')) {
    await _openSettings(tester);
    final qualityOption = find.descendant(
      of: _responsiveSheet(),
      matching: find.byTooltip(s.videoQuality),
    );
    await _ensureMoreMenuItemVisible(tester, find.byTooltip(s.videoQuality));
    await tester.tap(qualityOption);
    await tester.pumpAndSettle();
    await tester.tap(
      find.ancestor(
        of: find.text(value),
        matching: find.byType(PopupMenuItem<int>),
      ),
    );
  } else if (label.startsWith('${s.playbackSpeed}: ')) {
    await _closeSettings(tester);
    await tester.tap(find.byTooltip(s.playbackSpeed));
    await tester.pumpAndSettle();
    await tester.tap(
      find.ancestor(
        of: find.text(value.replaceAll('×', 'X')),
        matching: find.byType(PopupMenuItem<double>),
      ),
    );
  } else if (label.startsWith('${s.videoPlayerSubtitleTrack}: ')) {
    await _closeSettings(tester);
    await tester.tap(find.byTooltip(s.videoPlayerSubtitleTrack));
    await tester.pumpAndSettle();
    await tester.tap(
      find.ancestor(
        of: find.text(label),
        matching: find.byType(PopupMenuItem<String>),
      ),
    );
  } else {
    await _openSettings(tester);
    final setting = find.text(label);
    await _ensureMoreMenuItemVisible(tester, setting);
    await tester.tap(setting);
  }
  await tester.pump(const Duration(milliseconds: 350));
}

Future<void> _doubleTap(WidgetTester tester, Finder target) async {
  final position = tester.getCenter(target);
  await tester.tapAt(position);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tapAt(position);
}

Future<void> _selectVideoSource(
  WidgetTester tester,
  S s,
  String sourceKey,
) async {
  await tester.tap(find.byTooltip(s.switchVideoSource));
  await tester.pumpAndSettle();
  await tester.tap(
    find.byWidgetPredicate(
      (widget) =>
          widget is CheckedPopupMenuItem<String> && widget.value == sourceKey,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapGestureSurface(WidgetTester tester, Finder surface) async {
  final rect = tester.getRect(surface);
  await tester.tapAt(Offset(rect.center.dx, rect.top + rect.height * .2));
}

class _TestNavigationAuth extends StateNotifier<AuthState>
    implements AuthNotifier {
  _TestNavigationAuth() : super(const AuthState());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _app(
  _TestMissavClient client,
  VideoLibrary library,
  VideoDownloads downloads,
  Widget home, {
  Locale locale = const Locale('en'),
  double textScale = 1,
  ThemeData? theme,
  AudioTrack? audioTrack,
  JableClient? jableClient,
  bool? jableVerificationResult,
  List<String>? jableVerificationUrls,
  List<String>? missavAccountVerificationUrls,
  bool completeMissavWebLogin = false,
  AppNavigationController? appNavigationController,
  FakeLocalFavoritesDatabase? localFavoritesDatabase,
}) => ProviderScope(
  overrides: [
    if (appNavigationController != null)
      authProvider.overrideWith((ref) => _TestNavigationAuth()),
    videoClientProvider.overrideWith((ref) => client),
    videoSelectedSourceProvider.overrideWith((ref) => 'missav'),
    jableVideoClientProvider.overrideWith((ref) {
      final sourceClient = jableClient ?? JableClient();
      ref.onDispose(sourceClient.dispose);
      return sourceClient;
    }),
    if (missavAccountVerificationUrls != null)
      missavAccountVerifierProvider.overrideWithValue((
        _,
        _, {
        required sourceUrl,
      }) async {
        missavAccountVerificationUrls.add(sourceUrl);
        return (verified: false, signedIn: false);
      }),
    if (completeMissavWebLogin)
      missavAccountLoginProvider.overrideWithValue((_, _) async {
        client.completeWebLogin();
        return true;
      }),
    if (jableVerificationResult != null)
      jableAccessVerifierProvider.overrideWithValue((
        _,
        _, {
        required sourceUrl,
        requireLogin = false,
      }) async {
        expect(requireLogin, isFalse);
        jableVerificationUrls?.add(sourceUrl);
        return jableVerificationResult;
      }),
    videoLibraryProvider.overrideWith((ref) => library),
    videoDownloadsProvider.overrideWith((ref) => downloads),
    localFavoritesDatabaseProvider.overrideWithValue(
      localFavoritesDatabase ?? FakeLocalFavoritesDatabase(),
    ),
    currentTrackProvider.overrideWith((ref) => Stream.value(audioTrack)),
    if (audioTrack != null) ...[
      isTrackLoadingProvider.overrideWith((ref) => Stream.value(false)),
      positionProvider.overrideWith((ref) => Stream.value(Duration.zero)),
      durationProvider.overrideWith(
        (ref) => Stream.value(const Duration(minutes: 4)),
      ),
      playerStateProvider.overrideWith(
        (ref) => Stream.value(PlayerState(false, ProcessingState.ready)),
      ),
      queueProvider.overrideWith((ref) => Stream.value([audioTrack])),
      manualSkipAvailabilityProvider.overrideWith(
        (ref) => Stream.value(ManualSkipAvailability.unavailable),
      ),
      lyricAutoLoaderProvider.overrideWith((ref) {}),
    ],
  ],
  child: MaterialApp(
    locale: locale,
    supportedLocales: S.supportedLocales,
    localizationsDelegates: S.localizationsDelegates,
    theme: theme ?? ThemeData(useMaterial3: true),
    navigatorObservers: [
      if (appNavigationController != null) appNavigationController,
    ],
    builder: (context, child) {
      final navigation = appNavigationController;
      return MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: navigation == null
            ? child!
            : AppNavigationShell(controller: navigation, child: child!),
      );
    },
    home: home,
  ),
);

class _FailOnceVideoHistoryDatabase extends FakeLocalHistoryDatabase {
  bool _failed = false;
  LocalHistoryEntry? failedEntry;

  @override
  Future<void> save(LocalHistoryType type, LocalHistoryEntry entry) async {
    if (!_failed) {
      _failed = true;
      failedEntry = entry;
      throw StateError('history write failed');
    }
    await super.save(type, entry);
  }
}

Future<VideoLibrary> _testLibrary({
  double? volume,
  Duration? position,
  FakeLocalHistoryDatabase? historyDatabase,
}) async {
  SharedPreferences.setMockInitialValues({
    if (volume != null) 'video_volume_v1': volume,
  });
  final library = VideoLibrary(
    preferences: await SharedPreferences.getInstance(),
    historyDatabase: historyDatabase ?? FakeLocalHistoryDatabase(),
  );
  await library.initialize();
  if (position != null) await library.savePosition('dvd-1', position);
  return library;
}

VideoItem _video({
  List<VideoLink> actors = const [],
  List<VideoLink> tags = const [],
}) => VideoItem(
  id: 'dvd-1',
  title: 'Fixture video',
  pageUrl: 'https://missav.ai/cn/dvd-1',
  actors: actors,
  tags: tags,
);

VideoDetails _details({
  bool isFavorite = false,
  String description = '',
  Map<String, String> metadata = const {},
  List<VideoLink> tags = const [],
}) => VideoDetails(
  video: _video(tags: tags),
  description: description,
  metadata: metadata,
  streams: const [
    VideoStream(label: 'Auto', url: 'https://cdn.example/video.m3u8'),
    VideoStream(label: '720p', url: 'https://cdn.example/video-720.m3u8'),
  ],
  sourceId: 'source-id',
  isFavorite: isFavorite,
);

class _TestPlaybackJableClient extends JableClient {
  int detailsCalls = 0;
  VideoItem? requestedVideo;
  VideoCatalogPage? searchPage;
  Object? searchError;
  final List<String> searchQueries = [];
  String? _languageTag;
  String? searchLanguageTag;

  @override
  bool setLocale(String languageTag) {
    _languageTag = languageTag;
    return super.setLocale(languageTag);
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<VideoCatalogPage> search(String query) async {
    searchLanguageTag = _languageTag;
    searchQueries.add(query);
    if (searchError case final error?) {
      searchError = null;
      throw error;
    }
    return searchPage ??
        VideoCatalogPage(
          title: 'Search results',
          url: 'https://jable.tv/search/$query',
        );
  }

  @override
  Future<VideoDetails> details(
    VideoItem item, {
    FutureOr<void> Function(VideoDetails)? onReady,
    bool includeAccountState = true,
  }) async {
    detailsCalls++;
    requestedVideo = item;
    final details = VideoDetails(
      video: item,
      streams: const [
        VideoStream(label: 'Auto', url: 'https://cdn.example/jable.m3u8'),
      ],
    );
    await onReady?.call(details);
    return details;
  }
}

class _TestMissavClient extends MissavClient {
  _TestMissavClient(
    this.detailsResult, {
    this.loggedIn = false,
    this.initializeError,
  });

  VideoDetails detailsResult;
  VideoDetails? readyDetails;
  bool loggedIn;
  bool savedSession = false;
  final Object? initializeError;
  CancelToken? lastDetailsToken;
  CancelToken? lastRelatedToken;
  String? _accountName;
  final List<bool> actorFavoriteChanges = [];
  final List<bool> videoFavoriteChanges = [];
  Future<bool> Function()? accountRestore;
  Future<void>? favoriteResponse;
  MissavVerificationRequiredException? mediaError;
  Completer<VideoDetails>? detailsCompleter;
  Completer<VideoDetails>? supplementCompleter;
  VideoDetails Function(VideoItem video)? detailsForVideo;
  String? _languageTag;
  String? detailsLanguageTag;

  @override
  bool setLocale(String languageTag) {
    _languageTag = languageTag;
    return super.setLocale(languageTag);
  }

  int initializeCalls = 0;
  int detailsCalls = 0;
  int supplementCalls = 0;
  int playlistsCalls = 0;
  final List<String> playlistVideoIds = [];
  List<VideoLink> playlists = [];
  Completer<List<VideoLink>>? playlistsCompleter;
  final List<String> addedPlaylists = [];
  final List<String> browsedUrls = [];
  int _generation = 0;

  @override
  int get sessionGeneration => _generation;

  void reconnect() {
    _generation++;
    detailsResult = VideoDetails(
      video: _video(),
      streams: const [
        VideoStream(label: 'Auto', url: 'http://127.0.0.1:1235/video.m3u8'),
      ],
    );
    notifyListeners();
  }

  @override
  String get homeUrl => 'https://missav.ai/cn';

  @override
  Future<VideoStream> prepareMediaStream(
    VideoItem video,
    VideoStream stream,
  ) async {
    if (mediaError case final error?) throw error;
    return stream;
  }

  @override
  Future<VideoStream> prepareMediaStreamWithCancellation(
    VideoItem video,
    VideoStream stream,
    RemoteAssetCancellation cancellation,
  ) async {
    if (mediaError case final error?) throw error;
    return stream;
  }

  @override
  bool get isLoggedIn => loggedIn;

  @override
  bool get hasRestorableSession => savedSession || super.hasRestorableSession;

  @override
  String? get accountName => _accountName;

  @override
  Future<bool> restoreAccount({bool recheck = false}) =>
      accountRestore?.call() ?? super.restoreAccount(recheck: recheck);

  void switchAccount({required bool isFavorite}) {
    loggedIn = true;
    _accountName = 'Account B';
    detailsResult = _details(isFavorite: isFavorite);
    notifyListeners();
  }

  void completeWebLogin() {
    _generation++;
    final anonymous = detailsResult;
    loggedIn = true;
    _accountName = 'Account B';
    detailsResult = VideoDetails(
      video: anonymous.video,
      sourceId: anonymous.sourceId,
      streams: anonymous.streams,
      isFavorite: false,
    );
    notifyListeners();
  }

  @override
  Future<void> initialize() async {
    initializeCalls++;
    if (initializeError != null) throw initializeError!;
  }

  @override
  Future<VideoCatalogPage> browse(
    String url, {
    CancelToken? cancelToken,
    void Function(VideoCatalogPage page)? onParsed,
  }) async {
    browsedUrls.add(url);
    final page = VideoCatalogPage(title: url, url: url);
    onParsed?.call(page);
    return page;
  }

  @override
  Future<VideoDetails> details(
    VideoItem item, {
    FutureOr<void> Function(VideoDetails)? onReady,
    bool includeAccountState = true,
    CancelToken? cancelToken,
  }) async {
    detailsCalls++;
    detailsLanguageTag = _languageTag;
    lastDetailsToken = cancelToken;
    if (readyDetails case final preview?) await onReady?.call(preview);
    final completer = detailsCompleter;
    if (completer != null) return completer.future;
    return detailsForVideo?.call(item) ?? detailsResult;
  }

  @override
  Future<VideoDetails> supplementDetails(
    VideoDetails details, {
    FutureOr<void> Function(VideoDetails)? onReady,
    CancelToken? cancelToken,
  }) async {
    supplementCalls++;
    return supplementCompleter?.future ?? Future.value(detailsResult);
  }

  @override
  Future<List<VideoItem>> loadRelatedRecommendations(
    VideoItem video, {
    CancelToken? cancelToken,
  }) async {
    lastRelatedToken = cancelToken;
    return (detailsForVideo?.call(video) ?? detailsResult).related;
  }

  @override
  Future<List<VideoLink>> playlistsFor(VideoItem item) {
    playlistsCalls++;
    playlistVideoIds.add(item.id);
    return playlistsCompleter?.future ?? Future.value(playlists);
  }

  @override
  Future<void> addToPlaylist(VideoLink playlist, VideoItem item) async {
    addedPlaylists.add(playlist.sourceKey!);
  }

  @override
  Future<void> setActorFavorite(VideoLink actor, bool favorite) async {
    actorFavoriteChanges.add(favorite);
  }

  @override
  Future<void> setVideoFavorite(VideoDetails details, bool favorite) async {
    videoFavoriteChanges.add(favorite);
    await favoriteResponse;
  }
}

class _TestVideoDownloads extends VideoDownloads {
  _TestVideoDownloads({
    required super.client,
    required super.library,
    this.task,
  });

  VideoDownloadTask? task;
  VideoItem? lastAddedVideo;

  void completeDownload() {
    task = task!.copyWith(status: VideoDownloadStatus.completed, progress: 1);
    notifyListeners();
  }

  void moveLocalFile(String path) {
    task = task!.copyWith(localPath: path);
    notifyListeners();
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<VideoDownloadTask> add(VideoItem video, VideoStream stream) async {
    lastAddedVideo = video;
    return VideoDownloadTask(
      id: video.id,
      video: video,
      quality: stream.label,
      isHls: stream.url.endsWith('.m3u8'),
      status: VideoDownloadStatus.queued,
    );
  }

  @override
  VideoDownloadTask? forVideo(String videoId) =>
      task?.id == videoId ? task : null;

  @override
  List<VideoDownloadTask> get tasks => task == null ? const [] : [task!];
}

class _FakePlaybackSession implements VideoPlaybackSession {
  _FakePlaybackSession() {
    _testPlaybackSessions.add(this);
  }

  final ValueNotifier<VideoPlaybackSnapshot> _snapshot = ValueNotifier(
    const VideoPlaybackSnapshot(),
  );
  bool attached = false;
  int loadStreamCount = 0;
  int loadFileCount = 0;
  int playCount = 0;
  int pauseCount = 0;
  int disposeCount = 0;
  int seekCount = 0;
  int surfaceBuildCount = 0;
  int surfaceMountCount = 0;
  int surfaceDisposeCount = 0;
  Duration lastPosition = Duration.zero;
  double lastVolume = 0;
  double lastRate = 1;
  final List<double> rateChanges = [];
  final List<Duration> requestedPositions = [];
  String? localPath;
  String? lastStreamUrl;
  Completer<void>? nextLoadCompleter;
  Completer<void>? nextRateCompleter;
  Object? nextLoadError;
  Duration? nextLoadPosition;
  bool resetPositionOnError = false;
  String? selectedAudioTrack;
  String? selectedSubtitleTrack;
  final Completer<void> disposed = Completer<void>();

  void emitError(String error) {
    _snapshot.value = _snapshot.value.copyWith(error: error, buffering: true);
  }

  void complete() {
    _snapshot.value = _snapshot.value.copyWith(completed: true, playing: false);
  }

  void emitSnapshot({
    Duration? position,
    Duration? duration,
    bool? playing,
    bool? buffering,
    Duration? bufferPosition,
    List<VideoPlaybackTrack>? audioTracks,
    String? selectedAudioTrackId,
    List<VideoPlaybackTrack>? subtitleTracks,
  }) {
    _snapshot.value = _snapshot.value.copyWith(
      position: position,
      duration: duration,
      playing: playing,
      buffering: buffering,
      bufferPosition: bufferPosition,
      audioTracks: audioTracks,
      selectedAudioTrackId: selectedAudioTrackId,
      subtitleTracks: subtitleTracks,
    );
  }

  @override
  ValueListenable<VideoPlaybackSnapshot> get snapshot {
    attached = true;
    return _snapshot;
  }

  @override
  Widget buildSurface({required double aspectRatio}) {
    surfaceBuildCount++;
    return _FakeVideoSurface(session: this);
  }

  @override
  Future<void> loadStream(
    VideoStream stream, {
    required Duration position,
    required double volume,
  }) async {
    loadStreamCount++;
    requestedPositions.add(position);
    lastStreamUrl = stream.url;
    lastPosition = position;
    lastVolume = volume;
    _snapshot.value = _snapshot.value.copyWith(clearError: true);
    final loadCompleter = nextLoadCompleter;
    nextLoadCompleter = null;
    if (loadCompleter != null) await loadCompleter.future;
    final error = nextLoadError;
    nextLoadError = null;
    if (error != null) {
      if (resetPositionOnError) {
        _snapshot.value = _snapshot.value.copyWith(position: Duration.zero);
      }
      throw error;
    }
    final loadedPosition = nextLoadPosition ?? position;
    nextLoadPosition = null;
    _snapshot.value = _snapshot.value.copyWith(
      position: loadedPosition,
      duration: const Duration(minutes: 3),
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
    localPath = path;
    lastPosition = position;
    lastVolume = volume;
    _snapshot.value = _snapshot.value.copyWith(
      position: position,
      duration: const Duration(minutes: 3),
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
    seekCount++;
    lastPosition = position;
    _snapshot.value = _snapshot.value.copyWith(position: position);
  }

  @override
  Future<void> setRate(double rate) async {
    final rateCompleter = nextRateCompleter;
    nextRateCompleter = null;
    if (rateCompleter != null) await rateCompleter.future;
    rateChanges.add(rate);
    lastRate = rate;
    _snapshot.value = _snapshot.value.copyWith(rate: rate);
  }

  @override
  Future<void> setVolume(double volume) async {
    lastVolume = volume;
  }

  @override
  Future<void> selectAudioTrack(String id) async {
    selectedAudioTrack = id;
    _snapshot.value = _snapshot.value.copyWith(selectedAudioTrackId: id);
  }

  @override
  Future<void> selectSubtitleTrack(String id) async {
    selectedSubtitleTrack = id;
  }

  @override
  Future<void> dispose() async {
    disposeCount++;
    _snapshot.dispose();
    if (!disposed.isCompleted) disposed.complete();
  }
}

class _DelayedSeekPlaybackSession extends _FakePlaybackSession {
  Completer<void>? nextSeekCompleter;

  @override
  Future<void> seek(Duration position) async {
    seekCount++;
    lastPosition = position;
    final completer = nextSeekCompleter;
    nextSeekCompleter = null;
    if (completer != null) await completer.future;
  }
}

class _PauseGatedPlaybackSession extends _DelayedSeekPlaybackSession {
  Completer<void>? nextPauseCompleter;

  @override
  Future<void> pause() async {
    final completer = nextPauseCompleter;
    nextPauseCompleter = null;
    if (completer != null) await completer.future;
    await super.pause();
  }
}

class _FakeVideoSurface extends StatefulWidget {
  const _FakeVideoSurface({required this.session});

  final _FakePlaybackSession session;

  @override
  State<_FakeVideoSurface> createState() => _FakeVideoSurfaceState();
}

class _FakeVideoSurfaceState extends State<_FakeVideoSurface> {
  @override
  void initState() {
    super.initState();
    widget.session.surfaceMountCount++;
  }

  @override
  void dispose() {
    widget.session.surfaceDisposeCount++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const ColoredBox(
    key: ValueKey('fake-video-surface'),
    color: Colors.black,
  );
}

class _FakeAdvancedPlaybackSession extends _FakePlaybackSession
    implements VideoPlaybackAdvancedSession {
  _FakeAdvancedPlaybackSession({this.sourceAspectRatio = 16 / 9});

  final loopModes = <bool>[];
  final superResolutionModes = <VideoSuperResolution>[];
  int clearExternalSubtitleCount = 0;
  String? externalSubtitlePath;

  @override
  VideoController get videoController => _FakeVideoController();

  @override
  final double sourceAspectRatio;

  @override
  VideoPlaybackInfo get playbackInfo => (
    resolution: null,
    videoCodec: null,
    frameRate: null,
    videoBitrate: null,
    audioCodec: null,
    audioFormat: null,
  );

  @override
  Widget buildConfiguredSurface({
    required double? aspectRatio,
    required BoxFit fit,
    required SubtitleViewConfiguration subtitleViewConfiguration,
  }) => ClipRect(
    child: FittedBox(
      fit: fit,
      child: SizedBox(
        width: (aspectRatio ?? sourceAspectRatio) * 100,
        height: 100,
        child: buildSurface(aspectRatio: aspectRatio ?? sourceAspectRatio),
      ),
    ),
  );

  @override
  Future<Uint8List?> takeScreenshot() async => null;

  @override
  Future<void> setLoopSingle(bool enabled) async {
    loopModes.add(enabled);
  }

  @override
  Future<void> setSubtitleOffset(double seconds) async {}

  @override
  Future<void> loadExternalSubtitle(
    String path, {
    required String title,
  }) async {
    externalSubtitlePath = path;
  }

  @override
  Future<void> clearExternalSubtitle() async {
    clearExternalSubtitleCount++;
    externalSubtitlePath = null;
  }

  @override
  Future<void> setSuperResolution(VideoSuperResolution mode) async {
    superResolutionModes.add(mode);
  }
}

class _FakeVideoController extends Fake implements VideoController {}

class _FakeDesktopPiPPlatform extends VideoPlayerPlatform {
  _FakeDesktopPiPPlatform({
    TargetPlatform platform = TargetPlatform.windows,
    this._initiallyInPip = true,
  }) : super(platform: platform);

  final bool _initiallyInPip;

  final ValueNotifier<bool> _pictureInPicture = ValueNotifier(false);
  int exitCount = 0;
  final nativeFullscreenChanges = <bool>[];
  bool nativeFullscreen = false;
  bool? _fullscreenBeforePictureInPicture;
  Completer<void>? nextFullscreenCompleter;
  bool _disposed = false;

  @override
  ValueListenable<bool> get pictureInPicture => _pictureInPicture;

  @override
  bool get supportsPictureInPicture => true;

  @override
  Future<void> initialize() async {
    if (_initiallyInPip) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_disposed) _pictureInPicture.value = true;
      });
    }
  }

  void startPictureInPicture() {
    _fullscreenBeforePictureInPicture ??= nativeFullscreen;
    _pictureInPicture.value = true;
  }

  @override
  Future<void> exitPictureInPicture() async {
    exitCount++;
    _pictureInPicture.value = false;
    final fullscreen = _fullscreenBeforePictureInPicture;
    if (fullscreen != null) nativeFullscreen = fullscreen;
    _fullscreenBeforePictureInPicture = null;
  }

  @override
  Future<void> setNativeFullscreen(bool enabled) async {
    nativeFullscreenChanges.add(enabled);
    nativeFullscreen = enabled;
    if (enabled) {
      final transition = nextFullscreenCompleter;
      nextFullscreenCompleter = null;
      await transition?.future;
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _pictureInPicture.dispose();
  }
}

class _TestVideoPlayerPlatform extends VideoPlayerPlatform {
  final ValueNotifier<bool> _pictureInPicture = ValueNotifier(false);
  final List<bool> fullscreenStatusBarChanges = [];
  double brightness = 0.5;
  bool alwaysOnTop = false;
  Orientation? windowOrientation;
  Completer<void>? fullscreenStatusBarCompleter;

  @override
  Future<Orientation?> waitForWindowLayout() async => windowOrientation;

  @override
  ValueListenable<bool> get pictureInPicture => _pictureInPicture;

  @override
  bool get supportsBrightness => true;

  @override
  bool get supportsPictureInPicture => false;

  @override
  bool get supportsSystemBrightness => false;

  @override
  bool get supportsBatteryStatus => false;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> isAlwaysOnTop() async => alwaysOnTop;

  @override
  Future<void> setAlwaysOnTop(bool enabled) async {
    alwaysOnTop = enabled;
  }

  @override
  Future<void> setNativeFullscreen(bool enabled) async {}

  @override
  Future<void> setFullscreenStatusBarHidden(bool hidden) async {
    fullscreenStatusBarChanges.add(hidden);
    if (hidden) await fullscreenStatusBarCompleter?.future;
  }

  @override
  Future<double> getBrightness() async => brightness;

  @override
  Future<void> setBrightness(double value) async {
    brightness = value;
  }

  @override
  Future<void> setKeepScreenOn(bool enabled) async {}

  @override
  Future<void> setBackgroundPlayback(bool enabled) async {}

  @override
  Future<void> setAutoPictureInPicture(
    bool enabled, {
    double aspectRatio = 16 / 9,
  }) async {}

  @override
  Future<void> setGravityOrientation(bool enabled) async {}

  @override
  Future<void> dispose() async {
    _pictureInPicture.dispose();
  }
}

class _ToggleDesktopPiPPlatform extends _FakeDesktopPiPPlatform {
  _ToggleDesktopPiPPlatform() : super(initiallyInPip: false);

  @override
  Future<bool> enterPictureInPicture(
    VideoController controller, {
    required double aspectRatio,
  }) async {
    startPictureInPicture();
    return true;
  }
}

class _DelayedAndroidPiPPlatform extends _TestVideoPlayerPlatform {
  Completer<bool>? nextEnter;
  int enterCalls = 0;
  bool autoPictureInPictureEnabled = false;

  @override
  bool get supportsPictureInPicture => true;

  @override
  Future<void> attachVideoController(VideoController controller) async {}

  @override
  Future<void> setAutoPictureInPicture(
    bool enabled, {
    double aspectRatio = 16 / 9,
  }) async {
    autoPictureInPictureEnabled = enabled;
  }

  @override
  Future<bool> enterPictureInPicture(
    VideoController controller, {
    required double aspectRatio,
  }) async {
    enterCalls++;
    final gate = nextEnter;
    nextEnter = null;
    final entered = await gate?.future ?? false;
    if (entered) _pictureInPicture.value = true;
    return entered;
  }

  @override
  Future<void> exitPictureInPicture() async {
    _pictureInPicture.value = false;
  }
}

class _GatedAutoPiPPlatform extends _TestVideoPlayerPlatform {
  final Completer<void> autoPipGate = Completer<void>();
  bool autoPictureInPictureEnabled = false;
  int autoPipCalls = 0;
  bool? lastEnabled;

  @override
  bool get supportsPictureInPicture => true;

  @override
  Future<void> attachVideoController(VideoController controller) async {}

  @override
  Future<void> setAutoPictureInPicture(
    bool enabled, {
    double aspectRatio = 16 / 9,
  }) async {
    autoPipCalls++;
    lastEnabled = enabled;
    await autoPipGate.future;
    autoPictureInPictureEnabled = enabled;
  }
}
