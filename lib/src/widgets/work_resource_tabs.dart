import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:path/path.dart' as p;

import '../../l10n/app_localizations.dart';
import '../models/audio_track.dart';
import '../providers/player_subtitle_candidates_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/work_detail_display_provider.dart';
import '../providers/works_provider.dart' show LayoutType;
import '../services/audio_subtitle_generation_service.dart';
import '../services/file_preview_resolver.dart';
import '../services/generated_subtitle_store.dart';
import '../services/player_audio_variant_classifier.dart';
import '../services/subtitle_library_service.dart';
import '../utils/collection_grid_layout.dart';
import '../utils/file_tree_utils.dart';
import '../utils/file_icon_utils.dart';
import '../utils/snackbar_util.dart';
import '../utils/ui_tokens.dart';
import 'cached_image_widget.dart';
import 'file_explorer_header.dart';
import 'file_tree_view.dart';
import 'image_prefetch_queue.dart';
import 'pagination_bar.dart';
import 'sliver_masonry_grid_tail.dart';
import 'sliver_tab_page_view.dart';
import 'tab_page_motion.dart';
import 'work_detail/work_cover_frame.dart';

typedef ResourceAudioAction =
    void Function(dynamic file, String parentPath, List<dynamic> audioFiles);
typedef ResourceVideoAction = void Function(dynamic file, String parentPath);

typedef ResourceAudioLongPress =
    void Function(
      dynamic file,
      String title,
      String parentPath,
      List<dynamic> audioFiles,
      List<PlayerAudioVariant> variants,
    );

const _resourcePagePadding = EdgeInsets.symmetric(horizontal: 16);

enum WorkResourceTab { resources, audio, images, videos, recommendations }

class WorkResourceSession {
  WorkResourceTab? selectedTab;
  int imagePage = 1;
  bool recommendationVisited = false;
  final Set<String> expandedFolders = <String>{};
  final Map<WorkResourceTab, double> _scrollOffsets = {};
  final Map<WorkResourceTab, bool> _reachedResourceTop = {};

  double? scrollOffsetFor(WorkResourceTab tab) => _scrollOffsets[tab];

  bool reachedResourceTopFor(WorkResourceTab tab) =>
      _reachedResourceTop[tab] ?? false;

  void recordScrollOffset(WorkResourceTab tab, double offset) {
    if (!offset.isFinite) return;
    _reachedResourceTop[tab] = offset >= 0;
    _scrollOffsets[tab] = offset.clamp(0.0, double.infinity).toDouble();
  }

  void resetScrollOffset(WorkResourceTab tab) {
    _scrollOffsets[tab] = 0;
    _reachedResourceTop[tab] = true;
  }
}

class WorkResourceTabs extends ConsumerStatefulWidget {
  const WorkResourceTabs({
    super.key,
    required this.workId,
    required this.fileTree,
    required this.audioVariants,
    required this.resourceSliver,
    required this.resourceTitle,
    this.recommendationBuilder,
    this.initialTab = WorkResourceTab.audio,
    this.videoBeforeAudio = true,
    required this.onPlayAudio,
    this.onPlayVideo,
    required this.onFileTap,
    required this.resolveImage,
    required this.onImageTap,
    this.progressMessage,
    this.displayNameFor,
    this.metadataBuilder,
    this.audioMetadataBuilder,
    this.audioDurationBuilder,
    this.audioTrailingBuilder,
    this.onAudioLongPress,
    this.expandedFolders = const {},
    this.onVisibleNamesChanged,
    this.downloadedFiles = const {},
    this.audioWithLibrarySubtitles = const {},
    this.session,
  });

  final int workId;
  final List<dynamic> fileTree;
  final List<PlayerAudioVariant> audioVariants;
  final Widget resourceSliver;
  final String resourceTitle;
  final WidgetBuilder? recommendationBuilder;
  final WorkResourceTab initialTab;
  final bool videoBeforeAudio;
  final ResourceAudioAction onPlayAudio;
  final ResourceVideoAction? onPlayVideo;
  final FileTreeItemTap onFileTap;
  final Future<PreviewFileItem?> Function(dynamic) resolveImage;
  final ValueChanged<dynamic> onImageTap;
  final String? progressMessage;
  final FileTreeDisplayNameBuilder? displayNameFor;
  final FileTreeMetadataBuilder? metadataBuilder;
  final FileTreeMetadataBuilder? audioMetadataBuilder;
  final FileTreeMetadataBuilder? audioDurationBuilder;
  final FileTreeTrailingBuilder? audioTrailingBuilder;
  final ResourceAudioLongPress? onAudioLongPress;
  final Set<String> expandedFolders;
  final ValueChanged<List<String>>? onVisibleNamesChanged;
  final Map<String, bool> downloadedFiles;
  final Set<String> audioWithLibrarySubtitles;
  final WorkResourceSession? session;

  @override
  ConsumerState<WorkResourceTabs> createState() => _WorkResourceTabsState();
}

class _WorkResourceTabsState extends ConsumerState<WorkResourceTabs>
    with TickerProviderStateMixin {
  static const _imagesPerPage = 20;

  int _selected = 1;
  List<dynamic>? _tree;
  List<PlayerAudioVariant>? _variants;
  AudioFormatPreference? _preference;
  Locale? _subtitleTargetLocale;
  List<dynamic> _images = const [];
  List<FileTreeVideoFile> _videos = const [];
  List<PlayerAudioVariant> _audio = const [];
  List<PlayerSubtitleCandidate?> _subtitles = const [];
  Map<String, String> _generatedSubtitles = const {};
  StreamSubscription<void>? _subtitleUpdates;
  CancelToken? _generatedSubtitleCancelToken;
  List<({String? folder, int? index})> _audioRows = const [];
  Map<String, List<dynamic>> _audioFolderFiles = const {};
  int? _workId;
  final _imageTargets = <dynamic, Future<PreviewFileItem?>>{};
  final _resolvedImageTargets = <dynamic, PreviewFileItem>{};
  final _imageTargetSignals =
      <dynamic, ValueNotifier<Future<PreviewFileItem?>?>>{};
  final _imageAttempts = <dynamic, int>{};
  final _imageAspectRatios = <dynamic, ValueNotifier<double?>>{};
  final _imageFailures = <dynamic, ValueNotifier<bool>>{};
  final _imageItemKeys = <dynamic, GlobalKey>{};
  final _imagePageGatePassed = ValueNotifier(false);
  late final _imagePrefetchQueue = ImagePrefetchQueue<dynamic>(
    keyOf: (file) => (file, _imageAttempts[file] ?? 0, _imageCacheWidth),
    prepare: _prepareImage,
  );
  ScrollPosition? _verticalPosition;
  late final WorkResourceSession _session;
  int? _imageCacheWidth;
  bool _imageInspectionScheduled = false;
  Map<String, bool> _downloadedFiles = const {};
  List<String>? _reportedNames;
  late AnimationController _pagePosition;
  late TabController _tabs;
  final _resourceGroupKey = GlobalKey();
  bool _reduceMotion = false;
  bool _tabSyncScheduled = false;
  bool _configuringTabs = false;
  double? _unpinnedTransitionOffset;
  Orientation? _lastOrientation;
  int? _motionTarget;
  int _tabMotionGeneration = 0;
  WorkResourceTab? _transitionSource;
  late List<WorkResourceTab> _pageKinds;
  late List<WorkResourceTab> _tabKinds;

  int get _imagePage => _session.imagePage;
  set _imagePage(int value) => _session.imagePage = value;
  int get _maxImagePage =>
      math.max(1, (_images.length / _imagesPerPage).ceil());

  bool get _recommendationVisited => _session.recommendationVisited;
  set _recommendationVisited(bool value) =>
      _session.recommendationVisited = value;

  @override
  void initState() {
    super.initState();
    _subtitleUpdates = SubtitleLibraryService.onCacheUpdated.listen((_) {
      _loadGeneratedSubtitles();
    });
    _session = widget.session ?? WorkResourceSession();
    _images = FileTreeUtils.imageFilesRecursive(widget.fileTree);
    _videos = FileTreeUtils.videoFilesRecursive(
      widget.fileTree,
      videoBeforeAudio: widget.videoBeforeAudio,
    );
    _pageKinds = _buildPageKinds();
    _tabKinds = _visibleTabKinds(
      widget.recommendationBuilder != null &&
          ref.read(workDetailDisplayProvider).showRecommendations,
    );
    final savedTab = _session.selectedTab;
    _selected = savedTab == null ? -1 : _tabKinds.indexOf(savedTab);
    if (_selected < 0) _selected = _tabKinds.indexOf(widget.initialTab);
    if (_selected < 0) _selected = _tabKinds.indexOf(WorkResourceTab.audio);
    if (_selected < 0) _selected = 0;
    if (_tabKinds[_selected] == WorkResourceTab.recommendations) {
      _session.recommendationVisited = true;
    }
    _session.selectedTab = _tabKinds[_selected];
    _tabs = TabController(
      length: _tabKinds.length,
      initialIndex: _selected,
      animationDuration: Duration.zero,
      vsync: this,
    );
    _pagePosition = AnimationController(
      vsync: this,
      lowerBound: 0,
      upperBound: 4,
      value: _selected.toDouble(),
    )..addListener(_handlePagePositionChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final verticalPosition = Scrollable.maybeOf(
      context,
      axis: Axis.vertical,
    )?.position;
    if (_verticalPosition != verticalPosition) {
      _verticalPosition?.removeListener(_handleVerticalScroll);
      _verticalPosition = verticalPosition;
      _verticalPosition?.addListener(_handleVerticalScroll);
    }
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion && !_reduceMotion) {
      _pagePosition.stop(canceled: true);
      _pagePosition.value = (_motionTarget ?? _selected).toDouble();
    }
    _reduceMotion = reduceMotion;
    final orientation = MediaQuery.orientationOf(context);
    final firstDependencies = _lastOrientation == null;
    final orientationChanged =
        _lastOrientation != null && _lastOrientation != orientation;
    _lastOrientation = orientation;
    if (orientationChanged) {
      _restoreScrollAfterOrientationChange();
    } else if (firstDependencies) {
      _restoreInitialScrollIfNeeded();
    }
  }

  @override
  void dispose() {
    unawaited(_subtitleUpdates?.cancel());
    _generatedSubtitleCancelToken?.cancel();
    _verticalPosition?.removeListener(_handleVerticalScroll);
    _imagePrefetchQueue.dispose();
    for (final signal in _imageTargetSignals.values) {
      signal.dispose();
    }
    _imagePageGatePassed.dispose();
    _pagePosition
      ..removeListener(_handlePagePositionChanged)
      ..dispose();
    _tabs.dispose();
    super.dispose();
  }

  void _handleVerticalScroll() {
    _scheduleImageInspection();
    _captureResourceOffset();
  }

  void _captureResourceOffset() {
    if (!mounted || _configuringTabs || _transitionSource != null) return;
    final offset = _tryResourceScrollOffset();
    if (offset == null || !offset.isFinite) return;
    final selected = _selected.clamp(0, _tabKinds.length - 1);
    final tab = _tabKinds[selected];
    _session.recordScrollOffset(tab, offset);
  }

  void _restoreScrollAfterOrientationChange() {
    final selected = _selected.clamp(0, _tabKinds.length - 1);
    final tab = _tabKinds[selected];
    _configuringTabs = true;
    _pagePosition.stop(canceled: true);
    _pagePosition.value = selected.toDouble();
    syncTabWithPagePosition(_tabs, _pagePosition.value);
    _configuringTabs = false;
    _transitionSource = null;
    _unpinnedTransitionOffset = null;
    _motionTarget = null;
    final generation = ++_tabMotionGeneration;
    if (!_session.reachedResourceTopFor(tab)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _tabMotionGeneration) return;
      unawaited(_restoreResourceOffset(tab, generation));
    });
  }

  void _restoreInitialScrollIfNeeded() {
    final selected = _selected.clamp(0, _tabKinds.length - 1);
    final tab = _tabKinds[selected];
    if (!_session.reachedResourceTopFor(tab)) return;
    final generation = ++_tabMotionGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _tabMotionGeneration) return;
      unawaited(_restoreResourceOffset(tab, generation));
    });
  }

  void _updateResources(
    AudioFormatPreference preference,
    Locale? targetLocale,
  ) {
    for (final image in _images) {
      final hash = FileTreeUtils.property(image, 'hash')?.toString();
      if (_downloadedFiles[hash] != widget.downloadedFiles[hash]) {
        _imageTargets.remove(image);
        _resolvedImageTargets.remove(image);
        _imageTargetSignals[image]?.value = null;
        _imageAttempts[image] = (_imageAttempts[image] ?? 0) + 1;
      }
    }
    _downloadedFiles = Map.of(widget.downloadedFiles);
    final treeChanged = !identical(_tree, widget.fileTree);
    final workChanged = _workId != widget.workId;
    if (!treeChanged &&
        !workChanged &&
        identical(_variants, widget.audioVariants) &&
        identical(_preference, preference) &&
        _subtitleTargetLocale == targetLocale) {
      return;
    }
    if (treeChanged) {
      _imagePrefetchQueue.update(
        items: const [],
        visible: const [],
        active: false,
      );
      _images = FileTreeUtils.imageFilesRecursive(widget.fileTree);
      _videos = FileTreeUtils.videoFilesRecursive(
        widget.fileTree,
        videoBeforeAudio: widget.videoBeforeAudio,
      );
      _imagePage = _imagePage.clamp(1, _maxImagePage);
      _imageTargets.clear();
      _resolvedImageTargets.clear();
      for (final signal in _imageTargetSignals.values) {
        signal.dispose();
      }
      _imageTargetSignals.clear();
      _imageAttempts.clear();
      _imageAspectRatios.clear();
      _imageFailures.clear();
      _imageItemKeys.clear();
      _imagePageGatePassed.value = false;
    }
    _tree = widget.fileTree;
    _workId = widget.workId;
    _variants = widget.audioVariants;
    _preference = preference;
    _subtitleTargetLocale = targetLocale;
    _audio = const PlayerAudioVariantClassifier().selectBest(
      widget.audioVariants,
      preference: preference,
    );
    const repository = PlayerSubtitleCandidateRepository();
    // ponytail: scans subtitles per selected track; index names if large catalogs dominate.
    _subtitles = [
      for (final variant in _audio)
        repository
            .collectWorkCandidates(
              fileTree: widget.fileTree,
              audioTitle: variant.title,
              audioHash: FileTreeUtils.property(
                variant.source,
                'hash',
              )?.toString(),
              audioParentPath: variant.parentPath,
              workId: widget.workId,
              targetLocale: targetLocale,
            )
            .where((candidate) => candidate.matchesCurrentAudio)
            .firstOrNull,
    ];
    final folderIndices = <String, List<int>>{};
    for (var index = 0; index < _audio.length; index++) {
      folderIndices.putIfAbsent(_audio[index].parentPath, () => []).add(index);
    }
    _audioFolderFiles = {
      for (final entry in folderIndices.entries)
        entry.key: [for (final index in entry.value) _audio[index].source],
    };
    _audioRows = [
      for (final entry in folderIndices.entries) ...[
        (folder: entry.key, index: null),
        for (final index in entry.value) (folder: null, index: index),
      ],
    ];
    _loadGeneratedSubtitles();
  }

  void _loadGeneratedSubtitles() {
    _generatedSubtitleCancelToken?.cancel();
    final token = _generatedSubtitleCancelToken = CancelToken();
    final audio = _audio;
    final subtitles = _subtitles;
    unawaited(
      Future<void>.microtask(() async {
        final generated = <String, String>{};
        for (var index = 0; index < audio.length; index++) {
          if (token.isCancelled) return;
          final track = _audioTrackForVariant(audio[index]);
          try {
            final path = await const GeneratedSubtitleStore().find(track);
            if (token.isCancelled) return;
            if (path == null) continue;
            final subtitle = subtitles[index];
            if (subtitle != null &&
                await AudioSubtitleGenerationService.isUsableSubtitleCandidate(
                  subtitle,
                  AudioSubtitleRequest(track: track, fileTree: widget.fileTree),
                  token,
                  allowNetwork: false,
                )) {
              continue;
            }
            generated[GeneratedSubtitleStore.audioIdentity(track)] = path;
          } catch (_) {
            // The library may still be opening when the work appears.
          }
        }
        if (token.isCancelled || mapEquals(_generatedSubtitles, generated)) {
          return;
        }
        setState(() => _generatedSubtitles = generated);
      }),
    );
  }

  AudioTrack _audioTrackForVariant(PlayerAudioVariant variant) {
    final hash = FileTreeUtils.property(variant.source, 'hash')?.toString();
    final localPath = FileTreeUtils.property(
      variant.source,
      'localPath',
    )?.toString();
    final url = FileTreeUtils.property(variant.source, 'url')?.toString() ?? '';
    return AudioTrack(
      id:
          hash ??
          (localPath == null && url.isEmpty ? variant.fullPath : variant.title),
      title: variant.title,
      url: url,
      workId: widget.workId,
      hash: hash,
      sourcePath: localPath,
      startTimeMs:
          (FileTreeUtils.property(variant.source, 'startTimeMs') as num?)
              ?.toInt(),
      endTimeMs: (FileTreeUtils.property(variant.source, 'endTimeMs') as num?)
          ?.toInt(),
    );
  }

  @override
  Widget build(BuildContext context) {
    _updateResources(
      ref.watch(audioFormatPreferenceProvider),
      ref.watch(effectiveSubtitleTranslationTargetLocaleProvider).valueOrNull,
    );
    final showRecommendations =
        widget.recommendationBuilder != null &&
        ref.watch(
          workDetailDisplayProvider.select(
            (settings) => settings.showRecommendations,
          ),
        );
    _syncTabs(showRecommendations: showRecommendations);
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _reportVisibleNames();
    final s = S.of(context);
    final tabBar = TabBar(
      controller: _tabs,
      isScrollable: false,
      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
      onTap: _moveToTab,
      tabs: [
        for (final tab in _tabKinds)
          switch (tab) {
            WorkResourceTab.resources => Tab(
              key: const ValueKey('work-resource-files-tab'),
              text: widget.resourceTitle,
            ),
            WorkResourceTab.audio => Tab(
              key: const ValueKey('work-resource-audio-tab'),
              text: s.workResourceAudio,
            ),
            WorkResourceTab.images => Tab(
              key: const ValueKey('work-resource-images-tab'),
              text: s.workResourceImages,
            ),
            WorkResourceTab.videos => Tab(
              key: const ValueKey('work-resource-videos-tab'),
              text: s.navVideos,
            ),
            WorkResourceTab.recommendations => Tab(
              key: const ValueKey('work-resource-recommendations-tab'),
              child: Text(
                s.relatedRecommendations,
                maxLines: 2,
                textAlign: TextAlign.center,
              ),
            ),
          },
      ],
    );
    return SliverLayoutBuilder(
      builder: (context, groupConstraints) => SliverMainAxisGroup(
        key: _resourceGroupKey,
        slivers: [
          SliverPersistentHeader(
            pinned: true,
            delegate: _ResourceTabsHeaderDelegate(
              tabBar: tabBar,
              backgroundColor: Theme.of(context).scaffoldBackgroundColor,
            ),
          ),
          if (widget.progressMessage case final message?
              when message.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: _resourcePagePadding,
                child: FileExplorerProgressBanner(message: message),
              ),
            ),
          SliverLayoutBuilder(
            builder: (context, constraints) {
              final leadingExtent =
                  constraints.precedingScrollExtent -
                  groupConstraints.precedingScrollExtent;
              final transitionPages = _pageKinds;
              final transitionGeneration = _tabMotionGeneration;
              return SliverTabPageView(
                crossAxisPadding: collectionCardPadding(
                  context,
                ).left.clamp(0.0, _resourcePagePadding.left).toDouble(),
                position: _pagePosition,
                onDragStart: () {
                  _tabMotionGeneration++;
                  _motionTarget = null;
                  _beginTabTransition();
                  _pagePosition.stop(canceled: true);
                },
                onDragUpdate: _updatePagePosition,
                onDragEnd: _settlePagePosition,
                onDragCancel: () => _settlePagePosition(0),
                pageResourceOffsets: [
                  for (final tab in _pageKinds)
                    _unpinnedTransitionOffset ??
                        _session.scrollOffsetFor(tab) ??
                        0,
                ],
                leadingExtent: leadingExtent,
                minimumPageExtent: math.max(
                  0.0,
                  constraints.viewportMainAxisExtent -
                      tabBar.preferredSize.height,
                ),
                transitionSourceIndex: _transitionSource == null
                    ? null
                    : _pageKinds.indexOf(_transitionSource!),
                onPageResourceOffsetCorrected: (pageIndex, correction) {
                  final tab = transitionPages[pageIndex];
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (!mounted ||
                        transitionGeneration != _tabMotionGeneration ||
                        !_pageKinds.contains(tab)) {
                      return;
                    }
                    _session.recordScrollOffset(
                      tab,
                      (_session.scrollOffsetFor(tab) ?? 0) + correction,
                    );
                    setState(() {});
                  });
                },
                pages: [
                  for (final tab in _pageKinds)
                    SliverPadding(
                      key: ValueKey(tab),
                      padding:
                          tab == WorkResourceTab.recommendations ||
                              tab == WorkResourceTab.images
                          ? collectionCardPadding(
                              context,
                              padding: const EdgeInsets.only(top: 16),
                            )
                          : _resourcePagePadding,
                      sliver: _pageFor(tab, context),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  List<WorkResourceTab> _buildPageKinds() => [
    WorkResourceTab.resources,
    WorkResourceTab.audio,
    if (_images.isNotEmpty) WorkResourceTab.images,
    if (_videos.isNotEmpty) WorkResourceTab.videos,
    if (widget.recommendationBuilder != null) WorkResourceTab.recommendations,
  ];

  List<WorkResourceTab> _visibleTabKinds(bool showRecommendations) => [
    for (final tab in _pageKinds)
      if (tab != WorkResourceTab.recommendations || showRecommendations) tab,
  ];

  WorkResourceTab _fallbackTab({
    required WorkResourceTab current,
    required int oldIndex,
    required List<WorkResourceTab> nextTabs,
  }) {
    if (nextTabs.contains(current)) return current;
    for (var index = oldIndex - 1; index >= 0; index--) {
      final previous = _tabKinds[index];
      if (nextTabs.contains(previous)) return previous;
    }
    if (nextTabs.contains(WorkResourceTab.audio)) return WorkResourceTab.audio;
    return nextTabs.first;
  }

  void _syncTabs({required bool showRecommendations}) {
    final nextPages = _buildPageKinds();
    final nextTabs = [
      for (final tab in nextPages)
        if (tab != WorkResourceTab.recommendations || showRecommendations) tab,
    ];
    if (listEquals(_pageKinds, nextPages) && listEquals(_tabKinds, nextTabs)) {
      return;
    }

    final oldIndex = (_motionTarget ?? _selected)
        .clamp(0, _tabKinds.length - 1)
        .toInt();
    final current = _tabKinds[oldIndex];
    final selectedTab = _fallbackTab(
      current: current,
      oldIndex: oldIndex,
      nextTabs: nextTabs,
    );
    final selected = nextTabs.indexOf(selectedTab);
    _tabMotionGeneration++;
    _transitionSource = null;
    _unpinnedTransitionOffset = null;
    _configuringTabs = true;
    _pagePosition.stop(canceled: true);
    _pagePosition.value = selected.toDouble();
    _pageKinds = nextPages;
    _tabKinds = nextTabs;
    _selected = selected;
    _session.selectedTab = nextTabs[selected];
    _motionTarget = null;
    _tabs.dispose();
    _tabs = TabController(
      length: nextTabs.length,
      initialIndex: selected,
      animationDuration: Duration.zero,
      vsync: this,
    );
    _configuringTabs = false;
  }

  Widget _pageFor(WorkResourceTab tab, BuildContext context) => switch (tab) {
    WorkResourceTab.resources => widget.resourceSliver,
    WorkResourceTab.audio => _audioList(context),
    WorkResourceTab.images => _imageGrid(context),
    WorkResourceTab.videos => _videoList(context),
    WorkResourceTab.recommendations =>
      _recommendationVisited
          ? widget.recommendationBuilder!(context)
          : const SliverToBoxAdapter(child: SizedBox.shrink()),
  };

  void _visitRecommendation(WorkResourceTab tab) {
    if (tab != WorkResourceTab.recommendations || _recommendationVisited) {
      return;
    }
    setState(() => _recommendationVisited = true);
  }

  void _moveToTab(int index) {
    syncTabWithPagePosition(_tabs, _pagePosition.value);
    if ((_transitionSource == null && index == _selected) ||
        (_transitionSource != null && _motionTarget == index)) {
      return;
    }
    _beginTabTransition();
    _visitRecommendation(_tabKinds[index]);
    _animateToPage(index.toDouble());
  }

  void _beginTabTransition() {
    final resourceOffset = _resourceScrollOffset();
    _unpinnedTransitionOffset = resourceOffset < 0 ? resourceOffset : null;
    if (_transitionSource != null) return;
    final source = _tabKinds[_selected.clamp(0, _tabKinds.length - 1)];
    _session.recordScrollOffset(source, resourceOffset);
    setState(() {
      _transitionSource = source;
    });
  }

  Future<void> _animateToPage(double target) async {
    final page = target.clamp(0.0, (_tabs.length - 1).toDouble()).toDouble();
    final targetTab = _tabKinds[page.round()];
    if (_transitionSource == null && page.round() != _selected) {
      _beginTabTransition();
    }
    final generation = ++_tabMotionGeneration;
    _motionTarget = page.round();
    _updateImagePrefetch();
    _pagePosition.stop(canceled: true);
    if (_reduceMotion) {
      _pagePosition.value = page;
    } else {
      await _pagePosition.animateTo(
        page,
        duration: tabPageDuration,
        curve: Curves.ease,
      );
    }
    await _restoreResourceOffset(targetTab, generation);
  }

  void _updatePagePosition(double pageDelta) {
    _motionTarget = null;
    final maxPage = (_tabs.length - 1).toDouble();
    _pagePosition.value = (_pagePosition.value + pageDelta)
        .clamp(0.0, maxPage)
        .toDouble();
    _scheduleImageInspection();
  }

  void _settlePagePosition(double velocity) {
    final page = _pagePosition.value;
    final target = velocity.abs() > 0.5
        ? (velocity > 0 ? page.floor() + 1 : page.ceil() - 1)
        : page.round();
    _animateToPage(target.clamp(0, _tabs.length - 1).toDouble());
  }

  void _handlePagePositionChanged() {
    if (!mounted || _configuringTabs) return;
    final page = _pagePosition.value
        .clamp(0.0, (_tabs.length - 1).toDouble())
        .toDouble();
    if (_tabs.indexIsChanging) {
      _scheduleTabSync();
    } else {
      syncTabWithPagePosition(_tabs, page);
    }
    final selected = page.round();
    if (selected != _selected ||
        (_tabKinds[selected] == WorkResourceTab.recommendations &&
            !_recommendationVisited)) {
      setState(() {
        _selected = selected;
        _session.selectedTab = _tabKinds[selected];
        if (_tabKinds[selected] == WorkResourceTab.recommendations) {
          _recommendationVisited = true;
        }
      });
    }
    _scheduleImageInspection();
  }

  void _scheduleTabSync() {
    if (_tabSyncScheduled) return;
    _tabSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _tabSyncScheduled = false;
      if (!mounted) return;
      if (_tabs.indexIsChanging) {
        _scheduleTabSync();
        return;
      }
      syncTabWithPagePosition(_tabs, _pagePosition.value);
    });
  }

  void _reportVisibleNames() {
    final callback = widget.onVisibleNamesChanged;
    if (callback == null) return;
    final List<String> names = switch (_tabKinds[_selected]) {
      WorkResourceTab.resources => FileTreeUtils.collectNames(
        widget.fileTree,
        expandedFolders: widget.expandedFolders,
      ),
      WorkResourceTab.images =>
        _currentImagePage.map(FileTreeUtils.titleOf).toSet().toList(),
      WorkResourceTab.videos =>
        _videos
            .map((video) => FileTreeUtils.titleOf(video.file))
            .toSet()
            .toList(),
      WorkResourceTab.audio =>
        _audio.map((variant) => variant.title).toSet().toList(),
      WorkResourceTab.recommendations => const [],
    };
    if (listEquals(_reportedNames, names)) return;
    _reportedNames = names;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && listEquals(_reportedNames, names)) callback(names);
    });
  }

  String _displayName(String title) =>
      widget.displayNameFor?.call(title) ?? title;

  FileTreeEntry _entry(dynamic source, String parent, String title) =>
      FileTreeEntry(
        item: source,
        parentPath: parent,
        itemPath: FileTreeUtils.itemPath(parent, source),
        originalTitle: title,
        displayTitle: _displayName(title),
        isFolder: false,
        isExpanded: false,
        children: null,
        level: 0,
      );

  Widget _videoList(BuildContext context) => SliverList.builder(
    itemCount: _videos.length,
    itemBuilder: (context, index) {
      final video = _videos[index];
      final title = FileTreeUtils.titleOf(video.file);
      final entry = _entry(video.file, video.parentPath, title);
      final color = FileIconUtils.getFileIconColorByName(title);
      return ListTile(
        key: ValueKey('work-video-${entry.itemPath}'),
        contentPadding: EdgeInsets.zero,
        leading: Icon(Icons.video_library, color: color),
        title: Text(entry.displayTitle, style: const TextStyle(fontSize: 14)),
        subtitle: Text(
          video.parentPath.isEmpty
              ? S.of(context).rootDirectory
              : video.parentPath,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12),
        ),
        onTap: () => widget.onPlayVideo?.call(video.file, video.parentPath),
      );
    },
  );

  Widget _audioList(BuildContext context) {
    if (_audio.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(S.of(context).noPlayableAudioFiles),
        ),
      );
    }
    return SliverMainAxisGroup(
      slivers: [
        SliverList.builder(
          itemCount: _audioRows.length,
          itemBuilder: (context, rowIndex) {
            final row = _audioRows[rowIndex];
            final folder = row.folder;
            if (folder != null) {
              return _buildAudioFolderHeader(folder: folder);
            }
            final index = row.index!;
            final variant = _audio[index];
            final entry = _entry(
              variant.source,
              variant.parentPath,
              variant.title,
            );
            final subtitle = _subtitles[index];
            final generatedPath =
                _generatedSubtitles[GeneratedSubtitleStore.audioIdentity(
                  _audioTrackForVariant(variant),
                )];
            final hash = FileTreeUtils.property(
              variant.source,
              'hash',
            )?.toString();
            final metadata =
                widget.audioMetadataBuilder?.call(context, entry) ??
                (widget.audioDurationBuilder == null
                    ? widget.metadataBuilder?.call(context, entry)
                    : null);
            final duration = widget.audioDurationBuilder?.call(context, entry);
            final actions = widget.audioTrailingBuilder?.call(context, entry);
            final audioColor = FileIconUtils.getFileIconColorByName(
              variant.title,
            );
            return ListTile(
              key: ValueKey('work-audio-${variant.fullPath}'),
              contentPadding: EdgeInsets.zero,
              minTileHeight: UiControlSize.compact,
              leading: Icon(
                widget.downloadedFiles[hash] == true
                    ? Icons.download_done
                    : Icons.audiotrack,
                color: audioColor,
              ),
              title: Text(
                entry.displayTitle,
                style: const TextStyle(fontSize: 14),
              ),
              onTap: () => widget.onPlayAudio(
                variant.source,
                variant.parentPath,
                _audioFolderFiles[variant.parentPath]!,
              ),
              onLongPress: widget.onAudioLongPress == null
                  ? () => _copyName(entry.displayTitle)
                  : () => widget.onAudioLongPress!(
                      variant.source,
                      entry.displayTitle,
                      variant.parentPath,
                      _audioFolderFiles[variant.parentPath]!,
                      _audio,
                    ),
              trailing: SizedBox(
                height: UiControlSize.compact,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (actions != null) actions,
                    if (metadata != null) metadata,
                    if (subtitle != null ||
                        generatedPath != null ||
                        widget.audioWithLibrarySubtitles.contains(
                          variant.title,
                        ))
                      IconButton(
                        key: ValueKey(
                          'work-audio-subtitle-${variant.fullPath}',
                        ),
                        tooltip: S.of(context).preview,
                        icon: const Icon(Icons.visibility),
                        color: Colors.blue,
                        iconSize: 20,
                        onPressed: () => unawaited(
                          _previewAudioSubtitle(
                            variant,
                            subtitle,
                            generatedPath,
                          ),
                        ),
                      ),
                    if (duration != null) duration,
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildAudioFolderHeader({required String folder}) {
    final label = folder.isEmpty ? S.of(context).rootDirectory : folder;
    final style = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: Colors.grey[700],
    );
    return Padding(
      key: ValueKey('work-audio-folder-$folder'),
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Row(
        children: [
          Icon(Icons.folder_outlined, size: 16, color: Colors.grey[600]),
          const SizedBox(width: 6),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) => Text(
                _leadingEllipsisText(
                  context,
                  label,
                  style,
                  constraints.maxWidth,
                ),
                maxLines: 1,
                overflow: TextOverflow.clip,
                style: style,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _subtitleParent(PlayerSubtitleCandidate subtitle) {
    final separator = subtitle.pathLabel.lastIndexOf('/');
    return separator < 0 ? '' : subtitle.pathLabel.substring(0, separator);
  }

  Future<void> _previewAudioSubtitle(
    PlayerAudioVariant variant,
    PlayerSubtitleCandidate? subtitle,
    String? generatedPath,
  ) async {
    if (!mounted) return;
    if (subtitle != null && generatedPath == null) {
      widget.onFileTap(
        subtitle.source,
        _displayName(subtitle.title),
        _subtitleParent(subtitle),
      );
      return;
    }
    if (generatedPath != null) {
      final title = p.basename(generatedPath);
      widget.onFileTap(
        {
          'type': 'text',
          'title': title,
          'localPath': generatedPath,
          'workId': widget.workId,
        },
        _displayName(title),
        '',
      );
      return;
    }

    final track = _audioTrackForVariant(variant);
    final workId = widget.workId;
    final audioIdentity = GeneratedSubtitleStore.audioIdentity(track);
    final targetLocale = _subtitleTargetLocale;
    final candidates = await const PlayerSubtitleCandidateRepository().load(
      track: track,
      fileTree: widget.fileTree,
      libraryPriority: ref.read(subtitleLibraryPriorityProvider),
      audioParentPath: variant.parentPath,
      targetLocale: targetLocale,
    );
    final candidate = candidates
        .where(
          (candidate) =>
              candidate.origin == PlayerSubtitleCandidateOrigin.library &&
              candidate.matchesCurrentAudio &&
              !GeneratedSubtitleStore.isGeneratedRelativePath(
                candidate.pathLabel,
              ),
        )
        .firstOrNull;
    if (!mounted ||
        candidate == null ||
        widget.workId != workId ||
        _subtitleTargetLocale != targetLocale ||
        !_audio.any(
          (current) =>
              current.fullPath == variant.fullPath &&
              GeneratedSubtitleStore.audioIdentity(
                    _audioTrackForVariant(current),
                  ) ==
                  audioIdentity,
        )) {
      return;
    }
    widget.onFileTap(
      {...candidate.source, 'type': 'text'},
      _displayName(candidate.title),
      _subtitleParent(candidate),
    );
  }

  Future<void> _copyName(String title) async {
    await Clipboard.setData(ClipboardData(text: title));
    if (mounted) {
      SnackBarUtil.showSuccess(context, S.of(context).copiedName(title));
    }
  }

  bool get _shouldPrepareImageTab {
    if (_images.isEmpty) return false;
    final target = _motionTarget;
    if (target != null) {
      return _tabKinds[target] == WorkResourceTab.images;
    }
    final page = _pagePosition.value;
    return _tabKinds[page.floor()] == WorkResourceTab.images ||
        _tabKinds[page.ceil()] == WorkResourceTab.images;
  }

  void _scheduleImageInspection() {
    if (_imageInspectionScheduled) return;
    _imageInspectionScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _imageInspectionScheduled = false;
      if (mounted) _updateImagePrefetch();
    });
  }

  void _updateImagePrefetch() {
    final active = _shouldPrepareImageTab && _imageCacheWidth != null;
    if (!active) {
      _imagePrefetchQueue.update(
        items: const [],
        visible: const [],
        active: false,
      );
      return;
    }
    final pageImages = _currentImagePage;
    final visible = [
      for (final file in pageImages)
        if (_isImageVisible(file)) file,
    ];
    _imagePrefetchQueue.update(
      items: pageImages,
      visible: visible,
      // Wait for a real viewport cohort before warming anything. After the
      // page gate opens, keep prewarming even if the user scrolls past the grid.
      active: visible.isNotEmpty || _imagePageGatePassed.value,
    );
    if (!_imagePageGatePassed.value &&
        visible.isNotEmpty &&
        visible.every(_imageReady)) {
      setState(() => _imagePageGatePassed.value = true);
    }
  }

  bool _isImageVisible(dynamic file) {
    final itemContext = _imageItemKeys[file]?.currentContext;
    if (itemContext == null) return false;
    final renderObject = itemContext.findRenderObject();
    if (renderObject is! RenderBox ||
        !renderObject.attached ||
        !renderObject.hasSize) {
      return false;
    }
    final viewport = RenderAbstractViewport.maybeOf(renderObject);
    final position = Scrollable.maybeOf(
      itemContext,
      axis: Axis.vertical,
    )?.position;
    if (viewport == null || position == null) return false;
    final leading = viewport.getOffsetToReveal(renderObject, 0).offset;
    final trailing =
        viewport.getOffsetToReveal(renderObject, 1).offset +
        position.viewportDimension;
    return trailing > position.pixels &&
        leading < position.pixels + position.viewportDimension;
  }

  Future<void> _prepareImage(dynamic file) async {
    final attempt = _imageAttempts[file] ?? 0;
    if (!mounted ||
        !_shouldPrepareImageTab ||
        !_currentImagePage.contains(file)) {
      return;
    }
    final future = _imageTargets.putIfAbsent(
      file,
      () => Future.sync(() => widget.resolveImage(file)),
    );
    final signal = _imageTargetSignals.putIfAbsent(
      file,
      () => ValueNotifier(null),
    );
    if (signal.value != future) signal.value = future;
    PreviewFileItem? target;
    try {
      target = await future;
    } catch (_) {
      if (!_shouldPrepareImageTab || !_currentImagePage.contains(file)) return;
      _markImageFailed(file, attempt);
      return;
    }
    if (!mounted ||
        !_shouldPrepareImageTab ||
        !_currentImagePage.contains(file) ||
        (_imageAttempts[file] ?? 0) != attempt) {
      return;
    }
    final cacheWidth = _imageCacheWidth;
    if (target == null) {
      _markImageFailed(file, attempt);
      return;
    }
    _resolvedImageTargets[file] = target;
    if (cacheWidth == null) {
      return;
    }
    ImageStream? stream;
    ImageStreamListener? listener;
    try {
      final provider = CachedImageWidget.imageProvider(
        imageUrl: target.url,
        hash: target.hash,
        workId: widget.workId,
        cacheWidth: cacheWidth,
      );
      stream = provider.resolve(createLocalImageConfiguration(context));
      listener = ImageStreamListener((info, _) {
        final ratio = info.image.width / info.image.height;
        info.dispose();
        if (mounted &&
            _shouldPrepareImageTab &&
            _currentImagePage.contains(file) &&
            (_imageAttempts[file] ?? 0) == attempt) {
          _reportImageAspectRatio(file, ratio);
        }
      }, onError: (error, stackTrace) => _markImageFailed(file, attempt));
      stream.addListener(listener);
      await precacheImage(
        provider,
        context,
        onError: (error, stackTrace) => _markImageFailed(file, attempt),
      );
      _imagePrefetchQueue.retainImage((file, attempt, cacheWidth), stream);
    } catch (_) {
      _markImageFailed(file, attempt);
    } finally {
      if (stream != null && listener != null) {
        stream.removeListener(listener);
      }
    }
  }

  bool _imageReady(dynamic file) =>
      _imageAspectRatios[file]?.value != null ||
      _imageFailures[file]?.value == true;

  void _reportImageAspectRatio(dynamic file, double ratio) {
    if (!mounted ||
        !_shouldPrepareImageTab ||
        !_currentImagePage.contains(file)) {
      return;
    }
    final signal = _imageAspectRatios.putIfAbsent(
      file,
      () => ValueNotifier(null),
    );
    if (signal.value == ratio) return;
    signal.value = ratio;
    _scheduleImageInspection();
  }

  void _markImageFailed(dynamic file, int attempt) {
    if (!mounted ||
        !_shouldPrepareImageTab ||
        (_imageAttempts[file] ?? 0) != attempt ||
        !_currentImagePage.contains(file)) {
      return;
    }
    final signal = _imageFailures.putIfAbsent(file, () => ValueNotifier(false));
    if (!signal.value) signal.value = true;
    _scheduleImageInspection();
  }

  List<dynamic> get _currentImagePage {
    final start = (_imagePage - 1) * _imagesPerPage;
    return _images.skip(start).take(_imagesPerPage).toList(growable: false);
  }

  Widget _imageGrid(BuildContext context) {
    final pageImages = _currentImagePage;
    final loading = _shouldPrepareImageTab && !_imagePageGatePassed.value;
    return _SliverLoadingOverlay(
      loading: loading,
      sliver: SliverMainAxisGroup(
        slivers: [
          SliverLayoutBuilder(
            builder: (context, constraints) {
              final metrics = resolveCollectionGridMetrics(
                context,
                layoutType: LayoutType.bigGrid,
                availableWidth: constraints.crossAxisExtent,
                padding: EdgeInsets.zero,
              );
              final cardWidth =
                  (constraints.crossAxisExtent -
                      metrics.padding.horizontal -
                      metrics.spacing * (metrics.crossAxisCount - 1)) /
                  metrics.crossAxisCount;
              _imageCacheWidth =
                  (cardWidth * MediaQuery.devicePixelRatioOf(context)).ceil();
              _scheduleImageInspection();
              return SliverPadding(
                padding: metrics.padding,
                sliver: SliverMasonryGridTail(
                  itemCount: pageImages.length,
                  child: SliverMasonryGrid.count(
                    crossAxisCount: metrics.crossAxisCount,
                    crossAxisSpacing: metrics.spacing,
                    mainAxisSpacing: metrics.spacing,
                    childCount: pageImages.length,
                    itemBuilder: (context, index) {
                      final file = pageImages[index];
                      final itemKey = _imageItemKeys.putIfAbsent(
                        file,
                        GlobalKey.new,
                      );
                      final imageAspectRatio = _imageAspectRatios.putIfAbsent(
                        file,
                        () => ValueNotifier(null),
                      );
                      final imageFailure = _imageFailures.putIfAbsent(
                        file,
                        () => ValueNotifier(false),
                      );
                      final imageTarget = _imageTargetSignals.putIfAbsent(
                        file,
                        () => ValueNotifier(_imageTargets[file]),
                      );
                      final attempt = _imageAttempts[file] ?? 0;
                      return NotificationListener<
                        SizeChangedLayoutNotification
                      >(
                        onNotification: (_) {
                          _scheduleImageInspection();
                          return false;
                        },
                        child: SizedBox(
                          key: itemKey,
                          child: SizeChangedLayoutNotifier(
                            child: ValueListenableBuilder<Future<PreviewFileItem?>?>(
                              valueListenable: imageTarget,
                              builder: (context, future, _) => FutureBuilder<PreviewFileItem?>(
                                key: ObjectKey(file),
                                future: future,
                                initialData: _resolvedImageTargets[file],
                                builder: (context, snapshot) {
                                  final targetFutureFailed =
                                      snapshot.hasError ||
                                      (snapshot.connectionState ==
                                              ConnectionState.done &&
                                          snapshot.data == null);
                                  final target = snapshot.data;
                                  return ValueListenableBuilder<bool>(
                                    valueListenable: imageFailure,
                                    builder: (context, hasImageFailed, _) {
                                      final targetFailed =
                                          targetFutureFailed ||
                                          (hasImageFailed && target == null);
                                      return ValueListenableBuilder<double?>(
                                        valueListenable: imageAspectRatio,
                                        builder: (context, knownAspectRatio, _) {
                                          final aspectRatio =
                                              knownAspectRatio ?? 2 / 3;
                                          return ValueListenableBuilder<bool>(
                                            valueListenable:
                                                _imagePageGatePassed,
                                            builder: (context, pageReady, _) => Visibility(
                                              visible:
                                                  pageReady &&
                                                  (knownAspectRatio != null ||
                                                      hasImageFailed ||
                                                      targetFailed ||
                                                      attempt > 0),
                                              maintainSize: true,
                                              maintainAnimation: true,
                                              maintainState: true,
                                              child: Card(
                                                margin: EdgeInsets.zero,
                                                clipBehavior: Clip.antiAlias,
                                                shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        workCoverCompactRadius,
                                                      ),
                                                ),
                                                child: InkWell(
                                                  onTap: () =>
                                                      widget.onImageTap(file),
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .stretch,
                                                    children: [
                                                      WorkCoverClip(
                                                        cornerRadius:
                                                            workCoverCompactRadius,
                                                        child: AspectRatio(
                                                          aspectRatio:
                                                              aspectRatio,
                                                          child: targetFailed
                                                              ? Center(
                                                                  child: IconButton(
                                                                    tooltip: S
                                                                        .of(
                                                                          context,
                                                                        )
                                                                        .retry,
                                                                    icon: const Icon(
                                                                      Icons
                                                                          .broken_image_outlined,
                                                                    ),
                                                                    onPressed: () =>
                                                                        _retryImage(
                                                                          file,
                                                                        ),
                                                                  ),
                                                                )
                                                              : target == null
                                                              ? const TickerMode(
                                                                  enabled:
                                                                      false,
                                                                  child: Center(
                                                                    child:
                                                                        CircularProgressIndicator(),
                                                                  ),
                                                                )
                                                              : LayoutBuilder(
                                                                  builder: (context, _) => CachedImageWidget(
                                                                    key: ValueKey(
                                                                      attempt,
                                                                    ),
                                                                    imageUrl:
                                                                        target
                                                                            .url,
                                                                    hash: target
                                                                        .hash,
                                                                    workId: widget
                                                                        .workId,
                                                                    cacheWidth:
                                                                        _imageCacheWidth!,
                                                                    fadeInDuration:
                                                                        Duration
                                                                            .zero,
                                                                    fadeOutDuration:
                                                                        Duration
                                                                            .zero,
                                                                    onRetry: () =>
                                                                        _retryImage(
                                                                          file,
                                                                        ),
                                                                    onAspectRatio: (ratio) {
                                                                      if (mounted &&
                                                                          _shouldPrepareImageTab &&
                                                                          _currentImagePage.contains(
                                                                            file,
                                                                          ) &&
                                                                          _imageAspectRatios[file] ==
                                                                              imageAspectRatio &&
                                                                          imageAspectRatio.value !=
                                                                              ratio) {
                                                                        imageAspectRatio.value =
                                                                            ratio;
                                                                      }
                                                                    },
                                                                    onImageError: () {
                                                                      if (mounted &&
                                                                          _shouldPrepareImageTab &&
                                                                          _currentImagePage.contains(
                                                                            file,
                                                                          ) &&
                                                                          _imageFailures[file] ==
                                                                              imageFailure) {
                                                                        imageFailure.value =
                                                                            true;
                                                                      }
                                                                    },
                                                                  ),
                                                                ),
                                                        ),
                                                      ),
                                                      Padding(
                                                        padding:
                                                            const EdgeInsets.all(
                                                              8,
                                                            ),
                                                        child: Text(
                                                          _displayName(
                                                            FileTreeUtils.titleOf(
                                                              file,
                                                            ),
                                                          ),
                                                          style: Theme.of(context)
                                                              .textTheme
                                                              .titleSmall
                                                              ?.copyWith(
                                                                fontWeight:
                                                                    FontWeight
                                                                        .bold,
                                                                height: 1.1,
                                                                fontSize:
                                                                    MediaQuery.orientationOf(
                                                                          context,
                                                                        ) ==
                                                                        Orientation
                                                                            .landscape
                                                                    ? 14.5
                                                                    : 12,
                                                              ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      );
                                    },
                                  );
                                },
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              );
            },
          ),
          if (_images.length > _imagesPerPage)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: PaginationBar(
                  currentPage: _imagePage,
                  pageSize: _imagesPerPage,
                  totalCount: _images.length,
                  hasMore: _imagePage * _imagesPerPage < _images.length,
                  isLoading: false,
                  onPreviousPage: _imagePage > 1
                      ? () => _changeImagePage(_imagePage - 1)
                      : null,
                  onNextPage: _imagePage * _imagesPerPage < _images.length
                      ? () => _changeImagePage(_imagePage + 1)
                      : null,
                  onGoToPage: _changeImagePage,
                ),
              ),
            ),
        ],
      ),
      overlay: loading
          ? ColoredBox(
              color: Theme.of(context).scaffoldBackgroundColor,
              child: const Center(
                child: CircularProgressIndicator(
                  key: ValueKey('work-resource-images-loading'),
                ),
              ),
            )
          : const SizedBox.shrink(),
    );
  }

  void _changeImagePage(int page) {
    if (page < 1 || page > _maxImagePage || page == _imagePage) return;
    _imagePrefetchQueue.update(
      items: const [],
      visible: const [],
      active: false,
    );
    setState(() {
      _imagePage = page;
      _imagePageGatePassed.value = false;
    });
    _session.resetScrollOffset(WorkResourceTab.images);
    unawaited(_scrollToResourceTop(animate: true));
  }

  double? _tryResourceScrollOffset() {
    final position = _verticalPosition;
    final renderObject = _resourceGroupKey.currentContext?.findRenderObject();
    if (position == null ||
        !position.hasContentDimensions ||
        renderObject == null) {
      return null;
    }
    final viewport = RenderAbstractViewport.maybeOf(renderObject);
    if (viewport == null) return null;
    final resourceTop = viewport.getOffsetToReveal(renderObject, 0).offset;
    return position.pixels - resourceTop;
  }

  double _resourceScrollOffset() => _tryResourceScrollOffset() ?? 0;

  Future<void> _restoreResourceOffset(
    WorkResourceTab tab,
    int generation,
  ) async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || generation != _tabMotionGeneration) return;
    final position = _verticalPosition;
    final renderObject = _resourceGroupKey.currentContext?.findRenderObject();
    final viewport = renderObject == null
        ? null
        : RenderAbstractViewport.maybeOf(renderObject);
    if (position != null &&
        position.hasContentDimensions &&
        renderObject != null &&
        viewport != null) {
      final resourceTop = viewport.getOffsetToReveal(renderObject, 0).offset;
      final offset =
          (resourceTop +
                  (_unpinnedTransitionOffset ??
                      _session.scrollOffsetFor(tab) ??
                      0))
              .clamp(position.minScrollExtent, position.maxScrollExtent)
              .toDouble();
      if (position.pixels != offset) position.jumpTo(offset);
    }
    if (generation == _tabMotionGeneration && mounted) {
      setState(() {
        _transitionSource = null;
        _motionTarget = null;
        _unpinnedTransitionOffset = null;
      });
    }
  }

  Future<void> _scrollToResourceTop({bool animate = false}) async {
    await WidgetsBinding.instance.endOfFrame;
    final groupContext = _resourceGroupKey.currentContext;
    if (!mounted || groupContext == null || !groupContext.mounted) {
      return;
    }
    await Scrollable.ensureVisible(
      groupContext,
      alignment: 0,
      duration: animate && !MediaQuery.disableAnimationsOf(groupContext)
          ? UiMotion.travel
          : Duration.zero,
      curve: UiMotion.curve,
    );
  }

  void _retryImage(dynamic file) {
    setState(() {
      _imageFailures[file]?.value = false;
      _imageTargets.remove(file);
      _resolvedImageTargets.remove(file);
      _imageTargetSignals[file]?.value = null;
      _imageAttempts[file] = (_imageAttempts[file] ?? 0) + 1;
    });
    _scheduleImageInspection();
  }
}

String _leadingEllipsisText(
  BuildContext context,
  String text,
  TextStyle style,
  double maxWidth,
) {
  if (text.isEmpty || maxWidth <= 0) return '';
  if (!maxWidth.isFinite) return text;

  final defaultStyle = DefaultTextStyle.of(context);
  final effectiveStyle = defaultStyle.style.merge(style);
  final textScaler = MediaQuery.textScalerOf(context);
  final textDirection = Directionality.of(context);
  final locale = Localizations.maybeLocaleOf(context);

  double widthOf(String value) {
    final painter = TextPainter(
      text: TextSpan(text: value, style: effectiveStyle),
      textDirection: textDirection,
      textScaler: textScaler,
      locale: locale,
      textHeightBehavior: defaultStyle.textHeightBehavior,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  if (widthOf(text) <= maxWidth) return text;

  const ellipsis = '…';
  if (widthOf(ellipsis) > maxWidth) return '';

  final separator = text.lastIndexOf('/');
  final head = separator < 0 ? '' : text.substring(0, separator + 1);
  final tail = separator < 0 ? text : text.substring(separator + 1);
  var result = ellipsis;

  if (widthOf('$ellipsis$tail') <= maxWidth) {
    result = '$ellipsis$tail';
    final headCharacters = head.characters.toList(growable: false);
    var low = 0;
    var high = headCharacters.length;
    while (low <= high) {
      final middle = (low + high) ~/ 2;
      final candidate =
          '$ellipsis${headCharacters.skip(headCharacters.length - middle).join()}$tail';
      if (widthOf(candidate) <= maxWidth) {
        result = candidate;
        low = middle + 1;
      } else {
        high = middle - 1;
      }
    }
    return result;
  }

  final tailCharacters = tail.characters.toList(growable: false);
  var low = 0;
  var high = tailCharacters.length;
  while (low <= high) {
    final middle = (low + high) ~/ 2;
    final candidate =
        '$ellipsis${tailCharacters.skip(tailCharacters.length - middle).join()}';
    if (widthOf(candidate) <= maxWidth) {
      result = candidate;
      low = middle + 1;
    } else {
      high = middle - 1;
    }
  }
  return result;
}

class _ResourceTabsHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _ResourceTabsHeaderDelegate({
    required this.tabBar,
    required this.backgroundColor,
  });

  final TabBar tabBar;
  final Color backgroundColor;

  @override
  double get minExtent => tabBar.preferredSize.height;

  @override
  double get maxExtent => tabBar.preferredSize.height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => SizedBox.expand(
    child: Material(
      color: backgroundColor,
      child: Padding(padding: _resourcePagePadding, child: tabBar),
    ),
  );

  @override
  bool shouldRebuild(_ResourceTabsHeaderDelegate oldDelegate) =>
      tabBar != oldDelegate.tabBar ||
      backgroundColor != oldDelegate.backgroundColor;
}

class _SliverLoadingOverlay extends MultiChildRenderObjectWidget {
  _SliverLoadingOverlay({
    required Widget sliver,
    required this.loading,
    required Widget overlay,
  }) : super(children: [sliver, overlay]);

  final bool loading;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSliverLoadingOverlay(loading);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSliverLoadingOverlay renderObject,
  ) {
    renderObject.loading = loading;
  }
}

class _SliverLoadingOverlayParentData extends SliverPhysicalParentData
    with ContainerParentDataMixin<RenderObject> {}

class _RenderSliverLoadingOverlay extends RenderSliver
    with
        ContainerRenderObjectMixin<
          RenderObject,
          _SliverLoadingOverlayParentData
        > {
  _RenderSliverLoadingOverlay(this._loading);

  bool _loading;

  set loading(bool value) {
    if (_loading == value) return;
    _loading = value;
    markNeedsLayout();
    markNeedsSemanticsUpdate();
  }

  RenderSliver get _sliver => firstChild! as RenderSliver;
  RenderBox get _overlay => childAfter(_sliver)! as RenderBox;

  @override
  void setupParentData(RenderObject child) {
    if (child.parentData is! _SliverLoadingOverlayParentData) {
      child.parentData = _SliverLoadingOverlayParentData();
    }
  }

  @override
  void performLayout() {
    final sliver = _sliver;
    sliver.layout(constraints, parentUsesSize: true);
    final sliverGeometry = sliver.geometry!;
    geometry = sliverGeometry;
    (_parentData(sliver)).paintOffset = Offset.zero;

    final overlay = _overlay;
    if (!_loading || sliverGeometry.scrollOffsetCorrection != null) {
      overlay.layout(BoxConstraints.tight(Size.zero));
      _parentData(overlay).paintOffset = Offset.zero;
      return;
    }

    final size = constraints.axis == Axis.vertical
        ? Size(constraints.crossAxisExtent, sliverGeometry.paintExtent)
        : Size(sliverGeometry.paintExtent, constraints.crossAxisExtent);
    overlay.layout(BoxConstraints.tight(size), parentUsesSize: true);
    _parentData(overlay).paintOffset = Offset.zero;
  }

  _SliverLoadingOverlayParentData _parentData(RenderObject child) =>
      child.parentData! as _SliverLoadingOverlayParentData;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (geometry?.visible != true) return;
    final child = _loading ? _overlay : _sliver;
    context.paintChild(child, offset + _parentData(child).paintOffset);
  }

  @override
  bool hitTestChildren(
    SliverHitTestResult result, {
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) =>
      !_loading &&
      _sliver.hitTest(
        result,
        mainAxisPosition: mainAxisPosition,
        crossAxisPosition: crossAxisPosition,
      );

  @override
  bool hitTestSelf({
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) => _loading;

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    visitor(_loading ? _overlay : _sliver);
  }

  @override
  double childMainAxisPosition(covariant RenderObject child) => 0;

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    _parentData(child).applyPaintTransform(transform);
  }
}
