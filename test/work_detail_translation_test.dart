import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iroru/l10n/app_localizations.dart';
import 'package:iroru/src/models/audio_tap_playlist_mode.dart';
import 'package:iroru/src/models/audio_track.dart';
import 'package:iroru/src/models/work.dart';
import 'package:iroru/src/providers/audio_provider.dart';
import 'package:iroru/src/providers/auth_provider.dart';
import 'package:iroru/src/providers/lyric_provider.dart';
import 'package:iroru/src/providers/settings_provider.dart';
import 'package:iroru/src/screens/offline_work_detail_screen.dart';
import 'package:iroru/src/screens/work_detail_screen.dart';
import 'package:iroru/src/services/audio_player_service.dart';
import 'package:iroru/src/services/kikoeru_api_service.dart'
    show KikoeruApiService;
import 'package:iroru/src/services/storage_service.dart';
import 'package:iroru/src/utils/chinese_script_converter.dart';
import 'package:iroru/src/utils/theme.dart';
import 'package:iroru/src/widgets/offline_file_explorer_widget.dart';
import 'package:iroru/src/widgets/file_explorer_widget.dart';
import 'package:iroru/src/widgets/tab_page_motion.dart';
import 'package:iroru/src/widgets/text_preview_screen.dart';
import 'package:iroru/src/widgets/translation_toggle_button.dart';
import 'package:iroru/src/widgets/work_detail/work_title_header.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

class _NoImageCache extends Fake implements BaseCacheManager {
  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) => const Stream.empty();
}

class _Auth extends AuthNotifier {
  _Auth() : super(KikoeruApiService()) {
    state = const AuthState();
  }
}

class _OnlineApi extends KikoeruApiService {
  _OnlineApi(
    this.title, {
    this.pendingWork,
    this.lang = 'CHI_HANS',
    this.tracks = const [],
    this.refreshedTitle,
  });

  final String title;
  final Completer<Map<String, dynamic>>? pendingWork;
  final String? lang;
  final List<dynamic> tracks;
  final String? refreshedTitle;
  int workRequests = 0;
  bool workCompleted = false;

  @override
  Future<Map<String, dynamic>> getWork(
    int id, {
    bool forceRefresh = false,
    CancelToken? cancelToken,
  }) async {
    workRequests++;
    final response = pendingWork != null && !forceRefresh
        ? await pendingWork!.future
        : {
            'id': id,
            'title': forceRefresh ? refreshedTitle ?? title : title,
            'lang': lang,
          };
    workCompleted = true;
    return response;
  }

  @override
  Future<List<dynamic>> getWorkTracks(
    int id, {
    bool forceRefresh = false,
  }) async => tracks;
}

class _UnusedAudioPlayerService extends Fake implements AudioPlayerService {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.isMethod &&
        invocation.memberName == #updatePreloadThreshold) {
      return null;
    }
    if (invocation.isMethod) return Future<void>.value();
    return super.noSuchMethod(invocation);
  }
}

class _CapturingAudioPlayerController extends AudioPlayerController {
  _CapturingAudioPlayerController(super.service, super.ref);

  List<AudioTrack>? queuedTracks;
  int? startIndex;
  Work? queuedWork;
  AudioTapPlaylistMode? playlistMode;

  @override
  Future<void> playTracks(
    List<AudioTrack> tracks, {
    int startIndex = 0,
    Work? work,
    AudioTapPlaylistMode? playlistMode,
  }) async {
    queuedTracks = List<AudioTrack>.of(tracks);
    this.startIndex = startIndex;
    queuedWork = work;
    this.playlistMode = playlistMode;
  }
}

String _cache(String translation) => jsonEncode({
  'translation': translation,
  'timestamp': DateTime.now().millisecondsSinceEpoch,
});

Future<void> _pumpUntil(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 300 && !ready(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(ready(), isTrue);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late BaseCacheManager previousCacheManager;
  late Directory appDocuments;
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  setUpAll(() async {
    // Load assets outside widget tests so their cached futures use the real clock.
    await convertChineseScript('', toTraditional: false);
    await convertChineseScript('', toTraditional: true);
  });
  setUp(() async {
    appDocuments = await Directory.systemTemp.createTemp('work-translation-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          channel,
          (_) async => appDocuments.path,
        );
    previousCacheManager = CachedNetworkImageProvider.defaultCacheManager;
    CachedNetworkImageProvider.defaultCacheManager = _NoImageCache();
  });
  tearDown(() async {
    CachedNetworkImageProvider.defaultCacheManager = previousCacheManager;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    await appDocuments.delete(recursive: true);
  });

  const scenarios =
      <({bool automatic, TranslationTargetLanguage targetLanguage})>[
        (automatic: false, targetLanguage: TranslationTargetLanguage.english),
        (automatic: true, targetLanguage: TranslationTargetLanguage.english),
        (automatic: false, targetLanguage: TranslationTargetLanguage.zhHans),
        (automatic: true, targetLanguage: TranslationTargetLanguage.zhHans),
        (automatic: false, targetLanguage: TranslationTargetLanguage.zhHant),
        (automatic: true, targetLanguage: TranslationTargetLanguage.zhHant),
      ];
  for (final scenario in scenarios) {
    final automatic = scenario.automatic;
    final targetLanguage = scenario.targetLanguage;
    final targetCode = targetLanguage == TranslationTargetLanguage.zhHans
        ? 'zh_Hans'
        : targetLanguage == TranslationTargetLanguage.zhHant
        ? 'zh_Hant'
        : 'en';
    final shouldAutoTranslate = automatic;
    testWidgets('details target=${targetLanguage.value}, auto=$automatic', (
      tester,
    ) async {
      const title = '作品タイトル';
      const audioTitle = '音声.wav';
      const folder = '資料';
      const subtitleTitle = '音声.srt';
      const expandedNames = 'メモ.md\n非表示';
      const source = '1\n00:00:00,000 --> 00:00:01,000\n字幕';
      final directory = Directory.systemTemp.createTempSync(
        'detail-translation-',
      );
      File('${directory.path}/$audioTitle').writeAsBytesSync([]);
      File('${directory.path}/$subtitleTitle').writeAsStringSync(source);
      Directory('${directory.path}/$folder/非表示').createSync(recursive: true);
      File('${directory.path}/$folder/メモ.md').writeAsStringSync('memo');
      File('${directory.path}/$folder/非表示/秘密.md').writeAsStringSync('secret');
      SharedPreferences.setMockInitialValues({
        StorageService.customDownloadPathKey: directory.path,
        'locale_language': 'en',
        TranslationLanguagePreferencesNotifier.keyTargetLanguage:
            targetLanguage.value,
        AutoTranslateWorkDetailsNotifier.preferenceKey: automatic,
        AutoSaveTranslatedLyricsNotifier.preferenceKey: false,
        'translation_cache_ja_${targetCode}_${title.hashCode}': _cache(
          'Translated work',
        ),
        'translation_cache_ja_${targetCode}_${audioTitle.hashCode}': _cache(
          'Translated track.wav',
        ),
        'translation_cache_ja_${targetCode}_${'$folder\n$subtitleTitle'.hashCode}':
            _cache('Translated folder\nTranslated track.srt'),
        'translation_cache_ja_${targetCode}_${expandedNames.hashCode}': _cache(
          'Translated memo.md\nTranslated nested folder',
        ),
        'translation_cache_subtitle_auto_${targetCode}_${source.hashCode}': _cache(
          'Translated subtitle',
        ),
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
      final navigator = GlobalKey<NavigatorState>();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        await tester.runAsync(() => directory.delete(recursive: true));
      });
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            navigatorKey: navigator,
            locale: const Locale('en'),
            theme: AppTheme.lightTheme(null),
            localizationsDelegates: S.localizationsDelegates,
            supportedLocales: S.supportedLocales,
            home: const Scaffold(body: Text('Home')),
          ),
        ),
      );
      final route = MaterialPageRoute<void>(
        builder: (_) => OfflineWorkDetailScreen(
          work: const Work(id: 810, title: title, lang: 'JPN'),
          localWorkDirPath: directory.path,
          fileTree: const [
            {'type': 'audio', 'title': audioTitle, 'hash': 'track'},
            {
              'type': 'folder',
              'title': folder,
              'children': [
                {'type': 'text', 'title': 'メモ.md', 'hash': 'memo'},
                {
                  'type': 'folder',
                  'title': '非表示',
                  'children': [
                    {'type': 'text', 'title': '秘密.md', 'hash': 'secret'},
                  ],
                },
              ],
            },
            {'type': 'text', 'title': subtitleTitle, 'hash': 'subtitle'},
          ],
        ),
      );
      navigator.currentState!.push(route);
      await tester.pump();
      expect(
        tester
            .widget<WorkTitleHeader>(
              find.byType(WorkTitleHeader, skipOffstage: false),
            )
            .showTranslation,
        isFalse,
      );
      expect(find.byType(OfflineFileExplorerWidget), findsNothing);
      await tester.pump(route.transitionDuration);
      await _pumpUntil(
        tester,
        () => container.read(fileListControllerProvider).workId == 810,
      );
      if (!shouldAutoTranslate) {
        expect(
          tester
              .widget<WorkTitleHeader>(find.byType(WorkTitleHeader))
              .showTranslation,
          isFalse,
        );
        await tester.tap(find.byType(InlineTranslationButton));
      }
      await _pumpUntil(
        tester,
        () =>
            tester
                .widget<WorkTitleHeader>(find.byType(WorkTitleHeader))
                .displayTitle ==
            'Translated work',
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('work-resource-files-tab')),
      );
      await _pumpUntil(
        tester,
        () => find.text('Translated track.wav').evaluate().isNotEmpty,
      );
      expect(find.byType(TranslationToggleButton), findsNothing);
      await tester.tap(
        find.byKey(const ValueKey('work-audio-subtitle-$audioTitle')),
      );
      await _pumpUntil(
        tester,
        () => find.byType(TextPreviewScreen).evaluate().isNotEmpty,
      );
      expect(
        tester
            .widget<TextPreviewScreen>(find.byType(TextPreviewScreen))
            .autoTranslate,
        isTrue,
      );
      expect(
        tester.widget<TextPreviewScreen>(find.byType(TextPreviewScreen)).title,
        subtitleTitle,
      );
      navigator.currentState!.pop();
      await _pumpUntil(
        tester,
        () => find.byType(TextPreviewScreen).evaluate().isEmpty,
      );
      await tester.tap(find.byKey(const ValueKey('work-resource-files-tab')));
      await _pumpUntil(
        tester,
        () => find.text('Translated folder').evaluate().isNotEmpty,
      );
      expect(find.text('Translated memo.md'), findsNothing);
      await tester.tap(find.text('Translated folder'));
      await _pumpUntil(
        tester,
        () => find.text('Translated nested folder').evaluate().isNotEmpty,
      );
      expect(find.text('Translated memo.md'), findsOneWidget);
      expect(find.text('秘密.md'), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'translation_cache_ja_${targetCode}_${'秘密.md'.hashCode}',
        _cache('Translated secret.md'),
      );
      await tester.tap(find.text('Translated nested folder'));
      await _pumpUntil(
        tester,
        () => find.text('Translated secret.md').evaluate().isNotEmpty,
      );
      await tester.scrollUntilVisible(
        find.byType(InlineTranslationButton),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byType(InlineTranslationButton));
      await tester.pump();
      expect(
        tester
            .widget<WorkTitleHeader>(find.byType(WorkTitleHeader))
            .displayTitle,
        title,
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('work-resource-files-tab')),
      );
      expect(find.text('秘密.md'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('work-resource-audio-tab')));
      await tester.pump();
      await tester.pump(tabPageDuration);
      expect(find.text(audioTitle).hitTestable(), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('work-audio-subtitle-$audioTitle')),
      );
      await _pumpUntil(
        tester,
        () => find.byType(TextPreviewScreen).evaluate().isNotEmpty,
      );
      expect(
        tester
            .widget<TextPreviewScreen>(find.byType(TextPreviewScreen))
            .autoTranslate,
        isFalse,
      );
      await _pumpUntil(tester, () {
        final content = find.byKey(const ValueKey('text-preview-content'));
        return content.evaluate().isNotEmpty &&
            tester.widget<SelectableText>(content).data == source;
      });
      expect(
        File('${directory.path}/$subtitleTitle').readAsStringSync(),
        source,
      );
      expect(tester.takeException(), isNull);
    });
  }

  for (final online in [false, true]) {
    for (final automatic in [false, true]) {
      for (final chinese in [
        (lang: 'CHI_HANT', source: '環境音', target: 'zh_hans', expected: '环境音'),
        (lang: 'CHI_HANS', source: '后面', target: 'zh_hant', expected: '後面'),
        (lang: 'CHI_HANS', source: '后面', target: 'zh_hans', expected: '后面'),
        (lang: 'CHI_HANT', source: '環境音', target: 'zh_hant', expected: '環境音'),
      ]) {
        testWidgets(
          'Chinese details online=$online auto=$automatic ${chinese.lang}->${chinese.target}',
          (tester) async {
            final directory = Directory.systemTemp.createTempSync(
              'chinese-details-',
            );
            final filename = '${chinese.source}.wav';
            File('${directory.path}/$filename').writeAsBytesSync([]);
            final tracks = [
              {'type': 'audio', 'title': filename, 'hash': 'track'},
            ];
            final sourceCode = chinese.lang == 'CHI_HANS' ? 'zh-cn' : 'zh-tw';
            final targetCode = chinese.target == 'zh_hans'
                ? 'zh_Hans'
                : 'zh_Hant';
            SharedPreferences.setMockInitialValues({
              StorageService.customDownloadPathKey: directory.path,
              'locale_language': 'en',
              TranslationLanguagePreferencesNotifier.keyTargetLanguage:
                  chinese.target,
              AutoTranslateWorkDetailsNotifier.preferenceKey: automatic,
              'translation_cache_${sourceCode}_${targetCode}_${chinese.source.hashCode}':
                  _cache('Unwanted cached work'),
              'translation_cache_${sourceCode}_${targetCode}_${filename.hashCode}':
                  _cache('Unwanted cached filename.wav'),
            });
            await StorageService.initCritical(
              preferences: await SharedPreferences.getInstance(),
            );
            final api = _OnlineApi(
              chinese.source,
              lang: chinese.lang,
              tracks: tracks,
            );
            final container = ProviderContainer(
              overrides: [
                authProvider.overrideWith((ref) => _Auth()),
                kikoeruApiServiceProvider.overrideWithValue(api),
                currentTrackProvider.overrideWith((ref) => Stream.value(null)),
              ],
            );
            addTearDown(() async {
              await tester.pumpWidget(const SizedBox.shrink());
              container.dispose();
              await tester.runAsync(() => directory.delete(recursive: true));
            });
            final work = Work(
              id: 813,
              title: chinese.source,
              lang: chinese.lang,
            );
            await tester.pumpWidget(
              UncontrolledProviderScope(
                container: container,
                child: MaterialApp(
                  locale: const Locale('en'),
                  theme: AppTheme.lightTheme(null),
                  localizationsDelegates: S.localizationsDelegates,
                  supportedLocales: S.supportedLocales,
                  home: online
                      ? WorkDetailScreen(work: work)
                      : OfflineWorkDetailScreen(
                          work: work,
                          fileTree: tracks,
                          localWorkDirPath: directory.path,
                        ),
                ),
              ),
            );
            final appBarTitle = find.descendant(
              of: find.byType(AppBar),
              matching: find.text(work.displayId),
            );
            addTearDown(tester.view.reset);
            for (final size in [const Size(320, 640), const Size(1000, 600)]) {
              tester.view.physicalSize = size;
              tester.view.devicePixelRatio = 1;
              await tester.pump();
              expect(tester.getTopLeft(appBarTitle).dx, closeTo(16, 0.1));
            }
            tester.view.reset();
            await tester.pump();
            await _pumpUntil(
              tester,
              () => online
                  ? find.byType(FileExplorerWidget).evaluate().isNotEmpty
                  : container.read(fileListControllerProvider).workId ==
                        work.id,
            );
            if (!automatic) {
              expect(
                tester
                    .widget<WorkTitleHeader>(find.byType(WorkTitleHeader))
                    .showTranslation,
                isFalse,
              );
              await tester.ensureVisible(find.byType(InlineTranslationButton));
              await tester.tap(find.byType(InlineTranslationButton));
            }
            await _pumpUntil(tester, () {
              final header = tester.widget<WorkTitleHeader>(
                find.byType(WorkTitleHeader),
              );
              return header.showTranslation &&
                  header.displayTitle == chinese.expected &&
                  !header.isTranslating;
            });
            await _pumpUntil(
              tester,
              () => find
                  .byKey(const ValueKey('work-resource-files-tab'))
                  .evaluate()
                  .isNotEmpty,
            );
            await tester.ensureVisible(
              find.byKey(const ValueKey('work-resource-files-tab')),
            );
            await _pumpUntil(
              tester,
              () => find.text('${chinese.expected}.wav').evaluate().isNotEmpty,
            );
            expect(find.text('Unwanted cached filename.wav'), findsNothing);
            await tester.pump(Duration.zero);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }

  for (final online in [false, true]) {
    for (final automatic in [false, true]) {
      for (final scenario in [
        (
          label: 'hiragana filename',
          lang: 'CHI_HANS',
          target: 'zh_hans',
          title: '简体中文作品',
          expectedTitle: '简体中文作品',
          filename: 'こんにちは.wav',
          expectedFilename: '日语文件.wav',
        ),
        (
          label: 'katakana title',
          lang: 'CHI_HANT',
          target: 'zh_hans',
          title: '作品タイトル',
          expectedTitle: '作品标题',
          filename: '環境音.wav',
          expectedFilename: '环境音.wav',
        ),
        (
          label: 'half-width title',
          lang: 'CHI_HANS',
          target: 'zh_hans',
          title: '作品ﾀｲﾄﾙ',
          expectedTitle: '作品标题',
          filename: 'カタカナ.wav',
          expectedFilename: '日语文件.wav',
        ),
        (
          label: 'Japanese target',
          lang: 'CHI_HANS',
          target: 'ja',
          title: '日本語の作品',
          expectedTitle: '日本語の作品',
          filename: 'ﾀｲﾄﾙ.wav',
          expectedFilename: 'ﾀｲﾄﾙ.wav',
        ),
      ]) {
        testWidgets(
          'per-text Kana source online=$online auto=$automatic ${scenario.label}',
          (tester) async {
            final directory = Directory.systemTemp.createTempSync(
              'kana-details-',
            );
            File('${directory.path}/${scenario.filename}').writeAsBytesSync([]);
            final tracks = [
              {'type': 'audio', 'title': scenario.filename, 'hash': 'track'},
            ];
            final sourceCode = scenario.lang == 'CHI_HANS' ? 'zh-cn' : 'zh-tw';
            final targetCode = scenario.target == 'ja' ? 'ja' : 'zh_Hans';
            SharedPreferences.setMockInitialValues({
              StorageService.customDownloadPathKey: directory.path,
              'locale_language': 'en',
              TranslationLanguagePreferencesNotifier.keyTargetLanguage:
                  scenario.target,
              AutoTranslateWorkDetailsNotifier.preferenceKey: automatic,
              'translation_cache_${sourceCode}_${targetCode}_${scenario.title.hashCode}':
                  _cache('Wrong work-language title'),
              'translation_cache_${sourceCode}_${targetCode}_${scenario.filename.hashCode}':
                  _cache('Wrong work-language filename'),
              'translation_cache_ja_${targetCode}_${scenario.title.hashCode}':
                  _cache(
                    scenario.target == 'ja'
                        ? 'Wrong Japanese title'
                        : scenario.expectedTitle,
                  ),
              'translation_cache_ja_${targetCode}_${scenario.filename.hashCode}':
                  _cache(
                    scenario.target == 'ja'
                        ? 'Wrong Japanese filename'
                        : scenario.expectedFilename,
                  ),
            });
            await StorageService.initCritical(
              preferences: await SharedPreferences.getInstance(),
            );
            final api = _OnlineApi(
              scenario.title,
              lang: scenario.lang,
              tracks: tracks,
            );
            final container = ProviderContainer(
              overrides: [
                authProvider.overrideWith((ref) => _Auth()),
                kikoeruApiServiceProvider.overrideWithValue(api),
                currentTrackProvider.overrideWith((ref) => Stream.value(null)),
              ],
            );
            addTearDown(() async {
              await tester.pumpWidget(const SizedBox.shrink());
              container.dispose();
              await tester.runAsync(() => directory.delete(recursive: true));
            });
            final work = Work(
              id: 817,
              title: scenario.title,
              lang: scenario.lang,
            );
            await tester.pumpWidget(
              UncontrolledProviderScope(
                container: container,
                child: MaterialApp(
                  locale: const Locale('en'),
                  theme: AppTheme.lightTheme(null),
                  localizationsDelegates: S.localizationsDelegates,
                  supportedLocales: S.supportedLocales,
                  home: online
                      ? WorkDetailScreen(work: work)
                      : OfflineWorkDetailScreen(
                          work: work,
                          fileTree: tracks,
                          localWorkDirPath: directory.path,
                        ),
                ),
              ),
            );
            await _pumpUntil(
              tester,
              () => online
                  ? api.workCompleted &&
                        find.byType(FileExplorerWidget).evaluate().isNotEmpty
                  : container.read(fileListControllerProvider).workId ==
                        work.id,
            );
            if (!automatic) {
              expect(
                tester
                    .widget<WorkTitleHeader>(find.byType(WorkTitleHeader))
                    .showTranslation,
                isFalse,
              );
              await tester.ensureVisible(find.byType(InlineTranslationButton));
              await tester.tap(find.byType(InlineTranslationButton));
            }
            await _pumpUntil(tester, () {
              final header = tester.widget<WorkTitleHeader>(
                find.byType(WorkTitleHeader),
              );
              return header.showTranslation &&
                  !header.isTranslating &&
                  header.displayTitle == scenario.expectedTitle;
            });
            await _pumpUntil(
              tester,
              () => find
                  .byKey(const ValueKey('work-resource-files-tab'))
                  .evaluate()
                  .isNotEmpty,
            );
            await tester.ensureVisible(
              find.byKey(const ValueKey('work-resource-files-tab')),
            );
            await _pumpUntil(
              tester,
              () => find.text(scenario.expectedFilename).evaluate().isNotEmpty,
            );
            await tester.pump(const Duration(milliseconds: 16));
            expect(find.text('Wrong work-language filename'), findsNothing);
            expect(find.text('Wrong Japanese filename'), findsNothing);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }

  for (final pending in [
    (automatic: false, leaveEarly: false, initialLang: null),
    (automatic: true, leaveEarly: false, initialLang: null),
    (automatic: false, leaveEarly: true, initialLang: null),
    (automatic: true, leaveEarly: false, initialLang: 'ENG'),
    (automatic: true, leaveEarly: false, initialLang: 'CHI_HANS'),
  ]) {
    testWidgets(
      'pending language metadata auto=${pending.automatic} leave=${pending.leaveEarly} initial=${pending.initialLang}',
      (tester) async {
        const title = '環境音';
        const filename = '環境音.wav';
        final response = Completer<Map<String, dynamic>>();
        SharedPreferences.setMockInitialValues({
          'locale_language': 'en',
          TranslationLanguagePreferencesNotifier.keyTargetLanguage: 'zh_hans',
          AutoTranslateWorkDetailsNotifier.preferenceKey: pending.automatic,
          'translation_cache_auto_zh_Hans_${title.hashCode}': _cache(
            'Premature translated title',
          ),
          'translation_cache_auto_zh_Hans_${filename.hashCode}': _cache(
            'Premature translated filename',
          ),
          'translation_cache_en_zh_Hans_${title.hashCode}': _cache(
            'Known English title',
          ),
          'translation_cache_en_zh_Hans_${filename.hashCode}': _cache(
            'Known English filename',
          ),
        });
        await StorageService.initCritical(
          preferences: await SharedPreferences.getInstance(),
        );
        final api = _OnlineApi(
          title,
          pendingWork: response,
          tracks: const [
            {'type': 'audio', 'title': filename, 'hash': 'track'},
          ],
        );
        final container = ProviderContainer(
          overrides: [
            authProvider.overrideWith((ref) => _Auth()),
            kikoeruApiServiceProvider.overrideWithValue(api),
            currentTrackProvider.overrideWith((ref) => Stream.value(null)),
          ],
        );
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          container.dispose();
        });
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: S.localizationsDelegates,
              supportedLocales: S.supportedLocales,
              home: WorkDetailScreen(
                work: Work(id: 814, title: title, lang: pending.initialLang),
              ),
            ),
          ),
        );
        await _pumpUntil(
          tester,
          () =>
              api.workRequests == 1 &&
              find.byType(FileExplorerWidget).evaluate().isNotEmpty,
        );
        if (!pending.automatic) {
          await tester.ensureVisible(find.byType(InlineTranslationButton));
          await tester.tap(find.byType(InlineTranslationButton));
        }
        // A pending manual translation animates its progress indicator.
        await tester.pump(const Duration(milliseconds: 100));
        if (pending.initialLang != 'ENG') {
          expect(
            tester
                .widget<WorkTitleHeader>(find.byType(WorkTitleHeader))
                .displayTitle,
            title,
          );
        } else {
          await _pumpUntil(
            tester,
            () =>
                tester
                    .widget<WorkTitleHeader>(find.byType(WorkTitleHeader))
                    .displayTitle ==
                'Known English title',
          );
        }
        expect(find.text('Premature translated filename'), findsNothing);
        if (pending.leaveEarly) {
          await tester.pumpWidget(const SizedBox.shrink());
        }
        response.complete({'id': 814, 'title': title, 'lang': 'CHI_HANT'});
        await _pumpUntil(tester, () => api.workCompleted);
        if (!pending.leaveEarly) {
          await _pumpUntil(
            tester,
            () =>
                tester
                    .widget<WorkTitleHeader>(find.byType(WorkTitleHeader))
                    .displayTitle ==
                '环境音',
          );
          await tester.ensureVisible(
            find.byKey(const ValueKey('work-resource-files-tab')),
          );
          await _pumpUntil(
            tester,
            () => find.text('环境音.wav').evaluate().isNotEmpty,
          );
        } else {
          final prefs = await SharedPreferences.getInstance();
          expect(
            prefs.getKeys().where(
              (key) => key.startsWith('translation_cache_opencc_'),
            ),
            isEmpty,
          );
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'online automatic translation preserves simplified Chinese before cache',
    (tester) async {
      const title = '简体中文作品';
      SharedPreferences.setMockInitialValues({
        'locale_language': 'en',
        TranslationLanguagePreferencesNotifier.keyTargetLanguage:
            TranslationTargetLanguage.zhHans.value,
        AutoTranslateWorkDetailsNotifier.preferenceKey: true,
        'translation_cache_zh-cn_zh_Hans_${title.hashCode}': _cache(
          'Unwanted cached work',
        ),
      });
      await StorageService.initCritical(
        preferences: await SharedPreferences.getInstance(),
      );
      final api = _OnlineApi(title);
      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith((ref) => _Auth()),
          kikoeruApiServiceProvider.overrideWithValue(api),
          currentTrackProvider.overrideWith((ref) => Stream.value(null)),
        ],
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
      });
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: S.localizationsDelegates,
            supportedLocales: S.supportedLocales,
            home: WorkDetailScreen(
              work: Work(id: 811, title: title, lang: 'CHI_HANS'),
            ),
          ),
        ),
      );
      await _pumpUntil(tester, () => api.workRequests == 1);
      await _pumpUntil(tester, () {
        final header = tester.widget<WorkTitleHeader>(
          find.byType(WorkTitleHeader),
        );
        return header.showTranslation && !header.isTranslating;
      });
      await tester.pumpAndSettle();
      final header = tester.widget<WorkTitleHeader>(
        find.byType(WorkTitleHeader),
      );
      expect(header.showTranslation, isTrue);
      expect(header.displayTitle, title);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'online details wait for missing language metadata before auto translation',
    (tester) async {
      const initialTitle = '仮タイトル';
      const detailedTitle = '作品タイトル';
      final workResponse = Completer<Map<String, dynamic>>();
      SharedPreferences.setMockInitialValues({
        'locale_language': 'en',
        TranslationLanguagePreferencesNotifier.keyTargetLanguage:
            TranslationTargetLanguage.zhHans.value,
        AutoTranslateWorkDetailsNotifier.preferenceKey: true,
        'translation_cache_ja_zh_Hans_${initialTitle.hashCode}': _cache(
          'Translated initial work',
        ),
        'translation_cache_ja_zh_Hans_${detailedTitle.hashCode}': _cache(
          'Translated work',
        ),
      });
      await StorageService.initCritical(
        preferences: await SharedPreferences.getInstance(),
      );
      final api = _OnlineApi(initialTitle, pendingWork: workResponse);
      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith((ref) => _Auth()),
          kikoeruApiServiceProvider.overrideWithValue(api),
          currentTrackProvider.overrideWith((ref) => Stream.value(null)),
        ],
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
      });
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: S.localizationsDelegates,
            supportedLocales: S.supportedLocales,
            home: WorkDetailScreen(work: Work(id: 812, title: initialTitle)),
          ),
        ),
      );
      await _pumpUntil(tester, () => api.workRequests == 1);
      await tester.pumpAndSettle();
      expect(api.workCompleted, isFalse);
      expect(
        tester
            .widget<WorkTitleHeader>(find.byType(WorkTitleHeader))
            .showTranslation,
        isFalse,
      );

      workResponse.complete({
        'id': 812,
        'title': detailedTitle,
        'lang': 'CHI_HANS',
      });
      await _pumpUntil(tester, () => api.workCompleted);
      await _pumpUntil(
        tester,
        () =>
            tester
                .widget<WorkTitleHeader>(find.byType(WorkTitleHeader))
                .displayTitle ==
            'Translated work',
      );
      await tester.pumpAndSettle();
      var header = tester.widget<WorkTitleHeader>(find.byType(WorkTitleHeader));
      expect(header.showTranslation, isTrue);
      expect(header.displayTitle, 'Translated work');

      await tester.ensureVisible(find.byType(InlineTranslationButton));
      await tester.tap(find.byType(InlineTranslationButton));
      await _pumpUntil(
        tester,
        () => !tester
            .widget<WorkTitleHeader>(find.byType(WorkTitleHeader))
            .showTranslation,
      );
      header = tester.widget<WorkTitleHeader>(find.byType(WorkTitleHeader));
      expect(header.showTranslation, isFalse);
      expect(header.displayTitle, detailedTitle);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'online initial detail retitles a translated same-language work',
    (tester) async {
      const initialTitle = '初期タイトル';
      const detailedTitle = '詳細タイトル';
      const initialTranslation = 'Initial title';
      const detailedTranslation = 'Detailed title';
      final workResponse = Completer<Map<String, dynamic>>();
      SharedPreferences.setMockInitialValues({
        'locale_language': 'en',
        TranslationLanguagePreferencesNotifier.keyTargetLanguage:
            TranslationTargetLanguage.english.value,
        AutoTranslateWorkDetailsNotifier.preferenceKey: false,
        'translation_cache_ja_en_${initialTitle.hashCode}': _cache(
          initialTranslation,
        ),
        'translation_cache_ja_en_${detailedTitle.hashCode}': _cache(
          detailedTranslation,
        ),
      });
      await StorageService.initCritical(
        preferences: await SharedPreferences.getInstance(),
      );
      final api = _OnlineApi(
        initialTitle,
        lang: 'JPN',
        pendingWork: workResponse,
      );
      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith((ref) => _Auth()),
          kikoeruApiServiceProvider.overrideWithValue(api),
          currentTrackProvider.overrideWith((ref) => Stream.value(null)),
        ],
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: S.localizationsDelegates,
            supportedLocales: S.supportedLocales,
            home: WorkDetailScreen(
              work: Work(id: 815, title: initialTitle, lang: 'JPN'),
            ),
          ),
        ),
      );
      await _pumpUntil(tester, () => api.workRequests == 1);
      await _pumpUntil(
        tester,
        () => find.byType(InlineTranslationButton).evaluate().isNotEmpty,
      );
      await tester.ensureVisible(find.byType(InlineTranslationButton));
      await tester.tap(find.byType(InlineTranslationButton));
      await _pumpUntil(
        tester,
        () =>
            tester
                .widget<WorkTitleHeader>(find.byType(WorkTitleHeader))
                .displayTitle ==
            initialTranslation,
      );

      workResponse.complete({'id': 815, 'title': detailedTitle, 'lang': 'JPN'});
      await _pumpUntil(tester, () => api.workCompleted);
      await _pumpUntil(
        tester,
        () =>
            tester
                .widget<WorkTitleHeader>(find.byType(WorkTitleHeader))
                .displayTitle ==
            detailedTranslation,
      );
      expect(
        tester.widget<WorkTitleHeader>(find.byType(WorkTitleHeader)).title,
        detailedTitle,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('online same-language title refresh replaces its translation', (
    tester,
  ) async {
    const initialTitle = '初期タイトル';
    const refreshedTitle = '更新タイトル';
    const initialTranslation = 'Initial title';
    const refreshedTranslation = 'Refreshed title';
    SharedPreferences.setMockInitialValues({
      'locale_language': 'en',
      TranslationLanguagePreferencesNotifier.keyTargetLanguage:
          TranslationTargetLanguage.english.value,
      AutoTranslateWorkDetailsNotifier.preferenceKey: false,
      'translation_cache_ja_en_${initialTitle.hashCode}': _cache(
        initialTranslation,
      ),
      'translation_cache_ja_en_${refreshedTitle.hashCode}': _cache(
        refreshedTranslation,
      ),
    });
    await StorageService.initCritical(
      preferences: await SharedPreferences.getInstance(),
    );
    final api = _OnlineApi(
      initialTitle,
      lang: 'JPN',
      refreshedTitle: refreshedTitle,
    );
    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith((ref) => _Auth()),
        kikoeruApiServiceProvider.overrideWithValue(api),
        currentTrackProvider.overrideWith((ref) => Stream.value(null)),
      ],
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: WorkDetailScreen(
            work: Work(id: 816, title: initialTitle, lang: 'JPN'),
          ),
        ),
      ),
    );
    await _pumpUntil(tester, () => api.workRequests == 1);
    await _pumpUntil(
      tester,
      () => find.byType(InlineTranslationButton).evaluate().isNotEmpty,
    );
    await tester.ensureVisible(find.byType(InlineTranslationButton));
    await tester.tap(find.byType(InlineTranslationButton));
    await _pumpUntil(
      tester,
      () =>
          tester
              .widget<WorkTitleHeader>(find.byType(WorkTitleHeader))
              .displayTitle ==
          initialTranslation,
    );

    var refreshCompleted = false;
    final refresh = tester
        .widget<RefreshIndicator>(find.byType(RefreshIndicator))
        .onRefresh()
        .then<void>(
          (_) {
            refreshCompleted = true;
          },
          onError: (Object error, StackTrace stackTrace) {
            refreshCompleted = true;
            Error.throwWithStackTrace(error, stackTrace);
          },
        );
    await _pumpUntil(tester, () => api.workRequests == 2 && refreshCompleted);
    await refresh;
    await _pumpUntil(
      tester,
      () =>
          tester
              .widget<WorkTitleHeader>(find.byType(WorkTitleHeader))
              .displayTitle ==
          refreshedTranslation,
    );
    expect(
      tester.widget<WorkTitleHeader>(find.byType(WorkTitleHeader)).title,
      refreshedTitle,
    );
    expect(tester.takeException(), isNull);
  });

  for (final online in [false, true]) {
    for (final automatic in [false, true]) {
      testWidgets(
        'playback queue keeps translated names and original identity online=$online auto=$automatic',
        (tester) async {
          const workId = 818;
          const title = '作品タイトル';
          const translatedWork = 'Translated work';
          const audioTitle = '音声.wav';
          const translatedAudio = 'Translated audio.wav';
          const audioHash = 'audio-track-hash';
          const mediaUrl = 'https://media.example.invalid/work/audio/音声.wav';
          final directory = Directory.systemTemp.createTempSync(
            'detail-queue-translation-',
          );
          File('${directory.path}/$audioTitle').writeAsBytesSync([]);
          final audioFile = {
            'type': 'audio',
            'title': audioTitle,
            'hash': audioHash,
            'mediaStreamUrl': mediaUrl,
          };
          SharedPreferences.setMockInitialValues({
            StorageService.customDownloadPathKey: directory.path,
            'locale_language': 'en',
            TranslationLanguagePreferencesNotifier.keyTargetLanguage:
                TranslationTargetLanguage.english.value,
            AutoTranslateWorkDetailsNotifier.preferenceKey: automatic,
            AutoSaveTranslatedLyricsNotifier.preferenceKey: false,
            'translation_cache_ja_en_${title.hashCode}': _cache(
              translatedWork,
            ),
            'translation_cache_ja_en_${audioTitle.hashCode}': _cache(
              translatedAudio,
            ),
          });
          await StorageService.initCritical(
            preferences: await SharedPreferences.getInstance(),
          );

          final api = _OnlineApi(
            title,
            lang: 'JPN',
            tracks: [audioFile],
          );
          late final _CapturingAudioPlayerController audioController;
          final container = ProviderContainer(
            overrides: [
              authProvider.overrideWith((ref) => _Auth()),
              audioPlayerControllerProvider.overrideWith((ref) {
                audioController = _CapturingAudioPlayerController(
                  _UnusedAudioPlayerService(),
                  ref,
                );
                return audioController;
              }),
              kikoeruApiServiceProvider.overrideWithValue(api),
              currentTrackProvider.overrideWith((ref) => Stream.value(null)),
            ],
          );
          container.read(audioPlayerControllerProvider.notifier);
          await container.read(audioTapPlaylistModeProvider.notifier).getMode();
          addTearDown(() async {
            await tester.pumpWidget(const SizedBox.shrink());
            container.dispose();
            await tester.runAsync(() => directory.delete(recursive: true));
          });

          const work = Work(id: workId, title: title, lang: 'JPN');
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                locale: const Locale('en'),
                theme: AppTheme.lightTheme(null),
                localizationsDelegates: S.localizationsDelegates,
                supportedLocales: S.supportedLocales,
                home: online
                    ? const WorkDetailScreen(work: work)
                    : OfflineWorkDetailScreen(
                        work: work,
                        fileTree: [audioFile],
                        localWorkDirPath: directory.path,
                      ),
              ),
            ),
          );
          await _pumpUntil(
            tester,
            () => online
                ? api.workCompleted &&
                      find.byType(FileExplorerWidget).evaluate().isNotEmpty
                : container.read(fileListControllerProvider).workId == workId,
          );

          if (!automatic) {
            await tester.ensureVisible(find.byType(InlineTranslationButton));
            await tester.tap(find.byType(InlineTranslationButton));
          }
          await _pumpUntil(tester, () {
            final header = tester.widget<WorkTitleHeader>(
              find.byType(WorkTitleHeader),
            );
            return header.showTranslation &&
                header.displayTitle == translatedWork &&
                !header.isTranslating;
          });

          final audioTab = find.byKey(
            const ValueKey('work-resource-audio-tab'),
          );
          await _pumpUntil(
            tester,
            () => audioTab.evaluate().isNotEmpty,
          );
          await tester.ensureVisible(audioTab);
          await tester.tap(audioTab);
          await tester.pump(tabPageDuration);
          final audioRow = find.byKey(
            const ValueKey('work-audio-$audioTitle'),
          );
          await _pumpUntil(
            tester,
            () => find.text(translatedAudio).evaluate().isNotEmpty &&
                audioRow.evaluate().isNotEmpty,
          );
          await tester.ensureVisible(audioRow);
          await tester.tap(audioRow);
          await tester.pump();
          expect(tester.takeException(), isNull);
          await _pumpUntil(tester, () => audioController.queuedTracks != null);
          expect(
            audioController.queuedTracks,
            hasLength(1),
            reason: 'The selected audio should enter the playback queue.',
          );

          final queued = audioController.queuedTracks!.single;
          expect(queued.displayTitle, translatedAudio);
          expect(queued.displayAlbum, translatedWork);
          expect(queued.title, audioTitle);
          expect(queued.translatedTitle, translatedAudio);
          expect(queued.album, title);
          expect(queued.translatedAlbum, translatedWork);
          expect(queued.id, audioHash);
          expect(queued.hash, audioHash);
          expect(queued.workId, workId);
          expect(audioController.startIndex, 0);
          expect(audioController.queuedWork, work);
          expect(audioController.playlistMode, AudioTapPlaylistMode.addToQueue);
          if (online) {
            expect(
              Uri.decodeComponent(Uri.parse(queued.url).path),
              endsWith('/work/audio/$audioTitle'),
            );
          } else {
            expect(queued.url, startsWith('file:'));
            expect(
              p.equals(
                queued.sourcePath!,
                File('${directory.path}/$audioTitle').path,
              ),
              isTrue,
            );
            expect(queued.subtitleWorkDirPath, directory.path);
          }

          if (online && !automatic) {
            await tester.scrollUntilVisible(
              find.byType(InlineTranslationButton),
              -300,
              scrollable: find.byType(Scrollable).first,
            );
            await tester.tap(find.byType(InlineTranslationButton));
            await _pumpUntil(
              tester,
              () => !tester
                  .widget<WorkTitleHeader>(find.byType(WorkTitleHeader))
                  .showTranslation,
            );
            expect(audioController.queuedTracks!.single, queued);
            expect(
              audioController.queuedTracks!.single.displayTitle,
              translatedAudio,
            );
            expect(
              audioController.queuedTracks!.single.displayAlbum,
              translatedWork,
            );
          }

          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
