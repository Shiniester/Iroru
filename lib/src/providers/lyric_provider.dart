import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Locale;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as path;

import '../models/lyric.dart';
import '../models/audio_track.dart';
import '../services/audio_slice_store.dart';
import '../services/cache_service.dart';
import '../services/download_service.dart';
import '../services/local_work_metadata_service.dart';
import '../services/offline_local_file_scanner.dart';
import '../services/subtitle_library_service.dart';
import '../services/generated_subtitle_store.dart';
import '../services/generated_subtitle_translation_service.dart';
import '../services/work_subtitle_candidate_selector.dart';
import '../services/log_service.dart';
import '../utils/encoding_utils.dart';
import '../services/translation_service.dart';
import '../services/storage_service.dart';
import '../services/remote_asset_cache.dart';
import '../services/remote_text_loader.dart';
import 'auth_provider.dart';
import 'audio_provider.dart';
import 'settings_provider.dart';
import 'player_subtitle_candidates_provider.dart';

final _log = LogService.instance;

enum LyricSourceType { remote, localFile, subtitleLibrary, embedded }

class LyricSourceDescriptor {
  const LyricSourceDescriptor({
    required this.title,
    required this.type,
    this.url,
    this.localPath,
    this.hash,
    this.workId,
  });

  final String title;
  final LyricSourceType type;
  final String? url;
  final String? localPath;
  final String? hash;
  final int? workId;

  bool get canSaveOriginal =>
      (localPath?.isNotEmpty ?? false) || (url?.isNotEmpty ?? false);
}

// 字幕状态
class LyricState {
  List<LyricLine>? _cachedDisplayLyrics;

  final List<LyricLine> lyrics;
  final bool isLoading;
  final String? error;
  final String? lyricUrl;
  final Duration timelineOffset; // 时间轴偏移（毫秒）
  final List<LyricLine>? translatedLyrics; // 翻译后的歌词
  final bool isTranslating; // 是否正在翻译
  final bool showTranslated; // 是否显示翻译
  final int translatedCount;
  final int translationTotal;
  final String? translatedSubtitlePath;
  final String? translatedTargetLanguage;
  final LyricSourceDescriptor? source;
  final String? trackKey;

  LyricState({
    this.lyrics = const [],
    this.isLoading = false,
    this.error,
    this.lyricUrl,
    this.timelineOffset = Duration.zero,
    this.translatedLyrics,
    this.isTranslating = false,
    this.showTranslated = false,
    this.translatedCount = 0,
    this.translationTotal = 0,
    this.translatedSubtitlePath,
    this.translatedTargetLanguage,
    this.source,
    this.trackKey,
  });

  LyricState copyWith({
    List<LyricLine>? lyrics,
    bool? isLoading,
    String? error,
    String? lyricUrl,
    Duration? timelineOffset,
    List<LyricLine>? translatedLyrics,
    bool? isTranslating,
    bool? showTranslated,
    int? translatedCount,
    int? translationTotal,
    String? translatedSubtitlePath,
    String? translatedTargetLanguage,
    LyricSourceDescriptor? source,
    String? trackKey,
  }) {
    final nextState = LyricState(
      lyrics: lyrics ?? this.lyrics,
      isLoading: isLoading ?? this.isLoading,
      error: error ?? this.error,
      lyricUrl: lyricUrl ?? this.lyricUrl,
      timelineOffset: timelineOffset ?? this.timelineOffset,
      translatedLyrics: translatedLyrics ?? this.translatedLyrics,
      isTranslating: isTranslating ?? this.isTranslating,
      showTranslated: showTranslated ?? this.showTranslated,
      translatedCount: translatedCount ?? this.translatedCount,
      translationTotal: translationTotal ?? this.translationTotal,
      translatedSubtitlePath:
          translatedSubtitlePath ?? this.translatedSubtitlePath,
      translatedTargetLanguage:
          translatedTargetLanguage ?? this.translatedTargetLanguage,
      source: source ?? this.source,
      trackKey: trackKey ?? this.trackKey,
    );

    final cachedDisplayLyrics = _cachedDisplayLyrics;
    if (cachedDisplayLyrics != null &&
        nextState.showTranslated == this.showTranslated &&
        nextState.timelineOffset == this.timelineOffset &&
        identical(_displayLyricsSource, nextState._displayLyricsSource)) {
      nextState._cachedDisplayLyrics = cachedDisplayLyrics;
    }

    return nextState;
  }

  List<LyricLine> get _displayLyricsSource =>
      (showTranslated && translatedLyrics != null) ? translatedLyrics! : lyrics;

  /// 获取应用了时间轴偏移后的字幕列表
  List<LyricLine> get adjustedLyrics {
    if (timelineOffset == Duration.zero) {
      return lyrics;
    }
    return lyrics.map((lyric) => lyric.applyOffset(timelineOffset)).toList();
  }

  /// 是否已翻译
  bool get isTranslated => translatedLyrics != null;

  /// 用于显示的歌词列表（翻译后 > 原文，均应用时间轴偏移）
  List<LyricLine> get displayLyrics {
    final cachedDisplayLyrics = _cachedDisplayLyrics;
    if (cachedDisplayLyrics != null) return cachedDisplayLyrics;

    final source = _displayLyricsSource;
    final displayLyrics = timelineOffset == Duration.zero
        ? source
        : source.map((lyric) => lyric.applyOffset(timelineOffset)).toList();
    _cachedDisplayLyrics = displayLyrics;
    return displayLyrics;
  }

  /// 判断歌词是否需要翻译（大部分字符已经是当前语言则不需要）
  bool needsTranslation(Locale appLocale) {
    final allText = lyrics
        .where((l) => l.text.isNotEmpty && l.text != '♪ - ♪')
        .map((l) => l.text)
        .join();
    if (allText.length < 5) return false;

    int cjk = 0, hiragana = 0, katakana = 0, latin = 0, cyrillic = 0;
    for (final code in allText.runes) {
      if (code >= 0x4E00 && code <= 0x9FFF) {
        cjk++;
      } else if (code >= 0x3040 && code <= 0x309F) {
        hiragana++;
      } else if (code >= 0x30A0 && code <= 0x30FF) {
        katakana++;
      } else if ((code >= 0x0041 && code <= 0x005A) ||
          (code >= 0x0061 && code <= 0x007A)) {
        latin++;
      } else if (code >= 0x0400 && code <= 0x04FF) {
        cyrillic++;
      }
    }

    final total = cjk + hiragana + katakana + latin + cyrillic;
    if (total == 0) return false;

    switch (appLocale.languageCode) {
      case 'ja':
        // 日文：包含平/片假名+汉字
        return (hiragana + katakana + cjk) / total < 0.5;
      case 'zh':
        // 中文：纯汉字；有假名则可能是日语
        if (hiragana + katakana > 0) return true;
        return cjk / total < 0.5;
      case 'en':
        return latin / total < 0.5;
      case 'ru':
        return cyrillic / total < 0.5;
      default:
        return true;
    }
  }
}

// 字幕控制器
class LyricController extends StateNotifier<LyricState> {
  final Ref ref;
  int _loadRequestId = 0;
  String? _loadTrackKey;
  int _translationRequestId = 0;
  RemoteTextLease? _remoteTextLease;
  final _generatedTranslations =
      <(String, String), GeneratedSubtitleTranslation>{};

  int get loadRequestId => _loadRequestId;

  LyricController(this.ref, {LyricState? initialState})
    : super(initialState ?? LyricState());

  int _beginLoadRequest({AudioTrack? track, RemoteAssetKey? remoteHandoffKey}) {
    _loadTrackKey = track == null ? null : audioSliceTrackKey(track);
    if (_remoteTextLease?.key != remoteHandoffKey) {
      _releaseRemoteTextLease();
    }
    _translationRequestId++;
    return ++_loadRequestId;
  }

  void _releaseRemoteTextLease() {
    final lease = _remoteTextLease;
    _remoteTextLease = null;
    if (lease != null) unawaited(lease.release());
  }

  Future<RemoteTextContent> _loadRemoteText({
    required String url,
    required String hash,
  }) async {
    final key = CacheService.remoteAssetKey(
      kind: RemoteAssetKind.subtitle,
      identity: hash,
    );
    final lease = CacheService.remoteTextLoader.acquire(
      uri: Uri.parse(url),
      key: key,
      headers: StorageService.serverCookieHeaders,
    );
    final previousLease = _remoteTextLease;
    _remoteTextLease = lease;
    if (previousLease != null && !identical(previousLease, lease)) {
      unawaited(previousLease.release());
    }
    try {
      return await lease.content;
    } finally {
      if (identical(_remoteTextLease, lease)) _remoteTextLease = null;
      await lease.release();
    }
  }

  bool _isCurrentLoadRequest(int requestId) {
    return mounted && requestId == _loadRequestId;
  }

  void _setStateForLoadRequest(int requestId, LyricState nextState) {
    if (_isCurrentLoadRequest(requestId)) {
      state = nextState;
    }
  }

  LyricState _loadingStatePreservingCurrentLyrics() {
    return LyricState(
      lyrics: state.lyrics,
      isLoading: true,
      lyricUrl: state.lyricUrl,
      timelineOffset: state.timelineOffset,
      source: state.source,
      trackKey: state.trackKey,
    );
  }

  int _beginTranslationRequest() => ++_translationRequestId;

  bool _isCurrentTranslationRequest(int requestId) {
    return mounted && requestId == _translationRequestId;
  }

  bool _isSameTrack(AudioTrack? a, AudioTrack? b) {
    if (a == null || b == null) return identical(a, b);
    return a.id == b.id &&
        a.url == b.url &&
        a.title == b.title &&
        a.workId == b.workId &&
        a.hash == b.hash &&
        a.sourcePath == b.sourcePath;
  }

  // 根据音频轨道查找并加载字幕
  Future<void> loadLyricForTrack(
    AudioTrack track,
    List<dynamic> allFiles,
  ) async {
    final requestId = _beginLoadRequest(
      track: track,
      remoteHandoffKey: _remoteTextLease?.key,
    );
    _log.captureOutput(
      '[Lyric] 尝试加载: track="${track.title}", workId=${track.workId}, 文件数=${allFiles.length}',
    );
    _setStateForLoadRequest(requestId, _loadingStatePreservingCurrentLyrics());

    try {
      final targetLocale = await ref.read(
        effectiveSubtitleTranslationTargetLocaleProvider.future,
      );
      if (!_isCurrentLoadRequest(requestId)) return;
      final lyricFile = _findLyricFile(track, allFiles, targetLocale);
      // 获取字幕库优先级设置
      final libraryPriority = ref.read(subtitleLibraryPriorityProvider);
      final isLibraryFirst = libraryPriority == SubtitleLibraryPriority.highest;

      _log.captureOutput('[Lyric] 字幕库优先级: ${libraryPriority.displayName}');

      // 根据设置决定查找顺序
      if (isLibraryFirst) {
        // 优先级1：从字幕库查找匹配的字幕文件
        final libraryLyricPath = await _findLyricInLibrary(track, targetLocale);
        if (!_isCurrentLoadRequest(requestId)) return;
        if (libraryLyricPath != null) {
          _log.captureOutput('[Lyric] 从字幕库加载: $libraryLyricPath');
          await _loadLyricFromLocalFile(
            libraryLyricPath,
            requestId,
            source: LyricSourceDescriptor(
              title: path.basename(libraryLyricPath),
              type: LyricSourceType.subtitleLibrary,
              localPath: libraryLyricPath,
              workId: track.workId,
            ),
          );
          return;
        }
      }

      // 从完整文件树查找字幕文件
      if (lyricFile == null) {
        // 如果文件树未找到且优先级为最后，尝试字幕库
        if (!isLibraryFirst) {
          _log.captureOutput('[Lyric] 文件树未找到，尝试字幕库');
          final libraryLyricPath = await _findLyricInLibrary(
            track,
            targetLocale,
          );
          if (!_isCurrentLoadRequest(requestId)) return;
          if (libraryLyricPath != null) {
            _log.captureOutput('[Lyric] 从字幕库加载: $libraryLyricPath');
            await _loadLyricFromLocalFile(
              libraryLyricPath,
              requestId,
              source: LyricSourceDescriptor(
                title: path.basename(libraryLyricPath),
                type: LyricSourceType.subtitleLibrary,
                localPath: libraryLyricPath,
                workId: track.workId,
              ),
            );
            return;
          }
        }

        _log.captureOutput('[Lyric] 未找到匹配字幕: track="${track.title}"');
        _releaseRemoteTextLease();
        _setStateForLoadRequest(
          requestId,
          LyricState(lyrics: [], isLoading: false),
        );
        return;
      }

      _log.captureOutput(
        '[Lyric] 找到匹配字幕: title="${lyricFile['title']}", type="${lyricFile['type']}", hash=${lyricFile['hash']}',
      );

      final source = _lyricSourceFor(lyricFile, workId: track.workId);
      if (source == null ||
          (source.type == LyricSourceType.remote && track.workId == null)) {
        _releaseRemoteTextLease();
        _setStateForLoadRequest(
          requestId,
          LyricState(lyrics: [], isLoading: false),
        );
        return;
      }
      try {
        final loaded = await _readAndParseLyric(
          source,
          requestId,
          fileName: lyricFile['title'] ?? lyricFile['name'],
        );
        if (loaded != null) _setStateForLoadRequest(requestId, loaded);
      } on FormatException {
        // An untimed text file may match the audio name even after generation.
        if (!_isCurrentLoadRequest(requestId)) return;
        final generated = await const GeneratedSubtitleStore().find(track);
        if (!_isCurrentLoadRequest(requestId)) return;
        if (generated == null) rethrow;
        await _loadLyricFromLocalFile(
          generated,
          requestId,
          source: LyricSourceDescriptor(
            title: path.basename(generated),
            type: LyricSourceType.subtitleLibrary,
            localPath: generated,
            workId: track.workId,
          ),
        );
      }
    } catch (e) {
      if (_isCurrentLoadRequest(requestId)) _releaseRemoteTextLease();
      _log.captureOutput('[Lyric] 加载失败: $e');
      _setStateForLoadRequest(
        requestId,
        LyricState(lyrics: [], isLoading: false, error: '加载字幕失败: $e'),
      );
    }
  }

  // 从字幕库查找匹配的字幕文件（使用数据库查询）
  Future<String?> _findLyricInLibrary(
    AudioTrack track,
    Locale targetLocale,
  ) async {
    try {
      final candidates = await const PlayerSubtitleCandidateRepository().load(
        track: track,
        fileTree: const [],
        libraryPriority: SubtitleLibraryPriority.highest,
        targetLocale: targetLocale,
      );
      return candidates
          .where((candidate) => candidate.matchesCurrentAudio)
          .firstOrNull
          ?.source['localPath']
          ?.toString();
    } catch (e) {
      _log.captureOutput('[Lyric] 字幕库查找出错: $e');
      return null;
    }
  }

  // 查找字幕文件
  dynamic _findLyricFile(
    AudioTrack track,
    List<dynamic> allFiles,
    Locale targetLocale,
  ) {
    final candidates = const WorkSubtitleCandidateSelector()
        .collectWorkCandidates(
          fileTree: allFiles,
          audioTitle: track.title,
          audioHash: track.hash,
          workId: track.workId,
          targetLocale: targetLocale,
        );
    for (final candidate in candidates) {
      if (candidate.matchesCurrentAudio) return candidate.source;
    }
    return null;
  }

  // 清空字幕
  void clearLyrics() {
    _beginLoadRequest();
    state = LyricState();
  }

  String? generatedTranslationContent(
    String originalPath, {
    required Locale targetLocale,
  }) {
    final translation =
        _generatedTranslations[(
          originalPath,
          TranslationService.targetLanguageKey(targetLocale),
        )];
    return translation == null
        ? null
        : GeneratedSubtitleTranslationService.toSrt(translation.translated);
  }

  Future<void> showGeneratedTranslation(
    AudioTrack track,
    String originalPath,
    GeneratedSubtitleTranslation translation, {
    int? expectedLoadRequestId,
  }) async {
    final targetKey = TranslationService.targetLanguageKey(
      translation.targetLocale,
    );
    _generatedTranslations[(originalPath, targetKey)] = translation;
    if (expectedLoadRequestId == null) return;
    bool canShow() {
      if (!mounted) return false;
      final current = ref.read(currentTrackProvider).valueOrNull;
      return current != null &&
          GeneratedSubtitleStore.audioIdentity(current) ==
              GeneratedSubtitleStore.audioIdentity(track) &&
          state.source?.localPath == originalPath &&
          expectedLoadRequestId == _loadRequestId;
    }

    if (!canShow()) return;
    final target = await ref.read(
      effectiveSubtitleTranslationTargetLocaleProvider.future,
    );
    if (!canShow() ||
        targetKey != TranslationService.targetLanguageKey(target)) {
      return;
    }
    _beginTranslationRequest();
    state = state.copyWith(
      translatedLyrics: translation.translated,
      translatedSubtitlePath: translation.savedPath,
      translatedTargetLanguage: targetKey,
      showTranslated: true,
      isTranslating: false,
    );
  }

  /// 调整字幕轴偏移
  void adjustTimelineOffset(Duration offset) {
    state = state.copyWith(timelineOffset: offset);
  }

  /// 重置字幕轴偏移
  void resetTimelineOffset() {
    state = state.copyWith(timelineOffset: Duration.zero);
  }

  /// 切换歌词翻译（已有翻译时在原文/翻译间切换）。
  Future<void> toggleTranslation() async {
    if (state.lyrics.isEmpty || state.isTranslating) return;
    final loadRequest = _loadRequestId;
    final target = await ref.read(
      effectiveSubtitleTranslationTargetLocaleProvider.future,
    );
    if (!_isCurrentLoadRequest(loadRequest)) return;
    if (state.isTranslated &&
        state.translatedTargetLanguage ==
            TranslationService.targetLanguageKey(target)) {
      state = state.copyWith(showTranslated: !state.showTranslated);
      return;
    }

    await translateAndSaveCurrentLyrics();
  }

  /// 翻译当前播放字幕，完成后立即显示翻译，并按偏好设置保存到字幕库。
  Future<String?> translateAndSaveCurrentLyrics() async {
    if (state.lyrics.isEmpty || state.isTranslating) return null;
    final loadRequest = _loadRequestId;
    final target = await ref.read(
      effectiveSubtitleTranslationTargetLocaleProvider.future,
    );
    if (!_isCurrentLoadRequest(loadRequest)) return null;
    final targetKey = TranslationService.targetLanguageKey(target);
    if (state.isTranslated && state.translatedTargetLanguage == targetKey) {
      state = state.copyWith(showTranslated: true);
      return state.translatedSubtitlePath;
    }
    if (state.isTranslated) clearTranslation();

    final requestId = _beginTranslationRequest();
    final sourceLyrics = List<LyricLine>.from(state.lyrics);
    final sourceOffset = state.timelineOffset;
    final currentTrack = ref.read(currentTrackProvider).value;

    state = state.copyWith(
      isTranslating: true,
      translatedCount: 0,
      translationTotal: 0,
      translatedTargetLanguage: targetKey,
    );

    try {
      final originalPath = state.source?.localPath;
      if (originalPath != null &&
          GeneratedSubtitleStore.isGeneratedOriginalPath(originalPath)) {
        final save = await ref
            .read(autoSaveTranslatedLyricsProvider.notifier)
            .resolvedEnabled();
        final result = await GeneratedSubtitleTranslationService().translate(
          originalPath,
          targetLocale: target,
          saveTranslation: save,
          cancelToken: CancelToken(),
          onProgress: (_) {},
        );
        _generatedTranslations[(originalPath, targetKey)] = result;
        if (!_isCurrentTranslationRequest(requestId) ||
            !_isCurrentLoadRequest(loadRequest) ||
            !_isSameTrack(
              currentTrack,
              ref.read(currentTrackProvider).valueOrNull,
            )) {
          return null;
        }
        final currentTarget = await ref.read(
          effectiveSubtitleTranslationTargetLocaleProvider.future,
        );
        if (!_isCurrentTranslationRequest(requestId) ||
            !_isCurrentLoadRequest(loadRequest)) {
          return null;
        }
        if (targetKey != TranslationService.targetLanguageKey(currentTarget)) {
          clearTranslation();
          return null;
        }
        state = state.copyWith(
          translatedLyrics: result.translated,
          translatedSubtitlePath: result.savedPath,
          translatedTargetLanguage: targetKey,
          showTranslated: true,
          isTranslating: false,
        );
        return result.savedPath;
      }
      final translationService = TranslationService(TranslationScope.subtitle);

      // 收集需要翻译的文本（跳过空行和音符占位）
      final textsToTranslate = <String>[];
      final indexMap = <int>[];

      for (int i = 0; i < sourceLyrics.length; i++) {
        final text = sourceLyrics[i].text;
        if (text.isNotEmpty && text != '♪ - ♪') {
          textsToTranslate.add(text);
          indexMap.add(i);
        }
      }

      if (textsToTranslate.isEmpty) {
        if (_isCurrentTranslationRequest(requestId)) {
          state = state.copyWith(isTranslating: false);
        }
        return null;
      }

      // 将歌词行用换行符拼接后复用文本浏览的分块翻译机制。
      const separator = '\n';
      final joinedText = textsToTranslate.join(separator);
      final translatedText = await translationService.translateLongText(
        joinedText,
        targetLocale: target,
        onProgress: (current, total) {
          if (_isCurrentTranslationRequest(requestId)) {
            state = state.copyWith(
              translatedCount: current,
              translationTotal: total,
            );
          }
        },
      );
      if (!_isCurrentTranslationRequest(requestId)) return null;
      final currentTarget = await ref.read(
        effectiveSubtitleTranslationTargetLocaleProvider.future,
      );
      if (!_isCurrentTranslationRequest(requestId)) return null;
      if (targetKey !=
          TranslationService.targetLanguageKey(currentTarget)) {
        clearTranslation();
        return null;
      }

      final latestTrack = ref.read(currentTrackProvider).value;
      if (!_isSameTrack(currentTrack, latestTrack)) {
        if (_isCurrentTranslationRequest(requestId)) {
          state = state.copyWith(isTranslating: false);
        }
        return null;
      }

      // 将翻译结果按换行符拆回逐行，映射回原歌词
      final translatedTexts = translatedText.split(separator);
      if (translatedTexts.length > textsToTranslate.length) {
        final overflow = translatedTexts.skip(textsToTranslate.length - 1);
        translatedTexts
          ..removeRange(textsToTranslate.length - 1, translatedTexts.length)
          ..add(overflow.join(' '));
      } else if (translatedTexts.length < textsToTranslate.length) {
        for (var i = translatedTexts.length; i < textsToTranslate.length; i++) {
          translatedTexts.add(textsToTranslate[i]);
        }
      }

      // 构建翻译后的歌词列表（保留原时间戳）
      final translated = List<LyricLine>.from(sourceLyrics);
      for (int i = 0; i < indexMap.length; i++) {
        final idx = indexMap[i];
        translated[idx] = sourceLyrics[idx].copyWith(text: translatedTexts[i]);
      }

      final shouldAutoSave = await ref
          .read(autoSaveTranslatedLyricsProvider.notifier)
          .resolvedEnabled();
      if (!_isCurrentTranslationRequest(requestId) ||
          !_isSameTrack(currentTrack, ref.read(currentTrackProvider).value)) {
        return null;
      }

      final savedPath = shouldAutoSave
          ? await _saveTranslatedLyricsToLibrary(
              translated,
              requestId: requestId,
              currentTrack: currentTrack,
              timelineOffset: sourceOffset,
            )
          : null;
      if (!_isCurrentTranslationRequest(requestId)) return null;

      state = state.copyWith(
        translatedLyrics: translated,
        showTranslated: true,
        isTranslating: false,
        translatedCount: state.translationTotal,
        translationTotal: state.translationTotal,
        translatedSubtitlePath: savedPath,
      );
      return savedPath;
    } catch (e) {
      _log.captureOutput('[Lyric] 翻译失败: $e');
      if (_isCurrentTranslationRequest(requestId)) {
        state = state.copyWith(isTranslating: false);
      }
      rethrow;
    }
  }

  Future<String?> _saveTranslatedLyricsToLibrary(
    List<LyricLine> lyrics, {
    required int requestId,
    required AudioTrack? currentTrack,
    required Duration timelineOffset,
  }) async {
    bool isCurrentRequest() =>
        _isCurrentTranslationRequest(requestId) &&
        _isSameTrack(currentTrack, ref.read(currentTrackProvider).value);

    if (currentTrack == null || lyrics.isEmpty || !isCurrentRequest()) {
      return null;
    }

    final libraryDir =
        await SubtitleLibraryService.getSubtitleLibraryDirectory();
    if (!isCurrentRequest()) return null;
    final savedDir = Directory(
      path.join(libraryDir.path, SubtitleLibraryService.savedFolderName),
    );
    if (!await savedDir.exists()) {
      await savedDir.create(recursive: true);
    }
    if (!isCurrentRequest()) return null;

    final audioNameWithoutExt = SubtitleLibraryService.removeAudioExtension(
      currentTrack.title,
    );
    final filePath = path.join(savedDir.path, '$audioNameWithoutExt.lrc');
    final content = _exportLyricLines(
      lyrics,
      format: 'lrc',
      timelineOffset: timelineOffset,
    );
    if (content.isEmpty) return null;

    final tempFile = File('$filePath.translation-$requestId.tmp');
    try {
      await tempFile.writeAsString(content, flush: true);
      if (!isCurrentRequest()) return null;

      // Commit synchronously after the last identity check so a track-change
      // event cannot interleave between validation and the atomic rename.
      try {
        tempFile.renameSync(filePath);
      } on FileSystemException {
        final destination = File(filePath);
        if (destination.existsSync()) destination.deleteSync();
        tempFile.renameSync(filePath);
      }
    } finally {
      if (tempFile.existsSync()) tempFile.deleteSync();
    }
    await SubtitleLibraryService.refreshDirectoryCache(savedDir.path);
    return filePath;
  }

  /// 清除翻译结果
  void clearTranslation() {
    _beginTranslationRequest();
    state = LyricState(
      lyrics: state.lyrics,
      isLoading: state.isLoading,
      error: state.error,
      lyricUrl: state.lyricUrl,
      timelineOffset: state.timelineOffset,
      source: state.source,
      trackKey: state.trackKey,
    );
  }

  void clearTranslationForOtherTarget(Locale target) {
    if (state.translatedTargetLanguage != null &&
        state.translatedTargetLanguage !=
            TranslationService.targetLanguageKey(target)) {
      clearTranslation();
    }
  }

  /// 获取导出格式的字幕内容（应用了时间轴偏移）
  String exportLyrics({String format = 'lrc'}) {
    return _exportLyricLines(
      state.adjustedLyrics,
      format: format,
      timelineOffset: Duration.zero,
    );
  }

  String exportTranslatedLyrics({String format = 'lrc'}) {
    final lyrics = state.translatedLyrics;
    if (lyrics == null) return '';
    return _exportLyricLines(
      lyrics,
      format: format,
      timelineOffset: state.timelineOffset,
    );
  }

  String _exportLyricLines(
    List<LyricLine> sourceLyrics, {
    String format = 'lrc',
    Duration timelineOffset = Duration.zero,
  }) {
    final adjustedLyrics = timelineOffset == Duration.zero
        ? sourceLyrics
        : sourceLyrics
              .map((lyric) => lyric.applyOffset(timelineOffset))
              .toList();
    if (adjustedLyrics.isEmpty) return '';

    final buffer = StringBuffer();

    if (format == 'lrc') {
      // LRC 格式
      for (final lyric in adjustedLyrics) {
        if (lyric.text.isEmpty) continue; // 跳过占位符
        final minutes = lyric.startTime.inMinutes;
        final seconds = lyric.startTime.inSeconds % 60;
        final centiseconds = (lyric.startTime.inMilliseconds % 1000) ~/ 10;
        buffer.writeln(
          '[${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}.${centiseconds.toString().padLeft(2, '0')}]${lyric.text}',
        );
      }
    } else if (format == 'vtt') {
      // WebVTT 格式
      buffer.writeln('WEBVTT\n');
      for (final lyric in adjustedLyrics) {
        if (lyric.text.isEmpty) continue; // 跳过占位符
        buffer.writeln(
          '${_formatWebVTTTime(lyric.startTime)} --> ${_formatWebVTTTime(lyric.endTime)}',
        );
        buffer.writeln(lyric.text);
        buffer.writeln();
      }
    }

    return buffer.toString();
  }

  String _formatWebVTTTime(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes % 60;
    final seconds = duration.inSeconds % 60;
    final milliseconds = duration.inMilliseconds % 1000;
    return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}.${milliseconds.toString().padLeft(3, '0')}';
  }

  // 手动加载字幕文件
  /// 从本地文件路径加载字幕（用于字幕库）
  Future<void> loadLyricFromLocalFile(String filePath) async {
    final track = ref.read(currentTrackProvider).valueOrNull;
    final requestId = _beginLoadRequest(track: track);
    await _loadLyricFromLocalFile(
      filePath,
      requestId,
      expectedTrack: track,
      source: LyricSourceDescriptor(
        title: path.basename(filePath),
        type: LyricSourceType.localFile,
        localPath: filePath,
        workId: track?.workId,
      ),
    );
  }

  Future<void> _loadLyricFromLocalFile(
    String filePath,
    int requestId, {
    AudioTrack? expectedTrack,
    LyricSourceDescriptor? source,
  }) async {
    _releaseRemoteTextLease();
    _setStateForLoadRequest(requestId, _loadingStatePreservingCurrentLyrics());

    try {
      final loaded = await _readAndParseLyric(
        source ??
            LyricSourceDescriptor(
              title: path.basename(filePath),
              type: LyricSourceType.localFile,
              localPath: filePath,
            ),
        requestId,
      );
      if (!_isCurrentLoadRequest(requestId)) return;
      if (expectedTrack != null &&
          !_isSameTrack(
            expectedTrack,
            ref.read(currentTrackProvider).valueOrNull,
          )) {
        clearLyrics();
        return;
      }
      if (loaded != null) _setStateForLoadRequest(requestId, loaded);
    } catch (e) {
      _log.captureOutput('[Lyric] 从本地文件加载字幕失败: $e');
      if (!_isCurrentLoadRequest(requestId)) return;
      _setStateForLoadRequest(
        requestId,
        LyricState(lyrics: [], isLoading: false, error: '加载字幕失败: $e'),
      );
      rethrow;
    }
  }

  Future<void> loadLyricManually(dynamic lyricFile, {int? workId}) async {
    final requestId = _beginLoadRequest(
      track: ref.read(currentTrackProvider).valueOrNull,
      remoteHandoffKey: _remoteTextKeyFor(lyricFile),
    );
    _setStateForLoadRequest(requestId, _loadingStatePreservingCurrentLyrics());

    try {
      final isLocal = _localPathOf(lyricFile) != null;
      final effectiveWorkId = isLocal
          ? workId
          : workId ??
                lyricFile['workId'] as int? ??
                ref.read(currentTrackProvider).value?.workId;
      final source = _lyricSourceFor(lyricFile, workId: effectiveWorkId);
      if (source == null) {
        _releaseRemoteTextLease();
        _setStateForLoadRequest(
          requestId,
          LyricState(lyrics: [], isLoading: false, error: '缺少必要信息'),
        );
        return;
      }
      final loaded = await _readAndParseLyric(
        source,
        requestId,
        fileName: lyricFile['title'] ?? lyricFile['name'],
      );
      if (loaded != null) _setStateForLoadRequest(requestId, loaded);
    } catch (e) {
      if (_isCurrentLoadRequest(requestId)) _releaseRemoteTextLease();
      if (!_isCurrentLoadRequest(requestId)) return;
      _setStateForLoadRequest(
        requestId,
        LyricState(lyrics: [], isLoading: false, error: '加载字幕失败: $e'),
      );
      rethrow;
    }
  }

  /// Switches subtitle sources without discarding the currently visible
  /// subtitle when the requested candidate cannot be loaded or parsed.
  Future<void> selectLyricManually(dynamic lyricFile, {int? workId}) async {
    final previousState = state;
    final previousTrack = ref.read(currentTrackProvider).valueOrNull;
    final load = loadLyricManually(lyricFile, workId: workId);
    final requestId = _loadRequestId;
    try {
      await load;
    } catch (_) {
      if (_isCurrentLoadRequest(requestId) &&
          _isSameTrack(
            previousTrack,
            ref.read(currentTrackProvider).valueOrNull,
          )) {
        state = previousState;
      }
      rethrow;
    }
    if (!_isCurrentLoadRequest(requestId) ||
        !_isSameTrack(
          previousTrack,
          ref.read(currentTrackProvider).valueOrNull,
        )) {
      return;
    }
    if (state.error == null && state.lyrics.isNotEmpty) return;

    final message = state.error ?? '字幕文件中没有可显示的内容';
    state = previousState;
    throw StateError(message);
  }

  LyricSourceDescriptor? _lyricSourceFor(dynamic file, {int? workId}) {
    final localPath = _localPathOf(file);
    if (localPath != null) {
      return LyricSourceDescriptor(
        title: file['title']?.toString() ?? path.basename(localPath),
        type: LyricSourceType.localFile,
        localPath: localPath,
        hash: file['hash']?.toString(),
        workId: workId,
      );
    }
    final auth = ref.read(authProvider);
    final host = auth.host ?? '';
    final hash = file['hash'];
    if (hash == null || host.isEmpty) return null;
    var normalizedUrl = host;
    if (!host.startsWith('http://') && !host.startsWith('https://')) {
      final local =
          host.contains('localhost') ||
          host.startsWith('127.0.0.1') ||
          host.startsWith('192.168.');
      normalizedUrl = '${local ? 'http' : 'https'}://$host';
    }
    return LyricSourceDescriptor(
      title: (file['title'] ?? file['name'])?.toString() ?? 'subtitle',
      type: LyricSourceType.remote,
      url: '$normalizedUrl/api/media/stream/$hash?token=${auth.token ?? ''}',
      hash: hash.toString(),
      workId: workId,
    );
  }

  Future<LyricState?> _readAndParseLyric(
    LyricSourceDescriptor source,
    int requestId, {
    String? fileName,
  }) async {
    if (!_isCurrentLoadRequest(requestId)) return null;
    final localPath = source.localPath;
    final String content;
    final String lyricUrl;
    if (localPath != null) {
      _releaseRemoteTextLease();
      final file = File(localPath);
      final exists = await file.exists();
      if (!_isCurrentLoadRequest(requestId)) return null;
      if (!exists) {
        return LyricState(lyrics: [], isLoading: false, error: '文件不存在');
      }
      final (text, encoding) = await EncodingUtils.readFileWithEncoding(file);
      if (!_isCurrentLoadRequest(requestId)) return null;
      _log.captureOutput('[Lyric] 本地字幕编码: $encoding');
      content = text;
      lyricUrl = 'file://$localPath';
    } else {
      lyricUrl = source.url!;
      final cached = source.workId == null
          ? null
          : await CacheService.getCachedTextContent(
              workId: source.workId!,
              hash: source.hash!,
              fileName: fileName,
            );
      if (!_isCurrentLoadRequest(requestId)) return null;
      if (cached != null) {
        _releaseRemoteTextLease();
        _log.captureOutput('[Lyric] 从缓存加载字幕: ${source.hash}');
        content = cached;
      } else {
        final remote = await _loadRemoteText(url: lyricUrl, hash: source.hash!);
        if (!_isCurrentLoadRequest(requestId)) return null;
        _log.captureOutput('[Lyric] 网络字幕编码: ${remote.encoding}');
        content = remote.text;
      }
    }
    final lyrics = LyricParser.parse(content);
    final canHaveTranslation =
        localPath != null &&
        (GeneratedSubtitleStore.isGeneratedOriginalPath(localPath) ||
            _generatedTranslations.keys.any((key) => key.$1 == localPath));
    final targetLocale = canHaveTranslation
        ? await ref.read(effectiveSubtitleTranslationTargetLocaleProvider.future)
        : null;
    if (!_isCurrentLoadRequest(requestId)) return null;
    final targetKey = targetLocale == null
        ? null
        : TranslationService.targetLanguageKey(targetLocale);
    final remembered = _generatedTranslations[(localPath, targetKey)];
    var translatedPath =
        remembered?.savedPath ??
        (localPath == null || targetLocale == null
            ? null
            : await const GeneratedSubtitleStore().findTranslation(
                localPath,
                targetLocale: targetLocale,
              ));
    if (!_isCurrentLoadRequest(requestId)) return null;
    List<LyricLine>? translated = remembered?.translated;
    if (translated == null && translatedPath != null) {
      translated = LyricParser.parse(await File(translatedPath).readAsString());
      if (!_isCurrentLoadRequest(requestId)) return null;
    }
    if (translated != null) {
      final currentTarget = await ref.read(
        effectiveSubtitleTranslationTargetLocaleProvider.future,
      );
      if (!_isCurrentLoadRequest(requestId)) return null;
      if (targetKey != TranslationService.targetLanguageKey(currentTarget)) {
        translated = null;
        translatedPath = null;
      }
    }
    _log.captureOutput('[Lyric] 解析完成: ${lyrics.length} 行字幕');
    return LyricState(
      lyrics: lyrics,
      trackKey: _loadTrackKey,
      isLoading: false,
      lyricUrl: lyricUrl,
      source: source,
      translatedLyrics: translated,
      translatedSubtitlePath: translatedPath,
      translatedTargetLanguage: translated == null ? null : targetKey,
      showTranslated: translated != null,
    );
  }

  String? _localPathOf(dynamic file) {
    if (file is! Map) return null;
    final localPath = file['localPath'];
    if (localPath is String && localPath.isNotEmpty) {
      return localPath;
    }
    return null;
  }

  RemoteAssetKey? _remoteTextKeyFor(dynamic file) {
    if (file is! Map || _localPathOf(file) != null) return null;
    final hash = file['hash']?.toString().trim();
    if (hash == null || hash.isEmpty) return null;
    return CacheService.remoteAssetKey(
      kind: RemoteAssetKind.subtitle,
      identity: hash,
    );
  }

  @override
  void dispose() {
    final remoteLoad = _remoteTextLease;
    _remoteTextLease = null;
    if (remoteLoad != null) unawaited(remoteLoad.release());
    super.dispose();
  }
}

typedef PlaybackLyricFileTreeLoader =
    Future<List<dynamic>> Function(AudioTrack track);

final playbackLyricFileTreeLoaderProvider =
    Provider<PlaybackLyricFileTreeLoader>((ref) {
      final apiService = ref.watch(kikoeruApiServiceProvider);
      ref.watch(subtitleLibraryRefreshTriggerProvider);
      // The player may restore before AuthNotifier finishes loading persisted
      // credentials. Recreate the loader when the API session becomes ready so a
      // transient startup race does not permanently skip online subtitles.
      ref.watch(
        authProvider.select(
          (state) => (state.host, state.token, state.isLoggedIn),
        ),
      );
      final inFlight = <String, Future<List<dynamic>>>{};

      return (track) async {
        final workId = track.workId;
        if (workId == null) return const [];

        final storedWorkDirPath = track.subtitleWorkDirPath;
        final offlineWorkDirPath = (await DownloadService.instance
                .resolveOfflineWorkDirectory(workId, storedWorkDirPath))
            ?.path ??
            storedWorkDirPath;
        final contextKey = offlineWorkDirPath == null
            ? 'online:$workId'
            : 'offline:$workId:${path.normalize(offlineWorkDirPath)}';
        final pending = inFlight[contextKey];
        if (pending != null) return pending;

        final load = () async {
          if (offlineWorkDirPath != null && offlineWorkDirPath.isNotEmpty) {
            return _loadOfflineLyricFileTree(
              workId: workId,
              workDirPath: offlineWorkDirPath,
            );
          }

          try {
            return await apiService.getWorkTracks(workId);
          } catch (error) {
            // Sessions saved before subtitleWorkDirPath was introduced have no
            // explicit source marker. Only fall back to disk when the restored
            // audio path is actually inside this work's local directory.
            final sourcePath = track.sourcePath;
            if (sourcePath != null && sourcePath.isNotEmpty) {
              final workDir = await DownloadService.instance.getWorkDirectory(
                workId,
              );
              final normalizedWorkDir = path.normalize(workDir.path);
              final normalizedSourcePath = path.normalize(sourcePath);
              if (normalizedSourcePath == normalizedWorkDir ||
                  path.isWithin(normalizedWorkDir, normalizedSourcePath)) {
                _log.captureOutput(
                  '[Lyric] 在线文件树恢复失败，尝试旧版离线会话目录: '
                  'workId=$workId, error=$error',
                );
                return _loadOfflineLyricFileTree(
                  workId: workId,
                  workDirPath: workDir.path,
                );
              }
            }
            rethrow;
          }
        }();

        inFlight[contextKey] = load;
        try {
          return await load;
        } finally {
          if (identical(inFlight[contextKey], load)) {
            inFlight.remove(contextKey);
          }
        }
      };
    });

Future<List<dynamic>> _loadOfflineLyricFileTree({
  required int workId,
  required String workDirPath,
}) async {
  final workDir = Directory(workDirPath);
  if (!await workDir.exists()) return const [];

  List<dynamic>? storedFileTree;
  final metadataFile = File(
    path.join(workDir.path, LocalWorkMetadataService.metadataFileName),
  );
  if (await metadataFile.exists()) {
    try {
      final decoded = jsonDecode(await metadataFile.readAsString());
      if (decoded is Map && decoded['children'] is List) {
        storedFileTree = List<dynamic>.from(decoded['children'] as List);
      }
    } catch (error) {
      _log.captureOutput(
        '[Lyric] 读取离线作品文件树失败，改为扫描目录: '
        'workId=$workId, error=$error',
      );
    }
  }

  final fileTree =
      storedFileTree ??
      await const LocalWorkMetadataService().buildFileTree(workDir);
  final scanResult = await const OfflineLocalFileScanner().scan(
    fileTree: fileTree,
    workDirPath: workDir.path,
  );
  return scanResult.files;
}

// 存储当前工作的文件列表（用于查找字幕）
class FileListState {
  final List<dynamic> files;
  final int? workId;
  final String? subtitleWorkDirPath;

  FileListState({this.files = const [], this.workId, this.subtitleWorkDirPath});

  bool matches(AudioTrack track) {
    if (files.isEmpty || workId == null || workId != track.workId) {
      return false;
    }

    final expectedPath = track.subtitleWorkDirPath;
    if (expectedPath == null || expectedPath.isEmpty) {
      final actualPath = subtitleWorkDirPath;
      final sourcePath = track.sourcePath;
      if (actualPath != null &&
          actualPath.isNotEmpty &&
          sourcePath != null &&
          sourcePath.isNotEmpty) {
        final normalizedActualPath = path.normalize(actualPath);
        final normalizedSourcePath = path.normalize(sourcePath);
        return normalizedSourcePath == normalizedActualPath ||
            path.isWithin(normalizedActualPath, normalizedSourcePath);
      }
      return actualPath == null || actualPath.isEmpty;
    }
    final actualPath = subtitleWorkDirPath;
    return actualPath != null &&
        actualPath.isNotEmpty &&
        path.normalize(actualPath) == path.normalize(expectedPath);
  }
}

class FileListController extends StateNotifier<FileListState> {
  FileListController() : super(FileListState());

  void updateFiles(
    List<dynamic> files, {
    required int workId,
    String? subtitleWorkDirPath,
  }) {
    state = FileListState(
      files: files,
      workId: workId,
      subtitleWorkDirPath: subtitleWorkDirPath,
    );
  }

  void clear({int? workId}) {
    if (workId != null && state.workId != workId) return;
    state = FileListState();
  }
}

final fileListControllerProvider =
    StateNotifierProvider<FileListController, FileListState>((ref) {
      return FileListController();
    });

// Provider
final lyricControllerProvider =
    StateNotifierProvider<LyricController, LyricState>((ref) {
      final controller = LyricController(ref);
      ref.listen(effectiveSubtitleTranslationTargetLocaleProvider, (_, next) {
        final target = next.valueOrNull;
        if (target != null) controller.clearTranslationForOtherTarget(target);
      });
      return controller;
    });

// 监听曲目变化，自动重新加载字幕
final lyricAutoLoaderProvider = Provider<void>((ref) {
  final currentTrack = ref.watch(currentTrackProvider);
  final fileListState = ref.watch(fileListControllerProvider);
  final fileTreeLoader = ref.watch(playbackLyricFileTreeLoaderProvider);

  currentTrack.whenData((track) {
    if (track == null) {
      // 没有播放时清空字幕
      Future.microtask(() {
        if (ref.read(currentTrackProvider).value != null) return;
        ref.read(lyricControllerProvider.notifier).clearLyrics();
      });
      return;
    }

    if (fileListState.matches(track)) {
      Future.microtask(() {
        if (ref.read(currentTrackProvider).value != track) return;
        ref
            .read(lyricControllerProvider.notifier)
            .loadLyricForTrack(track, fileListState.files);
      });
      return;
    }

    Future.microtask(() async {
      try {
        _log.captureOutput(
          '[Lyric] 恢复播放字幕上下文: track="${track.title}", '
          'workId=${track.workId}, '
          'source=${track.subtitleWorkDirPath == null ? "online" : "offline"}',
        );
        final files = await fileTreeLoader(track);
        if (ref.read(currentTrackProvider).value != track) return;

        if (files.isNotEmpty && track.workId != null) {
          ref
              .read(fileListControllerProvider.notifier)
              .updateFiles(
                files,
                workId: track.workId!,
                subtitleWorkDirPath: track.subtitleWorkDirPath,
              );
          return;
        }

        await ref
            .read(lyricControllerProvider.notifier)
            .loadLyricForTrack(track, const []);
      } catch (error) {
        if (ref.read(currentTrackProvider).value != track) return;
        _log.captureOutput(
          '[Lyric] 恢复播放字幕上下文失败，继续尝试字幕库: '
          'workId=${track.workId}, error=$error',
        );
        await ref
            .read(lyricControllerProvider.notifier)
            .loadLyricForTrack(track, const []);
      }
    });
  });
});

// The position stream may update several times per second, but listeners of
// this provider rebuild only when the effective lyric index changes.
final currentLyricIndexProvider = Provider<int>((ref) {
  final lyricState = ref.watch(lyricControllerProvider);
  final playback = ref.watch(playbackPositionProvider);
  final displayLyrics = lyricState.displayLyrics;
  final Duration? currentPosition;
  if (playback == null) {
    final position = ref.watch(positionProvider);
    currentPosition = position.isLoading ? null : position.valueOrNull;
  } else {
    currentPosition = playback.previewPosition ?? playback.position;
  }
  if (displayLyrics.isEmpty || currentPosition == null) return -1;

  var low = 0;
  var high = displayLyrics.length - 1;
  var result = -1;
  while (low <= high) {
    final middle = low + ((high - low) >> 1);
    if (displayLyrics[middle].startTime <= currentPosition) {
      result = middle;
      low = middle + 1;
    } else {
      high = middle - 1;
    }
  }
  return result;
});

// 当前字幕文本 Provider（根据播放位置）
final currentLyricTextProvider = Provider<String?>((ref) {
  final displayLyrics = ref.watch(
    lyricControllerProvider.select((state) => state.displayLyrics),
  );
  final index = ref.watch(currentLyricIndexProvider);
  if (index < 0 || index >= displayLyrics.length) return null;
  return displayLyrics[index].text;
});
