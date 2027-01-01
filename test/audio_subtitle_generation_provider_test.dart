import 'dart:ui';
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iroru/src/models/audio_track.dart';
import 'package:iroru/src/models/lyric.dart';
import 'package:iroru/src/models/work.dart';
import 'package:iroru/src/providers/audio_provider.dart';
import 'package:iroru/src/providers/auth_provider.dart';
import 'package:iroru/src/providers/audio_subtitle_generation_provider.dart';
import 'package:iroru/src/providers/lyric_provider.dart';
import 'package:iroru/src/providers/player_work_details_provider.dart';
import 'package:iroru/src/services/audio_subtitle_generation_service.dart';
import 'package:iroru/src/services/download_file_path_service.dart';
import 'package:iroru/src/services/generated_subtitle_translation_service.dart';
import 'package:iroru/src/services/player_audio_variant_classifier.dart';
import 'package:iroru/src/providers/settings_provider.dart';
import 'package:iroru/src/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final hasSubtitle in [true, false]) {
    test(
      'work skips existing subtitles before consent: $hasSubtitle',
      () async {
        SharedPreferences.setMockInitialValues({});
        await StorageService.initCritical();
        final files = [
          {
            'type': 'audio',
            'title': 'a.mp3',
            'hash': 'a',
            'mediaStreamUrl': 'https://example.test/a.mp3',
          },
        ];
        final service = _DelayedGenerationService(
          (_, __, ___) async => fail('Must skip or decline before generation'),
          hasSubtitle: hasSubtitle,
        );
        final container = ProviderContainer(
          overrides: [
            audioSubtitleGenerationServiceProvider.overrideWithValue(service),
          ],
        );
        addTearDown(container.dispose);
        var asked = false;
        final showJobs = await container
            .read(audioSubtitleActionsProvider)
            .startWork(
              work: const Work(id: 1, title: 'Work'),
              fileTree: files,
              variants: const PlayerAudioVariantClassifier().scan(files),
              beforeGenerate: () async {
                asked = true;
                return false;
              },
            );
        expect(asked, !hasSubtitle);
        expect(showJobs, hasSubtitle);
        final jobs = container.read(audioSubtitleGenerationProvider);
        expect(jobs.map((j) => j.status), [
          if (hasSubtitle) AudioSubtitleGenerationStatus.skipped,
        ]);
      },
    );

    test(
      'checks existing subtitles before generation confirmation: $hasSubtitle',
      () async {
        SharedPreferences.setMockInitialValues({});
        await StorageService.initCritical();
        final track = _track('track-a', 'server-audio');
        var generated = false;
        var confirmationCalled = false;
        final service = _DelayedGenerationService((_, __, ___) async {
          generated = true;
          return (status: AudioSubtitleGenerationStatus.completed, path: null);
        }, hasSubtitle: hasSubtitle);
        final container = ProviderContainer(
          overrides: [
            currentTrackProvider.overrideWith((ref) => Stream.value(track)),
            audioSubtitleGenerationServiceProvider.overrideWithValue(service),
            playerWorkDetailsProvider.overrideWith((ref) async => null),
            playbackLyricFileTreeLoaderProvider.overrideWithValue(
              (_) async => [],
            ),
          ],
        );
        addTearDown(container.dispose);
        await container.read(currentTrackProvider.future);
        final result = await container
            .read(audioSubtitleActionsProvider)
            .startCurrentTrack(
              beforeGenerate: () async {
                confirmationCalled = true;
                return false;
              },
            );
        expect(result, hasSubtitle ? isFalse : isNull);
        expect(confirmationCalled, !hasSubtitle);
        expect(generated, isFalse);
        expect(container.read(audioSubtitleGenerationProvider), isEmpty);
      },
    );
  }

  test(
    'translation failure keeps the original and retry does not transcribe',
    () async {
      final request = _request('first', 'audio');
      final second = _request('second', 'second');
      var generated = 0;
      var translated = 0;
      final originals = <String>[];
      final controller = AudioSubtitleGenerationController(
        (request, _, __) async {
          generated++;
          return (
            status: AudioSubtitleGenerationStatus.completed,
            path: '/${request.track.id}.srt',
          );
        },
        translationRunner: (path, _, __) async {
          translated++;
          if (translated == 1) throw StateError('offline');
          return const GeneratedSubtitleTranslation(
            targetLocale: Locale('en'),
            original: [],
            translated: [],
          );
        },
        onCompleted: (_, path) => originals.add(path),
      );
      addTearDown(controller.dispose);
      controller.enqueue([request, second]);
      await _waitForJob(
        controller,
        second.identity,
        AudioSubtitleGenerationStatus.completed,
      );
      final failed = controller.state.first;
      expect(failed.status, AudioSubtitleGenerationStatus.translationFailed);
      expect(failed.failureStage, AudioSubtitleGenerationStatus.translating);
      expect(failed.path, '/first.srt');
      expect(originals, ['/first.srt', '/second.srt']);
      controller.enqueue([request], skipped: {request.identity});
      expect(controller.state.first, same(failed));
      controller.retryTranslation(request.identity);
      await _waitForJob(
        controller,
        request.identity,
        AudioSubtitleGenerationStatus.completed,
      );
      expect(generated, 2);
      expect(translated, 3);
      expect(originals, hasLength(2));
    },
  );

  test(
    'other tracks finish while a translation waits and is then cancelled',
    () async {
      final request = _request('first', 'audio');
      final second = _request('second', 'second');
      final third = _request('third', 'third');
      final started = Completer<void>();
      final result = Completer<GeneratedSubtitleTranslation>();
      const translated = GeneratedSubtitleTranslation(
        targetLocale: Locale('en'),
        original: [],
        translated: [],
      );
      final published = <String>[];
      final controller = AudioSubtitleGenerationController(
        (request, _, __) async => (
          status: AudioSubtitleGenerationStatus.completed,
          path: '/${request.track.id}.srt',
        ),
        translationRunner: (path, _, __) {
          if (path != '/first.srt') return Future.value(translated);
          started.complete();
          return result.future;
        },
        onTranslated: (_, path, __) => published.add(path),
      );
      addTearDown(controller.dispose);
      controller.enqueue([request, second, third]);
      await started.future;
      await _waitForJob(
        controller,
        third.identity,
        AudioSubtitleGenerationStatus.completed,
      );
      expect(
        controller.state.first.status,
        AudioSubtitleGenerationStatus.translating,
      );
      controller.cancelAll();
      final job = await _waitForJob(
        controller,
        request.identity,
        AudioSubtitleGenerationStatus.cancelled,
      );
      expect(job.path, '/first.srt');
      result.complete(translated);
      await Future<void>.delayed(Duration.zero);
      expect(published, ['/second.srt', '/third.srt']);
    },
  );

  test('skipped subtitles are never translated', () async {
    var translated = false;
    final controller = AudioSubtitleGenerationController(
      (_, __, ___) async => (
        status: AudioSubtitleGenerationStatus.skipped,
        path: '/existing.srt',
      ),
      translationRunner: (_, __, ___) async {
        translated = true;
        return const GeneratedSubtitleTranslation(
          targetLocale: Locale('en'),
          original: [],
          translated: [],
        );
      },
    );
    addTearDown(controller.dispose);
    final request = _request('existing', 'audio');
    controller.enqueue([request]);
    await _waitForJob(
      controller,
      request.identity,
      AudioSubtitleGenerationStatus.skipped,
    );
    expect(translated, isFalse);
  });

  for (final withFileTree in [true, false]) {
    test(
      'single generation preserves offline audio identity with file tree: $withFileTree',
      () async {
        SharedPreferences.setMockInitialValues({});
        await StorageService.initCritical();
        final track = _track('track-a', 'server-audio').copyWith(album: '作品A');
        final files = <dynamic>[
          {
            'type': 'folder',
            'title': 'chapter',
            'children': [
              {'type': 'audio', 'title': track.title, 'hash': track.hash},
            ],
          },
        ];
        final captured = Completer<AudioSubtitleRequest>();
        final service = _DelayedGenerationService((request, _, __) async {
          captured.complete(request);
          return (status: AudioSubtitleGenerationStatus.completed, path: null);
        });
        final container = ProviderContainer(
          overrides: [
            currentTrackProvider.overrideWith((ref) => Stream.value(track)),
            audioSubtitleGenerationServiceProvider.overrideWithValue(service),
            playerWorkDetailsProvider.overrideWith(
              (ref) async => PlayerWorkDetailsData(
                track: _track('track-b', 'other-audio').copyWith(workId: 2),
                work: const Work(id: 2, title: '其他作品'),
                fileTree: const [],
                variants: const [],
                fileTreeId: 'other',
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        await container.read(currentTrackProvider.future);
        await container.read(playerWorkDetailsProvider.future);
        if (withFileTree) {
          container
              .read(fileListControllerProvider.notifier)
              .updateFiles(files, workId: track.workId!);
        }
        expect(
          await container
              .read(audioSubtitleActionsProvider)
              .startCurrentTrack(),
          isTrue,
        );
        final request = await captured.future;
        expect(request.workMetadata!['id'], track.workId);
        expect(request.workMetadata!['title'], '作品A');
        final paths = DownloadFilePathService.localRelativePathsByHash(
          List<dynamic>.from(request.workMetadata!['children'] as List),
        );
        expect(
          paths[track.hash],
          withFileTree ? 'chapter/${track.title}' : track.title,
        );
        expect(request.parentPath, withFileTree ? 'chapter' : null);
      },
    );
  }

  test(
    'JP-ASMR subtitle downloads include the chapter bounds and cover',
    () async {
      SharedPreferences.setMockInitialValues({});
      await StorageService.initCritical();
      const work = Work(
        id: -31,
        title: 'Work',
        coverUrl: 'https://jp.example/cover.jpg',
      );
      final files = [
        {
          'type': 'audio',
          'title': 'Chapter.aac',
          'hash': 'jp-31-chapter-5000',
          'mediaStreamUrl': 'https://jp.example/work.m3u8',
          'mediaDownloadUrl': 'https://jp.example/work.m3u8',
          'startTimeMs': 5000,
          'endTimeMs': 12000,
        },
      ];
      final container = ProviderContainer(
        overrides: [
          audioSubtitleGenerationServiceProvider.overrideWithValue(
            _DelayedGenerationService(
              (_, _, _) async =>
                  (status: AudioSubtitleGenerationStatus.skipped, path: null),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container
          .read(audioSubtitleActionsProvider)
          .startWork(
            work: work,
            fileTree: files,
            variants: const PlayerAudioVariantClassifier().scan(files),
          );
      final request = container
          .read(audioSubtitleGenerationProvider)
          .single
          .request;
      expect(request.track.startTimeMs, 5000);
      expect(request.track.endTimeMs, 12000);
      expect(request.track.artworkUrl, work.coverUrl);
    },
  );

  test(
    'restored Japanese ASMR chapter loads chapter metadata without login',
    () async {
      SharedPreferences.setMockInitialValues({});
      await StorageService.initCritical();
      const playlistUrl = 'https://jp.example/audio.m3u8';
      const track = AudioTrack(
        id: 'jp-151342-chapter-5000',
        title: '01 - Chapter.aac',
        url: playlistUrl,
        album: 'Japanese ASMR work',
        workId: -151342,
        hash: 'jp-151342-chapter-5000',
        startTimeMs: 5000,
        endTimeMs: 12000,
      );
      final loadedTracks = <AudioTrack>[];
      final captured = Completer<AudioSubtitleRequest>();
      final service = _DelayedGenerationService((request, _, __) async {
        captured.complete(request);
        return (status: AudioSubtitleGenerationStatus.completed, path: null);
      });
      final container = ProviderContainer(
        overrides: [
          currentTrackProvider.overrideWith((ref) => Stream.value(track)),
          audioSubtitleGenerationServiceProvider.overrideWithValue(service),
          playerWorkDetailsProvider.overrideWith((ref) async => null),
          playbackLyricFileTreeLoaderProvider.overrideWithValue((
            loadedTrack,
          ) async {
            loadedTracks.add(loadedTrack);
            return [
              {
                'type': 'audio',
                'title': '01 - Chapter.aac',
                'hash': 'jp-151342-chapter-5000',
                'mediaStreamUrl': playlistUrl,
                'mediaDownloadUrl': playlistUrl,
                'originalDownloadUrl': 'https://jp.example/chapter1.flac',
                'startTimeMs': 5000,
                'endTimeMs': 12000,
              },
              {
                'type': 'audio',
                'title': '02 - Next chapter.aac',
                'hash': 'jp-151342-chapter-12000',
                'mediaStreamUrl': playlistUrl,
                'mediaDownloadUrl': playlistUrl,
                'startTimeMs': 12000,
              },
            ];
          }),
        ],
      );
      addTearDown(container.dispose);
      await container.read(currentTrackProvider.future);
      await container.read(playerWorkDetailsProvider.future);
      expect(container.read(authProvider).isLoggedIn, isFalse);
      expect(container.read(fileListControllerProvider).files, isEmpty);

      expect(
        await container.read(audioSubtitleActionsProvider).startCurrentTrack(),
        isTrue,
      );
      final request = await captured.future;

      expect(loadedTracks, hasLength(1));
      expect(identical(loadedTracks.single, track), isTrue);
      expect(request.track, same(track));
      expect(request.track.workId, -151342);
      expect(request.track.hash, 'jp-151342-chapter-5000');
      expect(request.track.startTimeMs, 5000);
      expect(request.track.endTimeMs, 12000);
      expect(request.downloadUrl, playlistUrl);
      expect(request.originalDownloadUrl, 'https://jp.example/chapter1.flac');
      expect(request.fileTree, hasLength(2));
      expect(request.workMetadata!['id'], -151342);
    },
  );

  test(
    'runs two different tracks together, deduplicates, and retries failures',
    () async {
      final first = _request('first', 'shared-audio');
      final duplicate = _request('duplicate', 'shared-audio');
      final second = _request('second', 'other-audio');
      final releaseFirst = Completer<void>();
      final calls = <AudioSubtitleRequest>[];
      final completed = <({AudioSubtitleRequest request, String path})>[];
      final controller = AudioSubtitleGenerationController(
        (request, _, __) async {
          calls.add(request);
          if (calls.length == 1) {
            await releaseFirst.future;
            throw StateError('transcription failed');
          }
          return (
            status: AudioSubtitleGenerationStatus.completed,
            path: '/generated/${request.track.id}.srt',
          );
        },
        onCompleted: (request, path) {
          completed.add((request: request, path: path));
        },
      );
      addTearDown(controller.dispose);

      controller.enqueue([first]);
      controller.enqueue([duplicate, second]);

      expect(calls, [first, second]);
      expect(controller.state, hasLength(2));
      expect(
        controller.state[0].status,
        AudioSubtitleGenerationStatus.checking,
      );
      final secondJob = await _waitForJob(
        controller,
        second.identity,
        AudioSubtitleGenerationStatus.completed,
      );

      expect(
        controller.state.first.status,
        AudioSubtitleGenerationStatus.checking,
      );
      releaseFirst.complete();
      await _waitForJob(
        controller,
        first.identity,
        AudioSubtitleGenerationStatus.failed,
      );
      expect(
        controller.state[0].failureStage,
        AudioSubtitleGenerationStatus.checking,
      );
      expect(secondJob.path, '/generated/second.srt');
      expect(completed, hasLength(1));
      expect(identical(completed.single.request, second), isTrue);

      controller.enqueue([first]);
      final retriedJob = await _waitForJob(
        controller,
        first.identity,
        AudioSubtitleGenerationStatus.completed,
      );

      expect(calls, [first, second, first]);
      expect(retriedJob.path, '/generated/first.srt');
      expect(identical(completed.last.request, first), isTrue);
    },
  );

  test(
    'retries a failed audio while the rest of the batch is running',
    () async {
      final first = _request('first', 'first-audio');
      final second = _request('second', 'second-audio');
      final releaseSecond = Completer<void>();
      final calls = <String>[];
      final controller = AudioSubtitleGenerationController((
        request,
        _,
        __,
      ) async {
        calls.add(request.track.id);
        if (calls.length == 1) throw StateError('download failed');
        if (request == second) {
          await releaseSecond.future;
        }
        return (status: AudioSubtitleGenerationStatus.completed, path: null);
      });
      addTearDown(controller.dispose);
      controller.enqueue([first, second]);
      await _waitForJob(
        controller,
        first.identity,
        AudioSubtitleGenerationStatus.failed,
      );
      controller.enqueue([first]);
      expect(controller.state, hasLength(2));
      await _waitForJob(
        controller,
        first.identity,
        AudioSubtitleGenerationStatus.completed,
      );
      expect(calls, ['first', 'second', 'first']);
      releaseSecond.complete();
      await _waitForJob(
        controller,
        second.identity,
        AudioSubtitleGenerationStatus.completed,
      );
    },
  );

  test(
    'cancelling one job frees its slot without stopping the other',
    () async {
      final active = _request('active', 'active-audio');
      final other = _request('other', 'other-audio');
      final next = _request('next', 'next-audio');
      final queued = _request('queued', 'queued-audio');
      final tokens = <AudioSubtitleRequest, CancelToken>{};
      final controller = AudioSubtitleGenerationController((
        request,
        cancelToken,
        progress,
      ) async {
        tokens[request] = cancelToken;
        progress(
          AudioSubtitleGenerationStatus.transcribing,
          request == other ? 0.7 : 0.2,
        );
        await cancelToken.whenCancel;
        return (status: AudioSubtitleGenerationStatus.cancelled, path: null);
      });
      addTearDown(controller.dispose);

      controller.enqueue([active, other, next, queued]);
      expect(tokens.keys, [active, other]);
      expect(controller.state.map((job) => job.progress), [0.2, 0.7, 0, 0]);
      expect(controller.state[2].status, AudioSubtitleGenerationStatus.queued);

      controller.cancel(queued.identity);
      controller.cancel(active.identity);
      final activeJob = await _waitForJob(
        controller,
        active.identity,
        AudioSubtitleGenerationStatus.cancelled,
      );

      expect(activeJob.status, AudioSubtitleGenerationStatus.cancelled);
      expect(
        controller.state
            .singleWhere((job) => job.identity == queued.identity)
            .status,
        AudioSubtitleGenerationStatus.cancelled,
      );
      await _waitForJob(
        controller,
        next.identity,
        AudioSubtitleGenerationStatus.transcribing,
      );
      expect(tokens[active]!.isCancelled, isTrue);
      expect(tokens[other]!.isCancelled, isFalse);
      expect(controller.state[1].progress, 0.7);
      expect(tokens.keys, [active, other, next]);
    },
  );

  test('cancelAll cancels active and queued jobs', () async {
    final active = _request('active', 'active-audio');
    final other = _request('other', 'other-audio');
    final queued = _request('queued', 'queued-audio');
    final tokens = <CancelToken>[];
    final controller = AudioSubtitleGenerationController((
      _,
      cancelToken,
      __,
    ) async {
      tokens.add(cancelToken);
      await cancelToken.whenCancel;
      return (status: AudioSubtitleGenerationStatus.cancelled, path: null);
    });
    addTearDown(controller.dispose);

    controller.enqueue([active, other, queued]);
    controller.cancelAll();
    expect(tokens, hasLength(2));
    expect(tokens.every((token) => token.isCancelled), isTrue);
    await _waitForJob(
      controller,
      other.identity,
      AudioSubtitleGenerationStatus.cancelled,
    );
    await _waitForJob(
      controller,
      active.identity,
      AudioSubtitleGenerationStatus.cancelled,
    );

    expect(controller.state.map((job) => job.status).toList(), [
      AudioSubtitleGenerationStatus.cancelled,
      AudioSubtitleGenerationStatus.cancelled,
      AudioSubtitleGenerationStatus.cancelled,
    ]);
  });

  test('dispose stops both runners without starting queued work', () async {
    final tokens = <CancelToken>[];
    final controller = AudioSubtitleGenerationController((
      _,
      cancelToken,
      __,
    ) async {
      tokens.add(cancelToken);
      throw await cancelToken.whenCancel;
    });

    controller.enqueue([
      _request('first', 'first'),
      _request('second', 'second'),
      _request('queued', 'queued'),
    ]);
    controller.dispose();
    await pumpEventQueue();
    expect(tokens, hasLength(2));
    expect(tokens.every((token) => token.isCancelled), isTrue);
  });

  for (final action in ['keep playing', 'change tracks', 'choose subtitles']) {
    final switchTracks = action == 'change tracks';
    test(
      'only displays generated subtitles for an unchanged track and source: $action',
      () async {
        final trackA = _track('track-a', 'audio-a');
        SharedPreferences.setMockInitialValues({
          AutoSaveTranslatedLyricsNotifier.preferenceKey: !switchTracks,
        });
        final trackB = _track('track-b', 'audio-b');
        final requestA = AudioSubtitleRequest(
          track: trackA,
          fileTree: const [],
        );
        final trackChanges = StreamController<AudioTrack?>.broadcast(
          sync: true,
        );
        final trackAReady = Completer<void>();
        final trackBReady = Completer<void>();
        final runnerStarted = Completer<void>();
        final generationResult = Completer<AudioSubtitleGenerationResult>();
        final translationPaths = <String>[];
        final translationSaves = <bool>[];
        late _RecordingLyricController lyricController;
        final service = _DelayedGenerationService((request, cancelToken, _) {
          expect(identical(request, requestA), isTrue);
          runnerStarted.complete();
          return Future.any([
            generationResult.future,
            cancelToken.whenCancel.then<AudioSubtitleGenerationResult>((_) {
              throw cancelToken.cancelError!;
            }),
          ]);
        });
        final container = ProviderContainer(
          overrides: [
            currentTrackProvider.overrideWith((ref) => trackChanges.stream),
            audioSubtitleGenerationServiceProvider.overrideWithValue(service),
            generatedSubtitleTranslationServiceProvider.overrideWithValue(
              _RecordingTranslationService(translationPaths, translationSaves),
            ),
            lyricControllerProvider.overrideWith((ref) {
              lyricController = _RecordingLyricController(ref);
              return lyricController;
            }),
          ],
        );
        final trackSubscription = container.listen(currentTrackProvider, (
          _,
          value,
        ) {
          if (value.valueOrNull == trackA && !trackAReady.isCompleted) {
            trackAReady.complete();
          }
          if (value.valueOrNull == trackB && !trackBReady.isCompleted) {
            trackBReady.complete();
          }
        }, fireImmediately: true);
        addTearDown(() async {
          trackSubscription.close();
          container.dispose();
          await trackChanges.close();
        });

        trackChanges.add(trackA);
        await trackAReady.future;
        final controller = container.read(
          audioSubtitleGenerationProvider.notifier,
        );
        container.read(lyricControllerProvider.notifier);
        controller.enqueue([requestA]);
        await runnerStarted.future;

        if (switchTracks) {
          trackChanges.add(trackB);
          await trackBReady.future;
        } else if (action == 'choose subtitles') {
          lyricController.selectOtherSource();
        }
        generationResult.complete((
          status: AudioSubtitleGenerationStatus.completed,
          path: '/generated/track-a.srt',
        ));
        final completedJob = await _waitForJob(
          controller,
          requestA.identity,
          AudioSubtitleGenerationStatus.completed,
        );

        expect(completedJob.request, requestA);
        expect(translationPaths, ['/generated/track-a.srt']);
        expect(translationSaves, [!switchTracks]);
        expect(lyricController.translatedTracks, [trackA]);
        expect(
          lyricController.loadedPaths,
          action == 'keep playing' ? ['/generated/track-a.srt'] : isEmpty,
        );
      },
    );
  }
}

AudioSubtitleRequest _request(String id, String hash) => AudioSubtitleRequest(
  track: AudioTrack(
    id: id,
    title: '$id.mp3',
    url: 'https://example.test/$id.mp3',
    workId: 1,
    hash: hash,
  ),
  fileTree: const [],
);

AudioTrack _track(String id, String hash) => AudioTrack(
  id: id,
  title: '$id.mp3',
  url: 'https://example.test/$id.mp3',
  workId: 1,
  hash: hash,
);

Future<AudioSubtitleJob> _waitForJob(
  AudioSubtitleGenerationController controller,
  String identity,
  AudioSubtitleGenerationStatus status,
) {
  AudioSubtitleJob? matchingJob(List<AudioSubtitleJob> jobs) {
    for (final job in jobs) {
      if (job.identity == identity && job.status == status) return job;
    }
    return null;
  }

  final current = matchingJob(controller.state);
  if (current != null) return Future.value(current);

  final completed = Completer<AudioSubtitleJob>();
  late final void Function() removeListener;
  removeListener = controller.addListener((jobs) {
    final job = matchingJob(jobs);
    if (job != null && !completed.isCompleted) {
      completed.complete(job);
    }
  }, fireImmediately: false);
  return completed.future.whenComplete(removeListener);
}

class _DelayedGenerationService extends AudioSubtitleGenerationService {
  _DelayedGenerationService(this.runner, {this.hasSubtitle = false});

  final AudioSubtitleRunner runner;
  final bool hasSubtitle;

  @override
  Future<bool> hasUsableSubtitle(
    AudioSubtitleRequest request,
    CancelToken cancelToken,
  ) async => hasSubtitle;

  @override
  Future<AudioSubtitleGenerationResult> generate(
    AudioSubtitleRequest request,
    CancelToken cancelToken,
    AudioSubtitleProgress onProgress,
  ) => runner(request, cancelToken, onProgress);
}

class _RecordingLyricController extends LyricController {
  _RecordingLyricController(super.ref);

  final loadedPaths = <String>[];
  final translatedTracks = <AudioTrack>[];

  void selectOtherSource() {
    state = LyricState(lyrics: LyricParser.parse('[00:00.00]manual'));
  }

  @override
  Future<void> loadLyricFromLocalFile(String filePath) async {
    loadedPaths.add(filePath);
  }

  @override
  Future<void> showGeneratedTranslation(
    AudioTrack track,
    String originalPath,
    GeneratedSubtitleTranslation translation, {
    int? expectedLoadRequestId,
  }) async {
    translatedTracks.add(track);
  }
}

class _RecordingTranslationService extends GeneratedSubtitleTranslationService {
  _RecordingTranslationService(this.paths, this.saves);

  final List<String> paths;
  final List<bool> saves;

  @override
  Future<GeneratedSubtitleTranslation> translate(
    String originalPath, {
    required bool saveTranslation,
    required Locale targetLocale,
    required CancelToken cancelToken,
    required void Function(double) onProgress,
  }) async {
    paths.add(originalPath);
    saves.add(saveTranslation);
    return const GeneratedSubtitleTranslation(
      targetLocale: Locale('en'),
      original: [],
      translated: [],
    );
  }
}
