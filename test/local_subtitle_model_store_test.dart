import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iroru/src/services/local_subtitle_model_store.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory temporaryDirectory;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'kikoflu_local_subtitle_models_test_',
    );
  });

  tearDown(() async {
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  test('downloads Haas INT8 models separately and reuses them', () async {
    const expectedFiles = [
      'encoder.int8.onnx',
      'decoder.int8.onnx',
      'joiner.int8.onnx',
      'tokens.txt',
      'silero_vad.onnx',
    ];
    final adapter = _DownloadAdapter();
    final store = LocalSubtitleModelStore(
      dio: Dio()..httpClientAdapter = adapter,
      rootDirectory: temporaryDirectory,
    );

    final readyPath = await store.ensureReady(
      cancelToken: CancelToken(),
      onProgress: (_) {},
    );

    expect(
      readyPath,
      p.join(
        temporaryDirectory.path,
        'local_audio_subtitles',
        'haas_ja_v1_0_int8',
      ),
    );
    expect(
      adapter.requests.map((request) => request.uri.pathSegments.last),
      unorderedEquals(expectedFiles),
    );
    expect(
      adapter.requests.map((request) => request.uri.toString()),
      unorderedEquals([
        'https://huggingface.co/csukuangfj/sherpa-onnx-nemo-haas-ja-v1.0-int8/resolve/main/encoder.int8.onnx',
        'https://huggingface.co/csukuangfj/sherpa-onnx-nemo-haas-ja-v1.0-int8/resolve/main/decoder.int8.onnx',
        'https://huggingface.co/csukuangfj/sherpa-onnx-nemo-haas-ja-v1.0-int8/resolve/main/joiner.int8.onnx',
        'https://huggingface.co/csukuangfj/sherpa-onnx-nemo-haas-ja-v1.0-int8/resolve/main/tokens.txt',
        'https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/silero_vad.onnx',
      ]),
    );
    final downloadedFiles = await Directory(readyPath).list().toList();
    expect(
      downloadedFiles.map((file) => p.basename(file.path)),
      unorderedEquals(expectedFiles),
    );

    expect(
      await store.ensureReady(cancelToken: CancelToken(), onProgress: (_) {}),
      readyPath,
    );
    expect(adapter.requests, hasLength(expectedFiles.length));
  });

  test('a failed model download is not ready and can be retried', () async {
    final failingAdapter = _DownloadAdapter(failOnRequest: 2);
    final dio = Dio()..httpClientAdapter = failingAdapter;
    final store = LocalSubtitleModelStore(
      dio: dio,
      rootDirectory: temporaryDirectory,
    );

    await expectLater(
      store.ensureReady(cancelToken: CancelToken(), onProgress: (_) {}),
      throwsA(isA<DioException>()),
    );

    final modelDirectory = Directory(
      p.join(
        temporaryDirectory.path,
        'local_audio_subtitles',
        'haas_ja_v1_0_int8',
      ),
    );
    final filesAfterFailure = await modelDirectory
        .list()
        .where((entry) => entry is File)
        .map((entry) => p.basename(entry.path))
        .toList();
    expect(filesAfterFailure, ['encoder.int8.onnx']);
    expect(filesAfterFailure.any((name) => name.endsWith('.part')), isFalse);

    final retryAdapter = _DownloadAdapter();
    dio.httpClientAdapter = retryAdapter;
    final progress = <double>[];
    final readyPath = await store.ensureReady(
      cancelToken: CancelToken(),
      onProgress: progress.add,
    );

    expect(readyPath, modelDirectory.path);
    expect(
      (await modelDirectory.list().toList()).whereType<File>(),
      hasLength(5),
    );
    expect(retryAdapter.requests, hasLength(4));
    expect(progress.last, 1);
  });

  test('cancellation between files leaves no temporary download', () async {
    final adapter = _DownloadAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    final store = LocalSubtitleModelStore(
      dio: dio,
      rootDirectory: temporaryDirectory,
    );
    final cancelToken = CancelToken();

    await expectLater(
      store.ensureReady(
        cancelToken: cancelToken,
        onProgress: (progress) {
          if (progress >= 0.2 && !cancelToken.isCancelled) {
            cancelToken.cancel('test cancellation');
          }
        },
      ),
      throwsA(isA<DioException>()),
    );

    final modelDirectory = Directory(
      p.join(
        temporaryDirectory.path,
        'local_audio_subtitles',
        'haas_ja_v1_0_int8',
      ),
    );
    final files = await modelDirectory.list().toList();
    expect(files.whereType<File>(), hasLength(1));
    expect(files.any((entry) => entry.path.endsWith('.part')), isFalse);
    expect(adapter.requests, hasLength(1));
  });

  test(
    'concurrent callers share a download and cancel independently',
    () async {
      final adapter = _GatedDownloadAdapter();
      final store = LocalSubtitleModelStore(
        dio: Dio()..httpClientAdapter = adapter,
        rootDirectory: temporaryDirectory,
      );
      final firstToken = CancelToken();
      final secondToken = CancelToken();

      final first = store.ensureReady(
        cancelToken: firstToken,
        onProgress: (_) {},
      );
      await adapter.firstRequestStarted.future;
      final second = store.ensureReady(
        cancelToken: secondToken,
        onProgress: (_) {},
      );

      firstToken.cancel('first caller stopped');
      await expectLater(first, throwsA(isA<DioException>()));
      expect(adapter.underlyingCancelled.isCompleted, isFalse);

      adapter.releaseFirst.complete();
      final readyPath = await second;
      expect(Directory(readyPath).listSync(), hasLength(5));
      expect(adapter.requests, hasLength(5));
      expect(adapter.underlyingCancelled.isCompleted, isFalse);
    },
  );

  test('last caller cancellation cleans up and allows a retry', () async {
    final adapter = _GatedDownloadAdapter();
    final store = LocalSubtitleModelStore(
      dio: Dio()..httpClientAdapter = adapter,
      rootDirectory: temporaryDirectory,
    );
    final cancelToken = CancelToken();

    final canceled = store.ensureReady(
      cancelToken: cancelToken,
      onProgress: (_) {},
    );
    await adapter.firstRequestStarted.future;
    final stopped = expectLater(canceled, throwsA(isA<DioException>()));
    cancelToken.cancel('only caller stopped');
    await adapter.underlyingCancelled.future;
    final retry = store.ensureReady(
      cancelToken: CancelToken(),
      onProgress: (_) {},
    );
    await stopped;
    final readyPath = await retry;
    expect(Directory(readyPath).listSync(), hasLength(5));
    expect(adapter.requests, hasLength(6));

    expect(
      Directory(
        readyPath,
      ).listSync().any((entry) => entry.path.endsWith('.part')),
      isFalse,
    );
  });
}

class _DownloadAdapter implements HttpClientAdapter {
  _DownloadAdapter({this.failOnRequest});

  final int? failOnRequest;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (requests.length == failOnRequest) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
        message: 'offline',
      );
    }
    return ResponseBody.fromString('model data', HttpStatus.ok);
  }

  @override
  void close({bool force = false}) {}
}

class _GatedDownloadAdapter implements HttpClientAdapter {
  final Completer<void> firstRequestStarted = Completer<void>();
  final Completer<void> releaseFirst = Completer<void>();
  final List<RequestOptions> requests = [];
  final underlyingCancelled = Completer<void>();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (requests.length == 1) {
      firstRequestStarted.complete();
      await Future.any<void>([
        releaseFirst.future,
        if (cancelFuture != null)
          cancelFuture.then<void>((_) {
            underlyingCancelled.complete();
            throw DioException(
              requestOptions: options,
              type: DioExceptionType.cancel,
            );
          }),
      ]);
    }
    return ResponseBody.fromString('model data', HttpStatus.ok);
  }

  @override
  void close({bool force = false}) {}
}
