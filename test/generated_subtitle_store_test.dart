import 'dart:ui';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iroru/src/models/audio_track.dart';
import 'package:iroru/src/providers/lyric_provider.dart';
import 'package:iroru/src/providers/settings_provider.dart';
import 'package:iroru/src/services/generated_subtitle_store.dart';
import 'package:iroru/src/services/storage_service.dart';
import 'package:iroru/src/services/subtitle_database.dart';
import 'package:iroru/src/services/subtitle_library_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test(
    'persists exact audio associations through index rebuild without overwriting',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'generated-subtitles-',
      );
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async => directory.path);
      SharedPreferences.setMockInitialValues({});
      await StorageService.initCritical();
      const store = GeneratedSubtitleStore();
      const original = '1\n00:00:01,000 --> 00:00:02,500\nこんにちは\n\n';
      const other = '1\n00:00:04,000 --> 00:00:05,000\nありがとう\n\n';
      const a = AudioTrack(
        id: 'a',
        title: '同名音声.mp3',
        url: 'file:///disc1/voice.mp3',
        sourcePath: '/disc1/voice.mp3',
        workId: 123456,
        hash: 'local:voice.mp3',
      );
      const b = AudioTrack(
        id: 'b',
        title: '同名音声.mp3',
        url: 'file:///disc2/voice.mp3',
        sourcePath: '/disc2/voice.mp3',
        workId: 123456,
        hash: 'local:voice.mp3',
      );
      final c = a.copyWith(workId: 654321);
      try {
        final (aPath, bPath) = await (
          store.save(a, original, cancelToken: CancelToken()),
          store.save(b, other, cancelToken: CancelToken()),
        ).wait;
        final cPath = await store.save(c, other, cancelToken: CancelToken());
        expect({aPath, bPath, cPath}, hasLength(3));
        expect(await File(aPath).readAsString(), original);
        expect(await File(bPath).readAsString(), other);
        final aTranslation = await store.saveTranslation(
          aPath,
          other,
          targetLocale: const Locale('en'),
          cancelToken: CancelToken(),
        );
        final bTranslation = await store.saveTranslation(
          bPath,
          original,
          targetLocale: const Locale('en'),
          cancelToken: CancelToken(),
        );
        expect(aTranslation, isNot(bTranslation));
        expect(await File(aPath).readAsString(), original);
        expect(await File(aTranslation).readAsString(), other);
        final hans = await store.saveTranslation(
          aPath,
          original,
          targetLocale: const Locale('zh'),
          cancelToken: CancelToken(),
        );
        final hant = await store.saveTranslation(
          aPath,
          other,
          targetLocale: const Locale.fromSubtags(
            languageCode: 'zh',
            scriptCode: 'Hant',
          ),
          cancelToken: CancelToken(),
        );
        expect({aTranslation, hans, hant}, hasLength(3));
        expect(
          await store.findTranslation(
            aPath,
            targetLocale: const Locale.fromSubtags(
              languageCode: 'zh',
              scriptCode: 'Hans',
            ),
          ),
          hans,
        );
        expect(
          await store.findTranslation(aPath, targetLocale: const Locale('ja')),
          isNull,
        );
        expect(await File(hant).readAsString(), other);
        final legacy = await File(
          cPath.replaceFirst(RegExp(r'\.srt$'), '.translated.srt'),
        ).writeAsString(original);
        expect(
          await store.findTranslation(cPath, targetLocale: const Locale('en')),
          isNull,
        );
        expect(await legacy.exists(), isTrue);
        expect(
          await store.findTranslation(aPath, targetLocale: const Locale('en')),
          aTranslation,
        );
        final cancelledTranslation = CancelToken()..cancel();
        await expectLater(
          store.saveTranslation(
            cPath,
            original,
            targetLocale: const Locale('en'),
            cancelToken: cancelledTranslation,
          ),
          throwsA(isA<DioException>()),
        );
        expect(
          await store.findTranslation(cPath, targetLocale: const Locale('en')),
          isNull,
        );
        expect(await store.save(a, other, cancelToken: CancelToken()), aPath);
        expect(await File(aPath).readAsString(), original);

        await SubtitleLibraryService.clearCache();
        expect(await const GeneratedSubtitleStore().find(a), aPath);
        expect(await store.find(b), bPath);
        expect(await store.find(c), cPath);
        expect(
          await store.findTranslation(aPath, targetLocale: const Locale('en')),
          aTranslation,
        );
        final association = await SubtitleDatabase.instance.getMeta(
          'generated_audio:${GeneratedSubtitleStore.audioIdentity(a)}',
        );
        expect(
          association,
          startsWith('${GeneratedSubtitleStore.relativeDirectory}/'),
        );
        expect(association, isNot(contains(directory.path)));

        final invalid = await File(
          '${directory.path}/同名音声.srt',
        ).writeAsString('Untimed text');
        final container = ProviderContainer();
        try {
          await container
              .read(subtitleLibraryPriorityProvider.notifier)
              .updatePriority(SubtitleLibraryPriority.lowest);
          await container
              .read(lyricControllerProvider.notifier)
              .loadLyricForTrack(a, [
                {
                  'type': 'text',
                  'title': '同名音声.srt',
                  'localPath': invalid.path,
                },
              ]);
          final loaded = container.read(lyricControllerProvider);
          expect(loaded.source?.localPath, aPath);
          expect(loaded.lyrics.single.text, 'こんにちは');
        } finally {
          container.dispose();
        }

        final cancelled = CancelToken()..cancel();
        final d = a.copyWith(sourcePath: '/disc3/voice.mp3');
        await expectLater(
          store.save(d, original, cancelToken: cancelled),
          throwsA(isA<DioException>()),
        );
        expect(await store.find(d), isNull);
        await File(bPath).delete();
        expect(await store.find(b), isNull);
        await expectLater(
          store.save(d, 'invalid', cancelToken: CancelToken()),
          throwsFormatException,
        );
        expect(await store.find(d), isNull);
      } finally {
        await (await SubtitleDatabase.instance.database).close();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
        await directory.delete(recursive: true);
      }
    },
  );

  test(
    'a real server hash keeps generated subtitles associated across downloads',
    () {
      const streamed = AudioTrack(
        id: 'remote',
        title: '音声.mp3',
        url: 'https://example.test/voice.mp3',
        workId: 123456,
        hash: 'server-audio-hash',
      );
      final downloaded = streamed.copyWith(sourcePath: '/download/音声.mp3');
      expect(
        GeneratedSubtitleStore.audioIdentity(downloaded),
        GeneratedSubtitleStore.audioIdentity(streamed),
      );
    },
  );
}
