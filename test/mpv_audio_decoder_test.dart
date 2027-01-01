import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:iroru/src/services/mpv_audio_decoder.dart';
import 'package:path/path.dart' as p;

void main() {
  test('PCM conversion rejects incomplete float samples', () {
    final bytes = Uint8List(8);
    final values = ByteData.sublistView(bytes)
      ..setFloat32(0, 0.5, Endian.host)
      ..setFloat32(4, -0.25, Endian.host);

    expect(MpvAudioDecoder.samplesForTesting(bytes), [0.5, -0.25]);
    expect(
      () => MpvAudioDecoder.samplesForTesting(values.buffer.asUint8List(0, 7)),
      throwsStateError,
    );
  });

  final libmpv = Platform.environment['LIBMPV_LIBRARY_PATH'];
  final skipLibmpv = libmpv == null || libmpv.isEmpty
      ? 'Set LIBMPV_LIBRARY_PATH to test the packaged libmpv.'
      : null;

  test('decodes a runtime WAV from a Unicode path in bounded reads', () async {
    final directory = await Directory.systemTemp.createTemp('音声-');
    try {
      final file = await _writeWave(directory, fileName: '日本語.audio');
      final decoder = MpvAudioDecoder.open(file.path);
      try {
        var frames = 0;
        var peak = 0.0;
        while (true) {
          final samples = await decoder.read(511);
          if (samples.isEmpty) break;
          expect(samples.length, lessThanOrEqualTo(511));
          for (final sample in samples) {
            expect(sample.isFinite, isTrue);
            if (sample.abs() > peak) peak = sample.abs();
          }
          frames += samples.length;
        }
        expect(frames, inInclusiveRange(30400, 33600));
        expect(peak, greaterThan(0));
      } finally {
        await decoder.close();
      }
    } finally {
      await directory.delete(recursive: true);
    }
  }, skip: skipLibmpv);

  test('reads a short file when libmpv finishes before the reader', () async {
    final directory = await Directory.systemTemp.createTemp('iroru-mpv-');
    try {
      final file = await _writeWave(
        directory,
        fileName: 'short.wav',
        sampleCount: 4000,
      );
      final decoder = MpvAudioDecoder.open(file.path);
      try {
        expect(await decoder.read(16000), hasLength(4000));
        expect(await decoder.read(16000), isEmpty);
      } finally {
        await decoder.close();
      }
    } finally {
      await directory.delete(recursive: true);
    }
  }, skip: skipLibmpv);

  test('parallel audio decoders keep their PCM streams separate', () async {
    final directory = await Directory.systemTemp.createTemp('iroru-mpv-');
    try {
      Future<int> decode(int samples) async {
        final file = await _writeWave(
          directory,
          fileName: '$samples.wav',
          sampleCount: samples,
        );
        final decoder = MpvAudioDecoder.open(file.path);
        try {
          return (await decoder.read(16000)).length;
        } finally {
          await decoder.close();
        }
      }

      expect(await Future.wait([decode(4000), decode(8000)]), [4000, 8000]);
    } finally {
      await directory.delete(recursive: true);
    }
  }, skip: skipLibmpv);

  test('opens successive pipe writers in a batch', () async {
    final directory = await Directory.systemTemp.createTemp('iroru-mpv-');
    try {
      final file = await _writeWave(directory, sampleCount: 4000);
      for (var i = 0; i < 8; i++) {
        final decoder = MpvAudioDecoder.open(file.path);
        try {
          await Future<void>.delayed(const Duration(milliseconds: 25));
          expect(await decoder.read(16000), hasLength(4000));
        } finally {
          await decoder.close();
        }
      }
    } finally {
      await directory.delete(recursive: true);
    }
  }, skip: skipLibmpv);

  test(
    'reports invalid and missing files without waiting for a pipe writer',
    () async {
      final directory = await Directory.systemTemp.createTemp('iroru-mpv-');
      try {
        final invalid = File(p.join(directory.path, 'not-audio.m4a'));
        await invalid.writeAsString('not audio');
        for (final path in [
          invalid.path,
          p.join(directory.path, 'missing.m4a'),
        ]) {
          final decoder = MpvAudioDecoder.open(path);
          try {
            await expectLater(
              decoder.read(1024).timeout(const Duration(seconds: 10)),
              throwsStateError,
            );
          } finally {
            await decoder.close().timeout(const Duration(seconds: 10));
          }
        }
      } finally {
        await directory.delete(recursive: true);
      }
    },
    skip: skipLibmpv,
  );

  test('closes before the first read and rejects subsequent reads', () async {
    final directory = await Directory.systemTemp.createTemp('iroru-mpv-');
    try {
      final file = await _writeWave(directory);
      final decoder = MpvAudioDecoder.open(file.path);
      await decoder.close().timeout(const Duration(seconds: 10));
      await expectLater(decoder.read(1), throwsStateError);
    } finally {
      await directory.delete(recursive: true);
    }
  }, skip: skipLibmpv);

  test(
    'cancellation drains and closes a decoder with unread output',
    () async {
      final directory = await Directory.systemTemp.createTemp('iroru-mpv-');
      try {
        final file = await _writeWave(directory, sampleCount: 48000);
        final decoder = MpvAudioDecoder.open(file.path);
        expect(await decoder.read(1), hasLength(1));
        var checks = 0;
        await expectLater(
          decoder.read(
            160000,
            checkCancelled: () {
              if (++checks == 2) throw StateError('cancelled');
            },
          ),
          throwsA(
            isA<StateError>().having((e) => e.message, 'message', 'cancelled'),
          ),
        );
        await decoder.close().timeout(const Duration(seconds: 10));
        await decoder.close();
        await expectLater(decoder.read(1), throwsStateError);
      } finally {
        await directory.delete(recursive: true);
      }
    },
    skip: skipLibmpv,
  );

  test(
    'cancellation closes a full Windows PCM pipe',
    () async {
      final directory = await Directory.systemTemp.createTemp('iroru-mpv-');
      try {
        final file = await _writeWave(directory, sampleCount: 48000);
        final decoder = MpvAudioDecoder.open(file.path);
        try {
          final wait = Stopwatch()..start();
          while (decoder.bufferedBytesForTesting < 65536 &&
              wait.elapsed < const Duration(seconds: 10)) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          expect(decoder.bufferedBytesForTesting, greaterThanOrEqualTo(65536));
          await expectLater(
            decoder.read(
              1,
              checkCancelled: () => throw StateError('cancelled'),
            ),
            throwsStateError,
          );
        } finally {
          await decoder.close().timeout(const Duration(seconds: 10));
        }
      } finally {
        await directory.delete(recursive: true);
      }
    },
    skip: !Platform.isWindows ? 'Windows named pipe test.' : skipLibmpv,
  );
}

Future<File> _writeWave(
  Directory directory, {
  String fileName = 'audio.wav',
  int sampleCount = 32000,
}) async {
  const sampleRate = 16000;
  const bytesPerSample = 2;
  final dataLength = sampleCount * bytesPerSample;
  final bytes = Uint8List(44 + dataLength);
  final data = ByteData.sublistView(bytes);

  void writeAscii(int offset, String value) {
    bytes.setRange(offset, offset + value.length, value.codeUnits);
  }

  writeAscii(0, 'RIFF');
  data.setUint32(4, 36 + dataLength, Endian.little);
  writeAscii(8, 'WAVE');
  writeAscii(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 1, Endian.little);
  data.setUint32(24, sampleRate, Endian.little);
  data.setUint32(28, sampleRate * bytesPerSample, Endian.little);
  data.setUint16(32, bytesPerSample, Endian.little);
  data.setUint16(34, 8 * bytesPerSample, Endian.little);
  writeAscii(36, 'data');
  data.setUint32(40, dataLength, Endian.little);
  for (var index = 0; index < sampleCount; index++) {
    final sample = math.sin(2 * math.pi * 440 * index / sampleRate) * 0.35;
    data.setInt16(
      44 + index * bytesPerSample,
      (sample * 32767).round(),
      Endian.little,
    );
  }

  final file = File(p.join(directory.path, fileName));
  await file.writeAsBytes(bytes, flush: true);
  return file;
}
