import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart'
    show BaseCacheManager, FileResponse;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iroru/l10n/app_localizations.dart';
import 'package:iroru/src/models/work.dart';
import 'package:iroru/src/providers/audio_provider.dart';
import 'package:iroru/src/providers/auth_provider.dart';
import 'package:iroru/src/providers/local_favorites_provider.dart';
import 'package:iroru/src/providers/lyric_provider.dart';
import 'package:iroru/src/screens/audio_local_favorites_screen.dart';
import 'package:iroru/src/screens/offline_work_detail_screen.dart';
import 'package:iroru/src/screens/main_screen.dart';
import 'package:iroru/src/services/kikoeru_api_service.dart';
import 'package:iroru/src/services/storage_service.dart';
import 'package:iroru/src/utils/theme.dart';
import 'package:iroru/src/widgets/offline_file_explorer_widget.dart';
import 'package:iroru/src/widgets/app_navigation_scope.dart';
import 'package:iroru/src/widgets/app_navigation_shell.dart';

import 'helpers/fake_local_favorites_database.dart';

class _NoImageCache extends Fake implements BaseCacheManager {
  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) => const Stream.empty();
}

class _Api extends KikoeruApiService {}

class _Auth extends AuthNotifier {
  _Auth() : super(_Api()) {
    state = const AuthState();
  }
}

void main() {
  late BaseCacheManager previousCacheManager;
  setUp(() {
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          channel,
          (_) async => Directory.systemTemp.path,
        );
    previousCacheManager = CachedNetworkImageProvider.defaultCacheManager;
    CachedNetworkImageProvider.defaultCacheManager = _NoImageCache();
  });
  tearDown(() {
    CachedNetworkImageProvider.defaultCacheManager = previousCacheManager;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets(
    'offline details defer local scan and retain missing-folder state',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync(
        'offline-detail-idle-',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final favorites = FakeLocalFavoritesDatabase();
      final container = ProviderContainer(
        overrides: [
          localFavoritesDatabaseProvider.overrideWithValue(favorites),
          authProvider.overrideWith((ref) => _Auth()),
          currentTrackProvider.overrideWith((ref) => Stream.value(null)),
        ],
      );
      addTearDown(container.dispose);
      SharedPreferences.setMockInitialValues({
        StorageService.customDownloadPathKey: directory.path,
      });
      await StorageService.initCritical(
        preferences: await SharedPreferences.getInstance(),
      );

      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            navigatorKey: navigator,
            theme: AppTheme.lightTheme(null),
            localizationsDelegates: S.localizationsDelegates,
            supportedLocales: S.supportedLocales,
            home: const Scaffold(body: Text('Home')),
          ),
        ),
      );

      navigator.currentState!.push<void>(
        MaterialPageRoute<void>(
          builder: (_) => OfflineWorkDetailScreen(
            work: const Work(
              id: 800,
              title: 'Offline work',
              circleId: 1,
              name: 'Known circle',
              vas: [Va(id: 'va', name: 'Known VA')],
              tags: [Tag(id: 987654, name: 'Known tag')],
              release: '2026-09-30',
            ),
            localWorkDirPath: '${directory.path}/missing-work-directory',
            fileTree: const [
              {'type': 'audio', 'title': 'track.mp3', 'hash': 'track'},
            ],
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(
        find.byType(OfflineFileExplorerWidget, skipOffstage: false),
        findsNothing,
      );
      expect(find.text('Known circle', skipOffstage: false), findsOneWidget);
      expect(find.text('Known VA', skipOffstage: false), findsOneWidget);
      expect(find.text('Known tag', skipOffstage: false), findsOneWidget);
      expect(find.text('2026-09-30', skipOffstage: false), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('2026-09-30', skipOffstage: false)).dy,
        lessThan(
          tester.getTopLeft(find.text('Known circle', skipOffstage: false)).dy,
        ),
      );
      expect(container.read(fileListControllerProvider).workId, isNull);
      expect(
        find.byType(OfflineWorkDetailScreen, skipOffstage: false),
        findsOneWidget,
      );
      expect(find.text('RJ800', skipOffstage: false), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byType(OfflineFileExplorerWidget), findsNothing);
      expect(find.text('Known circle'), findsOneWidget);
      expect(find.text('Known VA'), findsOneWidget);
      expect(container.read(fileListControllerProvider).workId, isNull);
      await tester.pump(const Duration(milliseconds: 351));
      await tester.pump();
      await tester.pump();

      expect(find.byType(OfflineFileExplorerWidget), findsOneWidget);
      expect(
        tester.getRect(find.text('RJ800')).left -
            tester.getRect(find.byType(BackButton)).right,
        closeTo(8, 0.1),
      );
      expect(find.text('Known VA'), findsOneWidget);
      final l10n = S.of(tester.element(find.byType(OfflineWorkDetailScreen)));
      final favorite = find.descendant(
        of: find.byType(AppBar),
        matching: find.byTooltip(l10n.addLocalFavorite),
      );
      expect(
        tester.getCenter(favorite).dx,
        greaterThan(tester.getCenter(find.byTooltip(l10n.exportAsZip)).dx),
      );
      await tester.tap(favorite);
      await tester.pump();
      await tester.pump();
      expect(find.byTooltip(l10n.removeLocalFavorite), findsOneWidget);
      final saved = (await favorites.list(LocalFavoriteType.audio)).single;
      expect(saved.id, '800');
      expect(saved.details['offline'], isTrue);
      expect(Work.fromJson(saved.details).tags!.single.name, 'Known tag');
      expect(saved.details, isNot(contains('children')));
      for (
        var i = 0;
        i < 20 && find.text(l10n.workFolderNotExist).evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      await tester.scrollUntilVisible(
        find.text(l10n.workFolderNotExist),
        200,
        maxScrolls: 10,
      );
      expect(find.text(l10n.workFolderNotExist), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets('offline favorites use the downloaded cover and tracks', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final root = Directory.systemTemp.createTempSync('offline-favorite-');
    addTearDown(() => root.deleteSync(recursive: true));
    final directory = Directory(p.join(root.path, 'audio', '801'))
      ..createSync(recursive: true);
    const track = {
      'type': 'audio',
      'title': 'track.mp3',
      'localRelativePath': 'track.mp3',
    };
    File(p.join(directory.path, 'track.mp3')).createSync();
    final cover = File(p.join(directory.path, 'cover.png'));
    cover.writeAsBytesSync(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      ),
    );
    File(p.join(directory.path, 'work_metadata.json')).writeAsStringSync(
      jsonEncode({
        'id': 801,
        'localCoverPath': 'cover.png',
        'children': [track],
      }),
    );
    SharedPreferences.setMockInitialValues({
      StorageService.customDownloadPathKey: root.path,
    });
    await StorageService.initCritical(
      preferences: await SharedPreferences.getInstance(),
    );
    final favorites = FakeLocalFavoritesDatabase();
    await favorites.save(
      LocalFavoriteType.audio,
      const LocalMediaItem(
        id: '801',
        details: {
          'id': 801,
          'source_id': 'RJ00000801',
          'title': 'Saved offline',
          'offline': true,
        },
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localFavoritesDatabaseProvider.overrideWithValue(favorites),
          authProvider.overrideWith((ref) => _Auth()),
          currentTrackProvider.overrideWith((ref) => Stream.value(null)),
        ],
        child: const MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: Scaffold(body: AudioLocalFavoritesScreen()),
        ),
      ),
    );
    Future<void> waitForFileRead(Finder target) async {
      for (var i = 0; i < 30 && target.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(target, findsOneWidget);
    }

    await tester.pumpAndSettle();
    await waitForFileRead(find.image(FileImage(cover)));
    await tester.tap(find.text('Saved offline'));
    final details = find.byType(OfflineWorkDetailScreen);
    await waitForFileRead(details);
    await tester.pump(const Duration(milliseconds: 500));
    await waitForFileRead(
      find.byTooltip(S.of(tester.element(details)).removeLocalFavorite),
    );
    final screen = tester.widget<OfflineWorkDetailScreen>(details);
    expect(find.text('RJ00000801'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(screen.localWorkDirPath, directory.path);
    expect(screen.localCoverPath, cover.path);
    expect(screen.fileTree, [track]);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('offline files publish only after entry is ready', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync(
      'offline-detail-publish-',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    File('${directory.path}/track.mp3').writeAsBytesSync(const []);
    SharedPreferences.setMockInitialValues({
      StorageService.customDownloadPathKey: directory.path,
    });
    await StorageService.initCritical(
      preferences: await SharedPreferences.getInstance(),
    );
    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith((ref) => _Auth()),
        currentTrackProvider.overrideWith((ref) => Stream.value(null)),
      ],
    );
    addTearDown(container.dispose);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          navigatorKey: navigator,
          theme: AppTheme.lightTheme(null),
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: const Scaffold(body: Text('Home')),
        ),
      ),
    );

    final route = MaterialPageRoute<void>(
      builder: (_) => OfflineWorkDetailScreen(
        work: const Work(id: 801, title: 'Offline files'),
        localWorkDirPath: directory.path,
        fileTree: const [
          {
            'type': 'audio',
            'title': 'track.mp3',
            'localRelativePath': 'track.mp3',
            'hash': 'track-hash',
          },
        ],
      ),
    );
    navigator.currentState!.push(route);
    await tester.pump();
    expect(find.byType(OfflineFileExplorerWidget), findsNothing);
    expect(container.read(fileListControllerProvider).workId, isNull);

    await tester.pump(const Duration(milliseconds: 150));
    expect(container.read(fileListControllerProvider).workId, isNull);
    await tester.pump(route.transitionDuration);
    await tester.pump();
    await tester.scrollUntilVisible(
      find.byType(OfflineFileExplorerWidget),
      250,
      maxScrolls: 20,
    );
    for (
      var i = 0;
      i < 30 && container.read(fileListControllerProvider).workId != 801;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }

    final fileList = container.read(fileListControllerProvider);
    expect(fileList.workId, 801);
    expect(fileList.files, hasLength(1));
    expect((fileList.files.single as Map)['title'], 'track.mp3');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('offline route popped during entry does not publish files', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync(
      'offline-detail-pop-',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    File('${directory.path}/track.mp3').writeAsBytesSync(const []);
    SharedPreferences.setMockInitialValues({
      StorageService.customDownloadPathKey: directory.path,
    });
    await StorageService.initCritical(
      preferences: await SharedPreferences.getInstance(),
    );
    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith((ref) => _Auth()),
        currentTrackProvider.overrideWith((ref) => Stream.value(null)),
      ],
    );
    addTearDown(container.dispose);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          navigatorKey: navigator,
          theme: AppTheme.lightTheme(null),
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: const Scaffold(body: Text('Home')),
        ),
      ),
    );
    final route = MaterialPageRoute<void>(
      builder: (_) => OfflineWorkDetailScreen(
        work: const Work(id: 802, title: 'Leaves immediately'),
        localWorkDirPath: directory.path,
        fileTree: const [
          {
            'type': 'audio',
            'title': 'track.mp3',
            'localRelativePath': 'track.mp3',
            'hash': 'track-hash',
          },
        ],
      ),
    );
    navigator.currentState!.push(route);
    await tester.pump();
    navigator.currentState!.pop();
    await tester.pump(route.reverseTransitionDuration);
    await tester.pump();

    expect(container.read(fileListControllerProvider).workId, isNull);
    expect(find.byType(OfflineFileExplorerWidget), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('offline progress dialogs close on the Audio tab navigator', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final directory = Directory.systemTemp.createTempSync(
      'offline-tab-progress-',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    final explorerDirectory = Directory('${directory.path}/explorer')
      ..createSync();
    File('${explorerDirectory.path}/track.mp3').writeAsBytesSync(const []);
    SharedPreferences.setMockInitialValues({
      StorageService.customDownloadPathKey: directory.path,
    });
    await StorageService.initCritical(
      preferences: await SharedPreferences.getInstance(),
    );
    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith((ref) => _Auth()),
        currentTrackProvider.overrideWith((ref) => Stream.value(null)),
      ],
    );
    addTearDown(container.dispose);
    final navigation = AppNavigationController();
    addTearDown(navigation.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.lightTheme(null),
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          navigatorObservers: [navigation],
          builder: (context, child) =>
              AppNavigationShell(controller: navigation, child: child!),
          home: const MainScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    navigation
        .tabNavigator(0)!
        .push<void>(
          MaterialPageRoute<void>(
            builder: (_) => OfflineWorkDetailScreen(
              work: const Work(id: 803, title: 'Missing export'),
              localWorkDirPath: '${directory.path}/missing-export',
              fileTree: const [],
            ),
          ),
        );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final l10n = S.of(tester.element(find.byType(OfflineWorkDetailScreen)));
    await tester.tap(find.byTooltip(l10n.exportAsZip));
    await tester.pump();
    for (
      var i = 0;
      i < 20 && find.byType(AlertDialog).evaluate().isNotEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(find.byType(OfflineWorkDetailScreen), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);

    navigation
        .tabNavigator(0)!
        .push<void>(
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              body: CustomScrollView(
                slivers: [
                  OfflineFileExplorerWidget(
                    work: const Work(id: 804, title: 'Delete file'),
                    fileTree: const [
                      {
                        'type': 'audio',
                        'title': 'track.mp3',
                        'localRelativePath': 'track.mp3',
                        'hash': 'delete-track',
                      },
                    ],
                    localWorkDirPath: explorerDirectory.path,
                  ),
                ],
              ),
            ),
          ),
        );
    await tester.pump(const Duration(milliseconds: 300));
    for (var i = 0; i < 30 && find.text('track.mp3').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    final trackPath = '${explorerDirectory.path}/track.mp3';
    tester
        .widget<IconButton>(
          find.ancestor(
            of: find.byTooltip(l10n.delete),
            matching: find.byType(IconButton),
          ),
        )
        .onPressed!
        .call();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text(l10n.delete),
      ),
    );
    await tester.pump();
    for (var i = 0; i < 30 && File(trackPath).existsSync(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(File(trackPath).existsSync(), isFalse);
    final progressDialog = find.byKey(
      const ValueKey('offline-file-delete-progress'),
    );
    for (var i = 0; i < 100 && progressDialog.evaluate().isNotEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(find.byType(OfflineFileExplorerWidget), findsOneWidget);
    expect(progressDialog, findsNothing);
    expect(tester.takeException(), isNull);
  });
}
