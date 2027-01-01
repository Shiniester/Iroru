import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Downloads and reuses the fixed Japanese local transcription model files.
class LocalSubtitleModelStore {
  static const _modelBaseUrl =
      'https://huggingface.co/csukuangfj/sherpa-onnx-nemo-haas-ja-v1.0-int8/resolve/main';

  static const _downloads = <String, String>{
    'encoder.int8.onnx': '$_modelBaseUrl/encoder.int8.onnx',
    'decoder.int8.onnx': '$_modelBaseUrl/decoder.int8.onnx',
    'joiner.int8.onnx': '$_modelBaseUrl/joiner.int8.onnx',
    'tokens.txt': '$_modelBaseUrl/tokens.txt',
    'silero_vad.onnx':
        'https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/silero_vad.onnx',
  };

  final Dio _dio;
  final Directory? rootDirectory;
  _ModelPreparation? _activePreparation;

  LocalSubtitleModelStore({Dio? dio, this.rootDirectory}) : _dio = dio ?? Dio();

  /// Returns the directory once every required model file is ready.
  Future<String> ensureReady({
    required CancelToken cancelToken,
    required void Function(double) onProgress,
  }) async {
    while (true) {
      _throwIfCancelled(cancelToken);
      var shared = _activePreparation;
      if (shared != null && shared.cancelToken.isCancelled) {
        // The cancelled download still owns its .part files until cleanup ends.
        await Future.any<void>([
          shared.settled,
          cancelToken.whenCancel.then<void>((error) => throw error),
        ]);
        continue;
      }

      if (shared == null) {
        shared = _ModelPreparation();
        _activePreparation = shared;
        shared.future = _ensureReadyFiles(
          cancelToken: shared.cancelToken,
          onProgress: shared.reportProgress,
        ).whenComplete(() => _activePreparation = null);
      }

      shared.listeners.add(onProgress);
      try {
        final progress = shared.latestProgress;
        if (progress != null) onProgress(progress);
        return await Future.any<String>([
          shared.future,
          cancelToken.whenCancel.then<String>((error) => throw error),
        ]);
      } finally {
        shared.listeners.remove(onProgress);
        if (shared.listeners.isEmpty && identical(_activePreparation, shared)) {
          shared.cancelToken.cancel('All model preparation callers cancelled');
          await shared.settled;
        }
      }
    }
  }

  Future<String> _ensureReadyFiles({
    required CancelToken cancelToken,
    required void Function(double) onProgress,
  }) async {
    final root = rootDirectory ?? await getApplicationSupportDirectory();
    final modelDirectory = Directory(
      p.join(root.path, 'local_audio_subtitles', 'haas_ja_v1_0_int8'),
    );
    await modelDirectory.create(recursive: true);

    final entries = _downloads.entries.toList(growable: false);
    var completed = 0;
    for (final entry in entries) {
      _throwIfCancelled(cancelToken);
      final target = File(p.join(modelDirectory.path, entry.key));
      if (await target.exists() && await target.length() > 0) {
        completed++;
        onProgress(completed / entries.length);
        continue;
      }
      if (await target.exists()) await target.delete();

      final temporary = File('${target.path}.part');
      if (await temporary.exists()) await temporary.delete();
      try {
        await _dio.download(
          entry.value,
          temporary.path,
          cancelToken: cancelToken,
          options: Options(receiveTimeout: const Duration(minutes: 2)),
          onReceiveProgress: (received, total) {
            if (total > 0) {
              final fraction = (received / total).clamp(0.0, 1.0).toDouble();
              onProgress((completed + fraction) / entries.length);
            }
          },
        );
        _throwIfCancelled(cancelToken);
        if (await temporary.length() == 0) {
          throw FileSystemException(
            'Downloaded model file is empty',
            temporary.path,
          );
        }
        await temporary.rename(target.path);
        completed++;
        onProgress(completed / entries.length);
      } finally {
        if (await temporary.exists()) await temporary.delete();
      }
    }

    _throwIfCancelled(cancelToken);
    onProgress(1);
    return modelDirectory.path;
  }

  static void _throwIfCancelled(CancelToken cancelToken) {
    final error = cancelToken.cancelError;
    if (error != null) throw error;
  }
}

class _ModelPreparation {
  final CancelToken cancelToken = CancelToken();
  final List<void Function(double)> listeners = [];
  late Future<String> future;
  double? latestProgress;

  Future<void> get settled => future.then<void>((_) {}, onError: (Object _) {});

  void reportProgress(double progress) {
    latestProgress = progress;
    for (final listener in listeners.toList(growable: false)) {
      listener(progress);
    }
  }
}
