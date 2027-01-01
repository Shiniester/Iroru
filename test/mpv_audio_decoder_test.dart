import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:iroru/src/services/mpv_audio_decoder.dart';
import 'package:path/path.dart' as p;

void main() {
  test('PCM conversion keeps stereo channels separate and ordered', () {
    final bytes = Uint8List(16);
    final values = ByteData.sublistView(bytes)
      ..setFloat32(0, 0.5, Endian.host)
      ..setFloat32(4, -0.25, Endian.host)
      ..setFloat32(8, 0.75, Endian.host)
      ..setFloat32(12, -1, Endian.host);
    final samples = MpvAudioDecoder.stereoSamplesForTesting(bytes);

    expect(samples.left, [0.5, 0.75]);
    expect(samples.right, [-0.25, -1]);
    expect(
      () => MpvAudioDecoder.stereoSamplesForTesting(
        values.buffer.asUint8List(0, 12),
      ),
      throwsStateError,
    );
  });

  test('PCM conversion rejects an incomplete float sample', () {
    final bytes = Uint8List(7);
    expect(
      () => MpvAudioDecoder.stereoSamplesForTesting(bytes),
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
          if (samples.left.isEmpty) {
            expect(samples.right, isEmpty);
            break;
          }
          expect(samples.left.length, lessThanOrEqualTo(511));
          expect(samples.right, hasLength(samples.left.length));
          expect(samples.left, samples.right);
          for (final sample in samples.left) {
            expect(sample.isFinite, isTrue);
            if (sample.abs() > peak) peak = sample.abs();
          }
          frames += samples.left.length;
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
        final samples = await decoder.read(16000);
        expect(samples.left, hasLength(4000));
        expect(samples.right, samples.left);
        final end = await decoder.read(16000);
        expect(end.left, isEmpty);
        expect(end.right, isEmpty);
      } finally {
        await decoder.close();
      }
    } finally {
      await directory.delete(recursive: true);
    }
  }, skip: skipLibmpv);

  test(
    'reads stereo channels in bounded frames without mixing them',
    () async {
      final directory = await Directory.systemTemp.createTemp('iroru-mpv-');
      try {
        final file = await _writeWave(
          directory,
          sampleCount: 4000,
          stereo: true,
        );
        final decoder = MpvAudioDecoder.open(file.path);
        try {
          var frames = 0;
          while (true) {
            final samples = await decoder.read(37);
            expect(samples.right, hasLength(samples.left.length));
            if (samples.left.isEmpty) break;
            expect(samples.left.length, lessThanOrEqualTo(37));
            for (var frame = 0; frame < samples.left.length; frame++) {
              expect(samples.left[frame], closeTo(0.25, 0.002));
              expect(samples.right[frame], closeTo(-0.5, 0.002));
            }
            frames += samples.left.length;
          }
          expect(frames, 4000);
        } finally {
          await decoder.close();
        }
      } finally {
        await directory.delete(recursive: true);
      }
    },
    skip: skipLibmpv,
  );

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
          return (await decoder.read(16000)).left.length;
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
          expect((await decoder.read(16000)).left, hasLength(4000));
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
        expect((await decoder.read(1)).left, hasLength(1));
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
  bool stereo = false,
}) async {
  const sampleRate = 16000;
  const bytesPerSample = 2;
  final channels = stereo ? 2 : 1;
  final frameBytes = channels * bytesPerSample;
  final dataLength = sampleCount * frameBytes;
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
  data.setUint16(22, channels, Endian.little);
  data.setUint32(24, sampleRate, Endian.little);
  data.setUint32(28, sampleRate * frameBytes, Endian.little);
  data.setUint16(32, frameBytes, Endian.little);
  data.setUint16(34, 8 * bytesPerSample, Endian.little);
  writeAscii(36, 'data');
  data.setUint32(40, dataLength, Endian.little);
  for (var index = 0; index < sampleCount; index++) {
    final offset = 44 + index * frameBytes;
    if (stereo) {
      data.setInt16(offset, 8192, Endian.little);
      data.setInt16(offset + bytesPerSample, -16384, Endian.little);
      continue;
    }
    final sample = math.sin(2 * math.pi * 440 * index / sampleRate) * 0.35;
    data.setInt16(offset, (sample * 32767).round(), Endian.little);
  }

  final file = File(p.join(directory.path, fileName));
  await file.writeAsBytes(bytes, flush: true);
  return file;
}
