import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../models/work.dart';
import '../models/audio_tap_playlist_mode.dart';
import '../models/download_task.dart';
import '../services/download_path_service.dart';
import '../services/download_service.dart';
import '../services/log_service.dart';
import '../services/translation_service.dart';
import '../services/subtitle_match_loader.dart';
import '../services/subtitle_library_service.dart';
import '../services/audio_playback_plan_builder.dart';
import '../services/file_preview_resolver.dart';
import '../services/file_size_resolver.dart';
import '../services/audio_file_url_resolver.dart';
import '../services/offline_local_file_scanner.dart';
import '../services/file_explorer_tap_resolver.dart';
import '../services/file_name_translation_service.dart';
import '../services/file_name_translation_controller.dart';
import '../services/file_delete_request_builder.dart';
import '../services/player_audio_variant_classifier.dart';
import '../providers/audio_provider.dart';
import '../providers/audio_subtitle_generation_provider.dart';
import '../providers/download_provider.dart';
import '../providers/lyric_provider.dart';
import '../providers/settings_provider.dart';
import '../utils/file_tree_utils.dart';
import '../utils/l10n_extensions.dart';
import '../utils/snackbar_util.dart';
import '../utils/string_utils.dart';
import 'app_navigation_scope.dart';
import 'file_tree_actions.dart';
import 'file_tree_view.dart';
import 'file_explorer_tree_panel.dart';
import 'audio_subtitle_generation_sheet.dart';
import 'file_delete_confirmation_dialog.dart';
import 'lyric_translation_confirmation.dart';
import 'work_image_reader.dart';
import 'work_resource_tabs.dart';
import 'app_bottom_dock_transition.dart';
import 'manual_subtitle_load_flow.dart';
import 'text_preview_screen.dart';
import 'pdf_preview_screen.dart';
import 'responsive_dialog.dart';
import '../../l10n/app_localizations.dart';
import '../videos/ui/file_video_playback_screen.dart';

final _log = LogService.instance;

/// 离线文件浏览器 - 显示已下载的文件
/// 只显示硬盘上实际存在的文件，不显示未下载的文件
class OfflineFileExplorerWidget extends ConsumerStatefulWidget {
  final Work work;
  final List<dynamic>? fileTree; // 从 work_metadata.json 中读取的文件树
  final String? localWorkDirPath;
  final String? localCoverRelativePath;
  final Future<bool> Function()? initialLoadReady;
  final bool translate;
  final String? Function()? translatedWorkTitle;
  final WorkResourceSession? session;

  const OfflineFileExplorerWidget({
    super.key,
    required this.work,
    this.fileTree,
    this.localWorkDirPath,
    this.localCoverRelativePath,
    this.initialLoadReady,
    this.translate = false,
    this.translatedWorkTitle,
    this.session,
  });

  @override
  ConsumerState<OfflineFileExplorerWidget> createState() =>
      _OfflineFileExplorerWidgetState();
}

class _OfflineFileExplorerWidgetState
    extends ConsumerState<OfflineFileExplorerWidget> {
  List<dynamic> _localFiles = []; // 仅包含本地存在的文件
  late final WorkResourceSession _session;
  final Map<String, bool> _manualFolderOverrides = {};
  final _audioVariantClassifier = const PlayerAudioVariantClassifier();
  List<PlayerAudioVariant> _audioVariants = const [];
  final Set<String> _audioWithLibrarySubtitles = {}; // 存储在字幕库中有匹配字幕的音频文件名
  bool _isLoading = true;
  String? _errorMessage;
  bool _audioVariantsReady = false;
  int _preferenceUpdateGeneration = 0;
  late final FileListController _fileListController;
  StreamSubscription<void>? _subtitleUpdates;
  int _loadGeneration = 0;
  bool _subtitleScanRequested = false;
  Future<bool>? _subtitleScanTask;
  String? _workDirPath;
  List<String> _visibleNames = const [];

  Set<String> get _expandedFolders => _session.expandedFolders;

  Future<String> _audioDownloadRootPath() async =>
      (await DownloadPathService.getDirectory(DownloadFolder.audio)).path;

  FilePreviewResolver get _previewResolver => FilePreviewResolver(
    downloadRootPath: _audioDownloadRootPath,
  );

  FileSizeResolver get _fileSizeResolver => FileSizeResolver(
    downloadRootPath: _audioDownloadRootPath,
  );

  AudioFileUrlResolver get _audioUrlResolver => AudioFileUrlResolver(
    resolveDownloadedPath: (_, __) async => null,
    downloadRootPath: _audioDownloadRootPath,
    resolveCachedAudioPath: (_) async => null,
  );

  final SubtitleMatchLoader _subtitleMatchLoader = const SubtitleMatchLoader();
  final FileExplorerTapResolver _tapResolver = const FileExplorerTapResolver(
    videoBeforeAudio: false,
  );
  final AudioPlaybackPlanBuilder _audioPlaybackPlanBuilder =
      const AudioPlaybackPlanBuilder();
  final FileNameTranslationController _translationController =
      FileNameTranslationController();
  final FileDeleteRequestBuilder _deleteRequestBuilder =
      const FileDeleteRequestBuilder();

  @override
  void initState() {
    super.initState();
    _session = widget.session ?? WorkResourceSession();
    _fileListController = ref.read(fileListControllerProvider.notifier);
    ref.listenManual(audioFormatPreferenceProvider, (previous, preference) {
      unawaited(_syncPreferredExpandedFolders(preference));
    });
    _subtitleUpdates = SubtitleLibraryService.onCacheUpdated.listen((_) {
      if (_workDirPath != null) {
        unawaited(_checkLibrarySubtitles(_loadGeneration));
      }
    });
    _loadLocalFiles();
  }

  @override
  void didUpdateWidget(covariant OfflineFileExplorerWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final sourceChanged =
        TranslationService.sourceLanguageForWork(oldWidget.work.lang) !=
        TranslationService.sourceLanguageForWork(widget.work.lang);
    if (sourceChanged) {
      _translationController.translations.clear();
      final generation = _translationController.beginBulkTranslation('');
      _translationController.failBulkTranslation(generation);
    }
    if (widget.translate && (sourceChanged || !oldWidget.translate)) {
      unawaited(_translateVisibleNames());
    }
  }

  @override
  void dispose() {
    _loadGeneration++;
    _translationController.dispose();
    unawaited(_subtitleUpdates?.cancel());
    // 离线页面关闭时清空文件列表，避免影响其他作品
    // 使用 Future.microtask 延迟执行，避免在 dispose 中直接修改 provider
    Future.microtask(() => _fileListController.clear(workId: widget.work.id));
    super.dispose();
  }

  bool _isCurrentLoad(int generation) {
    return mounted && generation == _loadGeneration;
  }

  Future<bool> _waitForLoadReady() async {
    return await widget.initialLoadReady?.call() ?? true;
  }

  // 加载本地存在的文件
  Future<void> _loadLocalFiles() async {
    final generation = ++_loadGeneration;
    _audioVariantsReady = false;

    try {
      if (!await _waitForLoadReady() || !_isCurrentLoad(generation)) return;
      if (widget.fileTree == null) {
        setState(() {
          _isLoading = false;
          _errorMessage = S.of(context).noFileTreeInfo;
        });
        return;
      }

      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });

      final workDir = widget.localWorkDirPath != null
          ? Directory(widget.localWorkDirPath!)
          : Directory(
              p.join(
                DownloadFolder.audio
                    .inRoot(await DownloadPathService.getDownloadDirectory())
                    .path,
                widget.work.id.toString(),
              ),
            );
      if (!_isCurrentLoad(generation)) return;

      final workDirectoryExists = await workDir.exists();
      if (!_isCurrentLoad(generation)) return;
      if (!await _waitForLoadReady() || !_isCurrentLoad(generation)) return;
      if (!workDirectoryExists) {
        setState(() {
          _isLoading = false;
          _errorMessage = S.of(context).workFolderNotExist;
        });
        return;
      }

      if (!await _waitForLoadReady() || !_isCurrentLoad(generation)) return;
      final scanResult = await const OfflineLocalFileScanner().scan(
        fileTree: widget.fileTree!,
        workDirPath: workDir.path,
      );
      if (!_isCurrentLoad(generation)) return;
      if (!await _waitForLoadReady() || !_isCurrentLoad(generation)) return;

      _workDirPath = workDir.path;
      _localFiles = scanResult.files;
      _audioVariants = _audioVariantClassifier.scan(
        _localFiles,
        workTitle: widget.work.title,
      );

      // 检查字幕库中的匹配项
      if (!await _checkLibrarySubtitles(generation)) return;
      if (!await _waitForLoadReady() || !_isCurrentLoad(generation)) return;

      // 更新全局文件列表供字幕自动加载使用
      _fileListController.updateFiles(
        List<dynamic>.from(_localFiles),
        workId: widget.work.id,
        subtitleWorkDirPath: workDir.path,
      );

      await ref.read(audioFormatPreferenceProvider.notifier).getPreference();
      if (!await _waitForLoadReady() || !_isCurrentLoad(generation)) return;

      // 与原有流程保持一致，在字幕匹配准备完成后再自动展开目录。
      _audioVariantsReady = true;
      _applyPreferredExpandedFolders(ref.read(audioFormatPreferenceProvider));

      setState(() {
        _isLoading = false;
      });
    } catch (e) {
      if (!_isCurrentLoad(generation)) return;
      if (!await _waitForLoadReady() || !_isCurrentLoad(generation)) return;
      setState(() {
        _isLoading = false;
        _errorMessage = S.of(context).loadFilesFailed(e.toString());
      });
    }
  }

  // 检查字幕库中哪些音频文件有匹配的字幕
  Future<bool> _checkLibrarySubtitles(int generation) {
    _subtitleScanRequested = true;
    final running = _subtitleScanTask;
    if (running != null) {
      return running.then(
        (scanSucceeded) => scanSucceeded && _isCurrentLoad(generation),
      );
    }
    final task = _drainLibrarySubtitleScans();
    _subtitleScanTask = task;
    return task.then(
      (scanSucceeded) => scanSucceeded && _isCurrentLoad(generation),
    );
  }

  Future<bool> _drainLibrarySubtitleScans() async {
    var scanLoadGeneration = _loadGeneration;
    var workId = widget.work.id;
    try {
      while (mounted && _subtitleScanRequested) {
        _subtitleScanRequested = false;
        scanLoadGeneration = _loadGeneration;
        workId = widget.work.id;
        final fileTree = List<dynamic>.of(_localFiles);
        bool requestIsCurrent() => !_subtitleScanRequested;
        if (!await _waitForLoadReady()) {
          if (!requestIsCurrent()) continue;
          return false;
        }
        if (!_isCurrentLoad(scanLoadGeneration) || workId != widget.work.id) {
          if (!requestIsCurrent()) continue;
          return false;
        }
        if (!requestIsCurrent()) continue;

        final Set<String> matches;
        try {
          matches = await _subtitleMatchLoader.loadMatches(
            workId: workId,
            fileTree: fileTree,
          );
        } catch (e) {
          _log.captureOutput('[OfflineFileExplorer] 检查字幕库失败: $e');
          if (!requestIsCurrent()) continue;
          return true;
        }
        if (!_isCurrentLoad(scanLoadGeneration) || workId != widget.work.id) {
          if (!requestIsCurrent()) continue;
          return false;
        }
        if (!requestIsCurrent()) continue;
        if (!await _waitForLoadReady()) {
          if (!requestIsCurrent()) continue;
          return false;
        }
        if (!_isCurrentLoad(scanLoadGeneration) || workId != widget.work.id) {
          if (!requestIsCurrent()) continue;
          return false;
        }
        if (!requestIsCurrent()) continue;

        if (!setEquals(_audioWithLibrarySubtitles, matches)) {
          setState(() {
            _audioWithLibrarySubtitles
              ..clear()
              ..addAll(matches);
          });
        }

        _log.captureOutput(
          '[OfflineFileExplorer] 字幕库匹配: ${_audioWithLibrarySubtitles.length} 个音频文件有字幕',
        );
      }
      return true;
    } catch (e) {
      _log.captureOutput('[OfflineFileExplorer] 检查字幕库失败: $e');
      return _isCurrentLoad(scanLoadGeneration) && workId == widget.work.id;
    } finally {
      _subtitleScanTask = null;
      if (mounted && _subtitleScanRequested) {
        unawaited(_checkLibrarySubtitles(_loadGeneration));
      }
    }
  }

  Future<void> _syncPreferredExpandedFolders(
    AudioFormatPreference preference,
  ) async {
    if (!_audioVariantsReady) return;
    final generation = _loadGeneration;
    final preferenceGeneration = ++_preferenceUpdateGeneration;
    if (!await _waitForLoadReady() ||
        !_isCurrentLoad(generation) ||
        !_audioVariantsReady ||
        preferenceGeneration != _preferenceUpdateGeneration) {
      return;
    }
    setState(() => _applyPreferredExpandedFolders(preference));
  }

  void _applyPreferredExpandedFolders(AudioFormatPreference preference) {
    final preferredPaths = _audioVariantClassifier.preferredExpandedPaths(
      _audioVariants,
      preference: preference,
    );
    _expandedFolders
      ..clear()
      ..addAll(
        preferredPaths.where((path) => _manualFolderOverrides[path] != false),
      )
      ..addAll(
        _manualFolderOverrides.entries
            .where((entry) => entry.value)
            .map((entry) => entry.key),
      );
  }

  // 切换文件夹展开/折叠状态
  void _toggleFolder(String path) {
    setState(() {
      if (_expandedFolders.contains(path)) {
        _expandedFolders.remove(path);
        _manualFolderOverrides[path] = false;
      } else {
        _expandedFolders.add(path);
        _manualFolderOverrides[path] = true;
      }
    });
  }

  // 播放音频文件（从本地）
  Future<void> _playAudioFile(
    dynamic audioFile,
    String parentPath, {
    AudioTapPlaylistMode? modeOverride,
    List<dynamic>? audioFiles,
  }) async {
    if (!mounted) return;
    final work = widget.work;
    final useTranslations = widget.translate;
    final translatedTitles = useTranslations
        ? Map<String, String>.unmodifiable(_translationController.translations)
        : null;
    final translatedAlbumTitle = useTranslations
        ? widget.translatedWorkTitle?.call()
        : null;
    final l10n = S.of(context);
    final title = FileTreeUtils.titleOf(audioFile, defaultValue: l10n.unknown);
    try {
      _log.captureOutput(
        '[OfflineFileExplorer] 点击播放: workId=${work.id}, '
        'title="$title", parentPath="$parentPath", '
        'localRelativePath=${FileTreeUtils.property(audioFile, 'localRelativePath')}, '
        'relativePath=${FileTreeUtils.property(audioFile, 'relativePath')}, '
        'localPath=${FileTreeUtils.property(audioFile, 'localPath')}, '
        'hash=${FileTreeUtils.property(audioFile, 'hash')}',
      );

      final targetResult = await _audioUrlResolver.resolveOfflinePlaybackTarget(
        file: audioFile,
        workId: work.id,
        parentPath: parentPath,
        unknownTitle: l10n.unknown,
        workDirPath: _workDirPath,
        coverRelativePath: widget.localCoverRelativePath,
      );

      if (!mounted) return;

      switch (targetResult.status) {
        case OfflineAudioPlaybackTargetStatus.missingId:
          _log.captureOutput(
            '[OfflineFileExplorer] 播放失败: 缺少文件标识 title="$title"',
          );
          SnackBarUtil.showError(context, l10n.cannotPlayAudioMissingId);
          return;
        case OfflineAudioPlaybackTargetStatus.missingFile:
          _log.captureOutput(
            '[OfflineFileExplorer] 播放失败: 本地文件不存在 title="$title"',
          );
          SnackBarUtil.showError(context, l10n.audioFileNotExist);
          return;
        case OfflineAudioPlaybackTargetStatus.ready:
          break;
      }

      final target = targetResult.requireTarget;
      _log.captureOutput(
        '[OfflineFileExplorer] 播放目标: title="$title", '
        'workDir=${target.workDir}, localPath=${target.localPath}',
      );
      final playlistMode =
          modeOverride ??
          await ref.read(audioTapPlaylistModeProvider.notifier).getMode();
      if (!mounted) return;
      final plan = await _audioPlaybackPlanBuilder.build(
        fileTree: _localFiles,
        parentPath: parentPath,
        selectedFile: audioFile,
        resolveUrl: (file) => _audioUrlResolver.resolveOffline(
          file: file,
          workDir: target.workDir,
          parentPath: parentPath,
        ),
        work: work,
        unknownTitle: l10n.unknown,
        artworkUrl: target.artworkUrl,
        subtitleWorkDirPath: target.workDir,
        playlistMode: playlistMode,
        audioFiles: audioFiles,
        translatedTitles: translatedTitles,
        translatedAlbumTitle: translatedAlbumTitle,
      );

      if (!mounted) return;

      switch (plan.status) {
        case AudioPlaybackPlanStatus.selectedFileMissing:
          _log.captureOutput(
            '[OfflineFileExplorer] 播放失败: 队列中找不到选中文件 title="${plan.selectedTitle}"',
          );
          SnackBarUtil.showError(
            context,
            l10n.cannotFindAudioFile(plan.selectedTitle),
          );
          return;
        case AudioPlaybackPlanStatus.emptyQueue:
          _log.captureOutput(
            '[OfflineFileExplorer] 播放失败: 可播放队列为空 title="${plan.selectedTitle}"',
          );
          SnackBarUtil.showError(context, l10n.noPlayableAudioFiles);
          return;
        case AudioPlaybackPlanStatus.ready:
          final queue = plan.queue!;
          _log.captureOutput(
            '[OfflineFileExplorer] 开始播放队列: count=${queue.tracks.length}, '
            'startIndex=${queue.startIndex}, '
            'startTitle="${queue.tracks[queue.startIndex].title}"',
          );
          await ref
              .read(audioPlayerControllerProvider.notifier)
              .playTracks(
                queue.tracks,
                startIndex: queue.startIndex,
                work: work,
                playlistMode: playlistMode,
              );
          if (mounted && playlistMode != AudioTapPlaylistMode.replaceQueue) {
            SnackBarUtil.showSuccess(
              context,
              playlistMode.localizedName(context),
            );
          }
      }
    } catch (e, st) {
      _log.captureOutput('[OfflineFileExplorer] 播放异常: title="$title", $e');
      _log.captureOutput(st.toString());
      if (!mounted) return;
      SnackBarUtil.showError(context, l10n.playbackFailed(e.toString()));
    }
  }

  Future<void> _generateSubtitles(List<PlayerAudioVariant> variants) async {
    if (!mounted) return;
    try {
      final started = await ref
          .read(audioSubtitleActionsProvider)
          .startWork(
            work: widget.work,
            fileTree: _localFiles,
            variants: variants,
            workDirPath: _workDirPath,
            beforeGenerate: () =>
                confirmLyricTranslationIfNeeded(context, forGeneration: true),
          );
      if (!mounted || !started) return;
      await showAudioSubtitleGenerationSheet(context);
    } catch (error) {
      if (!mounted) return;
      SnackBarUtil.showError(context, error.toString());
    }
  }

  Future<void> _showAudioActionMenu(
    dynamic file,
    String title,
    String parentPath,
    List<dynamic> audioFiles,
    List<PlayerAudioVariant> variants,
  ) async {
    final selected = variants.firstWhere(
      (variant) =>
          identical(variant.source, file) && variant.parentPath == parentPath,
    );
    await showBottomSheetMenu<void>(
      context: context,
      children: [
        Builder(
          builder: (sheetContext) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                key: const ValueKey('file-action-generate-subtitles'),
                leading: const Icon(Icons.subtitles_outlined),
                title: Text(S.of(context).subtitleGenerate),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _generateSubtitles([selected]);
                },
              ),
              ListTile(
                key: const ValueKey('file-action-generate-all-subtitles'),
                leading: const Icon(Icons.playlist_add_check),
                title: Text(S.of(context).subtitleGenerateAll),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _generateSubtitles(variants);
                },
              ),
              ListTile(
                key: const ValueKey('file-action-copy-name'),
                leading: const Icon(Icons.copy_outlined),
                title: Text(S.of(context).copyName),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  if (!mounted) return;
                  Clipboard.setData(ClipboardData(text: title));
                  SnackBarUtil.showSuccess(
                    context,
                    S.of(context).copiedName(title),
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _showFileActionMenu(
    dynamic file,
    String title,
    String parentPath, {
    List<dynamic>? audioFiles,
  }) async {
    final isAudio = _tapResolver.resolve(file) == FileExplorerTapAction.audio;
    await showBottomSheetMenu<void>(
      context: context,
      children: [
        Builder(
          builder: (sheetContext) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isAudio) ...[
                ListTile(
                  key: const ValueKey('file-action-add-to-queue'),
                  leading: const Icon(Icons.playlist_add),
                  title: Text(
                    AudioTapPlaylistMode.addToQueue.localizedName(context),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _playAudioFile(
                      file,
                      parentPath,
                      modeOverride: AudioTapPlaylistMode.addToQueue,
                      audioFiles: audioFiles,
                    );
                  },
                ),
                ListTile(
                  key: const ValueKey('file-action-play-next'),
                  leading: const Icon(Icons.queue_play_next),
                  title: Text(
                    AudioTapPlaylistMode.playNext.localizedName(context),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _playAudioFile(
                      file,
                      parentPath,
                      modeOverride: AudioTapPlaylistMode.playNext,
                      audioFiles: audioFiles,
                    );
                  },
                ),
                ListTile(
                  key: const ValueKey('file-action-replace-queue'),
                  leading: const Icon(Icons.playlist_play),
                  title: Text(
                    AudioTapPlaylistMode.replaceQueue.localizedName(context),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _playAudioFile(
                      file,
                      parentPath,
                      modeOverride: AudioTapPlaylistMode.replaceQueue,
                      audioFiles: audioFiles,
                    );
                  },
                ),
              ],
              ListTile(
                key: const ValueKey('file-action-delete'),
                leading: const Icon(Icons.delete_outline),
                title: Text(S.of(context).delete),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _deleteFile(file, parentPath);
                },
              ),
              ListTile(
                key: const ValueKey('file-action-copy-name'),
                leading: const Icon(Icons.copy_outlined),
                title: Text(S.of(context).copyName),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  if (!mounted) return;
                  Clipboard.setData(ClipboardData(text: title));
                  SnackBarUtil.showSuccess(
                    context,
                    S.of(context).copiedName(title),
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  // 辅助方法：判断文件名是否为音频格式
  // 手动加载字幕
  Future<void> _loadLyricManually(dynamic file) async {
    final l10n = S.of(context);
    final title = FileTreeUtils.titleOf(file, defaultValue: l10n.unknown);
    final currentTrack = ref.read(currentTrackProvider).value;

    await runManualSubtitleLoadFlow(
      context,
      file: file,
      workId: widget.work.id,
      subtitleTitle: title,
      currentAudioTitle: currentTrack?.title,
      loadSubtitle: (file, {required workId}) {
        return ref
            .read(lyricControllerProvider.notifier)
            .loadLyricManually(file, workId: workId);
      },
      isMounted: () => mounted,
    );
  }

  // 预览图片文件（从本地）
  Future<void> _previewImageFile(dynamic file) async {
    final l10n = S.of(context);

    final result = await _previewResolver.buildOfflineImageGalleryTarget(
      selectedFile: file,
      imageFiles: _getImageFilesFromCurrentDirectory(),
      fileTree: _localFiles,
      workId: widget.work.id,
      unknownTitle: l10n.unknown,
      workDirPath: _workDirPath,
    );

    if (!mounted) return;

    switch (result.status) {
      case PreviewImageGalleryStatus.ready:
        final target = result.requireTarget;
        AppNavigationScope.navigatorOf(context).push(
          MaterialPageRoute(
            settings: appImmersiveRouteSettings,
            builder: (context) => WorkImageReader(
              title: widget.work.title,
              images: target.toGalleryMaps(),
              initialIndex: target.initialIndex,
              workId: widget.work.id,
            ),
          ),
        );
        return;
      case PreviewImageGalleryStatus.missingSelectedImage:
        SnackBarUtil.showError(context, l10n.cannotFindImageFile);
        return;
      case PreviewImageGalleryStatus.empty:
        SnackBarUtil.showError(context, l10n.noPreviewableImages);
        return;
      case PreviewImageGalleryStatus.missingOnlineInfo:
        return;
    }
  }

  List<dynamic> _getImageFilesFromCurrentDirectory() {
    return FileTreeUtils.imageFilesRecursive(_localFiles);
  }

  Future<void> _previewTextFile(dynamic file) async {
    await _previewDocumentFile(file, isPdf: false);
  }

  Future<void> _previewPdfFile(dynamic file) async {
    await _previewDocumentFile(file, isPdf: true);
  }

  Future<void> _previewDocumentFile(dynamic file, {required bool isPdf}) async {
    final l10n = S.of(context);
    final result = await _previewResolver.resolveOfflineDocumentTarget(
      file: file,
      fileTree: _localFiles,
      workId: widget.work.id,
      unknownTitle: l10n.unknown,
      workDirPath: _workDirPath,
    );

    if (!mounted) return;

    switch (result.status) {
      case PreviewDocumentTargetStatus.ready:
        final target = result.requireTarget;
        final autoTranslate = widget.translate;
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) {
              if (isPdf) {
                return PdfPreviewScreen(
                  pdfUrl: target.url,
                  title: target.title,
                  workId: widget.work.id,
                  hash: target.hash,
                );
              }

              return TextPreviewScreen(
                textUrl: target.url,
                title: target.title,
                workId: widget.work.id,
                hash: target.hash,
                autoTranslate: autoTranslate,
              );
            },
          ),
        );
        return;
      case PreviewDocumentTargetStatus.missingId:
        SnackBarUtil.showError(
          context,
          isPdf
              ? l10n.cannotPreviewPdfMissingId
              : l10n.cannotPreviewTextMissingId,
        );
        return;
      case PreviewDocumentTargetStatus.missingPath:
        SnackBarUtil.showError(context, l10n.cannotFindFilePath);
        return;
      case PreviewDocumentTargetStatus.missingFile:
        SnackBarUtil.showError(context, l10n.fileNotExist(result.title));
        return;
      case PreviewDocumentTargetStatus.missingOnlineInfo:
      case PreviewDocumentTargetStatus.unavailable:
        return;
    }
  }

  Future<void> _playVideo(dynamic videoFile, String parentPath) async {
    WorkVideoPlaybackSource? source;
    try {
      source = await _resolveVideoPlaybackSource(
        context,
        videoFile,
        parentPath,
      );
    } on WorkVideoPlaybackResolutionError catch (error) {
      if (mounted) SnackBarUtil.showError(context, error.message);
      return;
    }
    if (!mounted || source == null) return;
    final resolvedSource = source;
    final siblingVideos = FileTreeUtils.videoFilesInDirectory(
      _localFiles,
      parentPath,
      videoBeforeAudio: false,
    );
    await pushBottomDockRoute(
      context,
      builder: (_) => FileVideoPlaybackScreen(
        videoId: resolvedSource.videoId,
        fileIdentity: resolvedSource.fileIdentity,
        fileName: resolvedSource.fileName,
        folderPath: resolvedSource.folderPath,
        localPath: resolvedSource.localPath,
        siblingVideos: siblingVideos,
        resolveSibling: (context, video) =>
            _resolveVideoPlaybackSource(context, video.file, video.parentPath),
      ),
    );
  }

  Future<WorkVideoPlaybackSource?> _resolveVideoPlaybackSource(
    BuildContext targetContext,
    dynamic videoFile,
    String parentPath,
  ) async {
    final l10n = S.of(targetContext);
    final targetResult = await _previewResolver.resolveOfflineVideoTarget(
      file: videoFile,
      fileTree: _localFiles,
      workId: widget.work.id,
      workDirPath: _workDirPath,
    );

    if (!mounted || !targetContext.mounted) return null;

    switch (targetResult.status) {
      case PreviewVideoTargetStatus.ready:
        final target = targetResult.requireTarget;
        final title = FileTreeUtils.titleOf(
          videoFile,
          defaultValue: l10n.unknown,
        );
        final downloadTask = ref
            .read(downloadServiceProvider)
            .taskById(
              DownloadTask.createId(
                workId: widget.work.id,
                hash: FileTreeUtils.property(videoFile, 'hash')?.toString(),
                fileName: FileTreeUtils.localRelativePathOf(
                  videoFile,
                  parentPath,
                ),
              ),
            );
        final sourceIdentity = workVideoSourceIdentity(
          workId: widget.work.id,
          localPath: target.localPath,
          downloadUrl: downloadTask?.status == DownloadStatus.completed
              ? downloadTask?.downloadUrl
              : null,
        );
        final fileIdentity = FileTreeUtils.itemPath(parentPath, videoFile);
        return WorkVideoPlaybackSource(
          videoId: workVideoPlaybackId(
            sourceIdentity: sourceIdentity,
            workId: widget.work.id,
            fileIdentity: fileIdentity,
          ),
          fileIdentity: fileIdentity,
          fileName: title,
          folderPath: parentPath,
          localPath: target.localPath,
        );
      case PreviewVideoTargetStatus.missingId:
        throw WorkVideoPlaybackResolutionError(l10n.cannotPlayVideoMissingId);
      case PreviewVideoTargetStatus.missingPath:
        throw WorkVideoPlaybackResolutionError(l10n.cannotFindFilePath);
      case PreviewVideoTargetStatus.missingFile:
        throw WorkVideoPlaybackResolutionError(l10n.videoFileNotExist);
      case PreviewVideoTargetStatus.missingParams:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return _buildFileList();
  }

  Widget _buildFileList() {
    final tree = FileExplorerTreePanel(
      isLoading: _isLoading,
      errorMessage: _errorMessage,
      empty: _localFiles.isEmpty,
      emptyMessage: S.of(context).noDownloadedFiles,
      onRetry: _loadLocalFiles,
      title: S.of(context).offlineFiles,
      items: _localFiles,
      expandedFolders: _expandedFolders,
      onToggleFolder: _toggleFolder,
      onFileTap: _handleFileTap,
      onFileLongPress: (file, title, path) =>
          _showFileActionMenu(file, title, path),
      displayNameFor: _getDisplayName,
      metadataBuilder: _buildFileMetadata,
      audioMetadataBuilder: _buildFileMetadata,
      audioDurationBuilder: _buildAudioDuration,
      videoBeforeAudio: false,
      trailingBuilder: _buildFileActions,
      audioWithLibrarySubtitles: _audioWithLibrarySubtitles,
      showHeader: false,
    );
    if (_isLoading || _errorMessage != null) {
      return SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: tree,
      );
    }
    return WorkResourceTabs(
      workId: widget.work.id,
      videoBeforeAudio: false,
      fileTree: _localFiles,
      audioVariants: _audioVariants,
      resourceSliver: tree,
      resourceTitle: S.of(context).workResources,
      onPlayAudio: (file, path, files) =>
          _playAudioFile(file, path, audioFiles: files),
      onFileTap: _handleFileTap,
      displayNameFor: _getDisplayName,
      metadataBuilder: _buildFileMetadata,
      audioMetadataBuilder: _buildFileMetadata,
      audioDurationBuilder: _buildAudioDuration,
      audioTrailingBuilder: _buildFileActions,
      onAudioLongPress: _showAudioActionMenu,
      onPlayVideo: (file, path) => unawaited(_playVideo(file, path)),
      expandedFolders: _expandedFolders,
      onVisibleNamesChanged: _onVisibleNamesChanged,
      audioWithLibrarySubtitles: _audioWithLibrarySubtitles,
      session: _session,
      onImageTap: _previewImageFile,
      resolveImage: (file) async {
        final items = await _previewResolver.buildOfflineImageItems(
          imageFiles: [file],
          fileTree: _localFiles,
          workId: widget.work.id,
          unknownTitle: S.of(context).unknown,
          workDirPath: _workDirPath,
        );
        return items.firstOrNull;
      },
    );
  }

  Widget? _buildFileMetadata(BuildContext context, FileTreeEntry entry) {
    if (entry.isFolder) return null;

    return FutureBuilder<int?>(
      future: _fileSizeResolver.resolveOffline(
        item: entry.item,
        workId: widget.work.id,
        parentPath: entry.parentPath,
        workDirPath: _workDirPath,
      ),
      builder: (context, snapshot) {
        final fileSize = snapshot.hasData
            ? FileSizeResolver.formatBytes(snapshot.data)
            : '';
        if (fileSize.isEmpty) return const SizedBox.shrink();
        return Text(
          fileSize,
          style: TextStyle(fontSize: 11, color: Colors.grey[600]),
        );
      },
    );
  }

  Widget? _buildAudioDuration(BuildContext context, FileTreeEntry entry) {
    final duration = FileTreeUtils.property(entry.item, 'duration');
    final durationText = formatDurationSeconds(duration, padHours: false);
    if (durationText.isEmpty) return null;
    return Text(
      durationText,
      style: TextStyle(fontSize: 11, color: Colors.grey[600]),
    );
  }

  Widget? _buildFileActions(BuildContext context, FileTreeEntry entry) {
    return FileTreeActions(
      entry: entry,
      showPreviewActions: false,
      showDeleteAction: true,
      onLoadSubtitle: (item, _) => _loadLyricManually(item),
      onDelete: (item, parentPath) => _deleteFile(item, parentPath),
    );
  }

  void _onVisibleNamesChanged(List<String> names) {
    _visibleNames = names;
    if (widget.translate) unawaited(_translateVisibleNames());
  }

  Future<void> _translateVisibleNames() async {
    if (!widget.translate ||
        _isLoading ||
        _errorMessage != null ||
        _translationController.isBulkTranslating) {
      return;
    }
    final names = _visibleNames
        .where((name) => !_translationController.translations.containsKey(name))
        .toList(growable: false);
    if (names.isEmpty) return;

    final generation = _translationController.beginBulkTranslation('');
    try {
      final result =
          await FileNameTranslationService(
            translate: TranslationService().translate,
            convertLocally: TranslationService().convertChineseLocally,
          ).translateNames(
            names: names,
            sourceLang: TranslationService.sourceLanguageForWork(
              widget.work.lang,
            ),
          );
      if (!mounted ||
          !_translationController.completeBulkTranslation(
            generation,
            result.translations,
          )) {
        return;
      }
      setState(() {});
      if (widget.translate) unawaited(_translateVisibleNames());
    } catch (e) {
      if (!mounted || !_translationController.failBulkTranslation(generation)) {
        return;
      }
      _log.captureOutput('[OfflineFileExplorer] 名称翻译失败: $e');
    }
  }

  String _getDisplayName(String originalName) {
    return _translationController.displayName(
      originalName,
      showTranslation: widget.translate,
    );
  }

  // 处理文件点击
  void _handleFileTap(dynamic file, String title, String parentPath) {
    final action = _tapResolver.resolve(file);
    _log.captureOutput(
      '[OfflineFileExplorer] 文件点击: workId=${widget.work.id}, '
      'title="$title", parentPath="$parentPath", action=$action, '
      'type=${FileTreeUtils.property(file, 'type')}, '
      'hash=${FileTreeUtils.property(file, 'hash')}',
    );

    switch (action) {
      case FileExplorerTapAction.audio:
        _playAudioFile(file, parentPath);
        return;
      case FileExplorerTapAction.video:
        unawaited(_playVideo(file, parentPath));
        return;
      case FileExplorerTapAction.image:
        _previewImageFile(file);
        return;
      case FileExplorerTapAction.pdf:
        _previewPdfFile(file);
        return;
      case FileExplorerTapAction.text:
        _previewTextFile(file);
        return;
      case FileExplorerTapAction.unsupported:
        SnackBarUtil.showInfo(
          context,
          S.of(context).unsupportedFileType(title),
        );
    }
  }

  // 删除单个文件
  Future<void> _deleteFile(dynamic file, String parentPath) async {
    final l10n = S.of(context);
    final request = _deleteRequestBuilder.build(
      file: file,
      parentPath: parentPath,
      unknownTitle: l10n.unknown,
    );

    final confirmed = await showFileDeleteConfirmationDialog(
      context,
      relativePath: request.relativePath,
    );

    if (!confirmed || !mounted) return;

    try {
      // 显示加载指示器
      if (mounted) {
        showDialog(
          context: context,
          useRootNavigator: false,
          barrierDismissible: false,
          builder: (context) => const Center(
            key: ValueKey('offline-file-delete-progress'),
            child: CircularProgressIndicator(),
          ),
        );
      }

      // 删除文件
      await DownloadService.instance.deleteFile(
        widget.work.id,
        request.relativePath,
        workDirPath: _workDirPath,
      );

      // 关闭加载指示器
      if (mounted) {
        Navigator.of(context).pop();
      }

      // 重新加载文件列表
      await _loadLocalFiles();

      // 显示成功消息
      if (mounted) {
        SnackBarUtil.showSuccess(context, l10n.deletedItem(request.title));
      }
    } catch (e) {
      // 关闭加载指示器
      if (mounted) {
        Navigator.of(context).pop();
      }

      // 显示错误消息
      if (mounted) {
        SnackBarUtil.showError(
          context,
          l10n.deleteFailedWithError(e.toString()),
        );
      }
    }
  }
}
