import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:iroru/src/services/local_history_database.dart';
import 'package:iroru/src/videos/video_library.dart';

import 'local_history_database_fake.dart';

class _FailOnceHistoryDatabase extends FakeLocalHistoryDatabase {
  bool _failed = false;

  @override
  Future<void> save(LocalHistoryType type, LocalHistoryEntry entry) async {
    if (!_failed) {
      _failed = true;
      throw StateError('write failed');
    }
    await super.save(type, entry);
  }
}

class _GatedSaveHistoryDatabase extends FakeLocalHistoryDatabase {
  final Completer<void> saveStarted = Completer<void>();
  final Completer<void> releaseSave = Completer<void>();

  @override
  Future<void> save(LocalHistoryType type, LocalHistoryEntry entry) async {
    if (!saveStarted.isCompleted) saveStarted.complete();
    await releaseSave.future;
    await super.save(type, entry);
  }
}

class _FailDeleteHistoryDatabase extends FakeLocalHistoryDatabase {
  @override
  Future<void> delete(LocalHistoryType type, String id) async {
    throw StateError('delete failed');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'resume positions and video volume survive reopening on this device',
    () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final historyDatabase = FakeLocalHistoryDatabase();
      final library = VideoLibrary(
        preferences: preferences,
        historyDatabase: historyDatabase,
      );
      await library.initialize();

      await library.savePosition(
        'video-a',
        const Duration(minutes: 2, seconds: 3),
        details: const {'title': 'First video', 'durationMs': 123000},
      );
      await library.savePosition('video-b', const Duration(seconds: 19));
      await library.setVolume(37.5);
      library.dispose();

      final saved = historyDatabase.entry(LocalHistoryType.video, 'video-a')!;
      expect(saved.position, 123000);
      expect(saved.details['title'], 'First video');
      expect(saved.updatedAt.millisecondsSinceEpoch, greaterThan(0));

      final restored = VideoLibrary(
        preferences: preferences,
        historyDatabase: historyDatabase,
      );
      await restored.initialize();
      expect(
        restored.positionFor('video-a'),
        const Duration(minutes: 2, seconds: 3),
      );
      expect(restored.positionFor('video-b'), const Duration(seconds: 19));
      expect(restored.positionFor('unknown'), Duration.zero);
      expect(restored.volume, 37.5);
      restored.dispose();
    },
  );

  test('video volume stays within the media-kit range', () async {
    SharedPreferences.setMockInitialValues({});
    final library = VideoLibrary(
      preferences: await SharedPreferences.getInstance(),
      historyDatabase: FakeLocalHistoryDatabase(),
    );
    await library.initialize();

    await library.setVolume(140);
    expect(library.volume, 100);
    await library.setVolume(-10);
    expect(library.volume, 0);
    library.dispose();
  });

  test('progress saves preserve playback time after reopening', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final historyDatabase = FakeLocalHistoryDatabase();
    final library = VideoLibrary(
      preferences: preferences,
      historyDatabase: historyDatabase,
    );
    addTearDown(library.dispose);
    final playedAt = DateTime(2026, 12, 30, 20, 15);
    await library.savePosition(
      'video',
      const Duration(minutes: 15),
      details: const {'title': 'Video'},
      playedAt: playedAt,
    );

    await library.savePosition(
      'video',
      const Duration(minutes: 25),
      details: const {'durationMs': 3600000},
    );

    final restored = VideoLibrary(
      preferences: preferences,
      historyDatabase: historyDatabase,
    );
    addTearDown(restored.dispose);
    await restored.initialize();
    expect(restored.positionFor('video'), const Duration(minutes: 25));
    expect(restored.historyEntries.single.updatedAt, playedAt);
    expect(restored.historyEntries.single.details, {
      'title': 'Video',
      'durationMs': 3600000,
    });
  });

  test('replay updates time at the same position', () async {
    SharedPreferences.setMockInitialValues({});
    final historyDatabase = FakeLocalHistoryDatabase();
    final library = VideoLibrary(historyDatabase: historyDatabase);
    addTearDown(library.dispose);
    final firstPlayedAt = DateTime(2026, 12, 30, 20);
    final lastPlayedAt = DateTime(2026, 12, 30, 21);
    const position = Duration(seconds: 4);
    await library.savePosition('video', position, playedAt: firstPlayedAt);
    await library.savePosition('other', position, playedAt: firstPlayedAt);

    await library.savePosition('video', position, playedAt: lastPlayedAt);

    expect(library.historyEntries.map((entry) => entry.id), ['video', 'other']);
    expect(library.historyEntries.first.updatedAt, lastPlayedAt);
    expect(
      historyDatabase.entry(LocalHistoryType.video, 'video')?.updatedAt,
      lastPlayedAt,
    );
  });

  for (final failsFirst in [false, true]) {
    test('older time keeps new progress (retry=$failsFirst)', () async {
      SharedPreferences.setMockInitialValues({});
      final historyDatabase = failsFirst
          ? _FailOnceHistoryDatabase()
          : FakeLocalHistoryDatabase();
      final library = VideoLibrary(historyDatabase: historyDatabase);
      addTearDown(library.dispose);
      final pausedAt = DateTime(2026, 12, 30, 20, 15);
      final replayedAt = DateTime(2026, 12, 30, 21);
      final replaySave = library.savePosition(
        'video',
        const Duration(minutes: 15),
        playedAt: replayedAt,
      );
      if (failsFirst) {
        await expectLater(replaySave, throwsStateError);
      } else {
        await replaySave;
      }

      await library.savePosition(
        'video',
        const Duration(minutes: 10),
        playedAt: pausedAt,
      );

      expect(library.historyEntries.single.updatedAt, replayedAt);
      expect(library.positionFor('video'), const Duration(minutes: 10));
      final saved = historyDatabase.entry(LocalHistoryType.video, 'video')!;
      expect(saved.updatedAt, replayedAt);
      expect(saved.position, const Duration(minutes: 10).inMilliseconds);
    });
  }

  test('legacy position preferences are ignored and preserved', () async {
    const legacy = '{"legacy":9000}';
    SharedPreferences.setMockInitialValues({
      'video_resume_positions_v1': legacy,
    });
    final preferences = await SharedPreferences.getInstance();
    final library = VideoLibrary(
      preferences: preferences,
      historyDatabase: FakeLocalHistoryDatabase(),
    );
    await library.initialize();

    expect(library.positionFor('legacy'), Duration.zero);
    await library.savePosition('fresh', const Duration(seconds: 4));
    expect(preferences.getString('video_resume_positions_v1'), legacy);
    library.dispose();
  });

  test('queued saves preserve captured playback time', () async {
    SharedPreferences.setMockInitialValues({});
    final historyDatabase = _GatedSaveHistoryDatabase();
    final library = VideoLibrary(historyDatabase: historyDatabase);
    addTearDown(library.dispose);
    final startedAt = DateTime(2026, 12, 30, 20);
    final pausedAt = DateTime(2026, 12, 30, 20, 15);
    final firstSave = library.savePosition(
      'video',
      Duration.zero,
      playedAt: startedAt,
    );
    await historyDatabase.saveStarted.future;
    final pausedSave = library.savePosition(
      'video',
      const Duration(minutes: 15),
      playedAt: pausedAt,
    );
    final seekSave = library.savePosition('video', const Duration(minutes: 25));
    historyDatabase.releaseSave.complete();
    await Future.wait([firstSave, pausedSave, seekSave]);

    expect(library.historyEntries.single.updatedAt, pausedAt);
    expect(library.positionFor('video'), const Duration(minutes: 25));
    expect(
      historyDatabase.entry(LocalHistoryType.video, 'video')?.updatedAt,
      pausedAt,
    );
  });

  test(
    'a failed write leaves the saved position available for retry',
    () async {
      SharedPreferences.setMockInitialValues({});
      final historyDatabase = _FailOnceHistoryDatabase();
      final library = VideoLibrary(historyDatabase: historyDatabase);
      addTearDown(library.dispose);
      const position = Duration(seconds: 4);
      final playedAt = DateTime(2026, 12, 30, 20, 15);

      await expectLater(
        library.savePosition('video', position, playedAt: playedAt),
        throwsStateError,
      );
      expect(library.positionFor('video'), Duration.zero);

      await library.savePosition('video', position);
      expect(library.positionFor('video'), position);
      expect(
        historyDatabase.entry(LocalHistoryType.video, 'video')?.position,
        4000,
      );
      expect(library.historyEntries.single.updatedAt, playedAt);
    },
  );

  test('history is newest first and deletion clears the resume cache', () async {
    SharedPreferences.setMockInitialValues({});
    final historyDatabase = FakeLocalHistoryDatabase();
    final library = VideoLibrary(
      preferences: await SharedPreferences.getInstance(),
      historyDatabase: historyDatabase,
    );
    addTearDown(library.dispose);
    final now = DateTime.now();
    await historyDatabase.save(
      LocalHistoryType.video,
      LocalHistoryEntry(
        id: 'older',
        position: 1000,
        updatedAt: now.subtract(const Duration(hours: 1)),
      ),
    );
    await historyDatabase.save(
      LocalHistoryType.video,
      LocalHistoryEntry(
        id: 'newer',
        position: 2000,
        updatedAt: now,
      ),
    );
    await library.initialize();

    expect(library.historyEntries.map((entry) => entry.id), [
      'newer',
      'older',
    ]);

    await library.deleteHistory('older');

    expect(library.positionFor('older'), Duration.zero);
    expect(historyDatabase.entry(LocalHistoryType.video, 'older'), isNull);
    expect(library.historyEntries.map((entry) => entry.id), ['newer']);
  });

  test('deletion prevents an in-flight save from restoring the card', () async {
    SharedPreferences.setMockInitialValues({});
    final historyDatabase = _GatedSaveHistoryDatabase();
    final library = VideoLibrary(
      preferences: await SharedPreferences.getInstance(),
      historyDatabase: historyDatabase,
    );
    addTearDown(library.dispose);

    final save = library.savePosition(
      'video',
      const Duration(seconds: 4),
      details: const {'title': 'Video'},
    );
    await historyDatabase.saveStarted.future;
    final deletion = library.deleteHistory('video');
    historyDatabase.releaseSave.complete();
    await save;
    await deletion;

    expect(library.historyEntries, isEmpty);
    expect(historyDatabase.entry(LocalHistoryType.video, 'video'), isNull);
  });

  test('a failed deletion restores the previous history entry', () async {
    SharedPreferences.setMockInitialValues({});
    final historyDatabase = _FailDeleteHistoryDatabase();
    final library = VideoLibrary(
      preferences: await SharedPreferences.getInstance(),
      historyDatabase: historyDatabase,
    );
    addTearDown(library.dispose);
    await library.savePosition('video', const Duration(seconds: 7));

    await expectLater(
      library.deleteHistory('video'),
      throwsStateError,
    );

    expect(library.positionFor('video'), const Duration(seconds: 7));
    expect(library.historyEntries.single.id, 'video');
  });
}
