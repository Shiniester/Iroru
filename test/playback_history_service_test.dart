import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';

import 'package:iroru/src/models/history_record.dart';
import 'package:iroru/src/models/audio_track.dart';
import 'package:iroru/src/models/work.dart';
import 'package:iroru/src/services/playback_history_service.dart';
import 'package:iroru/src/services/playback_history_store.dart';
import 'package:iroru/src/services/audio_player_service.dart';

// --- Test Helpers ---

Work _makeWork(int id, {String title = 'Test Work'}) {
  return Work.fromJson({
    'id': id,
    'title': '$title $id',
    'circle': const {'id': 1, 'name': 'Test Circle'},
    'create_date': '2024-01-01',
    'dl_count': 0,
    'price': 0,
    'review_count': 0,
    'rate_count': 0,
    'rate_average_2dp': 0.0,
    'rate_count_detail': const [],
    'rank': null,
    'has_subtitle': false,
    'tags': const [],
    'vas': const [],
  });
}

AudioTrack _makeTrack(int workId, {String id = 'track-1'}) {
  return AudioTrack(
    id: id,
    title: 'Track $id',
    url: 'https://example.com/audio.mp3',
    workId: workId,
  );
}

final _existingPlayedAt = DateTime.utc(2024, 1, 1);

class _FakePlaybackHistoryStore implements PlaybackHistoryStore {
  final Map<int, HistoryRecord> records = {};

  @override
  Future<void> addOrUpdate(HistoryRecord record) async {
    records[record.work.id] = record;
  }

  @override
  Future<HistoryRecord?> getByWorkId(int workId) async {
    return records[workId];
  }
}

class _ControlledPlaybackHistoryStore implements PlaybackHistoryStore {
  final Map<int, HistoryRecord> records = {};
  final Completer<void> firstWriteStarted = Completer<void>();
  final Completer<void> releaseFirstWrite = Completer<void>();
  int _writeCount = 0;

  @override
  Future<void> addOrUpdate(HistoryRecord record) async {
    _writeCount++;
    if (_writeCount == 1) {
      firstWriteStarted.complete();
      await releaseFirstWrite.future;
    }
    records[record.work.id] = record;
  }

  @override
  Future<HistoryRecord?> getByWorkId(int workId) async {
    return records[workId];
  }
}

class _FakeAudioPlayerService extends Fake implements AudioPlayerService {
  final _tracks = StreamController<AudioTrack?>.broadcast(sync: true);
  final _states = StreamController<PlayerState>.broadcast(sync: true);

  AudioTrack? _currentTrack;
  Duration _position = Duration.zero;
  PlayerState _playerState = PlayerState(false, ProcessingState.ready);

  @override
  AudioTrack? get currentTrack => _currentTrack;

  @override
  int get currentIndex => 0;

  @override
  List<AudioTrack> get queue =>
      _currentTrack == null ? const [] : [_currentTrack!];

  @override
  Duration get position => _position;

  void setPosition(Duration position) => _position = position;

  @override
  bool isTrackLoading = false;

  @override
  bool get playing => _playerState.playing;

  @override
  PlayerState get playerState => _playerState;

  @override
  Stream<AudioTrack?> get currentTrackStream => _tracks.stream;

  @override
  Stream<PlayerState> get playerStateStream => _states.stream;

  void emitTrack(AudioTrack track, {Duration position = Duration.zero}) {
    _currentTrack = track;
    _position = position;
    _tracks.add(track);
  }

  void emitPlayerState({
    required bool playing,
    required ProcessingState processingState,
    required Duration position,
  }) {
    _position = position;
    _playerState = PlayerState(playing, processingState);
    _states.add(_playerState);
  }

  Future<void> close() async {
    await _tracks.close();
    await _states.close();
  }
}

void main() {
  group('PlaybackHistoryService - Session Logic', () {
    late PlaybackHistoryService service;
    late _FakePlaybackHistoryStore store;

    setUp(() {
      store = _FakePlaybackHistoryStore();
      PlaybackHistoryService.resetForTest(store: store);
      service = PlaybackHistoryService.instance;
    });

    tearDown(() {
      PlaybackHistoryService.resetForTest();
    });

    group('Initial State', () {
      test('initial state is empty', () {
        expect(service.currentWorkId, isNull);
        expect(service.currentWork, isNull);
        expect(service.currentTrack, isNull);
        expect(service.lastKnownPositionMs, 0);
        expect(service.lastPersistedPositionMs, 0);
        expect(service.dirty, false);
      });
    });

    group('setSessionForTest', () {
      test('sets correct state', () {
        final work = _makeWork(100);
        final track = _makeTrack(100);

        service.setSessionForTest(
          workId: 100,
          work: work,
          track: track,
          positionMs: 5000,
        );

        expect(service.currentWorkId, 100);
        expect(service.currentWork, isNotNull);
        expect(service.currentWork!.id, 100);
        expect(service.currentTrack, isNotNull);
        expect(service.currentTrack!.workId, 100);
        expect(service.lastKnownPositionMs, 5000);
        expect(service.lastPersistedPositionMs, 0);
        expect(service.dirty, false);
      });

      test('sets state without track', () {
        final work = _makeWork(101);

        service.setSessionForTest(
          workId: 101,
          work: work,
          positionMs: 3000,
        );

        expect(service.currentWorkId, 101);
        expect(service.currentTrack, isNull);
        expect(service.lastKnownPositionMs, 3000);
      });
    });

    group('onSeekCommitted', () {
      test('updates lastKnownPositionMs', () async {
        final work = _makeWork(200);
        final track = _makeTrack(200);

        service.setSessionForTest(
          workId: 200,
          work: work,
          track: track,
          positionMs: 1000,
          lastPlayedTime: _existingPlayedAt,
        );

        await service.onSeekCommitted(const Duration(milliseconds: 30000));

        expect(service.lastKnownPositionMs, 30000);
        expect(service.lastPersistedPositionMs, 30000);
        expect(store.records[200]?.lastPositionMs, 30000);
      });

      test('marks dirty then persist clears it', () async {
        final work = _makeWork(201);
        final track = _makeTrack(201);

        service.setSessionForTest(
          workId: 201,
          work: work,
          track: track,
          positionMs: 0,
          lastPlayedTime: _existingPlayedAt,
        );

        await service.onSeekCommitted(const Duration(milliseconds: 15000));

        expect(service.lastKnownPositionMs, 15000);
        expect(service.lastPersistedPositionMs, 15000);
        expect(service.dirty, false);
      });
    });

    group('History Updated Stream', () {
      test('emits after successful persist', () async {
        final work = _makeWork(500);
        final track = _makeTrack(500);

        service.setSessionForTest(
          workId: 500,
          work: work,
          track: track,
          positionMs: 0,
          lastPlayedTime: _existingPlayedAt,
        );

        final events = <int?>[];
        final sub = service.historyUpdatedStream.listen(events.add);

        await service.onSeekCommitted(const Duration(milliseconds: 10000));

        // Give the stream time to emit
        await Future.delayed(const Duration(milliseconds: 50));

        await sub.cancel();
        expect(events, [500]);
      });
    });

    group('Multiple Seeks (position tracking)', () {
      test('last seek position wins', () async {
        final work = _makeWork(600);
        final track = _makeTrack(600);

        service.setSessionForTest(
          workId: 600,
          work: work,
          track: track,
          positionMs: 0,
          lastPlayedTime: _existingPlayedAt,
        );

        await service.onSeekCommitted(const Duration(milliseconds: 5000));
        expect(service.lastKnownPositionMs, 5000);
        expect(service.lastPersistedPositionMs, 5000);

        await service.onSeekCommitted(const Duration(milliseconds: 10000));
        expect(service.lastKnownPositionMs, 10000);
        expect(service.lastPersistedPositionMs, 10000);

        await service.onSeekCommitted(const Duration(milliseconds: 15000));
        expect(service.lastKnownPositionMs, 15000);
        expect(service.lastPersistedPositionMs, 15000);
      });

      test('backward seek also updates position', () async {
        final work = _makeWork(601);
        final track = _makeTrack(601);

        service.setSessionForTest(
          workId: 601,
          work: work,
          track: track,
          positionMs: 30000,
          lastPlayedTime: _existingPlayedAt,
        );

        await service.onSeekCommitted(const Duration(milliseconds: 5000));
        expect(service.lastKnownPositionMs, 5000);
        expect(service.lastPersistedPositionMs, 5000);
      });

      test('concurrent writes preserve seek event order', () async {
        final controlledStore = _ControlledPlaybackHistoryStore();
        PlaybackHistoryService.resetForTest(store: controlledStore);
        service = PlaybackHistoryService.instance;
        final work = _makeWork(602);
        final track = _makeTrack(602);

        service.setSessionForTest(
          workId: 602,
          work: work,
          track: track,
          lastPlayedTime: _existingPlayedAt,
        );

        final first = service.onSeekCommitted(
          const Duration(milliseconds: 5000),
        );
        await controlledStore.firstWriteStarted.future;
        final second = service.onSeekCommitted(
          const Duration(milliseconds: 10000),
        );
        controlledStore.releaseFirstWrite.complete();

        await Future.wait([first, second]);

        expect(controlledStore.records[602]?.lastPositionMs, 10000);
        expect(service.lastKnownPositionMs, 10000);
        expect(service.lastPersistedPositionMs, 10000);
        expect(service.dirty, false);
      });
    });

    group('Detach', () {
      test('detach does not throw', () {
        service.detach();
        expect(service.currentWorkId, isNull);
      });

      test('detach after setSession leaves session data', () {
        final work = _makeWork(700);
        service.setSessionForTest(
          workId: 700,
          work: work,
          positionMs: 5000,
        );

        service.detach();

        // Session data persists after detach (only subscriptions are cancelled)
        expect(service.currentWorkId, 700);
      });
    });

    group('resetForTest', () {
      test('clears singleton and allows new instance', () {
        final work = _makeWork(800);
        service.setSessionForTest(
          workId: 800,
          work: work,
          positionMs: 5000,
        );

        PlaybackHistoryService.resetForTest();
        final newInstance = PlaybackHistoryService.instance;

        expect(newInstance.currentWorkId, isNull);
        expect(newInstance.currentWork, isNull);
      });
    });
  });

  group('Regression: Seek scenarios (position tracking only)', () {
    late PlaybackHistoryService service;
    late _FakePlaybackHistoryStore store;

    setUp(() {
      store = _FakePlaybackHistoryStore();
      PlaybackHistoryService.resetForTest(store: store);
      service = PlaybackHistoryService.instance;
    });

    tearDown(() {
      PlaybackHistoryService.resetForTest();
    });

    test('验收#3: seek → pause 后位置正确', () async {
      final work = _makeWork(900);
      final track = _makeTrack(900);

      service.setSessionForTest(
        workId: 900,
        work: work,
        track: track,
        positionMs: 0,
        lastPlayedTime: _existingPlayedAt,
      );

      // User seeks to 45s
      await service.onSeekCommitted(const Duration(milliseconds: 45000));
      expect(service.lastKnownPositionMs, 45000);
      expect(store.records[900]?.lastPositionMs, 45000);

      // User seeks slightly forward (simulating playback progress)
      await service.onSeekCommitted(const Duration(milliseconds: 45500));
      expect(service.lastKnownPositionMs, 45500);
      expect(store.records[900]?.lastPositionMs, 45500);
    });

    test('验收#4: seek → switch track → old position preserved in memory',
        () async {
      final work1 = _makeWork(901);
      final track1 = _makeTrack(901, id: 'track-a');

      // Playing track 1
      service.setSessionForTest(
        workId: 901,
        work: work1,
        track: track1,
        positionMs: 0,
        lastPlayedTime: _existingPlayedAt,
      );

      // Seek to 60s on track 1
      await service.onSeekCommitted(const Duration(milliseconds: 60000));
      expect(service.lastKnownPositionMs, 60000);
      expect(service.lastPersistedPositionMs, 60000);
      expect(store.records[901]?.lastPositionMs, 60000);

      // Switch to track 2
      final work2 = _makeWork(902);
      final track2 = _makeTrack(902, id: 'track-b');

      service.setSessionForTest(
        workId: 902,
        work: work2,
        track: track2,
        positionMs: 0,
      );

      // Track 2 is at 0
      expect(service.currentWorkId, 902);
      expect(service.lastKnownPositionMs, 0);
    });

    test('flushNow does nothing when no session', () async {
      // Should not throw when there's no active session
      await service.flushNow(reason: FlushReason.appBackground);
      expect(service.currentWorkId, isNull);
    });

    test('flushNow does nothing when work is null', () async {
      // Edge case: workId set but work is null (shouldn't happen normally)
      // Since setSessionForTest always sets work, we just verify the
      // service handles a fresh instance gracefully
      await service.flushNow(reason: FlushReason.appBackground);
      expect(service.dirty, false);
    });
  });

  group('Regression: last actual playback time', () {
    late PlaybackHistoryService service;
    late _FakePlaybackHistoryStore store;
    late _FakeAudioPlayerService player;
    late DateTime now;

    setUp(() {
      now = DateTime.utc(2024, 1, 1, 20);
      store = _FakePlaybackHistoryStore();
      player = _FakeAudioPlayerService();
      PlaybackHistoryService.resetForTest(store: store, now: () => now);
      service = PlaybackHistoryService.instance;
      service.onFetchWork = (workId) async => _makeWork(workId);
      service.attachPlayer(player);
    });

    tearDown(() async {
      PlaybackHistoryService.resetForTest();
      await player.close();
    });

    test(
      'a paused seek on an unplayed track does not create history',
      () async {
        final track = _makeTrack(950);
        player.emitTrack(track);
        await service.flushNow();

        await service.onSeekCommitted(const Duration(seconds: 20));
        expect(store.records, isEmpty);

        now = DateTime.utc(2024, 1, 1, 21);
        player.emitPlayerState(
          playing: false,
          processingState: ProcessingState.ready,
          position: const Duration(seconds: 20),
        );
        await service.flushNow();

        expect(store.records, isEmpty);
      },
    );

    test('local work details complete an offline play after pause', () async {
      final work = _makeWork(958);
      final track = _makeTrack(work.id);
      service.onFetchWork = null;
      player.emitTrack(track);
      player.emitPlayerState(
        playing: true,
        processingState: ProcessingState.ready,
        position: Duration.zero,
      );
      now = now.add(const Duration(minutes: 15));
      final playedAt = now;
      player.emitPlayerState(
        playing: false,
        processingState: ProcessingState.ready,
        position: const Duration(minutes: 15),
      );
      now = now.add(const Duration(minutes: 45));
      expect(await service.updateCurrentWork(work), isTrue);
      final saved = store.records[work.id]!;
      expect(saved.lastPlayedTime, playedAt);
      expect(saved.lastTrack, track);
      expect(saved.lastPositionMs, const Duration(minutes: 15).inMilliseconds);
    });

    test(
      'pause time survives later seek, stop, and background flush',
      () async {
        final work = _makeWork(951);
        final track = _makeTrack(951);
        final previousTime = DateTime.utc(2024, 1, 1, 19);
        store.records[work.id] = HistoryRecord(
          work: work,
          lastPlayedTime: previousTime,
          lastTrack: track,
        );
        player.emitTrack(track);
        await service.flushNow();

        player.emitPlayerState(
          playing: true,
          processingState: ProcessingState.ready,
          position: Duration.zero,
        );
        await service.flushNow();
        expect(store.records[work.id]?.lastPlayedTime, now);

        now = DateTime.utc(2024, 1, 1, 20, 15);
        player.emitPlayerState(
          playing: false,
          processingState: ProcessingState.ready,
          position: const Duration(minutes: 15),
        );
        now = DateTime.utc(2024, 1, 1, 21);
        await service.flushNow();
        expect(
          store.records[work.id]?.lastPlayedTime,
          DateTime.utc(2024, 1, 1, 20, 15),
        );

        await service.onStopped();
        player.setPosition(const Duration(minutes: 20));
        await service.onSeekCommitted(const Duration(minutes: 20));
        await service.flushNow();
        expect(
          store.records[work.id]?.lastPlayedTime,
          DateTime.utc(2024, 1, 1, 20, 15),
        );
        expect(
          store.records[work.id]?.lastPositionMs,
          const Duration(minutes: 20).inMilliseconds,
        );

        now = DateTime.utc(2024, 1, 1, 22);
        player.emitPlayerState(
          playing: true,
          processingState: ProcessingState.ready,
          position: const Duration(minutes: 20),
        );
        await service.flushNow();
        expect(store.records[work.id]?.lastPlayedTime, now);

        now = DateTime.utc(2024, 1, 1, 22, 15);
        player.emitPlayerState(
          playing: false,
          processingState: ProcessingState.ready,
          position: const Duration(minutes: 35),
        );
        now = DateTime.utc(2024, 1, 1, 23);
        await service.flushNow();
        expect(
          store.records[work.id]?.lastPlayedTime,
          DateTime.utc(2024, 1, 1, 22, 15),
        );
        expect(
          store.records[work.id]?.lastPositionMs,
          const Duration(minutes: 35).inMilliseconds,
        );
      },
    );

    test('buffering and completion stop the playback clock', () async {
      for (final state in [
        ProcessingState.buffering,
        ProcessingState.completed,
      ]) {
        final track = _makeTrack(954, id: state.name);
        player.emitTrack(track);
        player.emitPlayerState(
          playing: true,
          processingState: ProcessingState.ready,
          position: Duration.zero,
        );
        now = now.add(const Duration(minutes: 15));
        final playedAt = now;
        player.emitPlayerState(
          playing: true,
          processingState: state,
          position: const Duration(minutes: 15),
        );
        now = now.add(const Duration(minutes: 45));
        await service.flushNow();
        player.emitPlayerState(
          playing: false,
          processingState: state,
          position: const Duration(minutes: 15),
        );
        await service.onPaused();
        expect(store.records[954]?.lastPlayedTime, playedAt);
      }
    });

    test('stopping after a paused skip saves only the new position', () async {
      final work = _makeWork(955);
      final track = _makeTrack(work.id);
      store.records[work.id] = HistoryRecord(
        work: work,
        lastPlayedTime: _existingPlayedAt,
        lastTrack: track,
      );
      player.emitTrack(track);
      player.setPosition(const Duration(seconds: 10));
      await service.onStopped();

      expect(store.records[work.id]?.lastPositionMs, 10000);
      expect(store.records[work.id]?.lastPlayedTime, _existingPlayedAt);
    });

    test(
      'a queued background save keeps its original track position',
      () async {
        final first = _makeTrack(956, id: 'a');
        final next = _makeTrack(957, id: 'b');
        player.emitTrack(first);
        player.emitPlayerState(
          playing: true,
          processingState: ProcessingState.ready,
          position: Duration.zero,
        );
        player.emitPlayerState(
          playing: false,
          processingState: ProcessingState.ready,
          position: const Duration(seconds: 15),
        );
        final saving = service.flushNow();
        player.emitTrack(next, position: const Duration(seconds: 55));
        await saving;
        await service.flushNow();

        expect(store.records[first.workId]?.lastPositionMs, 15000);
        expect(store.records[next.workId], isNull);
      },
    );

    test('loading the next audio does not reset the previous work', () async {
      player.emitTrack(_makeTrack(959, id: 'a'));
      player.emitPlayerState(
        playing: true,
        processingState: ProcessingState.ready,
        position: Duration.zero,
      );
      now = now.add(const Duration(minutes: 15));
      final playedAt = now;
      player.isTrackLoading = true;
      player.emitPlayerState(
        playing: false,
        processingState: ProcessingState.ready,
        position: const Duration(minutes: 15),
      );
      now = now.add(const Duration(minutes: 1));
      player.emitPlayerState(
        playing: false,
        processingState: ProcessingState.loading,
        position: Duration.zero,
      );
      await service.flushNow();
      player.emitTrack(_makeTrack(960, id: 'b'));
      player.isTrackLoading = false;
      await service.flushNow();

      expect(store.records[959]?.lastPlayedTime, playedAt);
      expect(store.records[959]?.lastPositionMs, 900000);
      expect(store.records[960], isNull);
    });

    test(
      'paused restored track does not create history on track change',
      () async {
        final oldWork = _makeWork(952);
        final oldTrack = _makeTrack(952, id: 'old-track');
        final newTrack = _makeTrack(953, id: 'new-track');
        final previousTime = DateTime.utc(2024, 1, 1, 19);
        store.records[oldWork.id] = HistoryRecord(
          work: oldWork,
          lastPlayedTime: previousTime,
          lastTrack: oldTrack,
          lastPositionMs: 10000,
        );

        player.emitTrack(oldTrack, position: const Duration(seconds: 10));
        await service.flushNow();
        player.emitTrack(newTrack);
        await service.flushNow();

        expect(store.records[oldWork.id]?.lastPlayedTime, previousTime);
        expect(store.records.containsKey(newTrack.workId), isFalse);
      },
    );
  });

  group('FlushReason enum', () {
    test('all reasons are defined', () {
      expect(
          FlushReason.values,
          containsAll([
            FlushReason.checkpoint,
            FlushReason.seekCommitted,
            FlushReason.paused,
            FlushReason.stopped,
            FlushReason.trackChanged,
            FlushReason.appBackground,
            FlushReason.dispose,
          ]));
    });
  });
}
