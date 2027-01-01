import 'dart:io';
import 'dart:ui';

import 'package:dio/dio.dart';

import '../models/lyric.dart';
import '../providers/settings_provider.dart';
import 'generated_subtitle_store.dart';
import 'translation_service.dart';

class GeneratedSubtitleTranslation {
  const GeneratedSubtitleTranslation({
    required this.original,
    required this.translated,
    required this.targetLocale,
    this.savedPath,
  });

  final List<LyricLine> original;
  final List<LyricLine> translated;
  final String? savedPath;
  final Locale targetLocale;
}

typedef GeneratedSubtitleTranslator =
    Future<String> Function(
      String text, {
      String? sourceLang,
      required bool throwOnFailure,
      Locale? targetLocale,
      Function(int current, int total)? onProgress,
    });

typedef GeneratedSubtitleTranslationRunner =
    Future<GeneratedSubtitleTranslation> Function(
      String originalPath,
      CancelToken token,
      void Function(double) progress,
    );

class GeneratedSubtitleTranslationService {
  GeneratedSubtitleTranslationService({
    GeneratedSubtitleTranslator? translate,
    GeneratedSubtitleStore? store,
  }) : _translate =
           translate ??
           TranslationService(TranslationScope.subtitle).translateLongText,
       _store = store ?? const GeneratedSubtitleStore();

  final GeneratedSubtitleTranslator _translate;
  final GeneratedSubtitleStore _store;

  Future<GeneratedSubtitleTranslation> translate(
    String originalPath, {
    required bool saveTranslation,
    required Locale targetLocale,
    required CancelToken cancelToken,
    required void Function(double) onProgress,
  }) async {
    void checkCancelled() {
      if (cancelToken.isCancelled) throw cancelToken.cancelError!;
    }

    checkCancelled();
    final original = LyricParser.parse(await File(originalPath).readAsString());
    checkCancelled();
    final translated = await translateCues(
      original,
      (text) => _translate(
        text,
        sourceLang: 'ja',
        throwOnFailure: true,
        targetLocale: targetLocale,
        onProgress: (current, total) {
          checkCancelled();
          onProgress(current / total);
        },
      ),
    );
    checkCancelled();
    final savedPath = saveTranslation
        ? await _store.saveTranslation(
            originalPath,
            toSrt(translated),
            cancelToken: cancelToken,
            targetLocale: targetLocale,
          )
        : null;
    checkCancelled();
    return GeneratedSubtitleTranslation(
      original: original,
      translated: translated,
      savedPath: savedPath,
      targetLocale: targetLocale,
    );
  }

  static Future<List<LyricLine>> translateCues(
    List<LyricLine> original,
    Future<String> Function(String text) translate,
  ) async {
    final indexes = <List<int>>[];
    final texts = <String>[];
    var previous = const <String, int>{};
    for (final cue in original) {
      final parts = cue.text.split('\n');
      final current = <String, int>{};
      for (final part in parts) {
        final text = part.trim();
        if (text.isEmpty || text == '♪ - ♪') continue;
        // A continuing voice spans several cues when the other side starts
        // or stops speaking. Keep one translation across the overlap.
        final prior = previous.length > 1 || parts.length > 1
            ? previous[text]
            : null;
        current[text] = prior ?? texts.length;
        if (prior == null) texts.add(text);
      }
      indexes.add(current.values.toList(growable: false));
      previous = current;
    }
    if (texts.isEmpty) throw const FormatException('No subtitle text.');
    final text = await translate(texts.join('\n'));
    final lines = text.trim().split(RegExp(r'\r?\n'));
    if (lines.length != texts.length ||
        lines.any((line) => line.trim().isEmpty)) {
      throw const FormatException(
        'Translation changed the subtitle line count.',
      );
    }
    return [
      for (var i = 0; i < original.length; i++)
        if (indexes[i].isEmpty)
          original[i]
        else
          original[i].copyWith(
            text: indexes[i].map((index) => lines[index]).join('\n'),
          ),
    ];
  }

  static String toSrt(List<LyricLine> lyrics) {
    String time(Duration value) {
      final hours = value.inHours.toString().padLeft(2, '0');
      final minutes = (value.inMinutes % 60).toString().padLeft(2, '0');
      final seconds = (value.inSeconds % 60).toString().padLeft(2, '0');
      final millis = (value.inMilliseconds % 1000).toString().padLeft(3, '0');
      return '$hours:$minutes:$seconds,$millis';
    }

    return [
      for (var i = 0; i < lyrics.length; i++)
        '${i + 1}\n${time(lyrics[i].startTime)} --> ${time(lyrics[i].endTime)}\n${lyrics[i].text}\n',
    ].join('\n');
  }
}
