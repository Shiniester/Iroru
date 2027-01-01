import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iroru/src/models/audio_track.dart';
import 'package:iroru/src/models/download_task.dart';
import 'package:iroru/src/models/download_task_change.dart';
import 'package:iroru/src/providers/player_subtitle_candidates_provider.dart';
import 'package:iroru/src/services/audio_subtitle_generation_service.dart';
import 'package:iroru/src/services/download_file_path_service.dart';
import 'package:iroru/src/services/generated_subtitle_store.dart';
import 'package:iroru/src/services/local_audio_transcriber.dart';
import 'package:iroru/src/services/local_subtitle_model_store.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory temporaryDirectory;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'audio-subtitle-generation-',
    );
  });

  tearDown(() async {
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  test(
    'only reuses a parseable subtitle that matches the current audio',
    () async {
      final matchingPath = p.join(temporaryDirectory.path, 'matching.srt');
      final mismatchedPath = p.join(temporaryDirectory.path, 'mismatched.srt');
      final corruptPath = p.join(temporaryDirectory.path, 'corrupt.srt');
      await File(matchingPath).writeAsString(_validSrt);
      await File(mismatchedPath).writeAsString(_validSrt);
      await File(corruptPath).writeAsString('not a subtitle');
      final request = _request(title: 'voice.txt');

      final matchingService = AudioSubtitleGenerationService(
        candidateRepository: _candidateRepository([
          _candidate(matchingPath, matchesCurrentAudio: true),
        ]),
      );
      final mismatchedService = AudioSubtitleGenerationService(
        candidateRepository: _candidateRepository([
          _candidate(mismatchedPath, matchesCurrentAudio: false),
        ]),
      );
      final corruptService = AudioSubtitleGenerationService(
        candidateRepository: _candidateRepository([
          _candidate(corruptPath, matchesCurrentAudio: true),
        ]),
      );

      final matchingResult = await matchingService.generate(
        request,
        CancelToken(),
        (_, _) {},
      );
      final mismatchedResult = await mismatchedService.generate(
        request,
        CancelToken(),
        (_, _) {},
      );
      final corruptResult = await corruptService.generate(
        request,
        CancelToken(),
        (_, _) {},
      );

      expect(matchingResult.status, AudioSubtitleGenerationStatus.skipped);
      expect(
        mismatchedResult.status,
        AudioSubtitleGenerationStatus.unsupported,
      );
      expect(corruptResult.status, AudioSubtitleGenerationStatus.unsupported);
    },
  );

  test('accepts supported audio extensions at the generation gate', () async {
    final audioPath = p.join(temporaryDirectory.path, 'voice.data');
    await File(audioPath).writeAsBytes([1, 2, 3]);
    final transcriber = _FakeTranscriber();
    final service = AudioSubtitleGenerationService(
      modelStore: _FakeModelStore(),
      transcriber: transcriber,
      subtitleStore: _FakeGeneratedSubtitleStore(),
      candidateRepository: _candidateRepository(const []),
    );
    const extensions = [
      '.mp3',
      '.wav',
      '.flac',
      '.aac',
      '.m4a',
      '.ogg',
      '.opus',
    ];

    for (final extension in extensions) {
      final result = await service.generate(
        _request(audioPath: audioPath, title: 'voice$extension'),
        CancelToken(),
        (_, _) {},
      );
      expect(
        result.status,
        AudioSubtitleGenerationStatus.completed,
        reason: '$extension must pass the extension gate',
      );
    }

    expect(transcriber.audioPaths, List.filled(extensions.length, audioPath));
  });

  test('rejects invalid formats, including standalone HLS playlists', () async {
    var downloadCalls = 0;
    final modelStore = _FakeModelStore();
    final transcriber = _FakeTranscriber();
    final service = AudioSubtitleGenerationService(
      modelStore: modelStore,
      transcriber: transcriber,
      subtitleStore: _FakeGeneratedSubtitleStore(),
      candidateRepository: _candidateRepository(const []),
      audioDownloader:
          ({
            required request,
            required fileName,
            required relativePath,
            required downloadUrl,
            required hash,
            required totalBytes,
            required cancelToken,
            required onProgress,
          }) async {
            downloadCalls++;
            return '/unexpected/$fileName';
          },
    );

    for (final extension in ['.m3u8', '.txt']) {
      final result = await service.generate(
        _request(
          title: 'voice$extension',
          downloadUrl: 'https://example.test/voice$extension',
        ),
        CancelToken(),
        (_, _) {},
      );
      expect(result.status, AudioSubtitleGenerationStatus.unsupported);
    }

    expect(downloadCalls, 0);
    expect(modelStore.calls, 0);
    expect(transcriber.audioPaths, isEmpty);
  });

  test(
    'passes Japanese ASMR chapter playlist bounds to the download path',
    () async {
      const playlistUrl = 'https://jp.example/audio.m3u8';
      const chapterTrack = AudioTrack(
        id: 'jp-151342-chapter-5000',
        title: '01 - Chapter.aac',
        url: playlistUrl,
        album: 'Japanese ASMR work',
        workId: -151342,
        hash: 'jp-151342-chapter-5000',
        startTimeMs: 5000,
        endTimeMs: 12000,
      );
      final downloads =
          <
            ({
              AudioTrack track,
              String fileName,
              String downloadUrl,
              String? hash,
            })
          >[];
      final fileTree = <dynamic>[
        {
          'type': 'audio',
          'title': '01 - Chapter.aac',
          'hash': 'jp-151342-chapter-5000',
          'mediaStreamUrl': playlistUrl,
          'mediaDownloadUrl': playlistUrl,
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
      final service = AudioSubtitleGenerationService(
        modelStore: _FakeModelStore(),
        transcriber: _FakeTranscriber(),
        subtitleStore: _FakeGeneratedSubtitleStore(),
        candidateRepository: _candidateRepository(const []),
        audioDownloader:
            ({
              required request,
              required fileName,
              required relativePath,
              required downloadUrl,
              required hash,
              required totalBytes,
              required cancelToken,
              required onProgress,
            }) async {
              downloads.add((
                track: request.track,
                fileName: fileName,
                downloadUrl: downloadUrl,
                hash: hash,
              ));
              return '/input/$fileName';
            },
      );

      final result = await service.generate(
        AudioSubtitleRequest(
          track: chapterTrack,
          fileTree: fileTree,
          downloadUrl: playlistUrl,
        ),
        CancelToken(),
        (_, _) {},
      );

      expect(result.status, AudioSubtitleGenerationStatus.completed);
      expect(downloads, hasLength(1));
      expect(identical(downloads.single.track, chapterTrack), isTrue);
      expect(downloads.single.fileName, '01 - Chapter.aac');
      expect(downloads.single.downloadUrl, playlistUrl);
      expect(downloads.single.hash, 'jp-151342-chapter-5000');
      expect(downloads.single.track.startTimeMs, 5000);
      expect(downloads.single.track.endTimeMs, 12000);
    },
  );

  test(
    'reuses the complete original file before considering an MP3 alternative',
    () async {
      final audioPath = p.join(temporaryDirectory.path, 'voice.mp3');
      await File(audioPath).writeAsBytes([1, 2, 3]);
      final modelStore = _FakeModelStore();
      final transcriber = _FakeTranscriber();
      final subtitleStore = _FakeGeneratedSubtitleStore();
      var downloadCalls = 0;
      final service = AudioSubtitleGenerationService(
        modelStore: modelStore,
        transcriber: transcriber,
        subtitleStore: subtitleStore,
        candidateRepository: _candidateRepository(const []),
        audioDownloader:
            ({
              required request,
              required fileName,
              required relativePath,
              required downloadUrl,
              required hash,
              required totalBytes,
              required cancelToken,
              required onProgress,
            }) async {
              downloadCalls++;
              return '/unexpected/$fileName';
            },
      );
      final progress = <AudioSubtitleGenerationStatus>[];
      final request = _request(
        audioPath: audioPath,
        parentPath: 'WAV',
        fileTree: [
          _folder('WAV', [
            _audioFile('voice.mp3', hash: 'voice-hash', size: 100),
          ]),
          _folder('MP3', [_audioFile('voice.mp3', hash: 'mp3-hash', size: 20)]),
        ],
      );

      final result = await service.generate(
        request,
        CancelToken(),
        (status, _) => progress.add(status),
      );

      expect(result.status, AudioSubtitleGenerationStatus.completed);
      expect(result.path, '/generated/voice.srt');
      expect(modelStore.calls, 1);
      expect(transcriber.audioPaths, [audioPath]);
      expect(transcriber.modelDirectories, ['/models']);
      expect(subtitleStore.saved, [_validSrt]);
      expect(subtitleStore.savedTracks, [same(request.track)]);
      expect(downloadCalls, 0);
      expect(progress, [
        AudioSubtitleGenerationStatus.checking,
        AudioSubtitleGenerationStatus.downloadingAudio,
        AudioSubtitleGenerationStatus.downloadingModel,
        AudioSubtitleGenerationStatus.transcribing,
        AudioSubtitleGenerationStatus.saving,
      ]);
    },
  );

  test(
    'downloads to the deduplicated path of the actual audio variant',
    () async {
      final files = [
        _folder('MP3', [
          _audioFile('a:b.mp3', hash: 'first', size: 10),
          _audioFile('a?b.mp3', hash: 'second', size: 10),
        ]),
      ];
      String? output;
      final service = AudioSubtitleGenerationService(
        modelStore: _FakeModelStore(),
        transcriber: _FakeTranscriber(),
        subtitleStore: _FakeGeneratedSubtitleStore(),
        candidateRepository: _candidateRepository(const []),
        audioDownloader:
            ({
              required request,
              required fileName,
              required relativePath,
              required downloadUrl,
              required hash,
              required totalBytes,
              required cancelToken,
              required onProgress,
            }) async {
              output = '$relativePath/$fileName';
              return '/download/$output';
            },
      );
      await service.generate(
        _request(
          title: 'a?b.mp3',
          hash: 'second',
          fileTree: files,
          parentPath: 'MP3',
          downloadUrl: 'https://example.test/second.mp3',
        ),
        CancelToken(),
        (_, __) {},
      );
      expect(output, 'MP3/a_b (2).mp3');
    },
  );

  test(
    'downloads a strict MP3 alternative using its own file identity',
    () async {
      final request = _request(
        title: '01.wav',
        hash: null,
        parentPath: 'CD1/WAV',
        fileTree: [
          _folder('CD1', [
            _folder('WAV', [_audioFile('01.wav', hash: 'wav-hash', size: 800)]),
            _folder('MP3', [
              _audioFile(
                '01.mp3',
                hash: 'mp3-hash',
                size: 80,
                mediaDownloadUrl: 'https://cdn.example/01.mp3',
              ),
            ]),
          ]),
        ],
        downloadUrl: 'https://cdn.example/01.wav',
        token: 'test-token',
      );
      final transcriber = _FakeTranscriber();
      final subtitleStore = _FakeGeneratedSubtitleStore();
      final downloads =
          <
            ({
              String fileName,
              String relativePath,
              String downloadUrl,
              String? hash,
              int? totalBytes,
            })
          >[];
      final service = AudioSubtitleGenerationService(
        modelStore: _FakeModelStore(),
        transcriber: transcriber,
        subtitleStore: subtitleStore,
        candidateRepository: _candidateRepository(const []),
        audioDownloader:
            ({
              required request,
              required fileName,
              required relativePath,
              required downloadUrl,
              required hash,
              required totalBytes,
              required cancelToken,
              required onProgress,
            }) async {
              downloads.add((
                fileName: fileName,
                relativePath: relativePath,
                downloadUrl: downloadUrl,
                hash: hash,
                totalBytes: totalBytes,
              ));
              return '/input/01.mp3';
            },
      );

      final result = await service.generate(request, CancelToken(), (_, _) {});

      expect(result.status, AudioSubtitleGenerationStatus.completed);
      expect(downloads, [
        (
          fileName: '01.mp3',
          relativePath: 'CD1/MP3',
          downloadUrl: 'https://cdn.example/01.mp3?token=test-token',
          hash: 'mp3-hash',
          totalBytes: 80,
        ),
      ]);
      expect(transcriber.audioPaths, ['/input/01.mp3']);
      expect(subtitleStore.savedTracks, [same(request.track)]);
    },
  );

  test(
    'keeps disc and SE or ejaculation variants out of MP3 matching',
    () async {
      final request = _request(
        title: '01.wav',
        hash: null,
        parentPath: 'CD1/WAV',
        fileTree: [
          _folder('CD1', [
            _folder('WAV', [_audioFile('01.wav', hash: 'wav-hash', size: 800)]),
            _folder('MP3', [
              _folder('無SE', [
                _audioFile('01.mp3', hash: 'se-cut-hash', size: 60),
              ]),
              _audioFile('01_無射精.mp3', hash: 'no-climax-hash', size: 55),
            ]),
          ]),
          _folder('CD2', [
            _folder('MP3', [_audioFile('01.mp3', hash: 'cd2-hash', size: 70)]),
          ]),
        ],
        downloadUrl: 'https://cdn.example/original.wav',
        totalBytes: 800,
      );
      final downloads =
          <
            ({
              String fileName,
              String relativePath,
              String downloadUrl,
              String? hash,
              int? totalBytes,
            })
          >[];
      final service = AudioSubtitleGenerationService(
        modelStore: _FakeModelStore(),
        transcriber: _FakeTranscriber(),
        subtitleStore: _FakeGeneratedSubtitleStore(),
        candidateRepository: _candidateRepository(const []),
        audioDownloader:
            ({
              required request,
              required fileName,
              required relativePath,
              required downloadUrl,
              required hash,
              required totalBytes,
              required cancelToken,
              required onProgress,
            }) async {
              downloads.add((
                fileName: fileName,
                relativePath: relativePath,
                downloadUrl: downloadUrl,
                hash: hash,
                totalBytes: totalBytes,
              ));
              return '/input/original.wav';
            },
      );

      final result = await service.generate(request, CancelToken(), (_, _) {});

      expect(result.status, AudioSubtitleGenerationStatus.completed);
      expect(downloads, [
        (
          fileName: '01.wav',
          relativePath: 'CD1/WAV',
          downloadUrl: 'https://cdn.example/original.wav',
          hash: 'wav-hash',
          totalBytes: 800,
        ),
      ]);
    },
  );

  test(
    'uses an existing local MP3 alternative without downloading it',
    () async {
      final alternativePath = p.join(temporaryDirectory.path, '01.mp3');
      await File(alternativePath).writeAsBytes([1, 2, 3]);
      final request = _request(
        title: '01.wav',
        hash: null,
        parentPath: 'WAV',
        fileTree: [
          _folder('WAV', [_audioFile('01.wav', hash: 'wav-hash', size: 800)]),
          _folder('MP3', [
            _audioFile(
              '01.mp3',
              hash: 'mp3-hash',
              size: 80,
              localPath: alternativePath,
            ),
          ]),
        ],
        downloadUrl: 'https://cdn.example/original.wav',
      );
      final transcriber = _FakeTranscriber();
      var downloadCalls = 0;
      final service = AudioSubtitleGenerationService(
        modelStore: _FakeModelStore(),
        transcriber: transcriber,
        subtitleStore: _FakeGeneratedSubtitleStore(),
        candidateRepository: _candidateRepository(const []),
        audioDownloader:
            ({
              required request,
              required fileName,
              required relativePath,
              required downloadUrl,
              required hash,
              required totalBytes,
              required cancelToken,
              required onProgress,
            }) async {
              downloadCalls++;
              return '/unexpected/$fileName';
            },
      );

      final result = await service.generate(request, CancelToken(), (_, _) {});

      expect(result.status, AudioSubtitleGenerationStatus.completed);
      expect(transcriber.audioPaths, [alternativePath]);
      expect(downloadCalls, 0);
    },
  );

  test(
    'does not save when cancellation reaches the generated subtitle store',
    () async {
      final audioPath = p.join(temporaryDirectory.path, 'voice.mp3');
      await File(audioPath).writeAsBytes([1, 2, 3]);
      final cancelToken = CancelToken();
      final subtitleStore = _FakeGeneratedSubtitleStore();
      final service = AudioSubtitleGenerationService(
        modelStore: _FakeModelStore(),
        transcriber: _FakeTranscriber(
          beforeReturn: (token) => token.cancel('test cancellation'),
        ),
        subtitleStore: subtitleStore,
        candidateRepository: _candidateRepository(const []),
      );

      await expectLater(
        service.generate(
          _request(audioPath: audioPath),
          cancelToken,
          (_, _) {},
        ),
        throwsA(isA<DioException>()),
      );

      expect(subtitleStore.saved, isEmpty);
    },
  );

  test(
    'returns an already completed download without waiting for a change',
    () async {
      final task = _downloadTask(status: DownloadStatus.completed);
      final repository = _FakeDownloadTaskRepository([task]);
      addTearDown(repository.close);

      final result = await AudioSubtitleGenerationService.waitForDownload(
        repository: repository,
        taskId: task.id,
        cancelToken: CancelToken(),
        onProgress: (_) {},
      );

      expect(result, task);
      expect(repository.changes.hasListener, isFalse);
    },
  );

  test('observes progress and completion after repository changes', () async {
    final pending = _downloadTask();
    final repository = _FakeDownloadTaskRepository([pending]);
    addTearDown(repository.close);
    final progress = <double>[];

    final waiting = AudioSubtitleGenerationService.waitForDownload(
      repository: repository,
      taskId: pending.id,
      cancelToken: CancelToken(),
      onProgress: progress.add,
    );
    final downloading = pending.copyWith(
      status: DownloadStatus.downloading,
      downloadedBytes: 25,
    );
    repository.update(downloading);
    final completed = downloading.copyWith(
      status: DownloadStatus.completed,
      downloadedBytes: 100,
    );
    repository.reset([completed]);

    expect(await waiting, completed);
    expect(progress, [0, 0.25]);
    expect(repository.changes.hasListener, isFalse);
  });

  for (final status in [DownloadStatus.paused, DownloadStatus.failed]) {
    test('stops waiting when the download becomes ${status.name}', () async {
      final pending = _downloadTask();
      final repository = _FakeDownloadTaskRepository([pending]);
      addTearDown(repository.close);

      final waiting = AudioSubtitleGenerationService.waitForDownload(
        repository: repository,
        taskId: pending.id,
        cancelToken: CancelToken(),
        onProgress: (_) {},
      );
      repository.update(pending.copyWith(status: status));

      await expectLater(waiting, throwsA(isA<StateError>()));
      expect(repository.changes.hasListener, isFalse);
    });
  }

  test('stops waiting when the download is removed', () async {
    final pending = _downloadTask();
    final repository = _FakeDownloadTaskRepository([pending]);
    addTearDown(repository.close);

    final waiting = AudioSubtitleGenerationService.waitForDownload(
      repository: repository,
      taskId: pending.id,
      cancelToken: CancelToken(),
      onProgress: (_) {},
    );
    repository.remove(pending.id);

    await expectLater(waiting, throwsA(isA<StateError>()));
    expect(repository.changes.hasListener, isFalse);
  });

  test(
    'cancellation releases the listener and preserves the download task',
    () async {
      final pending = _downloadTask();
      final repository = _FakeDownloadTaskRepository([pending]);
      addTearDown(repository.close);
      final cancelToken = CancelToken();

      final waiting = AudioSubtitleGenerationService.waitForDownload(
        repository: repository,
        taskId: pending.id,
        cancelToken: cancelToken,
        onProgress: (_) {},
      );
      cancelToken.cancel('test cancellation');

      await expectLater(waiting, throwsA(isA<DioException>()));
      expect(repository.changes.hasListener, isFalse);
      expect(repository.taskById(pending.id), pending);
    },
  );
}

const _validSrt = '1\n00:00:01,000 --> 00:00:02,000\nHello\n';

AudioSubtitleRequest _request({
  String? audioPath,
  String title = 'voice.mp3',
  String? hash = 'voice-hash',
  List<dynamic> fileTree = const [],
  String? parentPath,
  String? downloadUrl,
  int? totalBytes,
  String host = '',
  String token = '',
}) => AudioSubtitleRequest(
  track: AudioTrack(
    id: 'voice',
    title: title,
    url: 'file:///voice.mp3',
    workId: 123,
    hash: hash,
    sourcePath: audioPath,
  ),
  fileTree: fileTree,
  workMetadata: {
    'children': DownloadFilePathService.annotateFileTreeWithLocalPaths(
      fileTree,
    ),
  },
  parentPath: parentPath,
  downloadUrl: downloadUrl,
  totalBytes: totalBytes,
  host: host,
  token: token,
);

Map<String, dynamic> _folder(String title, List<dynamic> children) => {
  'type': 'folder',
  'title': title,
  'children': children,
};

Map<String, dynamic> _audioFile(
  String title, {
  required String hash,
  required int size,
  String? mediaDownloadUrl,
  String? localPath,
}) => {
  'type': 'audio',
  'title': title,
  'hash': hash,
  'size': size,
  if (mediaDownloadUrl != null) 'mediaDownloadUrl': mediaDownloadUrl,
  if (localPath != null) 'localPath': localPath,
};

PlayerSubtitleCandidateRepository _candidateRepository(
  List<PlayerSubtitleCandidate> candidates,
) => PlayerSubtitleCandidateRepository(libraryLoader: (_) async => candidates);

PlayerSubtitleCandidate _candidate(
  String localPath, {
  required bool matchesCurrentAudio,
}) => PlayerSubtitleCandidate(
  identity: 'local:$localPath',
  title: p.basename(localPath),
  pathLabel: localPath,
  origin: PlayerSubtitleCandidateOrigin.library,
  source: {'localPath': localPath},
  matchesCurrentAudio: matchesCurrentAudio,
  matchScore: matchesCurrentAudio ? 1 : 0,
  sameDirectory: false,
);

DownloadTask _downloadTask({DownloadStatus status = DownloadStatus.pending}) =>
    DownloadTask(
      id: '123:hash:audio-hash',
      workId: 123,
      workTitle: 'Work',
      fileName: 'voice.mp3',
      downloadUrl: 'https://example.test/voice.mp3',
      hash: 'audio-hash',
      totalBytes: 100,
      status: status,
      createdAt: DateTime(2026),
    );

class _FakeModelStore extends LocalSubtitleModelStore {
  int calls = 0;

  @override
  Future<String> ensureReady({
    required CancelToken cancelToken,
    required void Function(double) onProgress,
  }) async {
    calls++;
    return '/models';
  }
}

class _FakeTranscriber extends LocalAudioTranscriber {
  _FakeTranscriber({this.beforeReturn});

  final void Function(CancelToken cancelToken)? beforeReturn;
  final audioPaths = <String>[];
  final modelDirectories = <String>[];

  @override
  Future<String> transcribe({
    required String audioPath,
    required String modelDirectory,
    required CancelToken cancelToken,
    required void Function(double) onProgress,
  }) async {
    audioPaths.add(audioPath);
    modelDirectories.add(modelDirectory);
    beforeReturn?.call(cancelToken);
    return _validSrt;
  }
}

class _FakeGeneratedSubtitleStore extends GeneratedSubtitleStore {
  final saved = <String>[];
  final savedTracks = <AudioTrack>[];

  @override
  Future<String> save(
    AudioTrack track,
    String srt, {
    required CancelToken cancelToken,
  }) async {
    if (cancelToken.isCancelled) throw cancelToken.cancelError!;
    saved.add(srt);
    savedTracks.add(track);
    return '/generated/${track.title.replaceAll('.mp3', '.srt')}';
  }
}

class _FakeDownloadTaskRepository implements DownloadTaskRepository {
  _FakeDownloadTaskRepository(Iterable<DownloadTask> tasks)
    : _tasks = List.of(tasks);

  final StreamController<DownloadTaskChange> changes =
      StreamController<DownloadTaskChange>.broadcast(sync: true);
  final List<DownloadTask> _tasks;

  @override
  List<DownloadTask> get tasks => List.unmodifiable(_tasks);

  @override
  List<String> get taskIds => _tasks.map((task) => task.id).toList();

  @override
  DownloadTaskSummary get summary => DownloadTaskSummary.fromTasks(_tasks);

  @override
  Stream<DownloadTaskChange> get taskChangesStream => changes.stream;

  @override
  DownloadTask? taskById(String taskId) {
    for (final task in _tasks) {
      if (task.id == taskId) return task;
    }
    return null;
  }

  void update(DownloadTask task) {
    final index = _tasks.indexWhere((current) => current.id == task.id);
    final previous = _tasks[index];
    _tasks[index] = task;
    changes.add(
      DownloadTaskChange.updated(
        task: task,
        previousTask: previous,
        index: index,
      ),
    );
  }

  void reset(Iterable<DownloadTask> tasks) {
    _tasks
      ..clear()
      ..addAll(tasks);
    changes.add(DownloadTaskChange.reset(taskIds));
  }

  void remove(String taskId) {
    final index = _tasks.indexWhere((task) => task.id == taskId);
    final task = _tasks.removeAt(index);
    changes.add(DownloadTaskChange.removed(task, index));
  }

  Future<void> close() => changes.close();
}
