import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:url_launcher/url_launcher.dart';
import '../utils/snackbar_util.dart';
import '../../l10n/app_localizations.dart';

import '../models/work.dart';
import '../providers/auth_provider.dart';
import '../providers/settings_provider.dart';
import '../widgets/scrollable_appbar.dart';
import '../services/work_track_file_builder.dart';
import '../services/storage_service.dart';
import '../services/cache_service.dart';
import '../services/remote_asset_cache.dart';
import '../utils/system_ui_style.dart';
import '../utils/audio_source_headers.dart';
import '../utils/server_utils.dart';
import '../widgets/add_to_playlist_dialog.dart';
import '../widgets/file_explorer_widget.dart';
import '../widgets/file_selection_dialog.dart';
import '../widgets/work_resource_tabs.dart';
import '../widgets/app_bottom_dock_transition.dart';
import '../widgets/app_navigation_scope.dart';
import '../widgets/global_audio_player_wrapper.dart';
import '../widgets/responsive_dialog.dart';
import '../widgets/work_bookmark_manager.dart';
import '../widgets/rating_detail_popup.dart';
import '../services/translation_service.dart';
import '../widgets/download_fab.dart';
import '../providers/work_detail_display_provider.dart';
import '../widgets/work_detail/tag_vote_dialog.dart';
import '../widgets/work_detail/add_tag_dialog.dart';
import '../widgets/work_detail/recommendation_section.dart';
import '../widgets/work_detail/work_title_header.dart';
import '../widgets/work_detail/work_metadata_sections.dart';
import '../widgets/work_detail/work_stats_section.dart';
import '../widgets/work_detail/work_extra_sections.dart';
import '../widgets/work_detail/work_cover_frame.dart';
import '../widgets/work_detail/work_detail_responsive_layout.dart';
import '../widgets/work_detail/work_detail_error_banner.dart';
import '../widgets/work_detail/work_local_favorite_button.dart';
import '../widgets/work_detail/work_source_menu.dart';
import '../widgets/work_detail/work_progress_action_button.dart';
import '../providers/automatic_work_marking_provider.dart';
import '../widgets/work_detail_route_readiness.dart';

import '../widgets/cover_preview_dialog.dart';

final workDetailCoverCacheProvider = Provider(
  (ref) => CacheService.imageCacheManager,
);

class WorkDetailScreen extends ConsumerStatefulWidget {
  final Work work;
  final Work? alternateWork;
  final ImageProvider<Object>? initialCoverImageProvider;

  const WorkDetailScreen({
    super.key,
    required this.work,
    this.alternateWork,
    this.initialCoverImageProvider,
  });

  @override
  ConsumerState<WorkDetailScreen> createState() => _WorkDetailScreenState();
}

class _WorkDetailScreenState extends ConsumerState<WorkDetailScreen> {
  final Object _coverHeroTag = Object();
  Work? _detailedWork;
  final _metadataChanges = ValueNotifier(0);
  final _translationSourceLanguage = ValueNotifier<String?>(null);
  final _deferredContentReady = ValueNotifier(false);
  final _routeReadiness = WorkDetailRouteReadiness();
  Future<void>? _initialDetailLoad;
  bool _deferredContentScheduled = false;
  bool _translationChoiceMade = false;
  int _metadataLoadGeneration = 0;
  Work get _currentWork => _detailedWork ?? widget.work;
  String? _errorMessage;
  final _hdImageProvider = ValueNotifier<ImageProvider?>(null);
  String? _currentProgress; // 当前收藏状态
  int? _currentRating; // 当前评分
  bool _isUpdatingProgress = false; // 是否正在更新状态
  bool _isOpeningFileSelection = false; // iOS上防止快速重复点击造成对话框立即关闭
  bool _isOpeningProgressDialog = false; // 防止标记状态对话框重复快速打开
  final FileExplorerController _fileExplorerController =
      FileExplorerController();
  final WorkResourceSession _resourceSession = WorkResourceSession();
  RemoteAssetLease? _hdPreloadLease;
  Animation<double>? _routeAnimation;
  ImageStream? _hdDecodeStream;
  ImageStreamListener? _hdDecodeListener;
  ImageProvider? _hdDecodingProvider;
  Completer<bool>? _hdDecodeCompletion;
  int _hdGeneration = 0;
  bool _hdScheduled = false;
  bool _hdAttempted = false;
  final _showDetailCover = ValueNotifier(false);
  Size? _hdPixelSize;

  Size get _coverPixelSize {
    final media = MediaQuery.of(context);
    final landscape = media.orientation == Orientation.landscape;
    return Size(
      ((media.size.width * (landscape ? 0.4 : 1) - 32) * media.devicePixelRatio)
          .ceilToDouble()
          .clamp(1, double.infinity),
      ((media.size.height - 16) * media.devicePixelRatio).ceilToDouble().clamp(
        1,
        double.infinity,
      ),
    );
  }

  ImageProvider _sizedCover(ImageProvider provider) {
    final size = _coverPixelSize;
    return ResizeImage(
      provider,
      width: size.width.toInt(),
      height: size.height.toInt(),
      policy: ResizeImagePolicy.fit,
    );
  }

  // 翻译相关状态
  String? _translatedTitle; // 翻译后的标题
  bool _showTranslation = false; // 是否显示翻译
  bool _isTranslating = false; // 是否正在翻译

  @override
  void initState() {
    super.initState();
    ref.read(kikoeruApiServiceProvider).registerJapaneseAsmrWork(widget.work);
    _translationSourceLanguage.value = TranslationService.sourceLanguageForWork(
      widget.work.lang,
    );
    // 初始化收藏状态（从传入的work中获取）
    _currentProgress = widget.work.progress;
    _currentRating = widget.work.userRating;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = _coverPixelSize;
    if (_hdPixelSize != null && _hdPixelSize != size) {
      _cancelHDImage();
      _hdImageProvider.value = null;
    }
    _hdPixelSize = size;
    final navigator = Navigator.maybeOf(context);
    final navigation = AppNavigationScope.maybeOf(context);
    final route = ModalRoute.of(context);
    if (route != null) {
      navigation?.registerWorkDetailRoute(route, widget.work.id);
    }
    _routeReadiness.bind(
      route: route,
      navigator: navigator,
      navigationMotion:
          identical(navigator, navigation?.tabNavigator(appAudioTabIndex))
          ? AppNavigationScope.navigationMotionOf(context)
          : null,
    );
    final animation = ModalRoute.of(context)?.animation;
    if (_routeAnimation != animation) {
      _routeAnimation?.removeStatusListener(_onRouteStatus);
      _routeAnimation?.removeListener(_onRouteFrame);
      _routeAnimation = animation;
      animation?.addStatusListener(_onRouteStatus);
      animation?.addListener(_onRouteFrame);
    }
    _initialDetailLoad ??= _loadWorkDetail();
    _scheduleDeferredContent();
    _scheduleHDImage();
  }

  void _onRouteFrame() {
    if (_routeAnimation!.value < 1 &&
        (_hdPreloadLease != null || _hdDecodeStream != null)) {
      _cancelHDImage();
    }
  }

  void _onRouteStatus(AnimationStatus status) {
    if (status == AnimationStatus.reverse ||
        status == AnimationStatus.dismissed) {
      _cancelHDImage();
    } else if (status == AnimationStatus.completed) {
      _scheduleHDImage();
    }
  }

  void _scheduleDeferredContent() {
    if (_deferredContentScheduled || _deferredContentReady.value) return;
    _deferredContentScheduled = true;
    unawaited(_showDeferredContentWhenIdle());
  }

  Future<void> _showDeferredContentWhenIdle() async {
    final autoTranslateFuture = ref
        .read(autoTranslateWorkDetailsProvider.notifier)
        .resolvedEnabled();
    final ready = await _routeReadiness.waitForIdle();
    if (!mounted || !ready) return;
    _deferredContentReady.value = true;
    _scheduleHDImage();

    final autoTranslate = await autoTranslateFuture;
    if (!mounted) return;
    if (!_routeReadiness.isIdle) {
      final idle = await _routeReadiness.waitForIdle();
      if (!mounted || !idle) return;
    }
    if (autoTranslate && !_translationChoiceMade) {
      if (TranslationService.sourceLanguageForWork(_currentWork.lang) == null) {
        await _initialDetailLoad;
        if (!mounted || _translationChoiceMade) return;
      }
      if (!_routeReadiness.isIdle) {
        final idle = await _routeReadiness.waitForIdle();
        if (!mounted || !idle || _translationChoiceMade) return;
      }
      _setTranslationEnabled(true);
    }
  }

  Future<bool> _waitForWorkTranslationReady() async {
    if (TranslationService.sourceLanguageForWork(_currentWork.lang) == null) {
      await _initialDetailLoad;
      if (!mounted) return false;
    }
    if (!mounted) return false;
    return _routeReadiness.waitForIdle();
  }

  void _scheduleHDImage() {
    if (!_deferredContentReady.value ||
        _hdAttempted ||
        _hdScheduled ||
        _hdImageProvider.value != null) {
      return;
    }
    _hdScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _hdScheduled = false;
      if (!mounted || !_deferredContentReady.value) return;
      unawaited(_preloadHDImageWhenIdle());
    });
  }

  Future<void> _preloadHDImageWhenIdle() async {
    await Future<void>.delayed(Duration.zero);
    if (!_routeReadiness.isIdle && !await _routeReadiness.waitForIdle()) {
      return;
    }
    if (!mounted ||
        !_deferredContentReady.value ||
        _hdAttempted ||
        _hdImageProvider.value != null) {
      return;
    }
    _hdAttempted = true;
    await _preloadHDImage();
  }

  void _cancelDecode() {
    final stream = _hdDecodeStream;
    final listener = _hdDecodeListener;
    if (stream != null && listener != null) stream.removeListener(listener);
    final completion = _hdDecodeCompletion;
    if (completion != null && !completion.isCompleted) {
      completion.complete(false);
    }
    final provider = _hdDecodingProvider;
    if (provider != null) unawaited(provider.evict());
    _hdDecodeStream = null;
    _hdDecodeListener = null;
    _hdDecodeCompletion = null;
    _hdDecodingProvider = null;
  }

  void _cancelHDImage() {
    _hdGeneration++;
    _hdAttempted = false;
    _cancelDecode();
    final lease = _hdPreloadLease;
    _hdPreloadLease = null;
    if (lease != null) unawaited(lease.release());
  }

  Future<bool> _decodeHDImage(ImageProvider provider) {
    final completion = Completer<bool>();
    final stream = provider.resolve(createLocalImageConfiguration(context));
    late final ImageStreamListener listener;
    void detach() {
      stream.removeListener(listener);
      if (identical(_hdDecodeStream, stream)) {
        _hdDecodeStream = null;
        _hdDecodeListener = null;
        _hdDecodeCompletion = null;
        _hdDecodingProvider = null;
      }
    }

    listener = ImageStreamListener(
      (image, _) {
        image.dispose();
        detach();
        if (!completion.isCompleted) completion.complete(true);
      },
      onError: (Object error, StackTrace? stack) {
        detach();
        if (!completion.isCompleted) completion.completeError(error, stack);
      },
    );
    _hdDecodeStream = stream;
    _hdDecodeListener = listener;
    _hdDecodeCompletion = completion;
    _hdDecodingProvider = provider;
    stream.addListener(listener);
    return completion.future;
  }

  @override
  void dispose() {
    _metadataChanges.dispose();
    _translationSourceLanguage.dispose();
    _deferredContentReady.dispose();
    _showDetailCover.dispose();
    _hdImageProvider.dispose();
    _routeReadiness.dispose();
    _routeAnimation?.removeStatusListener(_onRouteStatus);
    _routeAnimation?.removeListener(_onRouteFrame);
    _cancelHDImage();
    super.dispose();
  }

  // 预加载高清图片，完全加载后再切换；取消或未完成时返回 false。
  Future<bool> _preloadHDImage({
    bool forceRevalidate = false,
    bool speculative = true,
    bool reportFailure = false,
  }) async {
    final generation = ++_hdGeneration;
    _cancelDecode();
    bool active() => mounted && generation == _hdGeneration;
    final authState = ref.read(authProvider);
    final host = authState.host ?? '';
    final token = authState.token ?? '';

    if (host.isEmpty) return true;

    final imageUrl = widget.work.getCoverImageUrl(host, token: token);
    final previousLease = _hdPreloadLease;
    if (forceRevalidate && previousLease != null) {
      _hdPreloadLease = null;
      await previousLease.release();
    }
    if (!active()) return false;
    final lease = ref
        .read(workDetailCoverCacheProvider)
        .acquireFile(
          imageUrl,
          key: 'work_cover_${widget.work.id}',
          headers: sourceAwareMediaHeaders(
            widget.work.id,
            accountHeaders: StorageService.serverCookieHeaders,
          ),
          speculative: speculative,
          forceRevalidate: forceRevalidate,
        );
    _hdPreloadLease = lease;
    if (!forceRevalidate && previousLease != null) {
      await previousLease.release();
    }

    try {
      final file = await lease.file;
      if (!await _routeReadiness.waitForIdle() || !active()) return false;
      final imageProvider = _sizedCover(FileImage(File(file.path)));
      if (forceRevalidate) await imageProvider.evict();
      if (!await _routeReadiness.waitForIdle() || !active()) return false;
      final decoded = await _decodeHDImage(imageProvider);
      if (!decoded || !await _routeReadiness.waitForIdle() || !active()) {
        return false;
      }
      _hdImageProvider.value = imageProvider;
      return true;
    } catch (e) {
      // 预加载失败，保持使用缓存图片
      if (await _routeReadiness.waitForIdle() && active()) {
        _showDetailCoverFallback();
        debugPrint('HD image preload failed: $e');
        if (reportFailure) rethrow;
      }
      return false;
    } finally {
      if (identical(_hdPreloadLease, lease)) _hdPreloadLease = null;
      await lease.release();
    }
  }

  void _showDetailCoverFallback() {
    if (!_showDetailCover.value) {
      _showDetailCover.value = true;
    }
  }

  void _toggleTranslation() {
    _translationChoiceMade = true;
    _setTranslationEnabled(!_showTranslation);
  }

  void _setTranslationEnabled(bool enabled) {
    if (_showTranslation == enabled) return;
    final translateTitle =
        enabled && _translatedTitle == null && !_isTranslating;
    setState(() {
      _showTranslation = enabled;
      if (translateTitle) _isTranslating = true;
    });
    if (translateTitle) unawaited(_translateTitle());
  }

  Future<void> _translateTitle() async {
    try {
      final ready = await _waitForWorkTranslationReady();
      if (!mounted || !ready || !_showTranslation) {
        if (mounted) setState(() => _isTranslating = false);
        return;
      }
      final work = _currentWork;
      final title = work.title;
      final sourceLang = TranslationService.sourceLanguageForText(
        title,
        sourceLang: TranslationService.sourceLanguageForWork(work.lang),
      );
      final translationService = TranslationService();
      final translated = await translationService.translate(
        title,
        sourceLang: sourceLang,
      );

      if (mounted) {
        if (!_showTranslation) {
          setState(() => _isTranslating = false);
          return;
        }
        final currentWork = _currentWork;
        final currentSourceLang = TranslationService.sourceLanguageForText(
          currentWork.title,
          sourceLang: TranslationService.sourceLanguageForWork(
            currentWork.lang,
          ),
        );
        if (sourceLang != currentSourceLang || title != currentWork.title) {
          setState(() {
            _translatedTitle = null;
            _isTranslating = _showTranslation;
          });
          if (_showTranslation) unawaited(_translateTitle());
        } else {
          setState(() {
            _translatedTitle = translated;
            _isTranslating = false;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isTranslating = false;
        });

        SnackBarUtil.showError(
          context,
          S.of(context).translationFailed(e.toString()),
          duration: const Duration(seconds: 2),
        );
      }
    }
  }

  Future<void> _syncAutomaticTranslationForWork(Work work) async {
    final autoTranslate = await ref
        .read(autoTranslateWorkDetailsProvider.notifier)
        .resolvedEnabled();
    if (!mounted ||
        _translationChoiceMade ||
        !autoTranslate ||
        TranslationService.sourceLanguageForWork(work.lang) !=
            TranslationService.sourceLanguageForWork(_currentWork.lang)) {
      return;
    }
    if (!_routeReadiness.isIdle) {
      final idle = await _routeReadiness.waitForIdle();
      if (!mounted ||
          !idle ||
          _translationChoiceMade ||
          !autoTranslate ||
          TranslationService.sourceLanguageForWork(work.lang) !=
              TranslationService.sourceLanguageForWork(_currentWork.lang)) {
        return;
      }
    }
    if (!_showTranslation) {
      _setTranslationEnabled(true);
    } else if (!_isTranslating) {
      setState(() => _isTranslating = true);
      unawaited(_translateTitle());
    }
  }

  void _onWorkLanguageChanged(Work work) {
    if (_translationChoiceMade) {
      if (!_showTranslation || _isTranslating) return;
      setState(() => _isTranslating = true);
      unawaited(_translateTitle());
      return;
    }
    unawaited(_syncAutomaticTranslationForWork(work));
  }

  // 复制文本到剪贴板并显示提示
  Future<void> _copyToClipboard(String text, String label) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      SnackBarUtil.showSuccess(
        context,
        S.of(context).copiedToClipboard(label, text),
        duration: const Duration(seconds: 2),
      );
    }
  }

  // 显示标签投票信息
  void _showTagInfo(Tag tag) {
    showDialog(
      context: context,
      builder: (context) => TagVoteDialog(
        tag: tag,
        workId: widget.work.id,
        onVoteChanged: (updatedTag) {
          // 投票成功后更新本地状态
          if (mounted) {
            setState(() {
              // 更新 _detailedWork 中的 tag
              if (_detailedWork != null && _detailedWork!.tags != null) {
                final tagIndex = _detailedWork!.tags!.indexWhere(
                  (t) => t.id == updatedTag.id,
                );
                if (tagIndex != -1) {
                  final updatedTags = List<Tag>.from(_detailedWork!.tags!);
                  updatedTags[tagIndex] = updatedTag;
                  _detailedWork = _detailedWork!.copyWith(tags: updatedTags);
                }
              }
            });
          }
        },
        onCopyTag: () => _copyToClipboard(tag.name, S.of(context).tagLabel),
      ),
    );
  }

  // 显示添加标签对话框
  void _showAddTagDialog() {
    showDialog(
      context: context,
      builder: (context) => AddTagDialog(
        workId: widget.work.id,
        existingTags: _detailedWork?.tags ?? widget.work.tags ?? [],
        onTagsAdded: () {
          // 添加成功后刷新作品详情
          _loadWorkDetail();
        },
      ),
    );
  }

  // 在外部浏览器打开原始链接
  Future<void> _openSourceUrl(String url) async {
    try {
      final uri = Uri.parse(url);
      // 直接尝试在外部浏览器打开，不依赖 canLaunchUrl 检查
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );

      if (!launched && mounted) {
        // 如果外部应用模式失败，尝试平台默认方式
        final fallbackLaunched = await launchUrl(
          uri,
          mode: LaunchMode.platformDefault,
        );

        if (!fallbackLaunched && mounted) {
          SnackBarUtil.showWarning(
            context,
            S.of(context).cannotOpenLink,
            duration: const Duration(seconds: 2),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        SnackBarUtil.showError(
          context,
          S.of(context).openLinkFailed(e.toString()),
          duration: const Duration(seconds: 2),
        );
      }
    }
  }

  // 显示文件选择对话框
  Future<void> _showFileSelectionDialog() async {
    // 防抖: 避免 iOS 上快速双击导致同一路由被重复创建又立即被关闭
    if (_isOpeningFileSelection) return;
    setState(() => _isOpeningFileSelection = true);

    final preparedWorkFuture = _prepareWorkForFileSelection();

    try {
      await showResponsiveBottomSheet<void>(
        context: context,
        maxHeight: MediaQuery.of(context).size.height * 0.9,
        builder: (dialogContext) {
          return FutureBuilder<Work>(
            future: preparedWorkFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(),
                        const SizedBox(height: 16),
                        Text(S.of(context).loadingFileList),
                      ],
                    ),
                  ),
                );
              }

              if (snapshot.hasError) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    BottomSheetHeader(title: S.of(context).loadFailed),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        S
                            .of(context)
                            .loadFileListFailed(snapshot.error.toString()),
                      ),
                    ),
                  ],
                );
              }

              final work = snapshot.data!;
              return FileSelectionDialog(work: work);
            },
          );
        },
      );
    } finally {
      if (mounted) setState(() => _isOpeningFileSelection = false);
    }
  }

  Future<Work> _prepareWorkForFileSelection() async {
    final apiService = ref.read(kikoeruApiServiceProvider);
    final files = await apiService.getWorkTracks(widget.work.id);
    final authState = ref.read(authProvider);
    final trackFileBuilder = WorkTrackFileBuilder(
      host: authState.host ?? '',
      token: authState.token ?? '',
    );
    final baseWork = _detailedWork ?? widget.work;
    return trackFileBuilder.withTracks(work: baseWork, files: files);
  }

  void _updateMetadata(VoidCallback update) {
    update();
    _metadataChanges.value++;
  }

  Future<void> _loadWorkDetail() async {
    final generation = ++_metadataLoadGeneration;
    try {
      if (!await _routeReadiness.waitForIdle() ||
          !mounted ||
          generation != _metadataLoadGeneration) {
        return;
      }
      _updateMetadata(() {
        _errorMessage = null;
      });

      final apiService = ref.read(kikoeruApiServiceProvider);
      final response = await apiService.getWork(widget.work.id);
      if (!await _routeReadiness.waitForIdle() ||
          !mounted ||
          generation != _metadataLoadGeneration) {
        return;
      }
      final detailedWork = _workFromDetailResponse(response);
      final sourceChanged =
          TranslationService.sourceLanguageForWork(_currentWork.lang) !=
          TranslationService.sourceLanguageForWork(detailedWork.lang);
      final titleChanged = _currentWork.title != detailedWork.title;

      _updateMetadata(() {
        _detailedWork = detailedWork;
        if (sourceChanged || titleChanged) _translatedTitle = null;
        // 更新收藏状态（从API响应中获取最新状态）
        _currentProgress = detailedWork.progress;
        _currentRating = detailedWork.userRating;
      });
      if (sourceChanged) {
        _translationSourceLanguage.value =
            TranslationService.sourceLanguageForWork(detailedWork.lang);
      }
      if (sourceChanged || titleChanged) {
        _onWorkLanguageChanged(detailedWork);
      }
    } catch (e) {
      if (await _routeReadiness.waitForIdle() &&
          mounted &&
          generation == _metadataLoadGeneration) {
        _updateMetadata(() {
          _errorMessage = S.of(context).loadFailedWithError(e.toString());
        });
      }
    }
  }

  // 下拉刷新：强制从网络获取最新数据
  Future<void> _refreshWorkDetail() async {
    final generation = ++_metadataLoadGeneration;
    try {
      if (!await _routeReadiness.waitForIdle() ||
          !mounted ||
          generation != _metadataLoadGeneration) {
        return;
      }
      if (!_deferredContentReady.value) {
        _deferredContentReady.value = true;
        await WidgetsBinding.instance.endOfFrame;
      }
      if (!await _routeReadiness.waitForIdle() ||
          !mounted ||
          generation != _metadataLoadGeneration) {
        return;
      }
      if (!_fileExplorerController.isAttached) {
        _deferredContentReady.value = true;
        await WidgetsBinding.instance.endOfFrame;
        if (!await _routeReadiness.waitForIdle() ||
            !mounted ||
            generation != _metadataLoadGeneration) {
          return;
        }
      }
      if (!_fileExplorerController.isAttached) {
        throw StateError('Work file list is not attached');
      }
      _updateMetadata(() {
        _errorMessage = null;
      });
      _hdAttempted = true;

      final apiService = ref.read(kikoeruApiServiceProvider);

      final marking = ref.read(automaticWorkMarkingProvider);
      final markingSnapshot = marking.refreshSnapshot(widget.work.id);
      // 元数据、文件树和封面都必须完成验证后再报告刷新成功。
      final refreshResults = await Future.wait<dynamic>([
        apiService.getWork(widget.work.id, forceRefresh: true),
        _fileExplorerController.refresh(forceRefresh: true),
        _preloadHDImage(
          forceRevalidate: true,
          speculative: false,
          reportFailure: true,
        ),
      ]);
      if (!mounted || generation != _metadataLoadGeneration) return;
      if (!await _routeReadiness.waitForIdle() ||
          !mounted ||
          generation != _metadataLoadGeneration) {
        return;
      }
      if (refreshResults.last != true) {
        throw StateError('Cover refresh cancelled');
      }
      final response = refreshResults.first as Map<String, dynamic>;
      final detailedWork = _workFromDetailResponse(response);
      marking.refreshedProgress(
        detailedWork.id,
        detailedWork.progress,
        snapshot: markingSnapshot,
      );
      final sourceChanged =
          TranslationService.sourceLanguageForWork(_currentWork.lang) !=
          TranslationService.sourceLanguageForWork(detailedWork.lang);
      final titleChanged = _currentWork.title != detailedWork.title;

      if (mounted && generation == _metadataLoadGeneration) {
        _updateMetadata(() {
          _detailedWork = detailedWork;
          if (sourceChanged || titleChanged) _translatedTitle = null;
          _currentProgress = detailedWork.progress;
          _currentRating = detailedWork.userRating;
        });
        if (sourceChanged) {
          _translationSourceLanguage.value =
              TranslationService.sourceLanguageForWork(detailedWork.lang);
        }
        if (sourceChanged || titleChanged) {
          _onWorkLanguageChanged(detailedWork);
        }

        // 显示刷新成功提示
        SnackBarUtil.showSuccess(
          context,
          S.of(context).refreshComplete,
          duration: const Duration(seconds: 1),
        );
      }
    } catch (e) {
      if (await _routeReadiness.waitForIdle() &&
          mounted &&
          generation == _metadataLoadGeneration) {
        _updateMetadata(() {
          _errorMessage = S.of(context).refreshFailed(e.toString());
        });

        SnackBarUtil.showError(
          context,
          S.of(context).refreshFailed(e.toString()),
          duration: const Duration(seconds: 2),
        );
      }
    }
  }

  Work _workFromDetailResponse(Map<String, dynamic> response) {
    final currentWork = _currentWork;
    final responseWork = Work.fromJson(response);
    final hasLanguageMetadata =
        response.containsKey('lang') ||
        response.containsKey('translation_info') ||
        response.containsKey('language_editions');
    return responseWork.copyWith(
      sourceId: responseWork.sourceId ?? currentWork.sourceId,
      sourceUrl: responseWork.sourceUrl ?? currentWork.sourceUrl,
      circleId: response.containsKey('circle_id') ? null : currentWork.circleId,
      name: response.containsKey('name') ? null : currentWork.name,
      vas: response.containsKey('vas') ? null : currentWork.vas,
      tags: response.containsKey('tags') ? null : currentWork.tags,
      release: response.containsKey('release') ? null : currentWork.release,
      images: currentWork.isJapaneseAsmr && !response.containsKey('images')
          ? currentWork.images
          : null,
      description:
          currentWork.isJapaneseAsmr && !response.containsKey('description')
          ? currentWork.description
          : null,
      lang: hasLanguageMetadata ? responseWork.lang ?? '' : currentWork.lang,
      otherLanguageEditions:
          response.containsKey('other_language_editions_in_db')
          ? null
          : currentWork.otherLanguageEditions,
    );
  }

  // 显示收藏状态选择对话框
  Future<void> _showProgressDialog() async {
    if (widget.work.isJapaneseAsmr) return;
    if (_isOpeningProgressDialog) return; // 防抖避免 iOS 双击导致立即关闭
    setState(() => _isOpeningProgressDialog = true);

    final manager = WorkBookmarkManager(ref: ref, context: context);

    try {
      await manager.showMarkDialog(
        workId: widget.work.id,
        currentProgress: _currentProgress,
        currentRating: _currentRating,
        workTitle: widget.work.title,
        onChanged: (newProgress, newRating) {
          // 更新本地状态
          if (mounted) {
            setState(() {
              _currentProgress = newProgress;
              _currentRating = newRating;
              _isUpdatingProgress = false;
            });
          }
        },
      );
    } finally {
      if (mounted) setState(() => _isOpeningProgressDialog = false);
    }
  }

  // 显示评分详情弹窗
  Future<void> _showRatingDetailDialog(Work work) async {
    if (work.rateCountDetail == null || work.rateCountDetail!.isEmpty) return;
    if (work.rateAverage == null || work.rateCount == null) return;

    await showDialog(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        child: RatingDetailPopup(
          ratingDetails: work.rateCountDetail!,
          averageRating: work.rateAverage!,
          totalCount: work.rateCount!,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 根据主题亮度设置状态栏图标颜色
    final brightness = Theme.of(context).brightness;
    final systemOverlayStyle = transparentSystemBarsForBrightness(brightness);
    final isOfficialServer = ServerUtils.isOfficialServer(
      ref.watch(authProvider.select((state) => state.host)),
    );
    return GlobalAudioPlayerWrapper(
      child: Scaffold(
        floatingActionButton: const DownloadFab(),
        appBar: ScrollableAppBar(
          centerTitle: false,
          leadingWidth: 48,
          titleSpacing: ModalRoute.of(context)?.canPop == true ? 0 : null,
          systemOverlayStyle: systemOverlayStyle,
          // 作品编号作为标题,支持长按复制
          title: GestureDetector(
            onLongPress: () => _copyToClipboard(
              widget.work.displayId,
              S.of(context).workIdLabel,
            ),
            child: Text(
              widget.work.displayId,
              maxLines: 1,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
            ),
          ),
          backgroundColor: Colors.transparent,
          elevation: 0,
          actions: [
            // 下载按钮
            IconButton(
              icon: const Icon(Icons.download),
              onPressed: _showFileSelectionDialog,
              tooltip: S.of(context).download,
              visualDensity: const VisualDensity(horizontal: -2),
            ),
            if (!widget.work.isJapaneseAsmr && isOfficialServer)
              IconButton(
                icon: const Icon(Icons.playlist_add),
                tooltip: S.of(context).addToPlaylist,
                visualDensity: const VisualDensity(horizontal: -2),
                onPressed: () => AddToPlaylistDialog.show(
                  context: context,
                  workId: widget.work.id,
                  workTitle: _currentWork.title,
                ),
              ),
            if (!widget.work.isJapaneseAsmr)
              ListenableBuilder(
                listenable: _metadataChanges,
                builder: (context, _) => Consumer(
                  builder: (context, ref, _) {
                    ref.watch(automaticWorkMarkingRevisionProvider);
                    return WorkProgressActionButton(
                      progress: ref
                          .read(automaticWorkMarkingProvider)
                          .progressFor(widget.work.id, _currentProgress),
                      isLoading: _isUpdatingProgress,
                      onPressed: _showProgressDialog,
                    );
                  },
                ),
              ),
            ListenableBuilder(
              listenable: _metadataChanges,
              builder: (context, _) => WorkLocalFavoriteButton(
                work: _currentWork,
                ready: _deferredContentReady,
              ),
            ),
          ],
        ),
        body: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    final authState = ref.watch(authProvider);
    final host = authState.host ?? '';
    final token = authState.token ?? '';

    // 使用已有的work信息（来自列表），详细信息加载后再更新
    final work = _detailedWork ?? widget.work;

    // 封面图片组件
    final coverUrl = work.getCoverImageUrl(host, token: token);
    final displaySettings = ref.watch(workDetailDisplayProvider);

    // 信息内容组件
    final infoWidget = SliverPadding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      sliver: SliverMainAxisGroup(
        slivers: [
          ListenableBuilder(
            listenable: _metadataChanges,
            builder: (context, _) => SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: _buildMetadata(_currentWork),
            ),
          ),
          // 文件浏览器组件 - 移除固定高度，让它自由展开
          ValueListenableBuilder<bool>(
            valueListenable: _deferredContentReady,
            builder: (context, ready, _) => ready
                ? ValueListenableBuilder<String?>(
                    valueListenable: _translationSourceLanguage,
                    builder: (context, sourceLang, _) => FileExplorerWidget(
                      work: widget.work,
                      currentWork: () => _currentWork,
                      translationSourceLang: sourceLang,
                      translationReady: _waitForWorkTranslationReady,
                      recommendationBuilder: (context) => ListenableBuilder(
                        listenable: _metadataChanges,
                        builder: (context, _) =>
                            RecommendationSection(work: _currentWork),
                      ),
                      controller: _fileExplorerController,
                      session: _resourceSession,
                      initialLoadReady: _routeReadiness.waitForIdle,
                      translate: _showTranslation,
                      translatedWorkTitle: () => _translatedTitle,
                    ),
                  )
                : const SliverToBoxAdapter(child: SizedBox.shrink()),
          ),
        ],
      ),
    );

    return WorkDetailResponsiveLayout(
      onRefresh: _refreshWorkDetail,
      coverBuilder: (context, _) {
        return ListenableBuilder(
          listenable: _metadataChanges,
          builder: (context, _) => WorkCoverFrame(
            heroTag: _coverHeroTag,
            showSubtitleBadge:
                displaySettings.showSubtitleTag &&
                _currentWork.hasSubtitle == true,
            showAgeRating: displaySettings.showAgeRating,
            age: _currentWork.age,
            onTap: () => CoverPreviewDialog.show(
              context,
              imageUrl: coverUrl,
              heroTag: _coverHeroTag,
              identifier: widget.work.id.toString(),
              cacheKey: 'work_cover_${widget.work.id}',
              isJapaneseAsmr: widget.work.id < 0,
            ),
            layers: [
              ValueListenableBuilder<bool>(
                valueListenable: _showDetailCover,
                builder: (context, showDetailCover, _) =>
                    ValueListenableBuilder<ImageProvider?>(
                      valueListenable: _hdImageProvider,
                      builder: (context, hdImageProvider, _) {
                        final imageProvider =
                            hdImageProvider ??
                            (showDetailCover
                                ? _sizedCover(
                                    CachedNetworkImageProvider(
                                      coverUrl,
                                      cacheKey: 'work_cover_${widget.work.id}',
                                    ),
                                  )
                                : widget.initialCoverImageProvider);
                        if (imageProvider == null) {
                          return _buildCoverPlaceholder();
                        }
                        return Image(
                          image: imageProvider,
                          fit: BoxFit.contain,
                          gaplessPlayback: true,
                          frameBuilder: (context, child, frame, _) =>
                              frame == null &&
                                  !identical(
                                    imageProvider,
                                    widget.initialCoverImageProvider,
                                  )
                              ? _buildCoverPlaceholder()
                              : child,
                          errorBuilder: (context, error, stack) =>
                              _buildCoverPlaceholder(),
                        );
                      },
                    ),
              ),
            ],
          ),
        );
      },
      infoSliver: infoWidget,
    );
  }

  Widget _buildMetadata(Work work) {
    return SliverList.list(
      addSemanticIndexes: false,
      children: [
        // 标题（可长按复制）+ 内联字幕图标（紧跟标题最后一个字，不换行）
        Consumer(
          builder: (context, ref, _) {
            final displaySettings = ref.watch(workDetailDisplayProvider);
            final sourceUrl = work.sourceUrl;
            return WorkTitleHeader(
              title: work.title,
              trailing: displaySettings.showExternalLinks && sourceUrl != null
                  ? IconButton(
                      icon: const Icon(Icons.open_in_new),
                      tooltip: S.of(context).openInBrowser,
                      visualDensity: const VisualDensity(horizontal: -2),
                      onPressed: () => _openSourceUrl(sourceUrl),
                    )
                  : null,
              translatedTitle: _translatedTitle,
              showTranslation: _showTranslation,
              showTranslateButton: displaySettings.showTranslateButton,
              isTranslating: _isTranslating,
              onTranslate: _toggleTranslation,
              onCopy: (title) =>
                  _copyToClipboard(title, S.of(context).titleLabel),
            );
          },
        ),
        const SizedBox(height: 8),
        WorkDetailErrorBanner(message: _errorMessage, onRetry: _loadWorkDetail),
        // 评分信息、价格、时长、销量和发售日
        Consumer(
          builder: (context, ref, _) {
            final displaySettings = ref.watch(workDetailDisplayProvider);
            return WorkStatsSection(
              work: work,
              sourceMenu: work.releaseCode == null
                  ? null
                  : WorkSourceMenu(
                      work: work,
                      alternateWork: widget.alternateWork,
                      onSelected: (selected) => replaceWorkDetailRoute(
                        context,
                        builder: (_) => WorkDetailScreen(
                          work: selected,
                          alternateWork: work,
                        ),
                      ),
                    ),
              currentRating: work.isJapaneseAsmr ? null : _currentRating,
              showRating: !work.isJapaneseAsmr && displaySettings.showRating,
              showPrice: displaySettings.showPrice,
              showDuration: displaySettings.showDuration,
              showSales: displaySettings.showSales,
              showReleaseDate: displaySettings.showReleaseDate,
              onShowRatingDetails: () => _showRatingDetailDialog(work),
              onShowProgress: work.isJapaneseAsmr ? null : _showProgressDialog,
            );
          },
        ),
        const SizedBox(height: 16),
        WorkCreatorChipsSection(work: work, onCopy: _copyToClipboard),
        WorkTagChipsSection(
          tags: work.tags,
          source: work.audioSource,
          onTagLongPress: work.isJapaneseAsmr ? null : _showTagInfo,
          onTagSecondaryTap: work.isJapaneseAsmr ? null : _showTagInfo,
          onAddTag: work.isJapaneseAsmr ? null : _showAddTagDialog,
        ),
        Builder(
          builder: (context) => OtherLanguageEditionsSection(
            editions: work.otherLanguageEditions,
            onEditionSelected: (edition) {
              pushWorkDetailRoute(
                context,
                builder: (context) => WorkDetailScreen(
                  work: Work(
                    id: edition.id,
                    title: edition.title,
                    sourceId: edition.sourceId,
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildCoverPlaceholder() {
    final initialCover = widget.initialCoverImageProvider;
    if (initialCover != null) {
      return Image(
        image: initialCover,
        fit: BoxFit.contain,
        gaplessPlayback: true,
        errorBuilder: (context, error, stackTrace) =>
            _buildMissingCoverPlaceholder(),
      );
    }
    return _buildMissingCoverPlaceholder();
  }

  Widget _buildMissingCoverPlaceholder() {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      height: 300,
      color: colorScheme.surfaceContainerHighest,
      child: Icon(
        Icons.image_not_supported,
        size: 64,
        color: colorScheme.onSurfaceVariant,
      ),
    );
  }
}
