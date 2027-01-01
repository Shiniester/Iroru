import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../../providers/audio_subtitle_generation_provider.dart';
import '../../providers/lyric_provider.dart';
import '../../providers/player_lyric_style_provider.dart';
import '../../providers/subtitle_search_query_provider.dart';
import '../../utils/snackbar_util.dart';
import '../audio_subtitle_generation_sheet.dart';
import '../lyric_translation_confirmation.dart';
import '../responsive_dialog.dart';
import 'lyric_display_widget.dart';
import 'player_glass_surface.dart';
import 'player_seek_preview.dart';
import 'player_subtitle_picker_sheet.dart';

class PlayerLyricsSurface extends ConsumerStatefulWidget {
  const PlayerLyricsSurface({
    super.key,
    required this.isWide,
    required this.onFullscreen,
    required this.translateButton,
    this.isActive = true,
    this.keepScrollActiveDuringPageDrag = false,
    this.seekingPosition,
    this.seekingPositionListenable,
    this.onDownload,
    this.onLongPress,
    this.scrollController,
    this.actionWidth,
    this.searchWidth,
    this.onTogglePlayback,
  });

  final bool isWide;
  final Duration? seekingPosition;
  final ValueListenable<PlayerSeekPreview?>? seekingPositionListenable;
  final VoidCallback onFullscreen;
  final Widget translateButton;
  final bool isActive;
  final bool keepScrollActiveDuringPageDrag;
  final VoidCallback? onDownload;
  final VoidCallback? onLongPress;
  final ScrollController? scrollController;
  final double? actionWidth;
  final double? searchWidth;
  final VoidCallback? onTogglePlayback;

  @override
  ConsumerState<PlayerLyricsSurface> createState() =>
      _PlayerLyricsSurfaceState();
}

class _PlayerLyricsSurfaceState extends ConsumerState<PlayerLyricsSurface>
    with SingleTickerProviderStateMixin {
  final FullLyricDisplayController _displayController =
      FullLyricDisplayController();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  late final AnimationController _searchRevealController;
  bool _searchControlsVisible = false;
  bool _searchSessionActive = false;
  bool _searchHighlightsVisible = false;
  bool _searchClosing = false;
  bool _skipNextAutoScrollResume = false;
  int _searchTransitionGeneration = 0;
  List<LyricSearchMatch> _matches = const [];
  int _matchCursor = -1;
  int _matchCenterGeneration = 0;
  int? _matchedLyricsSignature;
  double _currentVisibleBottomInset = 0;
  bool _startingSubtitleGeneration = false;

  Future<void> _openSubtitlePicker() async {
    final lyrics = ref.read(lyricControllerProvider);
    if (!lyrics.isLoading && lyrics.lyrics.isNotEmpty) {
      await showPlayerSubtitlePickerSheet(context);
      return;
    }
    if (_startingSubtitleGeneration) return;
    setState(() => _startingSubtitleGeneration = true);
    try {
      final started = await ref
          .read(audioSubtitleActionsProvider)
          .startCurrentTrack(
            beforeGenerate: () =>
                confirmLyricTranslationIfNeeded(context, forGeneration: true),
          );
      if (!mounted) return;
      setState(() => _startingSubtitleGeneration = false);
      if (started == true) {
        await showAudioSubtitleGenerationSheet(context);
      } else if (started == false) {
        await showPlayerSubtitlePickerSheet(context);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _startingSubtitleGeneration = false);
      SnackBarUtil.showError(context, error.toString());
    } finally {
      if (mounted && _startingSubtitleGeneration) {
        setState(() => _startingSubtitleGeneration = false);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _searchRevealController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 160),
      reverseDuration: const Duration(milliseconds: 140),
    );
  }

  @override
  void dispose() {
    _matchCenterGeneration++;
    _searchTransitionGeneration++;
    _searchRevealController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(lyricControllerProvider);
    final query = _searchController.text.trim();
    if (_searchHighlightsVisible && query.isNotEmpty) {
      final signature = _lyricTextSignature(state);
      if (_matchedLyricsSignature != signature) {
        _matchedLyricsSignature = signature;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              _searchHighlightsVisible &&
              _searchController.text.trim().isNotEmpty) {
            _updateMatches(ref.read(lyricControllerProvider));
          }
        });
      }
    }
    final mediaQuery = MediaQuery.of(context);
    const searchRowHeight = 56.0;
    const viewportClearance = 4.0;
    final keyboardInset = _searchSessionActive
        ? mediaQuery.viewInsets.bottom
        : 0.0;
    final keyboardLift = keyboardInset > mediaQuery.padding.bottom
        ? keyboardInset - mediaQuery.padding.bottom
        : 0.0;
    final controlsBottom = 14.0 + mediaQuery.padding.bottom;
    final selectedMatch = _matchCursor >= 0 && _matchCursor < _matches.length
        ? _matches[_matchCursor]
        : null;
    _completeSearchCloseWhenSettled(keyboardInset);
    final surface = RepaintBoundary(
      key: ValueKey('player-lyrics-surface-${widget.isWide}'),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final actionWidth = (widget.actionWidth ?? constraints.maxWidth)
              .clamp(0.0, constraints.maxWidth)
              .toDouble();
          final actionsPerRow = (actionWidth / 48).floor().clamp(1, 5).toInt();
          final actionRowHeight = 48.0 * (5 / actionsPerRow).ceil();
          final baseVisibleBottomInset =
              controlsBottom + actionRowHeight + viewportClearance;
          return AnimatedBuilder(
            animation: _searchRevealController,
            builder: (context, _) {
              final revealedSearchHeight =
                  searchRowHeight * _searchRevealController.value;
              final requestedViewportBottom =
                  controlsBottom +
                  keyboardLift +
                  actionRowHeight +
                  revealedSearchHeight +
                  viewportClearance;
              final lyricViewportBottom = requestedViewportBottom.clamp(
                0.0,
                (constraints.maxHeight - 1).clamp(0.0, double.infinity),
              );
              _currentVisibleBottomInset = lyricViewportBottom;
              final displayVisibleBottomInset = selectedMatch == null
                  ? baseVisibleBottomInset
                  : lyricViewportBottom;
              final lyricList = RepaintBoundary(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    FullLyricDisplay(
                      key: const PageStorageKey('player-full-lyrics-scroll'),
                      controller: _displayController,
                      scrollController: widget.scrollController,
                      seekingPosition: widget.seekingPosition,
                      seekingPositionListenable:
                          widget.seekingPositionListenable,
                      isActive:
                          widget.isActive ||
                          widget.keepScrollActiveDuringPageDrag,
                      isPageDragActive: widget.keepScrollActiveDuringPageDrag,
                      isPortrait: !widget.isWide,
                      onLongPress: widget.onLongPress,
                      suspendAutoScroll: _searchSessionActive,
                      searchMode: _searchHighlightsVisible,
                      searchQuery: _searchHighlightsVisible
                          ? _searchController.text
                          : '',
                      layoutSearchQuery: _searchSessionActive
                          ? _searchController.text
                          : null,
                      selectedSearchMatch: _searchHighlightsVisible
                          ? selectedMatch
                          : null,
                      contentWidth: (actionWidth - 24).clamp(
                        1.0,
                        double.infinity,
                      ),
                      visibleBottomInset: displayVisibleBottomInset,
                      snapOnAutoScrollResume: !_skipNextAutoScrollResume,
                      snapToCurrentOnFirstLayout: true,
                      onLineDoubleTap: widget.onTogglePlayback,
                      enableLineTapFeedback: true,
                      showPlaybackLineControls: true,
                    ),
                    if (state.isLoading)
                      const IgnorePointer(
                        child: Center(child: CircularProgressIndicator()),
                      ),
                  ],
                ),
              );
              final bottomControls = Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    key: ValueKey('lyric-bottom-queue-blank'),
                    width: double.infinity,
                    height: viewportClearance,
                  ),
                  Column(
                    key: const ValueKey('lyric-controls-keyboard-lift'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_searchControlsVisible)
                        SizeTransition(
                          sizeFactor: _searchRevealController,
                          alignment: Alignment.bottomCenter,
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: _buildSearchBar(context, state),
                          ),
                        ),
                      SizedBox(
                        key: const ValueKey('lyric-actions-width-boundary'),
                        width: actionWidth,
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          children: [
                            _ActionButton(
                              key: const ValueKey(
                                'lyric-subtitle-picker-button',
                              ),
                              icon: Icons.subtitles_outlined,
                              label: _startingSubtitleGeneration
                                  ? S.of(context).subtitleGenerationChecking
                                  : Localizations.of<S>(
                                          context,
                                          S,
                                        )?.playerSubtitleSelection ??
                                        _label(context, 'subtitleSelection'),
                              isLoading: _startingSubtitleGeneration,
                              onPressed: _startingSubtitleGeneration
                                  ? null
                                  : _openSubtitlePicker,
                            ),
                            _ActionButton(
                              key: const ValueKey('lyric-download-button'),
                              icon: Icons.download_outlined,
                              label: widget.onDownload == null
                                  ? _label(context, 'downloadUnavailable')
                                  : _label(context, 'download'),
                              onPressed: widget.onDownload,
                            ),
                            _ActionButton(
                              key: const ValueKey('lyric-fullscreen-button'),
                              icon: Icons.fullscreen,
                              label: _label(context, 'fullscreen'),
                              onPressed: state.lyrics.isEmpty
                                  ? null
                                  : widget.onFullscreen,
                            ),
                            Semantics(
                              key: const ValueKey('lyric-translate-button'),
                              label: _label(context, 'translate'),
                              button: true,
                              child: SizedBox(
                                width: 48,
                                child: widget.translateButton,
                              ),
                            ),
                            _ActionButton(
                              key: const ValueKey('lyric-search-button'),
                              icon: _searchControlsVisible
                                  ? Icons.close
                                  : Icons.search,
                              label: _label(context, 'search'),
                              onPressed: state.lyrics.isEmpty
                                  ? null
                                  : _toggleSearch,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              );
              return Stack(
                children: [
                  Positioned(
                    left: 0,
                    top: 0,
                    right: 0,
                    bottom: lyricViewportBottom,
                    child: RepaintBoundary(
                      child: ShaderMask(
                        key: const ValueKey('lyric-edge-fade-mask'),
                        blendMode: BlendMode.dstIn,
                        shaderCallback: (bounds) {
                          // Matching endpoints to the mask enables the native
                          // fast gradient; retain the helper's 2% minimum below.
                          if (bounds.height >= constraints.maxHeight * 0.02) {
                            return playerLyricEdgeFadeGradient(
                              bounds,
                            ).createShader(bounds);
                          }
                          final fullBounds = Rect.fromLTWH(
                            bounds.left,
                            bounds.top,
                            bounds.width,
                            constraints.maxHeight,
                          );
                          return playerLyricEdgeFadeGradient(
                            fullBounds,
                            visibleBottomInset: lyricViewportBottom,
                          ).createShader(fullBounds);
                        },
                        child: ClipRect(
                          key: const ValueKey('lyric-keyboard-safe-viewport'),
                          child: OverflowBox(
                            alignment: Alignment.topCenter,
                            minWidth: constraints.maxWidth,
                            maxWidth: constraints.maxWidth,
                            minHeight: constraints.maxHeight,
                            maxHeight: constraints.maxHeight,
                            child: SizedBox(
                              width: constraints.maxWidth,
                              height: constraints.maxHeight,
                              child: lyricList,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: controlsBottom,
                    child: Transform.translate(
                      key: const ValueKey('lyric-keyboard-controls-transform'),
                      offset: Offset(0, -keyboardLift),
                      child: RepaintBoundary(child: bottomControls),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
    // Hidden lyrics must not reclaim Android focus when an overlay closes.
    final excludeHiddenPage =
        !widget.isActive &&
        Theme.of(context).platform == TargetPlatform.android;
    return ExcludeFocus(
      excluding: excludeHiddenPage,
      child: ExcludeSemantics(excluding: excludeHiddenPage, child: surface),
    );
  }

  int _lyricTextSignature(LyricState state) {
    final lyrics = state.displayLyrics;
    return Object.hash(
      state.showTranslated,
      lyrics.length,
      Object.hashAll(lyrics.map((line) => line.text)),
    );
  }

  Widget _buildSearchBar(BuildContext context, LyricState state) {
    final countLabel = _matches.isEmpty
        ? '0/0'
        : '${_matchCursor + 1}/${_matches.length}';
    return Align(
      key: const ValueKey('lyric-search-center-boundary'),
      alignment: Alignment.center,
      child: SizedBox(
        key: const ValueKey('lyric-search-width-boundary'),
        width: widget.searchWidth ?? widget.actionWidth ?? double.infinity,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: PlayerTransientGlassSurface(
            borderRadius: BorderRadius.circular(14),
            child: Row(
              children: [
                const SizedBox(width: 12),
                const Icon(Icons.search, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    key: const ValueKey('lyric-search-field'),
                    controller: _searchController,
                    focusNode: _searchFocusNode,
                    textAlign: TextAlign.start,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: _label(context, 'searchHint'),
                      border: InputBorder.none,
                      isDense: true,
                    ),
                    onChanged: (_) => _handleQueryChanged(state),
                  ),
                ),
                Text(
                  countLabel,
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                IconButton(
                  tooltip: _label(context, 'previous'),
                  onPressed: _matches.isEmpty ? null : () => _moveMatch(-1),
                  icon: const Icon(Icons.keyboard_arrow_up),
                ),
                IconButton(
                  tooltip: _label(context, 'next'),
                  onPressed: _matches.isEmpty ? null : () => _moveMatch(1),
                  icon: const Icon(Icons.keyboard_arrow_down),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _toggleSearch() async {
    if (!_searchControlsVisible && !_searchSessionActive) {
      final generation = ++_searchTransitionGeneration;
      final rememberedQuery = ref.read(subtitleSearchQueryProvider);
      _searchController.value = TextEditingValue(
        text: rememberedQuery,
        selection: TextSelection.collapsed(offset: rememberedQuery.length),
      );
      setState(() {
        _searchControlsVisible = true;
        _searchSessionActive = true;
        _searchHighlightsVisible = true;
        _searchClosing = false;
      });
      _updateMatches(ref.read(lyricControllerProvider));
      _searchRevealController.stop();
      if (MediaQuery.disableAnimationsOf(context)) {
        _searchRevealController.value = 1;
      } else {
        unawaited(
          _searchRevealController.animateTo(
            1,
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
          ),
        );
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && generation == _searchTransitionGeneration) {
          _searchFocusNode.requestFocus();
        }
      });
      return;
    }
    if (_searchClosing) return;
    final generation = ++_searchTransitionGeneration;
    _searchClosing = true;
    _searchFocusNode.unfocus();
    _matchCenterGeneration++;
    setState(() {
      // Hide paint-only highlights immediately, but retain the search query,
      // measured line heights, and scroll anchor until both the search row and
      // keyboard have completely left the screen.
      _searchHighlightsVisible = false;
    });
    _searchRevealController.stop();
    if (MediaQuery.disableAnimationsOf(context)) {
      _searchRevealController.value = 0;
    } else {
      try {
        await _searchRevealController.animateTo(
          0,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeInCubic,
        );
      } catch (_) {
        return;
      }
    }
    if (!mounted || generation != _searchTransitionGeneration) return;
    setState(() {
      _searchControlsVisible = false;
    });
    _completeSearchCloseWhenSettled(MediaQuery.viewInsetsOf(context).bottom);
  }

  void _completeSearchCloseWhenSettled(double keyboardInset) {
    if (!_searchClosing ||
        _searchRevealController.value > 0.001 ||
        keyboardInset > 0.5) {
      return;
    }
    final generation = _searchTransitionGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          generation != _searchTransitionGeneration ||
          !_searchClosing ||
          _searchRevealController.value > 0.001 ||
          MediaQuery.viewInsetsOf(context).bottom > 0.5) {
        return;
      }
      setState(() {
        _skipNextAutoScrollResume = true;
        _searchSessionActive = false;
        _searchClosing = false;
        _searchController.clear();
        _matches = const [];
        _matchCursor = -1;
        _matchedLyricsSignature = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || generation != _searchTransitionGeneration) return;
        _skipNextAutoScrollResume = false;
        _displayController.centerCurrentIfOutside(
          visibleBottomInset: _currentVisibleBottomInset,
        );
      });
    });
  }

  void _updateMatches(LyricState state) {
    final query = _searchController.text;
    final matches = findLyricSearchMatches(state.displayLyrics, query);
    final playbackIndex = ref.read(currentLyricIndexProvider);
    final nextMatchIndex = matches.indexWhere(
      (match) => match.lineIndex > playbackIndex,
    );
    setState(() {
      _matches = matches;
      _matchCursor = matches.isEmpty
          ? -1
          : (nextMatchIndex < 0 ? 0 : nextMatchIndex);
      _matchedLyricsSignature = _lyricTextSignature(state);
    });
    if (matches.isNotEmpty) _centerSelectedMatch();
  }

  void _handleQueryChanged(LyricState state) {
    ref
        .read(subtitleSearchQueryProvider.notifier)
        .setQuery(_searchController.text);
    _updateMatches(state);
  }

  void _moveMatch(int delta) {
    if (_matches.isEmpty) return;
    setState(() {
      _matchCursor = (_matchCursor + delta) % _matches.length;
      if (_matchCursor < 0) _matchCursor += _matches.length;
    });
    _centerSelectedMatch();
  }

  void _centerSelectedMatch() {
    if (_matchCursor < 0 || _matchCursor >= _matches.length) return;
    final request = ++_matchCenterGeneration;
    final match = _matches[_matchCursor];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || request != _matchCenterGeneration) return;
      _displayController.centerOnMatch(
        match,
        visibleBottomInset: () => _currentVisibleBottomInset,
      );
    });
  }
}

Future<void> showPlayerLyricSettingsSheet(BuildContext context) {
  return showResponsiveBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => const _LyricSettingsSheet(),
  );
}

class _LyricSettingsSheet extends ConsumerWidget {
  const _LyricSettingsSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(playerLyricSettingsProvider);
    final controller = ref.read(playerLyricSettingsProvider.notifier);
    return BottomSheetMenu(
      children: [
        BottomSheetHeader(
          title:
              Localizations.of<S>(context, S)?.playerLyricViewSettings ??
              _label(context, 'lyricViewSettings'),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SettingSlider(
                label: _label(context, 'fontSize'),
                valueLabel: settings.fullActiveFontSize.toStringAsFixed(0),
                value: settings.fullActiveFontSize,
                min: 12,
                max: 32,
                divisions: 20,
                onChanged: controller.updateFullFontSize,
              ),
              _SettingSlider(
                label: _label(context, 'fontWeight'),
                valueLabel: settings.fullFontWeight.toString(),
                value: settings.fullFontWeight.toDouble(),
                min: 100,
                max: 900,
                divisions: 8,
                onChanged: (value) =>
                    controller.updateFullFontWeight(value.round()),
              ),
              _SettingSlider(
                label: _label(context, 'lineHeight'),
                valueLabel: settings.fullLineHeight.toStringAsFixed(1),
                value: settings.fullLineHeight,
                min: 1,
                max: 2.2,
                divisions: 12,
                onChanged: controller.updateFullLineHeight,
              ),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: controller.reset,
                  child: Text(_label(context, 'reset')),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SettingSlider extends StatelessWidget {
  const _SettingSlider({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });

  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(width: 76, child: Text(label)),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            label: valueLabel,
            onChanged: onChanged,
          ),
        ),
        SizedBox(width: 42, child: Text(valueLabel, textAlign: TextAlign.end)),
      ],
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.isLoading = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 48,
      child: IconButton(
        tooltip: label,
        onPressed: isLoading ? null : onPressed,
        icon: isLoading
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(icon),
      ),
    );
  }
}

String _label(BuildContext context, String key) {
  final zh = Localizations.localeOf(context).languageCode == 'zh';
  const zhLabels = <String, String>{
    'download': '下载',
    'subtitleSelection': '字幕选择',
    'lyricViewSettings': '字幕视图设置',
    'downloadUnavailable': '没有可保存的独立字幕源文件',
    'fullscreen': '全屏',
    'translate': '翻译',
    'search': '搜索',
    'searchHint': '搜索当前字幕',
    'previous': '上一个',
    'next': '下一个',
    'fontSize': '字号',
    'fontWeight': '字重',
    'lineHeight': '行高',
    'reset': '恢复默认',
  };
  const enLabels = <String, String>{
    'download': 'Download',
    'subtitleSelection': 'Select subtitles',
    'lyricViewSettings': 'Subtitle view settings',
    'downloadUnavailable': 'No standalone subtitle source is available',
    'fullscreen': 'Fullscreen',
    'translate': 'Translate',
    'search': 'Search',
    'searchHint': 'Search current subtitles',
    'previous': 'Previous',
    'next': 'Next',
    'fontSize': 'Size',
    'fontWeight': 'Weight',
    'lineHeight': 'Line height',
    'reset': 'Reset',
  };
  return (zh ? zhLabels : enLabels)[key] ?? key;
}
