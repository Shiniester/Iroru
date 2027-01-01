import 'dart:async';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'mpv_audio_decoder.dart';

const int _sampleRate = 16000;
const int _readFrames = _sampleRate * 10;
const int _vadWindowSize = 512;
const int _vadWindowsBetweenYields = 32;
const double _minimumSpeechSeconds = 0.25;
const double _maximumSpeechSeconds = 7;
const double _vadBufferSeconds = 24;

typedef _SubtitleCue = ({int startSample, int endSample, String text});

// Keep one block of lookahead so the gain can fall before a loud sound.
// The same leveled samples feed Silero and the recognizer on this channel.
final class _VadWindowBuffer {
  static const _blockSize = 32 * _vadWindowSize;
  static const _fadeSamples = 4 * _vadWindowSize;
  static const _maxGain = 48.0;
  static const _targetPeak = 0.2;
  static const _backgroundLimit = 0.002;
  static const _lead = _sampleRate * 160 ~/ 1000;
  static const _tail = _sampleRate * 64 ~/ 1000;

  Float32List _filling = Float32List(_blockSize);
  int _filled = 0;
  Float32List? _waiting;
  double _startGain = _maxGain;
  double _limit = _maxGain;
  final _history = <({int start, Float32List samples})>[];
  int _length = 0;

  Iterable<Float32List> add(Float32List samples) sync* {
    var offset = 0;
    while (offset < samples.length) {
      final count = min(_blockSize - _filled, samples.length - offset);
      _filling.setRange(_filled, _filled + count, samples, offset);
      _filled += count;
      offset += count;
      if (_filled == _blockSize) {
        yield* _advance(_filling);
        _filling = Float32List(_blockSize);
        _filled = 0;
      }
    }
  }

  Iterable<Float32List> flush() sync* {
    if (_filled > 0) {
      yield* _advance(Float32List.sublistView(_filling, 0, _filled));
    }
    yield* _advance(null);
  }

  static double _gainLimit(Float32List? samples) {
    if (samples == null) return _maxGain;
    var peak = 0.0;
    var quietest = double.infinity;
    var sum = 0.0;
    for (var i = 0; i < samples.length; i++) {
      final amplitude = samples[i].abs();
      peak = max(peak, amplitude);
      if (peak >= _targetPeak) return 1;
      sum += amplitude;
      if ((i + 1) % _vadWindowSize == 0) {
        quietest = min(quietest, sum / _vadWindowSize);
        sum = 0;
      }
    }
    // The quietest full window estimates the noise floor. Avoid raising
    // steady background sounds to the level of a voice during a pause.
    if (peak == 0) return _maxGain;
    final gain = min(_maxGain, _targetPeak / peak);
    return quietest == 0
        ? gain
        : min(gain, max(1.0, _backgroundLimit / quietest));
  }

  Iterable<Float32List> _advance(Float32List? next) sync* {
    final nextLimit = _gainLimit(next);
    final endGain = min(_limit, nextLimit);
    final block = _waiting;
    if (block != null) {
      if (_limit > 1) {
        // Restrict fades to the edges so a quiet reply between louder
        // blocks can still reach its own gain.
        final fade = min(_fadeSamples, block.length ~/ 2);
        for (var i = 0; i < block.length; i++) {
          var gain = _limit;
          if (i < fade) {
            gain = _startGain + (_limit - _startGain) * i / fade;
          } else if (i >= block.length - fade) {
            gain = endGain + (_limit - endGain) * (block.length - 1 - i) / fade;
          }
          block[i] *= gain;
        }
      }
      _history.add((start: _length, samples: block));
      _length += block.length;
      while (_history.first.start + _blockSize <=
          _length - _vadBufferSeconds * _sampleRate) {
        _history.removeAt(0);
      }
      for (var i = 0; i < block.length; i += _vadWindowSize) {
        if (i + _vadWindowSize <= block.length) {
          yield Float32List.sublistView(block, i, i + _vadWindowSize);
        } else {
          yield Float32List(_vadWindowSize)
            ..setRange(0, block.length - i, block, i);
        }
      }
    }
    _startGain = endGain;
    _limit = nextLimit;
    _waiting = next;
  }

  // Supply real consonants outside the detected boundaries without extending
  // subtitle times or copying the previous utterance into the next one.
  Float32List? speechSamples(int start, int end, int previousEnd) {
    final from = max(previousEnd, start - _lead);
    final to = min(_length, end + _tail);
    if (from < _history.first.start || from >= to) return null;
    final samples = Float32List(to - from);
    for (final block in _history) {
      final a = max(from, block.start);
      final b = min(to, block.start + block.samples.length);
      if (a < b) {
        samples.setRange(a - from, b - from, block.samples, a - block.start);
      }
    }
    return samples;
  }
}

typedef _SpeechSegment = ({int start, int end, Float32List samples});

final class _SpeechChannel {
  _SpeechChannel(sherpa.VadModelConfig config)
    : detector = sherpa.VoiceActivityDetector(
        config: config,
        bufferSizeInSeconds: _vadBufferSeconds,
      );

  final sherpa.VoiceActivityDetector detector;
  final windows = _VadWindowBuffer();
  final cues = <_SubtitleCue>[];
  int _previousEnd = 0;

  _SpeechSegment? takeSegment() {
    if (detector.isEmpty()) return null;
    final segment = detector.front();
    detector.pop();
    final start = segment.start;
    final end = start + segment.samples.length;
    final samples = windows.speechSamples(start, end, _previousEnd);
    _previousEnd = end;
    return (start: start, end: end, samples: samples ?? segment.samples);
  }
}

// The player shows one cue at a time. Split at speech boundaries so either
// channel can begin or finish a sentence while the other stays visible.
List<_SubtitleCue> _mergeChannels(
  List<_SubtitleCue> left,
  List<_SubtitleCue> right,
) {
  if (right.isEmpty) return left;
  if (left.isEmpty) return right;
  final boundaries = <int>{
    for (final cue in left.followedBy(right)) ...[
      cue.startSample,
      cue.endSample,
    ],
  }.toList()..sort();
  var leftIndex = 0;
  var rightIndex = 0;
  final merged = <_SubtitleCue>[];
  for (var i = 0; i + 1 < boundaries.length; i++) {
    final start = boundaries[i];
    final end = boundaries[i + 1];
    while (leftIndex < left.length && left[leftIndex].endSample <= start) {
      leftIndex++;
    }
    while (rightIndex < right.length && right[rightIndex].endSample <= start) {
      rightIndex++;
    }
    final active = [
      if (leftIndex < left.length && left[leftIndex].startSample <= start)
        left[leftIndex],
      if (rightIndex < right.length && right[rightIndex].startSample <= start)
        right[rightIndex],
    ];
    if (active.isEmpty) continue;
    final continuing = active.any((cue) => cue.startSample < start);
    // At a brief handoff, both phrases already have their own display time.
    // Keep short interjections that exist only inside the overlap.
    if (end - start < _minimumSpeechSeconds * _sampleRate &&
        active.any((cue) => cue.startSample == start && cue.endSample > end)) {
      active.removeWhere(
        (cue) => cue.startSample < start && cue.endSample == end,
      );
    }
    final text = active.map((cue) => cue.text).toSet().join('\n');
    final previous = merged.lastOrNull;
    var cueStart = start;
    if (continuing && previous?.endSample == start && previous?.text == text) {
      cueStart = merged.removeLast().startSample;
    }
    merged.add((startSample: cueStart, endSample: end, text: text));
  }
  return merged;
}

/// Transcribes supported local audio into a complete original-language SRT.
class LocalAudioTranscriber {
  /// Splits decoder-sized reads into the fixed Silero window size.
  @visibleForTesting
  static List<Float32List> vadWindowsForTesting(List<Float32List> reads) {
    final buffer = _VadWindowBuffer();
    return [for (final read in reads) ...buffer.add(read), ...buffer.flush()];
  }

  @visibleForTesting
  static Float32List speechSamplesForTesting(
    List<Float32List> reads, {
    required int start,
    required int end,
    int previousEnd = 0,
  }) {
    final buffer = _VadWindowBuffer();
    for (final read in reads) {
      buffer.add(read).toList();
    }
    buffer.flush().toList();
    return buffer.speechSamples(start, end, previousEnd)!;
  }

  /// Formats sample-offset cues using the production SRT formatter.
  @visibleForTesting
  static String formatSrtForTesting(
    List<({int startSample, int endSample, String text})> cues, {
    List<({int startSample, int endSample, String text})> right = const [],
  }) => _formatSrt(_mergeChannels(cues, right));

  Future<String> transcribe({
    required String audioPath,
    required String modelDirectory,
    required CancelToken cancelToken,
    required void Function(double) onProgress,
  }) async {
    _throwIfRequestCancelled(cancelToken);

    final messages = ReceivePort();
    final completer = Completer<String>();
    SendPort? workerControlPort;
    var cancellationRequested = false;
    var finished = false;

    messages.listen((message) {
      if (message == null) {
        if (!completer.isCompleted) {
          completer.completeError(
            StateError('Local transcription worker exited without a result.'),
          );
        }
        return;
      }

      if (message is List && message.length >= 2) {
        final error = message[0]?.toString() ?? 'Unknown worker error';
        final stack = message[1]?.toString() ?? '';
        if (!completer.isCompleted) {
          completer.completeError(
            StateError('Local transcription worker failed: $error'),
            StackTrace.fromString(stack),
          );
        }
        return;
      }

      if (message is! Map) return;
      switch (message['type']) {
        case 'ready':
          final port = message['port'];
          if (port is SendPort) {
            workerControlPort = port;
            if (cancellationRequested) port.send(null);
          }
          break;
        case 'progress':
          final progress = message['value'];
          if (progress is num) {
            onProgress(progress.toDouble().clamp(0.0, 1.0).toDouble());
          }
          break;
        case 'result':
          if (!completer.isCompleted) {
            completer.complete(message['srt'] as String);
          }
          break;
        case 'cancelled':
          if (!completer.isCompleted) {
            try {
              _throwIfRequestCancelled(cancelToken);
              completer.completeError(
                StateError('Local transcription was cancelled.'),
              );
            } catch (error, stack) {
              completer.completeError(error, stack);
            }
          }
          break;
        case 'error':
          if (!completer.isCompleted) {
            completer.completeError(
              StateError('Local transcription failed: ${message['message']}'),
              StackTrace.fromString(message['stack']?.toString() ?? ''),
            );
          }
          break;
      }
    });

    unawaited(
      cancelToken.whenCancel.then((_) {
        cancellationRequested = true;
        if (!finished) workerControlPort?.send(null);
      }),
    );

    Isolate? worker;
    try {
      worker = await Isolate.spawn<List<Object?>>(
        _startTranscriptionWorker,
        <Object?>[audioPath, modelDirectory, messages.sendPort],
        onError: messages.sendPort,
        onExit: messages.sendPort,
        errorsAreFatal: true,
      );
      final result = await completer.future;
      _throwIfRequestCancelled(cancelToken);
      return result;
    } finally {
      finished = true;
      worker?.kill(priority: Isolate.immediate);
      messages.close();
    }
  }

  static String _formatSrt(List<_SubtitleCue> cues) {
    final sorted = cues.where((cue) => cue.text.trim().isNotEmpty).toList()
      ..sort((a, b) => a.startSample.compareTo(b.startSample));
    if (sorted.isEmpty) return '';

    final output = StringBuffer();
    for (var index = 0; index < sorted.length; index++) {
      final cue = sorted[index];
      final startSample = cue.startSample < 0 ? 0 : cue.startSample;
      final endSample = cue.endSample < startSample
          ? startSample
          : cue.endSample;
      final startMilliseconds = (startSample * 1000 / _sampleRate).round();
      final endMilliseconds = (endSample * 1000 / _sampleRate).round();
      output
        ..writeln(index + 1)
        ..writeln(
          '${_formatTime(startMilliseconds)} --> ${_formatTime(endMilliseconds <= startMilliseconds ? startMilliseconds + 1 : endMilliseconds)}',
        )
        ..writeln(cue.text.trim());
      if (index + 1 < sorted.length) output.writeln();
    }
    return output.toString();
  }

  static String _formatTime(int milliseconds) {
    final hours = milliseconds ~/ 3600000;
    final minutes = (milliseconds ~/ 60000) % 60;
    final seconds = (milliseconds ~/ 1000) % 60;
    final fraction = milliseconds % 1000;
    return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')},${fraction.toString().padLeft(3, '0')}';
  }
}

void _throwIfRequestCancelled(CancelToken cancelToken) {
  final error = cancelToken.cancelError;
  if (error != null) throw error;
}

void _startTranscriptionWorker(List<Object?> arguments) {
  unawaited(
    _transcribeInWorker(
      arguments[0] as String,
      arguments[1] as String,
      arguments[2] as SendPort,
    ),
  );
}

Future<void> _transcribeInWorker(
  String audioPath,
  String modelDirectory,
  SendPort parentPort,
) async {
  final controlPort = ReceivePort();
  var cancellationRequested = false;
  controlPort.listen((_) => cancellationRequested = true);

  MpvAudioDecoder? mpvDecoder;
  sherpa.OfflineRecognizer? recognizer;
  final channels = <_SpeechChannel>[];
  late Map<String, Object?> outcome;

  try {
    parentPort.send({'type': 'ready', 'port': controlPort.sendPort});
    await Future<void>.delayed(Duration.zero);
    _throwIfCancelled(() => cancellationRequested);

    final decoder = MpvAudioDecoder.open(audioPath);
    mpvDecoder = decoder;
    sherpa.initBindings();
    String modelPath(String fileName) => p.join(modelDirectory, fileName);
    final offlineRecognizer = sherpa.OfflineRecognizer(
      sherpa.OfflineRecognizerConfig(
        model: sherpa.OfflineModelConfig(
          transducer: sherpa.OfflineTransducerModelConfig(
            encoder: modelPath('encoder.int8.onnx'),
            decoder: modelPath('decoder.int8.onnx'),
            joiner: modelPath('joiner.int8.onnx'),
          ),
          tokens: modelPath('tokens.txt'),
          numThreads: 2,
          debug: false,
          modelType: 'nemo_transducer',
        ),
      ),
    );
    recognizer = offlineRecognizer;
    final vadConfig = sherpa.VadModelConfig(
      sileroVad: sherpa.SileroVadModelConfig(
        model: modelPath('silero_vad.onnx'),
        // With gain applied, a low threshold can bridge silent pauses.
        threshold: 0.5,
        minSilenceDuration: 0.4,
        minSpeechDuration: _minimumSpeechSeconds,
        windowSize: _vadWindowSize,
        maxSpeechDuration: _maximumSpeechSeconds,
      ),
      numThreads: 1,
      debug: false,
    );
    final left = _SpeechChannel(vadConfig);
    channels.add(left);
    final right = _SpeechChannel(vadConfig);
    channels.add(right);

    _sendProgress(parentPort, 0);
    var processedVadWindows = 0;
    var processedFrames = 0;

    Future<void> feed(
      _SpeechChannel channel,
      Iterable<Float32List> windows,
    ) async {
      for (final window in windows) {
        channel.detector.acceptWaveform(window);
        processedVadWindows++;
        if (processedVadWindows % _vadWindowsBetweenYields == 0) {
          await Future<void>.delayed(Duration.zero);
          _throwIfCancelled(() => cancellationRequested);
        }
      }
    }

    Future<void> drain() async {
      var leftSegment = left.takeSegment();
      var rightSegment = right.takeSegment();
      while (leftSegment != null || rightSegment != null) {
        _throwIfCancelled(() => cancellationRequested);
        if (leftSegment != null &&
            (rightSegment == null || leftSegment.start <= rightSegment.start)) {
          _recognize(
            offlineRecognizer,
            leftSegment,
            left.cues,
            processedFrames,
          );
          // Mono decodes to identical channels. Compare complete segments,
          // since the two sides can diverge partway through a recording.
          if (rightSegment != null &&
              leftSegment.start == rightSegment.start &&
              listEquals(leftSegment.samples, rightSegment.samples)) {
            rightSegment = right.takeSegment();
          }
          leftSegment = left.takeSegment();
        } else if (rightSegment != null) {
          _recognize(
            offlineRecognizer,
            rightSegment,
            right.cues,
            processedFrames,
          );
          rightSegment = right.takeSegment();
        }
        await Future<void>.delayed(Duration.zero);
      }
    }

    while (true) {
      await Future<void>.delayed(Duration.zero);
      _throwIfCancelled(() => cancellationRequested);
      final samples = await decoder.read(
        _readFrames,
        checkCancelled: () => _throwIfCancelled(() => cancellationRequested),
      );
      if (samples.left.isEmpty) break;
      await feed(left, left.windows.add(samples.left));
      await feed(right, right.windows.add(samples.right));
      processedFrames += samples.left.length;
      await drain();
      final totalFrames = decoder.totalFrames;
      _sendProgress(
        parentPort,
        totalFrames > 0
            ? 0.9 * (processedFrames / totalFrames).clamp(0.0, 1.0)
            : 0,
      );
    }

    _throwIfCancelled(() => cancellationRequested);
    for (final channel in channels) {
      await feed(channel, channel.windows.flush());
      channel.detector.flush();
    }
    await drain();
    await Future<void>.delayed(Duration.zero);
    _throwIfCancelled(() => cancellationRequested);

    final srt = LocalAudioTranscriber._formatSrt(
      _mergeChannels(left.cues, right.cues),
    );
    if (srt.isEmpty) throw StateError('No speech was recognized in the audio.');
    _sendProgress(parentPort, 1);
    outcome = {'type': 'result', 'srt': srt};
  } on _TranscriptionCancelled {
    outcome = {'type': 'cancelled'};
  } catch (error, stack) {
    outcome = cancellationRequested
        ? {'type': 'cancelled'}
        : {
            'type': 'error',
            'message': error.toString(),
            'stack': stack.toString(),
          };
  } finally {
    try {
      await mpvDecoder?.close();
    } finally {
      try {
        for (final channel in channels) {
          channel.detector.free();
        }
      } finally {
        try {
          recognizer?.free();
        } finally {
          controlPort.close();
        }
      }
    }
  }

  parentPort.send(outcome);
}

void _recognize(
  sherpa.OfflineRecognizer recognizer,
  _SpeechSegment segment,
  List<_SubtitleCue> cues,
  int audioEndSample,
) {
  if (segment.samples.isEmpty) return;

  final stream = recognizer.createStream();
  late String text;
  try {
    stream.acceptWaveform(samples: segment.samples, sampleRate: _sampleRate);
    recognizer.decode(stream);
    text = recognizer
        .getResult(stream)
        .text
        .trim()
        .replaceAll(RegExp(r'[\r\n]+'), ' ');
  } finally {
    stream.free();
  }

  if (text.isNotEmpty) {
    final startSample = segment.start < 0 ? 0 : segment.start;
    cues.add((
      startSample: startSample,
      endSample: segment.end.clamp(0, audioEndSample).toInt(),
      text: text,
    ));
  }
}

void _sendProgress(SendPort port, double progress) {
  port.send({'type': 'progress', 'value': progress.clamp(0.0, 1.0)});
}

void _throwIfCancelled(bool Function() isCancelled) {
  if (isCancelled()) throw const _TranscriptionCancelled();
}

final class _TranscriptionCancelled implements Exception {
  const _TranscriptionCancelled();
}
