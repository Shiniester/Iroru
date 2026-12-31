import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';

import '../../l10n/app_localizations.dart';
import '../models/audio_source.dart';
import '../models/search_type.dart';
import '../models/search_query.dart';
import '../models/search_scope_session.dart';
import '../models/sort_options.dart';
import '../providers/auth_provider.dart';
import '../providers/audio_source_provider.dart';
import '../providers/collection_layout_provider.dart';
import '../providers/my_reviews_provider.dart';
import '../providers/unified_search_history_provider.dart';
import '../providers/works_provider.dart' show LayoutType;
import '../utils/l10n_extensions.dart';
import '../utils/server_utils.dart';
import '../utils/snackbar_util.dart';
import '../utils/tag_localizer.dart';
import '../utils/subtitle_filter.dart';
import '../utils/ui_tokens.dart';
import '../services/log_service.dart';
import '../widgets/scrollable_appbar.dart';
import '../widgets/download_fab.dart';
import '../widgets/floating_feed_toolbar.dart';
import '../widgets/material_popup_surface.dart';
import '../widgets/search_condition_chip.dart';
import '../widgets/search_history_section.dart';
import '../widgets/search_input_decoration.dart';
import '../widgets/search_options_button.dart';
import '../widgets/sort_dialog.dart';
import 'search_result_screen.dart';
import 'scoped_search_result_screen.dart';

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({
    super.key,
    this.showBackButton = false,
    this.scope,
    this.source,
    this.progressFilter,
    this.initialKeyword,
    this.initialSearchParams,
    this.initialSortOption,
    this.initialSortDirection,
    this.initialSubtitleFilter = 0,
  });

  final bool showBackButton;
  final SearchScope? scope;
  final AudioSource? source;
  final String? progressFilter;
  final String? initialKeyword;
  final Map<String, dynamic>? initialSearchParams;
  final SortOrder? initialSortOption;
  final SortDirection? initialSortDirection;
  final int initialSubtitleFilter;

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen>
    with AutomaticKeepAliveClientMixin, SingleTickerProviderStateMixin {
  late final AnimationController _conditionsReveal;
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  final _conditionsScrollController = ScrollController(); // 用于搜索条件横向滚动
  final List<SearchCondition> _searchConditions = [];
  final SearchScopeSession _scopeSession = SearchScopeSession();
  late final UnifiedSearchHistorySession _historySession;
  Key _autocompleteKey = UniqueKey(); // 用于强制刷新 Autocomplete
  String _activeKeyword = '';
  Map<String, dynamic>? _activeSearchParams;
  SearchQuery? _activeScopedQuery;
  SortOrder _activeSortOption = SortOrder.release;
  SortDirection _activeSortDirection = SortDirection.desc;
  int _activeSubtitleFilter = 0;
  int _searchRevision = 0;
  bool _hasSubmittedSearch = false;
  bool _isSubmittingHighlightedSuggestion = false;
  bool _showHistory = false;
  bool _didRestoreInitialQuery = false;

  SearchType _currentSearchType = SearchType.keyword;
  bool _isExcludeMode = false; // 是否处于反选（排除）模式
  double _minRate = 0;
  AgeRating _ageRating = AgeRating.all;
  SalesRange _salesRange = SalesRange.all;

  // 建议列表数据（使用原始 JSON 以保留 count 字段）
  List<Map<String, dynamic>> _allTags = [];
  List<Map<String, dynamic>> _allVas = [];
  List<Map<String, dynamic>> _allCircles = [];
  bool _isLoadingSuggestions = false;
  String? _suggestionError;
  CancelToken? _suggestionCancelToken;
  int _suggestionRequestId = 0;

  @override
  bool get wantKeepAlive => true; // 保持状态不被销毁

  @override
  void initState() {
    super.initState();
    _historySession = UnifiedSearchHistorySession(
      ref.read(unifiedSearchHistoryProvider.notifier),
    );
    _activeSortOption = widget.initialSortOption ?? SortOrder.release;
    _activeSortDirection = widget.initialSortDirection ?? SortDirection.desc;
    _activeSubtitleFilter = widget.initialSubtitleFilter;
    _conditionsReveal = AnimationController(
      vsync: this,
      duration: UiMotion.reveal,
    );
    _loadSuggestions();
  }

  @override
  void dispose() {
    _conditionsReveal.dispose();
    _conditionsScrollController.dispose();
    _searchFocusNode.dispose();
    _searchController.dispose();
    _suggestionCancelToken?.cancel();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_didRestoreInitialQuery &&
        (widget.initialKeyword != null || widget.initialSearchParams != null)) {
      _didRestoreInitialQuery = true;
      _restoreQuery(
        keyword: widget.initialKeyword ?? '',
        searchParams: widget.initialSearchParams,
        sortOption: widget.initialSortOption,
        sortDirection: widget.initialSortDirection,
        subtitleFilter: widget.initialSubtitleFilter,
      );
      _updateConditionsReveal();
      _hasSubmittedSearch = true;
      _searchRevision++;
      _activeKeyword = widget.initialKeyword ?? '';
      _activeSearchParams = widget.initialSearchParams;
      if (widget.scope != null && widget.scope != SearchScope.globalWorks) {
        _activeScopedQuery = _buildScopedQuery(_searchConditions);
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(
          _historySession.submit(
            _historyContext,
            _historyPayload(
              keyword: _activeKeyword,
              searchParams: _activeSearchParams ?? const {},
              conditions: _searchConditions,
            ),
          ),
        );
      });
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _conditionsReveal.value = _hasSelectedFilters ? 1 : 0;
    }
  }

  bool get _hasSelectedFilters =>
      _searchConditions.isNotEmpty ||
      _minRate > 0 ||
      _ageRating != AgeRating.all ||
      _salesRange != SalesRange.all;

  void _updateConditionsReveal() {
    final target = _hasSelectedFilters ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _conditionsReveal.value = target;
    } else {
      _conditionsReveal.animateTo(
        target,
        duration: UiMotion.reveal,
        curve: UiMotion.curve,
      );
    }
  }

  // 加载建议数据
  Future<void> _loadSuggestions() async {
    final requestId = ++_suggestionRequestId;
    _suggestionCancelToken?.cancel();
    _suggestionCancelToken = null;
    final searchType = _currentSearchType;
    final isJapanese = _isJapaneseGlobalSearch;
    if (searchType == SearchType.keyword || searchType == SearchType.rjNumber) {
      _isLoadingSuggestions = false;
      _suggestionError = null;
      return;
    }

    if (!mounted) return;
    final cancelToken = CancelToken();
    _suggestionCancelToken = cancelToken;
    setState(() {
      _isLoadingSuggestions = true;
      _suggestionError = null;
    });

    try {
      final api = ref.read(kikoeruApiServiceProvider);
      if (isJapanese) {
        final data = await api.getSearchCatalog(
          searchType,
          cancelToken: cancelToken,
        );
        if (!_isCurrentSuggestionRequest(requestId, searchType, isJapanese)) {
          return;
        }
        final catalog = List<Map<String, dynamic>>.from(data)
          ..sort((a, b) => (b['count'] ?? 0).compareTo(a['count'] ?? 0));
        switch (searchType) {
          case SearchType.tag:
            _allTags = catalog;
            break;
          case SearchType.va:
            _allVas = catalog;
            break;
          case SearchType.circle:
            _allCircles = catalog;
            break;
          case SearchType.keyword:
          case SearchType.rjNumber:
            break;
        }
      } else {
        switch (searchType) {
          case SearchType.tag:
            if (_allTags.isEmpty) {
              final data = await api.getAllTags(cancelToken: cancelToken);
              if (!_isCurrentSuggestionRequest(
                requestId,
                searchType,
                isJapanese,
              )) {
                return;
              }
              _allTags = List<Map<String, dynamic>>.from(data);
              _allTags.sort(
                (a, b) => (b['count'] ?? 0).compareTo(a['count'] ?? 0),
              );
            }
            break;
          case SearchType.va:
            if (_allVas.isEmpty) {
              final data = await api.getAllVas(cancelToken: cancelToken);
              if (!_isCurrentSuggestionRequest(
                requestId,
                searchType,
                isJapanese,
              )) {
                return;
              }
              _allVas = List<Map<String, dynamic>>.from(data);
              _allVas.sort(
                (a, b) => (b['count'] ?? 0).compareTo(a['count'] ?? 0),
              );
            }
            break;
          case SearchType.circle:
            if (_allCircles.isEmpty) {
              final data = await api.getAllCircles(cancelToken: cancelToken);
              if (!_isCurrentSuggestionRequest(
                requestId,
                searchType,
                isJapanese,
              )) {
                return;
              }
              _allCircles = List<Map<String, dynamic>>.from(data);
              _allCircles.sort(
                (a, b) => (b['count'] ?? 0).compareTo(a['count'] ?? 0),
              );
            }
            break;
          case SearchType.keyword:
          case SearchType.rjNumber:
            break;
        }
      }

      // 数据加载完成后刷新 Autocomplete
      if (!_isCurrentSuggestionRequest(requestId, searchType, isJapanese)) {
        return;
      }
      final restoreFocus = _searchFocusNode.hasFocus;
      setState(() {
        _autocompleteKey = UniqueKey();
      });
      if (restoreFocus) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _searchFocusNode.requestFocus();
          _refreshAutocomplete();
        });
      }
    } catch (e) {
      if (!mounted || requestId != _suggestionRequestId) return;
      logOutput('加载建议列表失败: $e');
      setState(() => _suggestionError = e.toString());
    } finally {
      if (mounted && requestId == _suggestionRequestId) {
        setState(() => _isLoadingSuggestions = false);
      }
    }
  }

  bool _isCurrentSuggestionRequest(
    int requestId,
    SearchType type,
    bool isJapanese,
  ) =>
      mounted &&
      requestId == _suggestionRequestId &&
      _currentSearchType == type &&
      _isJapaneseGlobalSearch == isJapanese;

  void _loadSuggestionsIfNeeded() {
    final type = _currentSearchType;
    if (_isLoadingSuggestions ||
        type == SearchType.keyword ||
        type == SearchType.rjNumber) {
      return;
    }
    final hasSuggestions = switch (type) {
      SearchType.tag => _allTags.isNotEmpty,
      SearchType.va => _allVas.isNotEmpty,
      SearchType.circle => _allCircles.isNotEmpty,
      SearchType.keyword || SearchType.rjNumber => true,
    };
    if (!hasSuggestions) {
      unawaited(_loadSuggestions());
    } else if (_searchController.text.isEmpty) {
      _refreshAutocomplete();
    }
  }

  void _refreshAutocomplete() {
    final value = _searchController.value;
    final affinity = value.selection.affinity == TextAffinity.upstream
        ? TextAffinity.downstream
        : TextAffinity.upstream;
    _searchController.value = value.copyWith(
      selection: value.selection.copyWith(affinity: affinity),
    );
  }

  bool get _isJapaneseGlobalSearch =>
      (widget.scope == null || widget.scope == SearchScope.globalWorks) &&
      _searchSource == AudioSource.jpAsmr;

  AudioSource? get _pinnedSource {
    final sourceName =
        widget.source?.name ??
        widget.initialSearchParams?['source']?.toString();
    for (final source in AudioSource.values) {
      if (source.name == sourceName) return source;
    }
    return null;
  }

  AudioSource get _searchSource =>
      _pinnedSource ?? ref.read(audioSourceProvider);

  List<_SearchSuggestion> _searchSuggestions(String query) {
    final source = switch (_currentSearchType) {
      SearchType.tag => _allTags,
      SearchType.va => _allVas,
      SearchType.circle => _allCircles,
      _ => const <Map<String, dynamic>>[],
    };
    final normalizedQuery = query.trim().toLowerCase();
    return [
      for (final item in source)
        if (item['name'] != null || item['title'] != null)
          _suggestionFromItem(item),
    ].where((suggestion) {
      return normalizedQuery.isEmpty ||
          suggestion.searchNames.any(
            (name) => name.toLowerCase().contains(normalizedQuery),
          );
    }).toList();
  }

  _SearchSuggestion _suggestionFromItem(Map<String, dynamic> item) {
    final name = (item['name'] ?? item['title']).toString();
    final id = item['id'];
    final rawNames = item['names'];
    final names = rawNames is Map
        ? {
            for (final entry in rawNames.entries)
              if (entry.value is String)
                entry.key.toString(): entry.value as String,
          }
        : const <String, String>{};
    final localizedName = _currentSearchType == SearchType.tag && id is int
        ? TagLocalizer.localize(
            id,
            name,
            Localizations.localeOf(context),
            names: names,
          )
        : name;
    final count = item['count'];
    return _SearchSuggestion(
      name: name,
      value: _isJapaneseGlobalSearch ? name : localizedName,
      localizedName: localizedName,
      searchNames: {name, localizedName, ...names.values}.toList(),
      count: count is num ? count.toInt() : 0,
    );
  }

  void _addSearchCondition({
    _SearchSuggestion? suggestion,
    bool submit = false,
  }) {
    final isDirectoryType =
        _currentSearchType == SearchType.tag ||
        _currentSearchType == SearchType.va ||
        _currentSearchType == SearchType.circle;
    final input = _searchController.text.trim();
    var selectedSuggestion = suggestion;
    if (selectedSuggestion == null &&
        _isJapaneseGlobalSearch &&
        isDirectoryType) {
      final matches = _searchSuggestions(input)
          .where(
            (candidate) => candidate.searchNames.any(
              (name) => name.trim().toLowerCase() == input.toLowerCase(),
            ),
          )
          .toList();
      if (matches.length == 1) selectedSuggestion = matches.single;
    }
    final value = selectedSuggestion?.value ?? input;
    if (value.isEmpty) {
      SnackBarUtil.showWarning(context, S.of(context).enterSearchContent);
      return;
    }

    final wasEmpty = _searchConditions.isEmpty;
    final condition = SearchCondition(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      type: _isJapaneseGlobalSearch && isDirectoryType
          ? SearchType.keyword
          : _currentSearchType,
      value: value,
      isExclude: !_isJapaneseGlobalSearch && _isExcludeMode,
    );
    final conditions = [..._searchConditions, condition];
    setState(() {
      _searchConditions.add(condition);
      _searchController.clear();
      _autocompleteKey = UniqueKey();
      // 添加后重置为正选模式
      _isExcludeMode = false;
    });

    if (wasEmpty) _updateConditionsReveal();
    // 取消焦点，关闭下拉框
    FocusScope.of(context).unfocus();

    // 自动滚动到最新添加的标签位置
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _conditionsScrollController.hasClients) {
        final target = _conditionsScrollController.position.maxScrollExtent;
        if (MediaQuery.disableAnimationsOf(context)) {
          _conditionsScrollController.jumpTo(target);
        } else {
          _conditionsScrollController.animateTo(
            target,
            duration: UiMotion.reveal,
            curve: Curves.easeOutCubic,
          );
        }
      }
    });
    if (submit || _hasSubmittedSearch) {
      _performSearch(conditions: conditions, manual: submit);
    }
  }

  void _removeSearchCondition(String id) {
    final conditions = _searchConditions
        .where((condition) => condition.id != id)
        .toList();
    setState(() {
      _searchConditions
        ..clear()
        ..addAll(conditions);
    });
    if (_searchConditions.isEmpty) _updateConditionsReveal();
    if (_hasSubmittedSearch) _performSearch(conditions: conditions);
  }

  Future<void> _performSearch({
    List<SearchCondition>? conditions,
    Map<String, dynamic>? searchParamsOverride,
    bool manual = false,
    bool includeInput = true,
    bool updateHistory = true,
    SortOrder? sortOption,
    SortDirection? sortDirection,
    int? subtitleFilter,
    AgeRating? ageRating,
    bool allowEmptyKeyword = false,
  }) async {
    final nextSortOption = sortOption ?? _activeSortOption;
    final nextSortDirection = sortDirection ?? _activeSortDirection;
    final nextSubtitleFilter = subtitleFilter ?? _activeSubtitleFilter;
    final nextAgeRating = ageRating ?? _ageRating;
    final effectiveConditions = List<SearchCondition>.of(
      conditions ?? _searchConditions,
    );
    final input = includeInput ? _searchController.text.trim() : '';
    final isDirectoryType =
        _currentSearchType == SearchType.tag ||
        _currentSearchType == SearchType.va ||
        _currentSearchType == SearchType.circle;
    if (input.isNotEmpty) {
      effectiveConditions.add(
        SearchCondition(
          id: 'input-${DateTime.now().microsecondsSinceEpoch}',
          type: _isJapaneseGlobalSearch && isDirectoryType
              ? SearchType.keyword
              : _currentSearchType,
          value: input,
          isExclude: !_isJapaneseGlobalSearch && _isExcludeMode,
        ),
      );
    }

    final hasAdvancedFilter =
        _minRate > 0 ||
        nextAgeRating != AgeRating.all ||
        _salesRange != SalesRange.all;
    if (effectiveConditions.isEmpty &&
        !hasAdvancedFilter &&
        !allowEmptyKeyword) {
      if (_hasSubmittedSearch && !manual) {
        setState(() {
          _hasSubmittedSearch = false;
          _activeKeyword = '';
          _activeSearchParams = null;
          _activeScopedQuery = null;
        });
        return;
      }
      SnackBarUtil.showWarning(
        context,
        S.of(context).addAtLeastOneSearchCondition,
      );
      return;
    }

    final searchKeyword = _searchKeyword(
      effectiveConditions,
      ageRating: nextAgeRating,
    );
    final searchParams = searchParamsOverride == null
        ? <String, dynamic>{
            'keyword': searchKeyword,
            'conditions': effectiveConditions.map(_conditionToJson).toList(),
            if (_pinnedSource != null || _isJapaneseGlobalSearch)
              'source': _searchSource.name,
            'minRate': _minRate,
            'ageRating': nextAgeRating.localizedLabel(context),
            'ageRatingValue': nextAgeRating.value,
            'salesRange': _salesRange.localizedLabel(context),
            'salesRangeValue': _salesRange.value,
          }
        : Map<String, dynamic>.from(searchParamsOverride);
    if (searchParamsOverride == null) {
      if (_minRate <= 0) searchParams.remove('minRate');
      if (nextAgeRating == AgeRating.all) {
        searchParams.remove('ageRating');
        searchParams.remove('ageRatingValue');
      }
      if (_salesRange == SalesRange.all) {
        searchParams.remove('salesRange');
        searchParams.remove('salesRangeValue');
      }
    }

    final payload = _historyPayload(
      keyword: searchKeyword,
      searchParams: searchParams,
      conditions: effectiveConditions,
      sortOption: nextSortOption,
      sortDirection: nextSortDirection,
      subtitleFilter: nextSubtitleFilter,
      ageRating: nextAgeRating,
    );

    setState(() {
      _activeKeyword = searchKeyword;
      _activeSearchParams = searchParams;
      _activeSortOption = nextSortOption;
      _activeSortDirection = nextSortDirection;
      _activeSubtitleFilter = nextSubtitleFilter;
      _ageRating = nextAgeRating;
      _hasSubmittedSearch = true;
      _showHistory = false;
      _searchRevision++;
      if (widget.scope != null && widget.scope != SearchScope.globalWorks) {
        _activeScopedQuery = _buildScopedQuery(effectiveConditions);
      }
    });
    if (ageRating != null) _updateConditionsReveal();
    FocusScope.of(context).unfocus();

    if (manual) {
      unawaited(_historySession.submit(_historyContext, payload));
    } else if (updateHistory) {
      unawaited(_historySession.update(_historyContext, payload));
    }
  }

  String _searchKeyword(
    List<SearchCondition> conditions, {
    AgeRating? ageRating,
  }) {
    final effectiveAgeRating = ageRating ?? _ageRating;
    final parts = [
      for (final condition in conditions)
        if (condition.sourcePath == null) condition.toSearchString(),
      if (_minRate > 0) '\$rate:${_minRate.toInt()}\$',
      if (!_isJapaneseGlobalSearch &&
          effectiveAgeRating != AgeRating.all &&
          effectiveAgeRating.value.isNotEmpty)
        '\$age:${effectiveAgeRating.value}\$',
      if (_salesRange != SalesRange.all && _salesRange.value > 0)
        '\$sell:${_salesRange.value}\$',
    ];
    return parts.join(' ');
  }

  Map<String, dynamic> _conditionToJson(SearchCondition condition) => {
    'type': condition.type.localizedLabel(context),
    'searchType': condition.type.name,
    'value': condition.value,
    'isExclude': condition.isExclude,
    if (condition.sourcePath != null) 'sourcePath': condition.sourcePath,
  };

  SearchQuery _buildScopedQuery(List<SearchCondition> conditions) =>
      SearchQuery(
        scope: widget.scope!,
        conditions: conditions,
        minRate: _minRate,
        ageRating: _ageRating,
        salesRange: _salesRange,
        progressFilter: widget.progressFilter,
      );

  Map<String, Object?> _historyPayload({
    required String keyword,
    required Map<String, dynamic> searchParams,
    required List<SearchCondition> conditions,
    SortOrder? sortOption,
    SortDirection? sortDirection,
    int? subtitleFilter,
    AgeRating? ageRating,
  }) {
    final effectiveAgeRating = ageRating ?? _ageRating;
    final labels = [
      ...conditions.map((condition) {
        final prefix = condition.isExclude
            ? '${S.of(context).excludeMode} '
            : '';
        final value = condition.type == SearchType.rjNumber
            ? 'RJ${condition.value}'
            : condition.type == SearchType.tag
            ? TagLocalizer.localizeByName(
                condition.value,
                Localizations.localeOf(context),
              )
            : condition.value;
        return '$prefix${condition.type.localizedLabel(context)}: $value';
      }),
      if (_isJapaneseGlobalSearch &&
          (effectiveAgeRating != AgeRating.all || conditions.isEmpty))
        '${S.of(context).ageRatingLabel}: ${effectiveAgeRating.localizedLabel(context)}',
    ].join(', ');
    return {
      'keyword': keyword,
      'displayText': labels.isEmpty ? keyword : labels,
      'searchParams': searchParams,
      'conditions': conditions.map(_conditionToJson).toList(),
      if (_minRate > 0) 'minRate': _minRate,
      'ageRatingValue': effectiveAgeRating.value,
      'salesRangeValue': _salesRange.value,
      'sortOption': (sortOption ?? _activeSortOption).name,
      'sortDirection': (sortDirection ?? _activeSortDirection).name,
      'subtitleFilter': subtitleFilter ?? _activeSubtitleFilter,
    };
  }

  UnifiedSearchHistoryContext get _historyContext {
    final scope = widget.scope;
    var entryScope = 'global-works';
    if (scope != null && scope != SearchScope.globalWorks) {
      entryScope = '${scope.name}|${widget.progressFilter ?? ''}';
      if (scope == SearchScope.onlineMarks) {
        final auth = ref.read(authProvider);
        entryScope +=
            '|${auth.host ?? ''}|${auth.currentUser?.id ?? ''}|${auth.currentUser?.name ?? ''}';
      }
    }
    return UnifiedSearchHistoryContext(
      contentType: 'audio',
      entryScope: entryScope,
      source: _searchSource.name,
    );
  }

  void _onResultSortRequested(SortOrder option, SortDirection direction) {
    unawaited(
      _performSearch(
        sortOption: option,
        sortDirection: direction,
        manual: !_hasSubmittedSearch,
      ),
    );
  }

  void _onResultSubtitleFilterRequested(int subtitleFilter) {
    unawaited(
      _performSearch(
        subtitleFilter: subtitleFilter,
        manual: !_hasSubmittedSearch,
      ),
    );
  }

  void _onResultAgeRatingRequested(AgeRating ageRating) {
    if (_ageRating == ageRating) return;
    unawaited(
      _performSearch(
        ageRating: ageRating,
        manual: !_hasSubmittedSearch,
        allowEmptyKeyword: _isJapaneseGlobalSearch,
      ),
    );
  }

  void _onOnlineAccountChanged() {
    if (!_hasSubmittedSearch || widget.scope != SearchScope.onlineMarks) return;
    unawaited(
      _historySession.replay(
        context: _historyContext,
        payload: _historyPayload(
          keyword: _activeKeyword,
          searchParams: _activeSearchParams ?? const {},
          conditions: _searchConditions,
        ),
      ),
    );
  }

  void _clearSearch() {
    final wasActive = _hasSubmittedSearch;
    setState(() {
      _searchController.clear();
      _searchConditions.clear();
      _currentSearchType = SearchType.keyword;
      _isExcludeMode = false;
      _minRate = 0;
      _ageRating = AgeRating.all;
      _salesRange = SalesRange.all;
      _activeKeyword = '';
      _activeSearchParams = null;
      _activeScopedQuery = null;
      _hasSubmittedSearch = false;
      _activeSubtitleFilter = 0;
      _activeSortOption = widget.initialSortOption ?? SortOrder.release;
      _activeSortDirection = widget.initialSortDirection ?? SortDirection.desc;
      _autocompleteKey = UniqueKey();
    });
    if (_conditionsReveal.value != 0) _updateConditionsReveal();
    if (wasActive) _loadSuggestions();
  }

  void _restoreQuery({
    required String keyword,
    required Map<String, dynamic>? searchParams,
    SortOrder? sortOption,
    SortDirection? sortDirection,
    int subtitleFilter = 0,
  }) {
    final paramsConditions = searchParams?['conditions'];
    final rawConditions = paramsConditions is List
        ? paramsConditions
        : const [];
    final conditions = <SearchCondition>[];
    for (final value in rawConditions) {
      if (value is! Map) continue;
      final row = Map<String, dynamic>.from(value);
      final typeName = row['searchType']?.toString();
      final typeLabel = row['type']?.toString();
      final type = SearchType.values.firstWhere(
        (candidate) =>
            candidate.name == typeName ||
            candidate.value == typeName ||
            candidate.localizedLabel(context) == typeLabel,
        orElse: () {
          final sourcePath = row['sourcePath'] as String?;
          if (sourcePath == null) return SearchType.keyword;
          return sourcePath.startsWith('/category/')
              ? SearchType.circle
              : SearchType.tag;
        },
      );
      final conditionValue = row['value']?.toString() ?? '';
      if (conditionValue.isEmpty) continue;
      conditions.add(
        SearchCondition(
          id: 'restored-${conditions.length}',
          type: type,
          value: conditionValue,
          isExclude: row['isExclude'] == true,
          sourcePath: row['sourcePath'] as String?,
        ),
      );
    }
    if (conditions.isEmpty && searchParams != null) {
      final metadataType = searchParams.containsKey('tagId')
          ? SearchType.tag
          : searchParams.containsKey('vaId')
          ? SearchType.va
          : searchParams.containsKey('circleId')
          ? SearchType.circle
          : null;
      final metadataName = switch (metadataType) {
        SearchType.tag => searchParams['tagName'],
        SearchType.va => searchParams['vaName'],
        SearchType.circle => searchParams['circleName'],
        _ => null,
      };
      if (metadataType != null && metadataName != null) {
        conditions.add(
          SearchCondition(
            id: 'restored-metadata',
            type: metadataType,
            value: metadataName.toString(),
          ),
        );
      }
    }
    final hasMetadataId =
        searchParams?.containsKey('tagId') == true ||
        searchParams?.containsKey('vaId') == true ||
        searchParams?.containsKey('circleId') == true;
    if (conditions.isEmpty &&
        !hasMetadataId &&
        _isJapaneseGlobalSearch &&
        keyword.trim().isNotEmpty) {
      conditions.add(
        SearchCondition(
          id: 'restored-jp-keyword',
          type: SearchType.keyword,
          value: keyword.trim(),
        ),
      );
    }
    final ageValue =
        searchParams?['ageRatingValue'] ?? searchParams?['ageRating'];
    final salesValue =
        searchParams?['salesRangeValue'] ?? searchParams?['salesRange'];
    _searchController.clear();
    _searchConditions
      ..clear()
      ..addAll(conditions);
    final restoredType = conditions.isEmpty
        ? SearchType.keyword
        : conditions.last.type;
    _currentSearchType =
        _isJapaneseGlobalSearch &&
            (restoredType == SearchType.tag ||
                restoredType == SearchType.va ||
                restoredType == SearchType.circle)
        ? SearchType.keyword
        : restoredType;
    _isExcludeMode = false;
    _minRate = _isJapaneseGlobalSearch
        ? 0
        : (searchParams?['minRate'] as num?)?.toDouble() ?? 0;
    _ageRating = AgeRating.values.firstWhere(
      (rating) =>
          (!_isJapaneseGlobalSearch ||
              rating == AgeRating.all ||
              rating == AgeRating.general) &&
          (rating.value == ageValue ||
              rating.localizedLabel(context) == ageValue ||
              rating.label == ageValue),
      orElse: () => AgeRating.all,
    );
    _salesRange = SalesRange.values.firstWhere(
      (range) =>
          !_isJapaneseGlobalSearch &&
          (range.value.toString() == salesValue?.toString() ||
              range.localizedLabel(context) == salesValue ||
              range.label == salesValue),
      orElse: () => SalesRange.all,
    );
    _activeSortOption = _isJapaneseGlobalSearch
        ? SortOrder.release
        : sortOption ?? widget.initialSortOption ?? SortOrder.release;
    _activeSortDirection = _isJapaneseGlobalSearch
        ? SortDirection.desc
        : sortDirection ?? widget.initialSortDirection ?? SortDirection.desc;
    _activeSubtitleFilter = _isJapaneseGlobalSearch ? 0 : subtitleFilter;
    _autocompleteKey = UniqueKey();
  }

  Future<void> _restoreHistory(UnifiedSearchHistoryEntry entry) async {
    final payload = Map<String, dynamic>.from(entry.payload);
    final params = payload['searchParams'];
    final searchParams = params is Map
        ? Map<String, dynamic>.from(params)
        : <String, dynamic>{};
    if (payload['minRate'] != null) {
      searchParams.putIfAbsent('minRate', () => payload['minRate']);
    }
    if (payload['ageRatingValue'] != null) {
      searchParams.putIfAbsent(
        'ageRatingValue',
        () => payload['ageRatingValue'],
      );
    }
    if (payload['salesRangeValue'] != null) {
      searchParams.putIfAbsent(
        'salesRangeValue',
        () => payload['salesRangeValue'],
      );
    }
    final rawSortOption = payload['sortOption'];
    final rawSortDirection = payload['sortDirection'];
    final sortOption = SortOrder.values.firstWhere(
      (value) => value.name == rawSortOption,
      orElse: () => SortOrder.release,
    );
    final sortDirection = SortDirection.values.firstWhere(
      (value) => value.name == rawSortDirection,
      orElse: () => SortDirection.desc,
    );
    setState(() {
      _restoreQuery(
        keyword: payload['keyword']?.toString() ?? '',
        searchParams: searchParams,
        sortOption: sortOption,
        sortDirection: sortDirection,
        subtitleFilter: payload['subtitleFilter'] as int? ?? 0,
      );
    });
    _updateConditionsReveal();
    final restoredKeyword = payload['keyword']?.toString() ?? '';
    await _historySession.replay(
      context: _historyContext,
      payload: _historyPayload(
        keyword: restoredKeyword,
        searchParams: searchParams,
        conditions: _searchConditions,
      ),
      entry: entry,
    );
    if (!mounted) return;
    unawaited(
      _performSearch(
        conditions: _searchConditions,
        searchParamsOverride: searchParams,
        includeInput: false,
        updateHistory: false,
        allowEmptyKeyword: _isJapaneseGlobalSearch,
      ),
    );
  }

  String _searchScopeLabel(BuildContext context) {
    final s = S.of(context);
    return switch (widget.scope!) {
      SearchScope.globalWorks => s.navHome,
      SearchScope.onlineMarks => () {
        final filter = widget.progressFilter;
        if (filter == null || filter.isEmpty) return s.onlineMarks;
        return MyReviewFilter.values
            .firstWhere(
              (value) => value.value == filter,
              orElse: () => MyReviewFilter.all,
            )
            .localizedLabel(context);
      }(),
      SearchScope.history => s.historyRecord,
      SearchScope.localFavorites => s.localFavorites,
      SearchScope.playlists => s.playlists,
      SearchScope.downloads => s.downloaded,
    };
  }

  @override
  Widget build(BuildContext context) {
    super.build(context); // 必须调用以保持状态
    ref.watch(
      authProvider.select(
        (value) => (value.host, value.currentUser?.id, value.currentUser?.name),
      ),
    );
    ref.listen(
      authProvider.select(
        (value) => (value.host, value.currentUser?.id, value.currentUser?.name),
      ),
      (previous, next) {
        if (previous != null && previous != next) _onOnlineAccountChanged();
      },
    );
    ref.listen<AudioSource>(audioSourceProvider, (previous, next) {
      if (previous == next) return;
      if (_pinnedSource != null ||
          (widget.scope != null && widget.scope != SearchScope.globalWorks)) {
        return;
      }
      final shouldRerun = _hasSubmittedSearch;
      if (next == AudioSource.jpAsmr) {
        setState(() {
          _allTags = [];
          _allVas = [];
          _allCircles = [];
          _currentSearchType = SearchType.keyword;
          _searchConditions.removeWhere(
            (condition) =>
                condition.type != SearchType.keyword &&
                condition.type != SearchType.rjNumber,
          );
          _minRate = 0;
          _ageRating = AgeRating.all;
          _salesRange = SalesRange.all;
          _isExcludeMode = false;
          _activeSortOption = SortOrder.release;
          _activeSortDirection = SortDirection.desc;
          _activeSubtitleFilter = 0;
        });
      } else if (previous == AudioSource.jpAsmr) {
        setState(() {
          _allTags = [];
          _allVas = [];
          _allCircles = [];
          _searchConditions.removeWhere(
            (condition) =>
                condition.type != SearchType.keyword &&
                condition.type != SearchType.rjNumber,
          );
          if (_currentSearchType == SearchType.tag ||
              _currentSearchType == SearchType.va ||
              _currentSearchType == SearchType.circle) {
            _currentSearchType = SearchType.keyword;
          }
          _isExcludeMode = false;
          _minRate = 0;
          _ageRating = AgeRating.all;
          _salesRange = SalesRange.all;
          _activeSortOption = SortOrder.release;
          _activeSortDirection = SortDirection.desc;
          _activeSubtitleFilter = 0;
        });
      } else {
        setState(() {
          _allTags = [];
          _allVas = [];
          _allCircles = [];
        });
        _loadSuggestions();
        if (shouldRerun) _performSearch();
        return;
      }
      _updateConditionsReveal();
      _loadSuggestions();
      if (shouldRerun) _performSearch();
    });
    final currentSource = _pinnedSource ?? ref.watch(audioSourceProvider);
    final isJapaneseGlobalSearch =
        (widget.scope == null || widget.scope == SearchScope.globalWorks) &&
        currentSource == AudioSource.jpAsmr;
    final theme = Theme.of(context);
    final resultLayoutType = ref.watch(audioLayoutProvider);
    return GestureDetector(
      // 点击任何地方（包括 AppBar）都取消焦点，关闭下拉框
      onTap: () {
        FocusScope.of(context).unfocus();
      },
      child: Scaffold(
        floatingActionButton: const DownloadFab(),
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(kToolbarHeight),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final title =
                  widget.scope == null ||
                      widget.scope == SearchScope.globalWorks
                  ? S.of(context).search
                  : S.of(context).searchInScope(_searchScopeLabel(context));
              final titleWidth = TextPainter.computeWidth(
                text: TextSpan(
                  text: title,
                  style:
                      (theme.appBarTheme.titleTextStyle ??
                              theme.textTheme.titleLarge)
                          ?.merge(UiTextStyles.pageTitle),
                ),
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
                locale: Localizations.maybeLocaleOf(context),
                maxLines: 1,
              );
              final titleSpacing = widget.showBackButton
                  ? 0.0
                  : theme.appBarTheme.titleSpacing ??
                        NavigationToolbar.kMiddleSpacing;
              final availableWidth =
                  (constraints.maxWidth -
                          MediaQuery.paddingOf(context).horizontal -
                          (widget.showBackButton ? 48 : 0) -
                          titleSpacing * 2)
                      .clamp(0.0, constraints.maxWidth);
              final minActionsWidth = availableWidth < 40
                  ? availableWidth
                  : 40.0;
              final maxActionsWidth =
                  (availableWidth - titleWidth.ceilToDouble() - 8).clamp(
                    minActionsWidth,
                    availableWidth,
                  );
              final scrollBehavior = ScrollConfiguration.of(context);
              return FocusTraversalGroup(
                policy: ReadingOrderTraversalPolicy(
                  requestFocusCallback:
                      (node, {alignment, alignmentPolicy, duration, curve}) =>
                          FocusTraversalPolicy.defaultTraversalRequestFocusCallback(
                            node,
                            alignment: 0.5,
                            alignmentPolicy:
                                ScrollPositionAlignmentPolicy.explicit,
                            duration: duration,
                            curve: curve,
                          ),
                ),
                child: ScrollableAppBar(
                  centerTitle: false,
                  leadingWidth: 48,
                  titleSpacing: widget.showBackButton ? 0 : null,
                  title: Text(
                    title,
                    style: UiTextStyles.pageTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  leading: widget.showBackButton
                      ? IconButton(
                          tooltip: S.of(context).back,
                          icon: const Icon(Icons.arrow_back),
                          visualDensity: const VisualDensity(horizontal: -2),
                          onPressed: () => Navigator.of(context).maybePop(),
                        )
                      : null,
                  automaticallyImplyLeading: false,
                  clipBehavior: Clip.none,
                  actions: [
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: maxActionsWidth),
                      child: ScrollConfiguration(
                        behavior: scrollBehavior.copyWith(
                          dragDevices: {
                            ...scrollBehavior.dragDevices,
                            PointerDeviceKind.mouse,
                          },
                        ),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          reverse: true,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                key: const ValueKey(
                                  'audio-search-layout-toggle',
                                ),
                                tooltip: _layoutActionLabel(resultLayoutType),
                                icon: Icon(_layoutIcon(resultLayoutType)),
                                visualDensity: const VisualDensity(
                                  horizontal: -2,
                                ),
                                onPressed: () => ref
                                    .read(audioLayoutProvider.notifier)
                                    .cycle(),
                              ),
                              if ((widget.scope == null ||
                                  widget.scope == SearchScope.globalWorks)) ...[
                                if (!isJapaneseGlobalSearch)
                                  IconButton(
                                    key: const ValueKey(
                                      'audio-search-subtitle-toggle',
                                    ),
                                    tooltip: SubtitleFilterMode.fromValue(
                                      _activeSubtitleFilter,
                                    ).localizedTooltip(context),
                                    icon: Icon(
                                      _activeSubtitleFilter ==
                                              SubtitleFilterMode
                                                  .withSubtitles
                                                  .value
                                          ? Icons.closed_caption
                                          : Icons.closed_caption_disabled,
                                    ),
                                    visualDensity: const VisualDensity(
                                      horizontal: -2,
                                    ),
                                    onPressed: () =>
                                        _onResultSubtitleFilterRequested(
                                          SubtitleFilterMode.fromValue(
                                            _activeSubtitleFilter,
                                          ).next.value,
                                        ),
                                  ),
                                IconButton(
                                  key: const ValueKey(
                                    'audio-search-sort-button',
                                  ),
                                  tooltip: S.of(context).sort,
                                  icon: const Icon(Icons.sort),
                                  visualDensity: const VisualDensity(
                                    horizontal: -2,
                                  ),
                                  onPressed: _showResultSortDialog,
                                ),
                              ],
                              if (!isJapaneseGlobalSearch)
                                SearchOptionsButton(
                                  key: const ValueKey(
                                    'audio-search-advanced-filter',
                                  ),
                                  icon: Icons.tune,
                                  tooltip: S.of(context).advancedFilter,
                                  contentBuilder: (_, setDialogState) =>
                                      Consumer(
                                        builder: (context, ref, _) => Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: _buildAdvancedFilterSections(
                                            setDialogState,
                                            isOfficialServer:
                                                ServerUtils.isOfficialServer(
                                                  ref.watch(authProvider).host,
                                                ),
                                          ),
                                        ),
                                      ),
                                ),
                              IconButton(
                                key: const ValueKey(
                                  'audio-search-history-toggle',
                                ),
                                tooltip: _showHistory
                                    ? S.of(context).close
                                    : S.of(context).searchHistory,
                                icon: const Icon(Icons.history),
                                visualDensity: const VisualDensity(
                                  horizontal: -2,
                                ),
                                onPressed: () => setState(
                                  () => _showHistory = !_showHistory,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        resizeToAvoidBottomInset: true, // 自动调整以避免键盘遮挡
        body: LayoutBuilder(
          builder: (context, constraints) => Column(
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: constraints.maxHeight * .6,
                ),
                child: SingleChildScrollView(
                  key: const ValueKey('audio-search-top-controls'),
                  primary: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 8, bottom: 4),
                          child: Row(
                            children: [
                              Expanded(child: _buildSearchInput()),
                              IconButton(
                                key: const ValueKey('audio-search-submit'),
                                tooltip: S.of(context).search,
                                onPressed: () {
                                  if (_isJapaneseGlobalSearch &&
                                      (_currentSearchType == SearchType.tag ||
                                          _currentSearchType == SearchType.va ||
                                          _currentSearchType ==
                                              SearchType.circle) &&
                                      _searchController.text
                                          .trim()
                                          .isNotEmpty) {
                                    _addSearchCondition(submit: true);
                                  } else {
                                    _performSearch(manual: true);
                                  }
                                },
                                icon: const Icon(Icons.search),
                              ),
                            ],
                          ),
                        ),
                        _buildSearchTypeControls(
                          theme,
                          isJapaneseGlobalSearch: isJapaneseGlobalSearch,
                        ),
                        _buildSearchConditionsSection(theme),
                      ],
                    ),
                  ),
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: _hasSubmittedSearch
                    ? IndexedStack(
                        index: _showHistory ? 1 : 0,
                        children: [
                          _buildActiveResults(),
                          SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                            child: _buildHistorySection(),
                          ),
                        ],
                      )
                    : SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                        child: _buildHistorySection(),
                      ),
              ),
            ],
          ),
        ),
      ), // Scaffold 的闭合
    ); // GestureDetector 的闭合
  }

  Widget _buildSearchInput() {
    final isDirectoryType =
        _currentSearchType == SearchType.tag ||
        _currentSearchType == SearchType.va ||
        _currentSearchType == SearchType.circle;
    return Row(
      children: [
        Expanded(
          child: isDirectoryType
              ? Autocomplete<_SearchSuggestion>(
                  displayStringForOption: (option) => option.display,
                  focusNode: _searchFocusNode,
                  key: _autocompleteKey,
                  optionsBuilder: (value) => _searchSuggestions(value.text),
                  optionsMaxHeight: 300,
                  textEditingController: _searchController,
                  optionsViewBuilder: (context, onSelected, options) {
                    final highlightedIndex = AutocompleteHighlightedOption.of(
                      context,
                    );
                    return Align(
                      alignment: Alignment.topLeft,
                      child: MaterialPopupSurface(
                        maxHeight: 300,
                        child: ListView.builder(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          shrinkWrap: true,
                          itemCount: options.length,
                          itemBuilder: (context, index) {
                            final option = options.elementAt(index);
                            return Semantics(
                              button: true,
                              child: InkWell(
                                key: ValueKey(option.value),
                                onTap: () => onSelected(option),
                                child: Container(
                                  color: highlightedIndex == index
                                      ? Theme.of(context).focusColor
                                      : null,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 12,
                                  ),
                                  child: Text(option.display),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    );
                  },
                  onSelected: (suggestion) => _addSearchCondition(
                    suggestion: suggestion,
                    submit: _isSubmittingHighlightedSuggestion,
                  ),
                  fieldViewBuilder: (
                    context,
                    controller,
                    focusNode,
                    onFieldSubmitted,
                  ) {
                    if (controller.text != _searchController.text) {
                      controller.value = _searchController.value;
                    }
                    return Focus(
                      canRequestFocus: false,
                      onKeyEvent: (_, event) {
                        if (event is KeyDownEvent &&
                            event.logicalKey == LogicalKeyboardKey.escape) {
                          focusNode.unfocus();
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      child: TextField(
                        controller: controller,
                        focusNode: focusNode,
                        decoration: searchInputDecoration(
                          hintText: _currentSearchType.localizedHint(context),
                          prefixText: _currentSearchType == SearchType.rjNumber
                              ? 'RJ'
                              : null,
                          suffixIcon: _searchInputSuffix(),
                        ),
                        onTap: _loadSuggestionsIfNeeded,
                        textInputAction: TextInputAction.search,
                        onChanged: (_) =>
                            _searchController.value = controller.value,
                        onSubmitted: (_) {
                          if (!_isJapaneseGlobalSearch) {
                            _performSearch(manual: true);
                            return;
                          }
                          final conditionCount = _searchConditions.length;
                          _isSubmittingHighlightedSuggestion = true;
                          try {
                            onFieldSubmitted();
                          } finally {
                            _isSubmittingHighlightedSuggestion = false;
                          }
                          if (_searchConditions.length == conditionCount) {
                            if (_searchController.text.trim().isNotEmpty) {
                              _addSearchCondition(submit: true);
                            } else {
                              _performSearch(manual: true);
                            }
                          }
                        },
                      ),
                    );
                  },
                )
              : TextField(
                  controller: _searchController,
                  decoration: searchInputDecoration(
                    hintText: _currentSearchType.localizedHint(context),
                    prefixText: _currentSearchType == SearchType.rjNumber
                        ? 'RJ'
                        : null,
                    suffixIcon: _searchInputSuffix(),
                  ),
                  onTap: _loadSuggestionsIfNeeded,
                  keyboardType: _currentSearchType == SearchType.rjNumber
                      ? TextInputType.number
                      : TextInputType.text,
                  inputFormatters: _currentSearchType == SearchType.rjNumber
                      ? [FilteringTextInputFormatter.digitsOnly]
                      : null,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _performSearch(manual: true),
                ),
        ),
        IconButton(
          tooltip: S.of(context).add,
          onPressed: _addSearchCondition,
          icon: const Icon(Icons.add),
        ),
      ],
    );
  }

  Widget _searchInputSuffix() => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (_isLoadingSuggestions)
        const Padding(
          padding: EdgeInsets.all(12),
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      IconButton(
        tooltip: S.of(context).clear,
        onPressed: _clearSearch,
        icon: const Icon(Icons.clear),
      ),
    ],
  );

  IconData _layoutIcon(LayoutType layoutType) => switch (layoutType) {
    LayoutType.bigGrid => Icons.grid_view,
    LayoutType.smallGrid => Icons.grid_on,
    LayoutType.list => Icons.view_list,
  };

  String _layoutActionLabel(LayoutType layoutType) => switch (layoutType) {
    LayoutType.bigGrid => S.of(context).switchToSmallGrid,
    LayoutType.smallGrid => S.of(context).switchToList,
    LayoutType.list => S.of(context).switchToLargeGrid,
  };

  void _showResultSortDialog() {
    showDialog(
      context: context,
      builder: (context) => _isJapaneseGlobalSearch
          ? SortOptionsDialog<SortOrder>(
              currentOption: _activeSortOption,
              currentDirection: _activeSortDirection,
              currentAgeRating: _ageRating,
              availableAgeRatings: const [AgeRating.all, AgeRating.general],
              availableOptions: const [SortOrder.release],
              labelBuilder: (option) => option.localizedLabel(context),
              onSort: (_, _, ageRating) =>
                  _onResultAgeRatingRequested(ageRating),
              showSortOptions: false,
              filledSelection: true,
            )
          : CommonSortDialog(
              currentOption: _activeSortOption,
              currentDirection: _activeSortDirection,
              availableOptions: SortOrder.values
                  .where(
                    (option) =>
                        option != SortOrder.nsfw &&
                        option != SortOrder.updatedAt,
                  )
                  .toList(),
              onSort: _onResultSortRequested,
              autoClose: true,
            ),
    );
  }

  Widget _buildSearchTypeControls(
    ThemeData theme, {
    required bool isJapaneseGlobalSearch,
  }) {
    final isDirectoryType =
        _currentSearchType == SearchType.tag ||
        _currentSearchType == SearchType.va ||
        _currentSearchType == SearchType.circle;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          key: const ValueKey('audio-search-type-row'),
          height: 48,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: SearchType.values
                  .map((type) => _buildSearchTypeButton(type, theme))
                  .toList(),
            ),
          ),
        ),
        if (!isJapaneseGlobalSearch && isDirectoryType)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Icon(
                  _isExcludeMode
                      ? Icons.remove_circle_outline
                      : Icons.info_outline,
                  size: 14,
                  color: _isExcludeMode
                      ? theme.colorScheme.error
                      : theme.colorScheme.primary,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    _isExcludeMode
                        ? '${S.of(context).excludeMode}: ${_currentSearchType.localizedLabel(context)}'
                        : S
                              .of(context)
                              .includeModeTapAgainHint(
                                _currentSearchType.localizedLabel(context),
                              ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: _isExcludeMode
                          ? theme.colorScheme.error
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (_suggestionError != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    S.of(context).loadFailed,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
                IconButton(
                  tooltip: S.of(context).retry,
                  onPressed: _loadSuggestions,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildActiveResults() {
    if (widget.scope != null && widget.scope != SearchScope.globalWorks) {
      return ScopedSearchResultScreen(
        query: _activeScopedQuery ?? _buildScopedQuery(_searchConditions),
        session: _scopeSession,
        embedded: true,
        queryRevision: _searchRevision,
      );
    }
    return SearchResultScreen(
      source: _pinnedSource,
      keyword: _activeKeyword,
      searchParams: _activeSearchParams,
      embedded: true,
      queryRevision: _searchRevision,
      initialSortOption: _activeSortOption,
      initialSortDirection: _activeSortDirection,
      initialSubtitleFilter: _activeSubtitleFilter,
      onSortRequested: _onResultSortRequested,
      onSubtitleFilterRequested: _onResultSubtitleFilterRequested,
    );
  }

  Widget _buildHistorySection() {
    final history = ref.watch(unifiedSearchHistoryProvider);
    final notifier = ref.read(unifiedSearchHistoryProvider.notifier);
    final context = _historyContext;
    return SearchHistorySection(
      entries: history.itemsFor(context),
      labelFor: (entry) {
        final displayText = entry.payload['displayText'];
        if (displayText is String && displayText.isNotEmpty) return displayText;
        return entry.payload['keyword']?.toString() ?? '';
      },
      onSelect: (entry) => unawaited(_restoreHistory(entry)),
      onRemove: (entry) => unawaited(notifier.remove(context, entry.id)),
      onClear: () => unawaited(notifier.clear(context)),
      isLoading: history.isLoading,
      canPersist: notifier.canPersist,
    );
  }

  Widget _buildSearchConditionsSection(ThemeData theme) {
    final hidden = !_hasSelectedFilters;
    final selectedChips = <Widget>[
      for (final condition in _searchConditions)
        SearchConditionChip(
          avatar: Icon(
            condition.isExclude
                ? Icons.remove_circle_outline
                : _getSearchTypeIcon(condition.type),
            size: UiIconSize.small,
          ),
          label:
              '${condition.type.localizedLabel(context)}: ${_conditionDisplayValue(condition)}',
          backgroundColor: condition.isExclude
              ? theme.colorScheme.errorContainer
              : theme.colorScheme.secondaryContainer,
          onDeleted: () => _removeSearchCondition(condition.id),
        ),
      if (_minRate > 0)
        SearchConditionChip(
          avatar: const Icon(Icons.star, size: UiIconSize.small),
          label:
              '${S.of(context).minRating}: ${S.of(context).minRatingStars(_minRate.toStringAsFixed(2))}',
          backgroundColor: theme.colorScheme.tertiaryContainer,
        ),
      if (_ageRating != AgeRating.all)
        SearchConditionChip(
          avatar: const Icon(Icons.shield, size: UiIconSize.small),
          label:
              '${S.of(context).ageRatingLabel}: ${_ageRating.localizedLabel(context)}',
          backgroundColor: theme.colorScheme.tertiaryContainer,
        ),
      if (_salesRange != SalesRange.all)
        SearchConditionChip(
          avatar: const Icon(Icons.trending_up, size: UiIconSize.small),
          label: '${S.of(context).salesLabel}: ${_salesRange.label}',
          backgroundColor: theme.colorScheme.tertiaryContainer,
        ),
    ];
    return ExcludeSemantics(
      excluding: hidden,
      child: IgnorePointer(
        ignoring: hidden,
        child: SizeTransition(
          key: const ValueKey('search-conditions-reveal'),
          sizeFactor: _conditionsReveal,
          alignment: Alignment.topCenter,
          child: FadeTransition(
            opacity: _conditionsReveal,
            child: SizedBox(
              height: MediaQuery.textScalerOf(context).scale(40),
              child: ListView.builder(
                controller: _conditionsScrollController,
                scrollDirection: Axis.horizontal,
                itemCount: selectedChips.length,
                itemBuilder: (context, index) {
                  return Padding(
                    padding: EdgeInsets.only(
                      right: index == selectedChips.length - 1 ? 0 : 6,
                    ),
                    child: selectedChips[index],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _conditionDisplayValue(SearchCondition condition) =>
      condition.type == SearchType.rjNumber
      ? 'RJ${condition.value}'
      : condition.type == SearchType.tag
      ? TagLocalizer.localizeByName(
          condition.value,
          Localizations.localeOf(context),
        )
      : condition.value;

  Widget _buildSearchTypeButton(SearchType type, ThemeData theme) {
    final supportsExclude =
        !_isJapaneseGlobalSearch &&
        (type == SearchType.tag ||
            type == SearchType.va ||
            type == SearchType.circle);
    final isCurrentType = _currentSearchType == type;
    final isExcluded = isCurrentType && _isExcludeMode && supportsExclude;
    final colors = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Semantics(
        selected: isCurrentType,
        button: true,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(UiRadii.capsule),
            onTap: () {
              setState(() {
                if (isCurrentType && supportsExclude) {
                  _isExcludeMode = !_isExcludeMode;
                } else {
                  _currentSearchType = type;
                  _isExcludeMode = false;
                  _searchController.clear();
                  _autocompleteKey = UniqueKey();
                }
              });
              if (!isCurrentType) _loadSuggestions();
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              height: UiControlSize.compact,
              padding: const EdgeInsets.symmetric(horizontal: UiSpacing.medium),
              decoration: BoxDecoration(
                color: isCurrentType
                    ? (isExcluded
                          ? colors.errorContainer
                          : colors.primaryContainer)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(UiRadii.capsule),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isCurrentType) ...[
                    Icon(
                      isExcluded ? Icons.remove_circle_outline : Icons.check,
                      size: UiIconSize.standard,
                      color: isExcluded
                          ? colors.onErrorContainer
                          : colors.primary,
                    ),
                    const SizedBox(width: UiSpacing.small),
                  ],
                  Text(
                    type.localizedLabel(context),
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: isCurrentType
                          ? (isExcluded
                                ? colors.onErrorContainer
                                : colors.primary)
                          : colors.onSurfaceVariant,
                      fontWeight: isCurrentType
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration _filterInputDecoration(
    ThemeData theme, {
    required String labelText,
    required Widget prefixIcon,
  }) {
    return InputDecoration(
      labelText: labelText,
      prefixIcon: prefixIcon,
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      filled: false,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
      labelStyle: theme.textTheme.labelMedium,
    );
  }

  void _handleFilterChange(VoidCallback change, StateSetter setDialogState) {
    setState(change);
    setDialogState(() {});
    _updateConditionsReveal();
    _performSearch(manual: !_hasSubmittedSearch);
  }

  List<Widget> _buildAdvancedFilterSections(
    StateSetter setDialogState, {
    required bool isOfficialServer,
  }) {
    final theme = Theme.of(context);
    final filterValueStyle = theme.textTheme.labelLarge?.copyWith(
      color: theme.colorScheme.onSurface,
      fontWeight: FontWeight.w500,
    );
    final supportsScopeFiltering =
        widget.scope != null && widget.scope != SearchScope.globalWorks;
    final supportsAdvancedFilters = isOfficialServer || supportsScopeFiltering;

    return [
      if (supportsAdvancedFilters) ...[
        Row(
          children: [
            const Icon(Icons.star, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${S.of(context).minRating}: ${S.of(context).minRatingStars(_minRate.toStringAsFixed(2))}',
                    style: theme.textTheme.bodyMedium,
                  ),
                  Slider(
                    value: _minRate,
                    min: 0,
                    max: 5,
                    divisions: 20,
                    label: _minRate.toStringAsFixed(2),
                    onChanged: (value) {
                      setState(() => _minRate = value);
                      setDialogState(() {});
                    },
                    onChangeEnd: (value) => _handleFilterChange(
                      () => _minRate = value,
                      setDialogState,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
      ],
      FloatingToolbarSurface(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: DropdownButtonFormField<AgeRating>(
          initialValue: _ageRating,
          isExpanded: true,
          decoration: _filterInputDecoration(
            theme,
            labelText: S.of(context).ageRatingLabel,
            prefixIcon: const Icon(Icons.shield),
          ),
          items: AgeRating.values
              .where(
                (rating) => supportsAdvancedFilters || rating != AgeRating.r15,
              )
              .map((rating) {
                return DropdownMenuItem(
                  value: rating,
                  child: Text(
                    rating.localizedLabel(context),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: filterValueStyle,
                  ),
                );
              })
              .toList(),
          style: filterValueStyle,
          menuMaxHeight: 300,
          onChanged: (value) => _handleFilterChange(
            () => _ageRating = value ?? AgeRating.all,
            setDialogState,
          ),
        ),
      ),
      if (supportsAdvancedFilters) ...[
        const SizedBox(height: 12),
        FloatingToolbarSurface(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: DropdownButtonFormField<SalesRange>(
            initialValue: _salesRange,
            isExpanded: true,
            decoration: _filterInputDecoration(
              theme,
              labelText: S.of(context).salesLabel,
              prefixIcon: const Icon(Icons.trending_up),
            ),
            items: SalesRange.values.map((range) {
              return DropdownMenuItem(
                value: range,
                child: Text(
                  range == SalesRange.all
                      ? S.of(context).salesRangeAll
                      : range.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: filterValueStyle,
                ),
              );
            }).toList(),
            style: filterValueStyle,
            menuMaxHeight: 300,
            onChanged: (value) => _handleFilterChange(
              () => _salesRange = value ?? SalesRange.all,
              setDialogState,
            ),
          ),
        ),
      ],
      const SizedBox(height: 12),
    ];
  }

  IconData _getSearchTypeIcon(SearchType type) {
    switch (type) {
      case SearchType.keyword:
        return Icons.search;
      case SearchType.rjNumber:
        return Icons.tag;
      case SearchType.tag:
        return Icons.label;
      case SearchType.circle:
        return Icons.group;
      case SearchType.va:
        return Icons.person;
    }
  }
}

class _SearchSuggestion {
  const _SearchSuggestion({
    required this.name,
    required this.value,
    required this.localizedName,
    required this.searchNames,
    required this.count,
  });

  final String name;
  final String value;
  final String localizedName;
  final List<String> searchNames;
  final int count;

  String get display => '$localizedName ($count)';
}
