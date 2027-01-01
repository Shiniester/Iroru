import 'dart:async';
import 'dart:io';
import 'package:iroru/src/widgets/mini_player.dart';

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:just_audio/just_audio.dart';
import 'package:iroru/l10n/app_localizations.dart';
import 'package:iroru/src/models/audio_track.dart';
import 'package:iroru/src/models/automatic_marking_event.dart';
import 'package:iroru/src/services/audio_cache_downloader.dart';
import 'package:iroru/src/services/audio_player_service.dart';
import 'package:iroru/src/services/cache_service.dart';
import 'package:iroru/src/services/playback_session_store.dart';
import 'package:iroru/src/services/storage_service.dart';
import 'package:iroru/src/providers/audio_provider.dart';
import 'package:iroru/src/providers/auth_provider.dart';
import 'package:iroru/src/providers/automatic_work_marking_provider.dart';
import 'package:iroru/src/services/kikoeru_api_service.dart'
    show KikoeruApiService;
import 'package:iroru/src/widgets/player/player_controls_widget.dart';
import 'package:iroru/src/providers/lyric_provider.dart';
import 'package:iroru/src/screens/audio_player_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'automatic_work_marking_test.dart' as marking_fixture;

const tracks = [
  AudioTrack(id: 'a', title: 'A', url: 'https://example.invalid/a.wav'),
  AudioTrack(id: 'b', title: 'B', url: 'https://example.invalid/b.flac'),
  AudioTrack(id: 'c', title: 'C', url: 'https://example.invalid/c.wav'),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ControlledPlayer player;
  late AudioPlayerService service;
  late _RecordingCacheDownloader cacheDownloader;
  late MemorySessionStore sessions;
  late Directory cacheRoot;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'server_host': 'https://example.invalid',
      'current_user': '{"name":"tester"}',
    });
    await StorageService.initCritical(
      preferences: await SharedPreferences.getInstance(),
    );
    cacheRoot = await Directory.systemTemp.createTemp('kiko-player-request-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => cacheRoot.path,
        );
    player = ControlledPlayer();
    sessions = MemorySessionStore();
    cacheDownloader = _RecordingCacheDownloader();
    service = AudioPlayerService.forTesting(
      player,
      sessionStore: sessions,
      cacheDownloader: cacheDownloader,
    );
    service.updatePreloadThreshold(null);
  });

  tearDown(() async {
    await service.dispose();
    await cacheRoot.delete(recursive: true);
  });

  test(
    'automatic marking distinguishes actual start, resume, skip, and completion',
    () async {
      final events = <AutomaticMarkingEvent>[];
      final subscription = service.automaticMarkingEvents.listen(events.add);
      addTearDown(subscription.cancel);
      await service.updateQueue(tracks, autoplay: true);
      expect(
        events.where(
          (event) => event.type == AutomaticMarkingEventType.started,
        ),
        isEmpty,
      );
      player.position = const Duration(seconds: 1);
      player.positions.add(player.position);
      expect(
        events
            .where((event) => event.type == AutomaticMarkingEventType.started)
            .map((event) => event.track?.id),
        ['a'],
      );
      await service.pause();
      await service.play();
      player.positions.add(const Duration(seconds: 2));
      expect(
        events.where(
          (event) => event.type == AutomaticMarkingEventType.started,
        ),
        hasLength(2),
      );
      await service.skipToNext();
      expect(
        events.where(
          (event) => event.type == AutomaticMarkingEventType.completed,
        ),
        isEmpty,
      );
      expect(
        events.where(
          (event) => event.type == AutomaticMarkingEventType.selected,
        ),
        isEmpty,
      );
      player.processingState = ProcessingState.completed;
      player.emitPlayerState();
      await until(() => service.currentTrack?.id == 'c');
      expect(
        events
            .where((event) => event.type == AutomaticMarkingEventType.completed)
            .map((event) => event.track?.id),
        ['b'],
      );
    },
  );

  test(
    'no-op additions do not leave replay choices for the current audio',
    () async {
      final events = <AutomaticMarkingEvent>[];
      final subscription = service.automaticMarkingEvents.listen(events.add);
      addTearDown(subscription.cancel);
      await service.updateQueue(tracks, autoplay: true);
      await service.enqueueNext(tracks.first);
      await service.appendTracks([tracks.first]);
      expect(
        events.where((event) => event.type == AutomaticMarkingEventType.added),
        isEmpty,
      );
    },
  );

  test(
    'reselecting a pending item waits for its actual playback before marking started',
    () async {
      final events = <AutomaticMarkingEvent>[];
      final subscription = service.automaticMarkingEvents.listen(events.add);
      addTearDown(subscription.cancel);
      await service.updateQueue(tracks, autoplay: true);
      player.holdNextLoad = true;
      final selecting = service.skipToIndex(1);
      await until(() => player.pendingLoad != null);
      await service.skipToIndex(1);
      expect(
        events.where(
          (event) => event.type == AutomaticMarkingEventType.started,
        ),
        isEmpty,
      );
      player.finishLoad();
      await selecting;
      player.position = const Duration(seconds: 1);
      player.positions.add(player.position);
      expect(
        events
            .where((event) => event.type == AutomaticMarkingEventType.started)
            .map((event) => event.track?.id),
        ['b'],
      );
    },
  );

  test(
    'interrupted complete-cache load preserves the file and avoids fallback',
    () async {
      const hash = 'complete-audio';
      final partial = await CacheService.prepareAudioCacheTempFile(hash);
      await partial.writeAsBytes([1, 2, 3, 4]);
      expect(
        await CacheService.finalizeAudioCacheFile(hash, expectedSize: 4),
        isTrue,
      );
      final path = await CacheService.audioCacheFinalPath(hash);
      final cached = AudioTrack(
        id: 'cache',
        title: 'cache.wav',
        url: Uri.file(path).toString(),
        hash: hash,
      );
      player.holdNextLoad = true;
      final first = service.updateQueue([cached, tracks[2]], autoplay: true);
      await until(() => player.pendingLoad != null);
      await service.skipToNext();
      await first;
      expect(await File(path).readAsBytes(), [1, 2, 3, 4]);
      expect(await CacheService.getCachedAudioFile(hash), path);
      expect(player.loaded.where((path) => path.startsWith('http')), [
        tracks[2].url,
      ]);
      expect(service.currentTrack?.id, 'c');
    },
  );

  test('HLS playlist URLs bypass progressive byte-stream caching', () async {
    const hlsTrack = AudioTrack(
      id: 'jp-main',
      title: 'RJ01726738.m4a',
      url: 'https://v.weeab0o.xyz/RJ01726738.m3u8',
      workId: -1726738,
      hash: 'jp-1726738-main',
    );

    await service.updateQueue([hlsTrack], autoplay: true);

    expect(player.loaded, [hlsTrack.url]);
    expect(player.played, [hlsTrack.url]);
    expect(
      player.requestHeaders?[HttpHeaders.acceptEncodingHeader],
      'identity',
    );
    expect(
      player.requestHeaders,
      containsPair('Referer', 'https://japaneseasmr.com/'),
    );
    expect(
      player.requestHeaders,
      containsPair('Origin', 'https://japaneseasmr.com'),
    );
    expect(player.requestHeaders, isNot(contains('Cookie')));
    expect(cacheDownloader.targets.whereType<AudioCacheRequest>(), isEmpty);
  });

  test(
    'HLS playlist URLs bypass automatic caching without a work ID',
    () async {
      const hlsTrack = AudioTrack(
        id: 'hls',
        title: 'playlist.m3u8',
        url: 'https://media.example.invalid/playlist.m3u8',
        hash: 'hls-playlist',
      );

      await service.updateQueue([hlsTrack], autoplay: true);

      expect(player.loaded, [hlsTrack.url]);
      expect(cacheDownloader.targets.whereType<AudioCacheRequest>(), isEmpty);
    },
  );

  test(
    'clips online chapter playback and leaves downloaded chapter files alone',
    () async {
      const chapter = AudioTrack(
        id: 'jp-31-chapter-425000',
        title: 'Chapter.aac',
        url: 'https://media.example.invalid/work.m3u8',
        workId: -31,
        hash: 'jp-31-chapter-425000',
        startTimeMs: 425000,
        endTimeMs: 1313000,
      );
      const relativePosition = Duration(seconds: 12);

      await service.updateQueue([chapter], initialPosition: relativePosition);

      final source = player.audioSource;
      expect(source, isA<ClippingAudioSource>());
      final clippingSource = source! as ClippingAudioSource;
      expect(clippingSource.start, const Duration(seconds: 425));
      expect(clippingSource.end, const Duration(seconds: 1313));
      expect(clippingSource.child.uri, Uri.parse(chapter.url));
      expect(player.initialPositions.last, relativePosition);

      const lastChapter = AudioTrack(
        id: 'jp-31-chapter-3956000',
        title: 'Chapter 7.aac',
        url: 'https://media.example.invalid/work.m3u8',
        workId: -31,
        hash: 'jp-31-chapter-3956000',
        startTimeMs: 3956000,
      );
      await service.updateQueue([lastChapter]);

      final lastSource = player.audioSource! as ClippingAudioSource;
      expect(lastSource.start, const Duration(milliseconds: 3956000));
      expect(lastSource.end, isNull);

      final localFile = await File(
        '${cacheRoot.path}/Chapter.aac',
      ).writeAsBytes([1, 2, 3]);
      final downloadedChapter = chapter.copyWith(
        id: 'offline-chapter',
        url: localFile.uri.toString(),
      );
      await service.updateQueue([downloadedChapter]);

      expect(player.audioSource, isA<UriAudioSource>());
      expect((player.audioSource! as UriAudioSource).uri.scheme, 'file');
    },
  );

  test(
    'downloaded chapters keep their own seek range across track changes',
    () async {
      final file = await File(
        '${cacheRoot.path}/chapter.aac',
      ).writeAsBytes([1, 2, 3]);
      final chapter = AudioTrack(
        id: 'jp-31-chapter-5000',
        title: 'Chapter.aac',
        url: file.uri.toString(),
        workId: -31,
        startTimeMs: 5000,
        endTimeMs: 12000,
        duration: player.duration,
      );
      final lastChapter = AudioTrack(
        id: 'jp-31-chapter-12000',
        title: 'Last.aac',
        url: file.uri.toString(),
        workId: -31,
        startTimeMs: 12000,
        duration: const Duration(seconds: 18),
      );
      final container = ProviderContainer(
        overrides: [audioPlayerServiceProvider.overrideWithValue(service)],
      );
      addTearDown(container.dispose);
      await service.updateQueue([chapter, lastChapter, tracks.first]);
      expect(player.duration, const Duration(minutes: 5));
      expect(
        await container.read(durationProvider.future),
        const Duration(seconds: 7),
      );
      expect(await service.durationStream.first, const Duration(seconds: 7));
      await service.seekForward(const Duration(seconds: 10));
      expect(player.seeks.last, const Duration(seconds: 7));

      await service.skipToNext();
      await until(
        () =>
            container.read(durationProvider).valueOrNull ==
            const Duration(seconds: 18),
      );
      await service.skipToNext();
      await until(
        () => container.read(durationProvider).valueOrNull == player.duration,
      );
    },
  );

  test('next during A loading merges B and C and publishes only C', () async {
    final published = <String?>[];
    final loading = <bool>[];
    final trackSub = service.currentTrackStream.listen(
      (t) => published.add(t?.id),
    );
    final loadSub = service.trackLoadingStream.listen(loading.add);
    player.holdNextLoad = true;
    final first = service.updateQueue(tracks, autoplay: true);
    await until(() => player.pendingLoad != null);
    final second = service.skipToNext();
    expect(service.canSkipPreviousManually, isTrue);
    expect(service.canSkipNextManually, isTrue);
    final third = service.skipToNext();
    expect(service.canSkipPreviousManually, isTrue);
    expect(service.canSkipNextManually, isFalse);
    await Future.wait([first, second, third]);
    await Future<void>.delayed(Duration.zero);
    expect(player.loaded, [tracks[0].url, tracks[2].url]);
    expect(player.stopCount, 1);
    expect(published, ['c']);
    expect(loading, [true, false]);
    expect(service.currentIndex, 2);
    expect(player.played, [tracks[2].url]);
    await service.persistPlaybackSession();
    expect(sessions.snapshot?.currentIndex, 2);
    await trackSub.cancel();
    await loadSub.cancel();
  });

  test('immediately awaited switches do not strand the drain', () async {
    await service.updateQueue(tracks);
    await service.skipToNext();
    await service.skipToNext();
    expect(service.currentTrack?.id, 'c');
    expect(service.isTrackLoading, isFalse);
  });

  test(
    'completed bursts advance once and later completions advance again',
    () async {
      await service.updateQueue(tracks, autoplay: true);

      void emitCompleted() {
        player.playing = false;
        player.processingState = ProcessingState.completed;
        player.emitPlayerState();
      }

      emitCompleted();
      emitCompleted();
      await until(
        () => service.currentTrack?.id == 'b' && !service.isTrackLoading,
      );
      expect(player.loaded, [tracks[0].url, tracks[1].url]);

      emitCompleted();
      emitCompleted();
      await until(
        () => service.currentTrack?.id == 'c' && !service.isTrackLoading,
      );
      expect(player.loaded, [tracks[0].url, tracks[1].url, tracks[2].url]);
    },
  );

  test('single-track loop accepts each later natural completion', () async {
    await service.updateQueue([tracks.first], autoplay: true);
    await service.setRepeatMode(LoopMode.one);

    void emitCompleted() {
      player.playing = false;
      player.processingState = ProcessingState.completed;
      player.emitPlayerState();
    }

    emitCompleted();
    emitCompleted();
    await until(() => player.seeks.length == 1 && player.played.length == 2);
    expect(player.seeks, [Duration.zero]);

    emitCompleted();
    emitCompleted();
    await until(() => player.seeks.length == 2 && player.played.length == 3);
    expect(player.seeks, [Duration.zero, Duration.zero]);
  });

  for (final intent in ['pause', 'stop', 'new track']) {
    test(
      'single-track completion does not override pending-seek $intent',
      () async {
        await service.updateQueue([tracks.first], autoplay: true);
        await service.setRepeatMode(LoopMode.one);
        player.holdNextSeek = true;
        player.playing = false;
        player.processingState = ProcessingState.completed;
        player.emitPlayerState();
        player.emitPlayerState();
        await until(() => player.pendingSeek != null);

        if (intent == 'pause') {
          await service.pause();
        } else if (intent == 'stop') {
          await service.stop();
        } else {
          await service.updateQueue([tracks[1]], autoplay: true);
        }
        player.finishSeek();
        await until(() => player.pendingSeek == null);

        if (intent == 'new track') {
          expect(service.currentTrack?.id, 'b');
          expect(player.played, [tracks[0].url, tracks[1].url]);
          expect(player.playing, isTrue);
        } else {
          expect(service.currentTrack?.id, 'a');
          expect(player.played, [tracks[0].url]);
          expect(player.playing, isFalse);
        }
      },
    );
  }

  test('final completion cannot clear a newer queue session', () async {
    await service.updateQueue([tracks.first], autoplay: true);
    player.pauseGate = Completer<void>();
    player.playing = false;
    player.processingState = ProcessingState.completed;
    player.emitPlayerState();
    await until(() => player.pauseStarted);

    await service.updateQueue([tracks[1]], autoplay: true);
    await until(() => !service.isTrackLoading);
    await service.persistPlaybackSession();
    player.pauseGate!.complete();
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(service.currentTrack?.id, 'b');
    expect(sessions.snapshot?.queue.map((track) => track.id), ['b']);
    expect(sessions.clearCount, 0);
  });

  test(
    'manual skip providers follow service replacement without stale events',
    () async {
      await service.updateQueue(tracks);
      final replacement = AudioPlayerService.forTesting(
        ControlledPlayer(),
        sessionStore: MemorySessionStore(),
      );
      addTearDown(replacement.dispose);

      final selectedServiceProvider = StateProvider<AudioPlayerService>(
        (ref) => service,
      );
      final container = ProviderContainer(
        overrides: [
          audioPlayerServiceProvider.overrideWith(
            (ref) => ref.watch(selectedServiceProvider),
          ),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(canSkipNextProvider), isTrue);
      expect(container.read(canSkipPreviousProvider), isFalse);
      await container.read(manualSkipAvailabilityProvider.future);
      expect(container.read(canSkipNextProvider), isTrue);
      expect(container.read(canSkipPreviousProvider), isFalse);

      container.read(selectedServiceProvider.notifier).state = replacement;
      expect(container.read(manualSkipAvailabilityProvider).isLoading, isTrue);
      expect(container.read(canSkipNextProvider), isFalse);
      expect(container.read(canSkipPreviousProvider), isFalse);

      await service.setRepeatMode(LoopMode.all);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(canSkipNextProvider), isFalse);
      expect(container.read(canSkipPreviousProvider), isFalse);

      await replacement.updateQueue(tracks);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(canSkipNextProvider), isTrue);
      expect(container.read(canSkipPreviousProvider), isFalse);

      await replacement.setRepeatMode(LoopMode.all);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(canSkipPreviousProvider), isTrue);
    },
  );

  test('manual skip availability is synchronous and deduplicated', () async {
    final updates = <ManualSkipAvailability>[];
    final subscription = service.manualSkipAvailabilityStream.listen(
      updates.add,
    );
    addTearDown(subscription.cancel);

    expect(service.manualSkipAvailability, ManualSkipAvailability.unavailable);
    await service.updateQueue(tracks);
    await Future<void>.delayed(Duration.zero);
    expect(
      service.manualSkipAvailability,
      const ManualSkipAvailability(canSkipNext: true, canSkipPrevious: false),
    );
    expect(updates, const [
      ManualSkipAvailability(canSkipNext: true, canSkipPrevious: false),
    ]);

    await service.setRepeatMode(LoopMode.off);
    await Future<void>.delayed(Duration.zero);
    expect(updates, const [
      ManualSkipAvailability(canSkipNext: true, canSkipPrevious: false),
    ]);

    final repeat = service.setRepeatMode(LoopMode.all);
    expect(service.canSkipPreviousManually, isTrue);
    await repeat;
    await Future<void>.delayed(Duration.zero);
    expect(updates, const [
      ManualSkipAvailability(canSkipNext: true, canSkipPrevious: false),
      ManualSkipAvailability(canSkipNext: true, canSkipPrevious: true),
    ]);

    player.positions.add(const Duration(seconds: 12));
    await Future<void>.delayed(Duration.zero);
    expect(updates, hasLength(2));
  });

  test(
    'pending navigation reverses and cancellation restores availability',
    () async {
      await service.updateQueue(tracks);
      final updates = <ManualSkipAvailability>[];
      final subscription = service.manualSkipAvailabilityStream.listen(
        updates.add,
      );
      addTearDown(subscription.cancel);
      player.holdNextLoad = true;
      final next = service.skipToNext();
      await until(() => player.pendingLoad != null);
      expect(
        service.manualSkipAvailability,
        const ManualSkipAvailability(canSkipNext: true, canSkipPrevious: true),
      );
      await service.skipToPrevious();
      await next;
      expect(service.currentTrack?.id, 'a');
      expect(service.canSkipPreviousManually, isFalse);

      player.holdNextLoad = true;
      final canceled = service.skipToNext();
      await until(() => player.pendingLoad != null);
      await service.stop();
      await canceled;
      await Future<void>.delayed(Duration.zero);
      expect(service.currentTrack?.id, 'a');
      expect(
        service.manualSkipAvailability,
        const ManualSkipAvailability(canSkipNext: true, canSkipPrevious: false),
      );
      expect(updates, const [
        ManualSkipAvailability(canSkipNext: true, canSkipPrevious: true),
        ManualSkipAvailability(canSkipNext: true, canSkipPrevious: false),
        ManualSkipAvailability(canSkipNext: true, canSkipPrevious: true),
        ManualSkipAvailability(canSkipNext: true, canSkipPrevious: false),
      ]);
    },
  );

  test('failed load restores the committed navigation position', () async {
    await service.updateQueue(tracks);
    player.holdNextLoad = true;
    final next = service.skipToNext();
    final failed = expectLater(next, throwsA(isA<StateError>()));
    await until(() => player.pendingLoad != null);
    expect(service.canSkipPreviousManually, isTrue);
    player.pendingLoad!.completeError(StateError('load failed'));
    await failed;
    expect(service.currentTrack?.id, 'a');
    expect(service.canSkipPreviousManually, isFalse);
    expect(service.canSkipNextManually, isTrue);
  });

  test(
    'queue edits and clearing publish current navigation capabilities',
    () async {
      final updates = <ManualSkipAvailability>[];
      final subscription = service.manualSkipAvailabilityStream.listen(
        updates.add,
      );
      addTearDown(subscription.cancel);
      await service.updateQueue([tracks.first]);
      await service.appendTracks([tracks[1]]);
      expect(service.canSkipNextManually, isTrue);
      await service.moveTrack(0, 1);
      expect(service.canSkipNextManually, isFalse);
      expect(service.canSkipPreviousManually, isTrue);
      final insertion = service.enqueueNext(tracks[2]);
      expect(service.canSkipNextManually, isTrue);
      await insertion;
      await service.removeTrackAt(0);
      expect(service.canSkipPreviousManually, isFalse);
      await service.skipToNext();
      expect(service.currentTrack?.id, 'c');
      expect(service.canSkipNextManually, isFalse);
      await service.clearQueue();
      await Future<void>.delayed(Duration.zero);
      expect(
        service.manualSkipAvailability,
        ManualSkipAvailability.unavailable,
      );
      expect(updates, const [
        ManualSkipAvailability(canSkipNext: true, canSkipPrevious: false),
        ManualSkipAvailability(canSkipNext: false, canSkipPrevious: true),
        ManualSkipAvailability(canSkipNext: true, canSkipPrevious: true),
        ManualSkipAvailability(canSkipNext: true, canSkipPrevious: false),
        ManualSkipAvailability(canSkipNext: false, canSkipPrevious: true),
        ManualSkipAvailability.unavailable,
      ]);
      await expectLater(service.skipToNext(), throwsException);
      await expectLater(service.skipToPrevious(), throwsException);
    },
  );

  test('restoration publishes pending and committed availability', () async {
    sessions.snapshot = const PlaybackSessionSnapshot(
      queue: tracks,
      currentIndex: 2,
      position: Duration(seconds: 24),
      ownerKey: 'https://example.invalid\ntester',
    );
    final updates = <ManualSkipAvailability>[];
    final subscription = service.manualSkipAvailabilityStream.listen(
      updates.add,
    );
    addTearDown(subscription.cancel);
    player.holdNextLoad = true;
    final restore = service.restorePlaybackSession();
    await until(() => player.pendingLoad != null);
    expect(service.canSkipNextManually, isFalse);
    expect(service.canSkipPreviousManually, isTrue);
    player.finishLoad();
    await restore;
    await Future<void>.delayed(Duration.zero);
    expect(service.currentTrack?.id, 'c');
    expect(updates, const [
      ManualSkipAvailability(canSkipNext: false, canSkipPrevious: true),
    ]);
  });

  for (final mode in LoopMode.values) {
    test(
      'single track manual navigation agrees with $mode capabilities',
      () async {
        await service.updateQueue([tracks.first]);
        await service.setRepeatMode(mode);
        final wraps = mode == LoopMode.all;
        expect(service.canSkipNextManually, wraps);
        expect(service.canSkipPreviousManually, wraps);
        if (wraps) {
          await service.skipToNext();
          await service.skipToPrevious();
          expect(player.loaded, hasLength(3));
          expect(service.currentTrack?.id, 'a');
        } else {
          await expectLater(service.skipToNext(), throwsException);
          await expectLater(service.skipToPrevious(), throwsException);
        }
      },
    );
  }

  testWidgets(
    'player mark updates for optimistic progress and conflict rollback',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final marking = marking_fixture.Harness()..offline = true;
      marking.service.observeProgress(1, 'marked');
      final api = _ProgressApi();
      final container = ProviderContainer(
        overrides: [
          audioPlayerServiceProvider.overrideWithValue(service),
          lyricAutoLoaderProvider.overrideWith((ref) {}),
          automaticWorkMarkingProvider.overrideWithValue(marking.service),
          kikoeruApiServiceProvider.overrideWithValue(api),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(api.dispose);
      await tester.runAsync(
        () => service.updateQueue([marking_fixture.a], autoplay: true),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            localizationsDelegates: S.localizationsDelegates,
            supportedLocales: S.supportedLocales,
            home: AudioPlayerScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await marking.event(
        AutomaticMarkingEventType.started,
        track: marking_fixture.a,
      );
      container.read(automaticWorkMarkingRevisionProvider.notifier).state++;
      await tester.pump();
      final controls = find.byType(PlayerControlsWidget, skipOffstage: false);
      expect(controls, findsWidgets);
      expect(
        tester
            .widgetList<PlayerControlsWidget>(controls)
            .map((widget) => widget.currentProgress),
        everyElement('listening'),
      );
      marking.offline = false;
      marking.online[1] = 'postponed';
      await marking.service.reconcilePending();
      container.read(automaticWorkMarkingRevisionProvider.notifier).state++;
      await tester.pump();
      expect(
        tester
            .widgetList<PlayerControlsWidget>(controls)
            .map((widget) => widget.currentProgress),
        everyElement('postponed'),
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );

  testWidgets(
    'mini swipes submit during loading and can reverse an active transition',
    (tester) async {
      await tester.runAsync(() => service.updateQueue(tracks, autoplay: true));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            audioPlayerServiceProvider.overrideWithValue(service),
            lyricAutoLoaderProvider.overrideWith((ref) {}),
          ],
          child: const MaterialApp(
            localizationsDelegates: S.localizationsDelegates,
            supportedLocales: S.supportedLocales,
            home: Scaffold(bottomNavigationBar: MiniPlayer()),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      final swipe = find.byKey(
        const ValueKey('mini-player-track-swipe-region'),
      );
      player.holdNextLoad = true;
      await tester.runAsync(() => tester.drag(swipe, const Offset(-100, 0)));
      for (var i = 0; i < 10 && player.pendingLoad == null; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(service.isTrackLoading, isTrue);
      await tester.runAsync(() => tester.drag(swipe, const Offset(-100, 0)));
      for (var i = 0; i < 15 && service.currentTrack?.id != 'c'; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(service.currentTrack?.id, 'c');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 45));
      await tester.runAsync(() => tester.drag(swipe, const Offset(100, 0)));
      for (var i = 0; i < 15 && service.currentTrack?.id != 'b'; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(service.currentTrack?.id, 'b');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('B'), findsOneWidget);
      expect(find.text('C'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'loading overlay accepts next while protecting the progress slider',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.runAsync(() => service.updateQueue(tracks, autoplay: true));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            audioPlayerServiceProvider.overrideWithValue(service),
            lyricAutoLoaderProvider.overrideWith((ref) {}),
          ],
          child: const MaterialApp(
            localizationsDelegates: S.localizationsDelegates,
            supportedLocales: S.supportedLocales,
            home: AudioPlayerScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      player.holdNextLoad = true;
      final next = find.byKey(const ValueKey('player-skip-next-button'));
      await tester.runAsync(() => tester.tap(next));
      for (var i = 0; i < 10 && player.pendingLoad == null; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(service.isTrackLoading, isTrue);
      await tester.pump();
      expect(tester.widget<IconButton>(next).onPressed, isNotNull);
      expect(
        tester
            .widget<IconButton>(
              find.byKey(const ValueKey('player-skip-previous-button')),
            )
            .onPressed,
        isNotNull,
      );
      expect(
        tester
            .widget<IgnorePointer>(
              find.byKey(const ValueKey('player-progress-loading-guard')),
            )
            .ignoring,
        isTrue,
      );
      expect(player.seeks, isEmpty);
      await tester.runAsync(() => tester.tap(next));
      for (var i = 0; i < 15 && service.currentTrack?.id != 'c'; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(service.currentTrack?.id, 'c');
      expect(player.played, [tracks[0].url, tracks[2].url]);
      await tester.pump();
      expect(tester.widget<IconButton>(next).onPressed, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  test(
    'stopping the initial load retains its selected index for play',
    () async {
      final published = <String?>[];
      final subscription = service.currentTrackStream.listen(
        (track) => published.add(track?.id),
      );
      player.holdNextLoad = true;
      final loading = service.updateQueue(tracks, startIndex: 2);
      await until(() => player.pendingLoad != null);
      await service.stop();
      await loading;
      await service.play();
      await Future<void>.delayed(Duration.zero);
      expect(service.currentTrack?.id, 'c');
      expect(service.currentIndex, 2);
      expect(player.played, [tracks[2].url]);
      expect(published, ['c']);
      await subscription.cancel();
    },
  );

  test(
    'play after canceling a replacement queue resumes its selected track',
    () async {
      await service.updateQueue([tracks[0]], autoplay: true);
      player.holdNextLoad = true;
      final replacement = service.updateQueue([tracks[2]], autoplay: true);
      await until(() => player.pendingLoad != null);
      await service.stop();
      await replacement;
      await service.play();
      expect(service.currentTrack?.id, 'c');
      expect(player.played, [tracks[0].url, tracks[2].url]);
      expect(service.playing, isTrue);
    },
  );

  test('replacement queue waits for an outstanding clear stop', () async {
    await service.updateQueue(tracks, autoplay: true);
    player.stopGate = Completer<void>();
    final clearing = service.clearQueue();
    await until(() => player.stopCount == 1);
    final replacement = service.updateQueue([tracks[2]], autoplay: true);
    await Future<void>.delayed(Duration.zero);
    expect(player.loaded, [tracks[0].url]);
    player.stopGate!.complete();
    await Future.wait([clearing, replacement]);
    expect(service.currentTrack?.id, 'c');
    expect(service.playing, isTrue);
  });

  test('pause during loading prevents automatic playback', () async {
    player.holdNextLoad = true;
    final loading = service.updateQueue(tracks, autoplay: true);
    await until(() => player.pendingLoad != null);
    await service.pause();
    player.finishLoad();
    await loading;
    expect(service.currentTrack?.id, 'a');
    expect(player.played, isEmpty);
    expect(service.playing, isFalse);
  });

  test('stop during B load then play reloads the committed A source', () async {
    await service.updateQueue(tracks, autoplay: true);
    player.holdNextLoad = true;
    final loading = service.skipToNext();
    await until(() => player.pendingLoad != null);
    await service.stop();
    await loading;
    await service.play();
    expect(service.currentTrack?.id, 'a');
    expect(player.source, tracks[0].url);
    expect(player.played, [tracks[0].url, tracks[0].url]);
  });

  test(
    'play while stop is unwinding resumes after its native barrier',
    () async {
      await service.updateQueue(tracks, autoplay: true);
      player.holdNextLoad = true;
      final loading = service.skipToNext();
      await until(() => player.pendingLoad != null);
      player.stopGate = Completer<void>();
      final stopping = service.stop();
      await service.play();
      expect(player.played, [tracks[0].url]);
      player.stopGate!.complete();
      await Future.wait([loading, stopping]);
      expect(player.source, tracks[0].url);
      expect(service.playing, isTrue);
    },
  );

  test(
    'a new selection during stop wins without being stopped afterwards',
    () async {
      await service.updateQueue(tracks, autoplay: true);
      player.stopGate = Completer<void>();
      final stopping = service.stop();
      await until(() => player.stopCount == 1);
      final switching = service.skipToIndex(2);
      player.stopGate!.complete();
      await Future.wait([stopping, switching]);
      expect(player.source, tracks[2].url);
      expect(service.currentTrack?.id, 'c');
      expect(service.playing, isTrue);
    },
  );

  test(
    'superseded history restore cannot seek or play its replacement',
    () async {
      player.holdNextLoad = true;
      final restoring = service.updateQueue(
        [tracks[0]],
        autoplay: true,
        initialPosition: const Duration(seconds: 24),
      );
      await until(() => player.pendingLoad != null);
      final latest = service.updateQueue([tracks[2]], autoplay: true);
      await Future.wait([restoring, latest]);
      expect(player.seeks, isEmpty);
      expect(player.played, [tracks[2].url]);
      expect(service.currentTrack?.id, 'c');
      expect(player.initialPositions, [const Duration(seconds: 24), null]);
    },
  );

  test('session restoration loads its initial position natively', () async {
    sessions.snapshot = PlaybackSessionSnapshot(
      queue: [tracks[0]],
      currentIndex: 0,
      position: const Duration(seconds: 24),
      ownerKey: 'https://example.invalid\ntester',
    );

    await service.restorePlaybackSession();

    expect(player.initialPositions, [const Duration(seconds: 24)]);
    expect(player.seeks, isEmpty);
    expect(player.position, const Duration(seconds: 24));
  });

  test('restoring a Japanese ASMR track keeps its media credentials', () async {
    await StorageService.setString('auth_token', 'account-token');
    const japaneseTrack = AudioTrack(
      id: 'jp',
      title: 'Japanese work',
      url: 'https://media.example/audio.m4a?token=media-token',
      artworkUrl: 'https://media.example/cover.jpg?token=cover-token',
      lyricUrl: 'https://media.example/subtitle.vtt?token=lyric-token',
      workId: -42,
    );
    const accountTrack = AudioTrack(
      id: 'account',
      title: 'Account work',
      url: 'https://example.invalid/audio?token=old-token',
      workId: 42,
    );
    sessions.snapshot = const PlaybackSessionSnapshot(
      queue: [japaneseTrack, accountTrack],
      currentIndex: 0,
      position: Duration.zero,
      ownerKey: 'https://example.invalid\ntester',
    );

    await service.restorePlaybackSession();

    expect(service.queue.first, japaneseTrack);
    expect(
      service.queue.last.url,
      'https://example.invalid/audio?token=account-token',
    );
  });

  test('a newer track cancels a hanging restore position correction', () async {
    sessions.snapshot = PlaybackSessionSnapshot(
      queue: [tracks[0]],
      currentIndex: 0,
      position: const Duration(minutes: 6),
      ownerKey: 'https://example.invalid\ntester',
    );
    player.holdNextSeek = true;

    final restoring = service.restorePlaybackSession();
    await until(() => player.pendingSeek != null);
    final replacing = service.updateQueue([tracks[1]], autoplay: true);

    try {
      await replacing.timeout(const Duration(milliseconds: 100));
    } finally {
      player.finishSeek();
      await Future.wait([restoring, replacing]);
    }

    expect(service.currentTrack?.id, tracks[1].id);
    expect(player.source, tracks[1].url);
  });

  test('stop cancels a hanging restore position correction', () async {
    sessions.snapshot = PlaybackSessionSnapshot(
      queue: [tracks[0]],
      currentIndex: 0,
      position: const Duration(minutes: 6),
      ownerKey: 'https://example.invalid\ntester',
    );
    player.holdNextSeek = true;

    final restoring = service.restorePlaybackSession();
    await until(() => player.pendingSeek != null);
    final stopping = service.stop();

    try {
      await Future.wait([
        restoring,
        stopping,
      ]).timeout(const Duration(milliseconds: 100));
    } finally {
      player.finishSeek();
      await Future.wait([restoring, stopping]);
    }

    expect(player.playing, isFalse);
    expect(service.isTrackLoading, isFalse);
  });

  test(
    'session restoration bounds a hanging position correction seek',
    () async {
      final timeoutPlayer = _RestoreTimeoutPlayer()..holdNextSeek = true;
      final timeoutSessions = MemorySessionStore()
        ..snapshot = PlaybackSessionSnapshot(
          queue: [tracks[0]],
          currentIndex: 0,
          position: const Duration(minutes: 6),
          ownerKey: 'https://example.invalid\ntester',
        );
      final timeoutService = AudioPlayerService.forTesting(
        timeoutPlayer,
        sessionStore: timeoutSessions,
        androidSeekRecovery: true,
        seekRecoveryTimeout: const Duration(milliseconds: 30),
      );
      timeoutService.updatePreloadThreshold(null);
      addTearDown(timeoutService.dispose);

      final restoring = timeoutService.restorePlaybackSession();
      await until(() => timeoutPlayer.pendingSeek != null);

      try {
        await restoring.timeout(const Duration(milliseconds: 100));
      } finally {
        timeoutPlayer.finishSeek();
        await restoring;
      }

      expect(timeoutService.isTrackLoading, isFalse);
    },
  );

  test(
    'clear during loading leaves no published track or saved session',
    () async {
      await service.updateQueue(tracks, autoplay: true);
      player.holdNextLoad = true;
      final loading = service.skipToNext();
      await until(() => player.pendingLoad != null);
      await service.clearQueue();
      await loading;
      expect(service.queue, isEmpty);
      expect(service.currentTrack, isNull);
      expect(service.isTrackLoading, isFalse);
      expect(player.playing, isFalse);
      expect(sessions.snapshot, isNull);
    },
  );

  test('seek remains protected while the new source is loading', () async {
    player.holdNextLoad = true;
    final loading = service.updateQueue(tracks);
    await until(() => player.pendingLoad != null);
    await service.seek(const Duration(seconds: 8));
    await service.seekForward(const Duration(seconds: 10));
    await service.seekBackward(const Duration(seconds: 10));
    expect(player.seeks, isEmpty);
    player.finishLoad();
    await loading;
    await service.seek(const Duration(seconds: 8));
    expect(player.seeks, [const Duration(seconds: 8)]);
  });

  test(
    'restore read completed after a new queue cannot overwrite it',
    () async {
      sessions.loadGate = Completer<PlaybackSessionSnapshot?>();
      final restore = service.restorePlaybackSession();
      await service.updateQueue([tracks[2]], autoplay: true);
      sessions.loadGate!.complete(
        const PlaybackSessionSnapshot(
          queue: tracks,
          currentIndex: 0,
          position: Duration(seconds: 24),
          ownerKey: 'https://example.invalid\ntester',
        ),
      );
      await restore;
      expect(service.currentTrack?.id, 'c');
      expect(player.seeks, isEmpty);
    },
  );
}

Future<void> until(bool Function() ready) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    if (ready()) return;
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  fail('Expected operation did not start');
}

class _ProgressApi extends KikoeruApiService {
  @override
  Future<Map<String, dynamic>> getWork(
    int id, {
    bool forceRefresh = false,
    CancelToken? cancelToken,
  }) async => {'id': id, 'title': 'Work', 'progress': 'marked'};
}

class ControlledPlayer extends Fake implements AudioPlayer {
  final positions = StreamController<Duration>.broadcast(sync: true);
  final states = StreamController<PlayerState>.broadcast();
  final loaded = <String>[];
  final played = <String?>[];
  final seeks = <Duration>[];
  final initialPositions = <Duration?>[];
  String? source;
  Map<String, String>? requestHeaders;
  AudioSource? loadedAudioSource;
  bool holdNextLoad = false;
  bool holdNextSeek = false;
  bool failFileAudioSource = false;
  bool pauseStarted = false;
  Completer<Duration?>? pendingLoad;
  Completer<void>? pendingSeek;
  Completer<void>? stopGate;
  Completer<void>? pauseGate;
  int stopCount = 0;
  @override
  bool playing = false;
  @override
  Duration position = Duration.zero;
  @override
  Duration bufferedPosition = const Duration(minutes: 5);
  @override
  Duration? get duration => const Duration(minutes: 5);
  @override
  ProcessingState processingState = ProcessingState.idle;
  @override
  PlayerState get playerState => PlayerState(playing, processingState);
  @override
  Stream<PlayerState> get playerStateStream => states.stream;
  @override
  AudioSource? get audioSource => loadedAudioSource;
  @override
  Stream<Duration> get positionStream => positions.stream;
  @override
  Stream<Duration?> get durationStream => Stream.value(duration);
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<void> setSpeed(double speed) async {}
  @override
  Future<void> setLoopMode(LoopMode mode) async {}

  void emitPlayerState() => states.add(playerState);

  @override
  Future<Duration?> setAudioSource(
    AudioSource audioSource, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) async {
    final uriAudioSource = audioSource is ClippingAudioSource
        ? audioSource.child
        : audioSource as UriAudioSource;
    final uri = uriAudioSource.uri;
    requestHeaders = uriAudioSource.headers;
    if (failFileAudioSource && uri.scheme == 'file') {
      throw PlayerException(1, 'Local file source failed');
    }
    loadedAudioSource = audioSource;
    source = uri.scheme == 'file' ? uri.toFilePath() : uri.toString();
    loaded.add(source!);
    initialPositions.add(initialPosition);
    position = initialPosition ?? Duration.zero;
    processingState = ProcessingState.loading;
    emitPlayerState();
    if (holdNextLoad) {
      holdNextLoad = false;
      final pending = Completer<Duration?>();
      pendingLoad = pending;
      await pending.future;
      if (identical(pendingLoad, pending)) pendingLoad = null;
    }
    processingState = ProcessingState.ready;
    emitPlayerState();
    return duration;
  }

  void finishLoad() {
    pendingLoad!.complete(duration);
  }

  @override
  Future<void> play() async {
    playing = true;
    played.add(source);
    emitPlayerState();
  }

  @override
  Future<void> pause() async {
    playing = false;
    emitPlayerState();
    pauseStarted = true;
    await pauseGate?.future;
  }

  @override
  Future<void> stop() async {
    stopCount++;
    playing = false;
    final pending = pendingLoad;
    pendingLoad = null;
    if (pending != null && !pending.isCompleted) {
      pending.completeError(PlayerInterruptedException('Loading interrupted'));
    }
    await stopGate?.future;
    processingState = ProcessingState.idle;
    emitPlayerState();
  }

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    this.position = position ?? Duration.zero;
    seeks.add(this.position);
    processingState = ProcessingState.buffering;
    emitPlayerState();
    if (holdNextSeek) {
      holdNextSeek = false;
      final pending = Completer<void>();
      pendingSeek = pending;
      await pending.future;
      if (identical(pendingSeek, pending)) pendingSeek = null;
    }
    processingState = ProcessingState.ready;
    emitPlayerState();
  }

  void finishSeek() {
    final pending = pendingSeek;
    if (pending != null && !pending.isCompleted) pending.complete();
  }

  @override
  Future<void> dispose() async {
    await states.close();
    await positions.close();
  }
}

class _RestoreTimeoutPlayer extends ControlledPlayer {
  @override
  Stream<PlaybackEvent> get playbackEventStream => const Stream.empty();
}

class _RecordingCacheDownloader extends AudioCacheDownloader {
  _RecordingCacheDownloader() : super(files: CacheService.audioCacheFiles);

  final targets = <AudioCacheRequest?>[];

  @override
  Future<bool> setTarget(AudioCacheRequest? request) async {
    targets.add(request);
    return false;
  }
}

class MemorySessionStore implements PlaybackSessionStore {
  PlaybackSessionSnapshot? snapshot;
  Completer<PlaybackSessionSnapshot?>? loadGate;
  int clearCount = 0;
  @override
  Future<PlaybackSessionSnapshot?> load() async => loadGate?.future ?? snapshot;
  @override
  Future<void> save(PlaybackSessionSnapshot snapshot) async =>
      this.snapshot = snapshot;
  @override
  Future<void> savePosition(Duration position) async {}
  @override
  Future<void> clear() async {
    clearCount++;
    snapshot = null;
  }
}
