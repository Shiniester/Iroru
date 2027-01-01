import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:iroru/src/models/lyric/lyric_parser.dart';
import 'package:iroru/src/services/local_audio_transcriber.dart';

void main() {
  test(
    'Silero input windows preserve samples across decoder read boundaries',
    () {
      final firstRead = Float32List.fromList(
        List<double>.generate(700, (index) => index.toDouble()),
      );
      final secondRead = Float32List.fromList(
        List<double>.generate(325, (index) => (index + 700).toDouble()),
      );

      final windows = LocalAudioTranscriber.vadWindowsForTesting([
        firstRead,
        secondRead,
      ]);

      expect(windows, hasLength(3));
      expect(windows.every((window) => window.length == 512), isTrue);
      final samples = windows.expand((window) => window).toList();
      expect(
        samples.take(1025),
        orderedEquals(List<double>.generate(1025, (index) => index.toDouble())),
      );
      expect(samples.skip(1025).every((sample) => sample == 0), isTrue);
    },
  );

  test('generated SRT keeps sample-offset timeline and parses as subtitles', () {
    final srt = LocalAudioTranscriber.formatSrtForTesting([
      (startSample: 88000, endSample: 131200, text: '後半'),
      (startSample: 16000, endSample: 64000, text: 'こんにちは'),
    ]);

    expect(
      srt,
      '1\n00:00:01,000 --> 00:00:04,000\nこんにちは\n\n'
      '2\n00:00:05,500 --> 00:00:08,200\n後半\n',
    );

    final subtitles = LyricParser.parse(srt);
    expect(subtitles, hasLength(2));
    expect(subtitles[0].text, 'こんにちは');
    expect(subtitles[0].startTime, const Duration(seconds: 1));
    // The app's shared parser treats each cue as ending at the next cue start.
    expect(subtitles[0].endTime, const Duration(seconds: 5, milliseconds: 500));
    expect(
      subtitles[1].startTime,
      const Duration(seconds: 5, milliseconds: 500),
    );
    expect(subtitles[1].endTime, const Duration(seconds: 8, milliseconds: 200));
  });

  test(
    'quiet speech is raised before detection without clipping louder audio',
    () {
      const block = 32 * 512;
      final samples = Float32List(block * 4 + 17)
        ..fillRange(0, block * 2, -0.01)
        ..fillRange(4096, 4608, 0)
        ..fillRange(block + 4096, block + 4608, 0)
        ..fillRange(block * 2, block * 3, 0.65)
        ..fillRange(block * 3, block * 4, 0.00001);
      final windows = LocalAudioTranscriber.vadWindowsForTesting([
        samples.sublist(0, 913),
        samples.sublist(913, 2 * block + 827),
        samples.sublist(2 * block + 827),
      ]);
      final leveled = windows.expand((w) => w).toList();

      expect(leveled.first, closeTo(-0.2, 1e-6));
      expect(leveled[block], closeTo(-0.2, 1e-6));
      expect(leveled[2 * block - 1], closeTo(-0.01, 1e-5));
      expect(
        leveled.sublist(2 * block, 3 * block),
        everyElement(samples[2 * block]),
      );
      expect(leveled[4 * block - 1], closeTo(0.00048, 1e-6));
      expect(leveled.skip(4 * block), everyElement(0.0));
      expect(samples.first, closeTo(-0.01, 1e-7));
      expect(
        LocalAudioTranscriber.vadWindowsForTesting([samples]).expand((w) => w),
        orderedEquals(leveled),
      );
    },
  );

  test('steady background noise limits gain even on low peaks', () {
    final samples = Float32List(32 * 512)..fillRange(0, 32 * 512, 0.0005);
    samples[2048] = -0.006;
    final leveled = LocalAudioTranscriber.vadWindowsForTesting([samples]);
    expect(leveled.first.first, closeTo(0.002, 1e-7));
    expect(leveled[4].first, closeTo(-0.024, 1e-6));
  });

  test('recognition uses real audio before and after a speech boundary', () {
    final audio = Float32List.fromList(
      List.generate(16000 * 32 + 37, (i) => (i % 113) / 113),
    );
    const start = 16000 * 30;
    const end = start + 16000;
    final actual = LocalAudioTranscriber.speechSamplesForTesting(
      [audio.sublist(0, start), audio.sublist(start)],
      start: start,
      end: end,
    );
    expect(actual, orderedEquals(audio.sublist(start - 2560, end + 1024)));
  });

  test(
    'a quiet reply between loud blocks is raised with smooth transitions',
    () {
      const block = 32 * 512;
      final samples = Float32List(3 * block)
        ..fillRange(0, block, 0.65)
        ..fillRange(block, 2 * block, 0.004)
        ..fillRange(block + 4096, block + 4608, 0)
        ..fillRange(2 * block, 3 * block, -0.65);
      final leveled = LocalAudioTranscriber.vadWindowsForTesting([
        samples,
      ]).expand((w) => w).toList();
      expect(leveled[block], samples[block]);
      expect(leveled[block + 1024], closeTo(0.098, 1e-6));
      expect(leveled[block + block ~/ 2], closeTo(0.192, 1e-6));
      expect(leveled[2 * block - 1], samples[block]);
      expect(leveled.last, samples.last);
    },
  );

  test(
    'speech context stops at file boundaries and the previous utterance',
    () {
      final audio = Float32List.fromList(List.generate(2050, (i) => i / 2050));
      expect(
        LocalAudioTranscriber.speechSamplesForTesting(
          [audio],
          start: 0,
          end: 2048,
        ),
        orderedEquals(audio),
      );
      expect(
        LocalAudioTranscriber.speechSamplesForTesting(
          [audio],
          start: 1480,
          end: 2048,
          previousEnd: 1350,
        ),
        orderedEquals(audio.sublist(1350)),
      );
    },
  );

  test('simultaneous speech stays on separate lines in left/right order', () {
    final srt = LocalAudioTranscriber.formatSrtForTesting(
      [(startSample: 16000, endSample: 64000, text: '左の声')],
      right: [
        (startSample: 0, endSample: 32000, text: '右の声'),
        (startSample: 48000, endSample: 64000, text: '次の声'),
      ],
    );

    final cues = LyricParser.parse(srt);
    expect(cues.map((cue) => cue.text), ['右の声', '左の声\n右の声', '左の声', '左の声\n次の声']);
    expect(cues.map((cue) => cue.startTime.inSeconds), [0, 1, 2, 3]);
    expect(cues.map((cue) => cue.endTime.inSeconds), [1, 2, 3, 4]);
  });

  test(
    'identical overlapping speech collapses without removing repetitions',
    () {
      final srt = LocalAudioTranscriber.formatSrtForTesting(
        [
          (startSample: 0, endSample: 32000, text: '聞こえる？'),
          (startSample: 48000, endSample: 64000, text: '聞こえる？'),
        ],
        right: [(startSample: 512, endSample: 32512, text: '聞こえる？')],
      );
      expect(srt, startsWith('1\n00:00:00,000 --> 00:00:02,032\n聞こえる？\n'));
      expect(LyricParser.parse(srt).map((line) => line.text), [
        '聞こえる？',
        '聞こえる？',
      ]);
    },
  );

  test('a silent left channel preserves the right channel time origin', () {
    final srt = LocalAudioTranscriber.formatSrtForTesting(
      [],
      right: [(startSample: 176000, endSample: 192000, text: '右だけ')],
    );
    expect(srt, '1\n00:00:11,000 --> 00:00:12,000\n右だけ\n');
  });

  test(
    'brief speaker transitions do not flash a third cue or hide a short reply',
    () {
      final srt = LocalAudioTranscriber.formatSrtForTesting(
        [
          (startSample: 0, endSample: 17248, text: '先に'),
          (startSample: 24000, endSample: 25600, text: 'はい'),
          (startSample: 48000, endSample: 64000, text: '最後'),
        ],
        right: [(startSample: 16000, endSample: 49248, text: '次に')],
      );
      final cues = LyricParser.parse(srt);
      expect(cues.map((line) => line.text), ['先に', '次に', 'はい\n次に', '次に', '最後']);
      expect(cues.map((line) => line.startTime.inMilliseconds), [
        0,
        1000,
        1500,
        1600,
        3000,
      ]);
    },
  );
}
