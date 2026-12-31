import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../l10n/app_localizations.dart';
import '../../utils/snackbar_util.dart';
import '../../providers/works_provider.dart';
import '../../providers/local_favorites_provider.dart';
import '../../utils/collection_grid_layout.dart';
import '../../widgets/app_bottom_dock_transition.dart';
import '../../widgets/app_navigation_scope.dart';
import '../../widgets/async_state_view.dart';
import '../../widgets/global_audio_player_wrapper.dart';
import '../../widgets/local_favorite_button.dart';
import '../../widgets/media_source_menu.dart';
import '../../widgets/responsive_dialog.dart';
import '../../widgets/work_detail_route_readiness.dart';
import '../../widgets/work_detail/work_detail_section_title.dart';
import '../../widgets/work_detail/work_title_header.dart';
import '../jable_client.dart';
import '../missav_client.dart';
import '../missav_mirrors.dart';
import '../video_download_task.dart';
import '../video_downloads.dart';
import '../video_library.dart';
import '../video_models.dart';
import '../video_providers.dart';
import '../video_source_client.dart';
import '../video_player_platform.dart';
import 'video_account_screen.dart';
import 'jable_account_screen.dart';
import 'video_collection_view.dart';
import 'video_playback_panel.dart';
import 'video_screen.dart';

VideoVerificationRequired videoVerificationFor(
  VideoItem video,
  VideoVerificationRequired? current,
) =>
    current ??
    (video.sourceKey == 'jable'
        ? JableVerificationRequiredException(sourceUrl: video.pageUrl)
        : MissavVerificationRequiredException(sourceUrl: video.pageUrl));

Map<String, Object?> _videoHistoryDetails(VideoItem video) {
  final cover = stableVideoHistoryUrl(video.cover);
  final pageUrl = stableVideoHistoryUrl(video.pageUrl);
  return {
    'title': video.title,
    'sourceKey': video.sourceKey,
    'videoId': video.id,
    'storageKey': video.storageKey,
    if (cover != null) 'cover': cover,
    if (pageUrl != null) 'pageUrl': pageUrl,
    if (video.durationSeconds case final seconds? when seconds > 0)
      'durationMs': seconds * 1000,
  };
}

class VideoDetailsScreen extends ConsumerStatefulWidget {
  const VideoDetailsScreen({
    super.key,
    required this.video,
    this.downloadedTask,
    this.alternateVideo,
    this.sessionFactory,
    this.platformFactory,
    this.autoPlayVideo = false,
    this.searchCollectionKey,
  });

  final VideoItem video;
  final VideoDownloadTask? downloadedTask;
  final VideoItem? alternateVideo;
  final VideoPlaybackSessionFactory? sessionFactory;
  final VideoPlayerPlatform Function()? platformFactory;
  final bool autoPlayVideo;
  final String? searchCollectionKey;

  @override
  ConsumerState<VideoDetailsScreen> createState() => _VideoDetailsScreenState();
}

class _VideoDetailsScreenState extends ConsumerState<VideoDetailsScreen>
    with SingleTickerProviderStateMixin {
  final WorkDetailRouteReadiness _routeReadiness = WorkDetailRouteReadiness();
  late final MissavClient _client;
  late VideoSourceClient _sourceClient;
  late final VideoLibrary _library;
  late final VideoDownloads _downloads;
  VideoDetails? _details;
  VideoDownloadTask? _downloadedTask;
  VideoStream? _selectedStream;
  List<VideoItem>? _missavRelated;
  String? _missavRelatedVideoKey;
  int _missavRelatedRequestGeneration = 0;
  bool _missavRelatedLoading = false;
  bool _missavRelatedFailed = false;
  bool _loading = true;
  bool _favorite = false;
  bool _savingFavorite = false;
  bool _switchingSource = false;
  int _sourceSwitchGeneration = 0;
  Object? _error;
  VideoVerificationRequired? _verificationError;
  MissavVerificationRequiredException? _mediaVerification;
  bool _verifyingAccess = false;
  bool _accountChangedDuringVerification = false;
  int _loadGeneration = 0;
  CancelToken? _detailsRequestToken;
  VideoPlaybackSession? _preparedPlaybackSession;
  bool _accountWasLoggedIn = false;
  String? _accountName;
  late int _sessionGeneration;
  bool _fullscreen = false;
  late final AnimationController _fullscreenTransition = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
  );
  late final Animation<double> _fullscreenProgressAnimation =
      _fullscreenTransition.drive(CurveTween(curve: Curves.easeInOut));
  GlobalKey _playerKey = GlobalKey();
  final ScrollController _portraitDetailsController = ScrollController();
  final ScrollController _landscapeDetailsController = ScrollController();
  ({Size window, Size pane})? _inlineDetailsViewport;

  double get _fullscreenProgress => _fullscreenProgressAnimation.value;

  JableAccount? get _jableAccount => _sourceClient is JableClient
      ? (_sourceClient as JableClient).account
      : null;

  VideoDownloadTask? get _availableTask =>
      _downloads.forVideo(widget.video.storageKey) ??
      widget.downloadedTask ??
      _downloadedTask;

  VideoDownloadTask? get _completedDownloadTask {
    for (final task in [
      _downloads.forVideo(widget.video.storageKey),
      widget.downloadedTask,
      _downloadedTask,
    ]) {
      if (task?.status == VideoDownloadStatus.completed &&
          task?.localPath?.isNotEmpty == true) {
        return task;
      }
    }
    return null;
  }

  VideoItem get _favoriteVideo {
    final detailsVideo = _details?.video;
    return detailsVideo?.catalogNumber == null &&
            widget.video.catalogNumber != null
        ? widget.video
        : detailsVideo ?? widget.video;
  }

  VideoDetails _offlineDetails(VideoDownloadTask task) => VideoDetails(
    video: task.video,
    metadata: {
      if (task.video.sourceKey != 'jable' && task.video.releaseDate != null)
        S.of(context).releaseDateInfo: task.video.releaseDate!,
    },
  );

  // Keep the source chosen at load time when a background download completes.
  bool get _isOffline =>
      _downloadedTask?.status == VideoDownloadStatus.completed &&
      _downloadedTask?.localPath?.isNotEmpty == true;

  @override
  void initState() {
    super.initState();
    _client = ref.read(videoClientProvider);
    _sourceClient = ref.read(videoSourceClientProvider(widget.video.sourceKey));
    _library = ref.read(videoLibraryProvider);
    _downloads = ref.read(videoDownloadsProvider);
    _accountWasLoggedIn = _client.isLoggedIn;
    _accountName = _client.accountName;
    _sessionGeneration = _client.sessionGeneration;
    if (widget.video.sourceKey == 'missav') {
      _client.addListener(_onMissavClientChanged);
    }
    _jableAccount?.addListener(_onJableAccountChanged);
    _scheduleInitialize();
  }

  void _scheduleInitialize() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_initialize());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final windowSize = MediaQuery.sizeOf(context);
    final windowChanged =
        _inlineDetailsViewport != null &&
        _inlineDetailsViewport!.window != windowSize;
    if (windowChanged) {
      _inlineDetailsViewport = null;
    }
    if (windowChanged ||
        MediaQuery.orientationOf(context) != Orientation.landscape ||
        MediaQuery.disableAnimationsOf(context)) {
      final target = _fullscreen ? 1.0 : 0.0;
      if (_fullscreenTransition.value != target) {
        // The shell listens to this animation above the route.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _fullscreenTransition.value = _fullscreen ? 1 : 0;
        });
      }
    }
    _routeReadiness.bind(
      route: ModalRoute.of(context),
      navigator: Navigator.maybeOf(context),
    );
  }

  void _onMissavClientChanged() {
    final mediaVerification = _client.mediaVerification;
    if (!identical(mediaVerification, _mediaVerification)) {
      _mediaVerification = mediaVerification;
      if (mounted) setState(() {});
    }
    _onClientChanged();
  }

  void _onClientChanged() {
    if (widget.video.sourceKey != 'missav') return;
    final isLoggedIn = _client.isLoggedIn;
    final accountName = _client.accountName;
    final sessionChanged = _sessionGeneration != _client.sessionGeneration;
    final accountRestored = isLoggedIn && !_accountWasLoggedIn;
    if (!sessionChanged &&
        isLoggedIn == _accountWasLoggedIn &&
        accountName == _accountName) {
      return;
    }
    _sessionGeneration = _client.sessionGeneration;
    _accountWasLoggedIn = isLoggedIn;
    _accountName = accountName;
    if (!mounted || _isOffline) return;
    if (_verifyingAccess) {
      _loadGeneration++;
      _accountChangedDuringVerification = true;
      return;
    }

    if (!sessionChanged && (_loading || (_savingFavorite && accountRestored))) {
      return;
    }
    _loadGeneration++;
    unawaited(_reloadAfterClientChanged(refreshStreams: sessionChanged));
  }

  Future<void> _reloadAfterClientChanged({bool refreshStreams = false}) async {
    final generation = _loadGeneration;
    if (!await _waitForRouteIdle(generation)) return;
    final details = _details;
    final uri = Uri.tryParse(details?.video.pageUrl ?? '');
    if (_client.isLoggedIn &&
        details != null &&
        uri != null &&
        uri.hasAuthority &&
        !missavOfficialHosts.contains(uri.host)) {
      _resetMissavRelated();
      await _initialize(supplement: refreshStreams ? null : details);
      return;
    }
    setState(() {
      _details = null;
      _resetMissavRelated();
      _favorite = false;
      _selectedStream = null;
      _error = null;
      _verificationError = null;
      _loading = true;
    });
    await _initialize();
  }

  Future<bool> _waitForRouteIdle(int generation) async {
    if (!mounted || generation != _loadGeneration) return false;
    final ready = await _routeReadiness.waitForIdle();
    return ready && mounted && generation == _loadGeneration;
  }

  Future<void> _preparePlaybackSession(
    int generation,
    CancelToken token,
  ) async {
    if (!await _waitForRouteIdle(generation) ||
        token.isCancelled ||
        !_loading ||
        _details != null ||
        _completedDownloadTask != null) {
      return;
    }
    _preparedPlaybackSession = _createPlaybackSession();
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  VideoPlaybackSession _createPlaybackSession() =>
      widget.sessionFactory?.call() ?? MediaKitVideoPlaybackSession();

  VideoPlaybackSession _takePlaybackSession() {
    final session = _preparedPlaybackSession;
    _preparedPlaybackSession = null;
    return session ?? _createPlaybackSession();
  }

  void _discardPreparedPlaybackSession() {
    final session = _preparedPlaybackSession;
    _preparedPlaybackSession = null;
    session?.dispose().ignore();
  }

  Future<void> _initialize({VideoDetails? supplement}) async {
    final generation = ++_loadGeneration;
    int? jableContentGeneration;
    _cancelDetailsRequest();
    final requestToken = _detailsRequestToken = CancelToken();
    final loadDuringEntry =
        widget.video.sourceKey == 'missav' && supplement == null;
    setState(() {
      _loading = true;
      _error = null;
      _verificationError = null;
    });
    if (!loadDuringEntry && !await _waitForRouteIdle(generation)) return;
    try {
      await Future.wait([_library.initialize(), _downloads.initialize()]);
      if (!mounted ||
          generation != _loadGeneration ||
          requestToken.isCancelled) {
        return;
      }
      var task = supplement != null
          ? _downloadedTask
          : widget.downloadedTask ??
                _downloads.forVideo(widget.video.storageKey);
      final completedDownload = supplement == null
          ? _completedDownloadTask
          : null;
      if (completedDownload != null) {
        if (!await _waitForRouteIdle(generation)) return;
        setState(() {
          _downloadedTask = completedDownload;
          _details = _offlineDetails(completedDownload);
          _loading = false;
        });
        return;
      }
      await _sourceClient.initialize();
      if (!mounted ||
          generation != _loadGeneration ||
          requestToken.isCancelled) {
        return;
      }
      if (!loadDuringEntry && !await _waitForRouteIdle(generation)) return;
      if (loadDuringEntry) {
        _preparePlaybackSession(generation, requestToken).ignore();
      }
      jableContentGeneration = _jableAccount?.contentGeneration;
      Future<void> onReady(VideoDetails details) async {
        if (!await _waitForRouteIdle(generation)) return;
        if (jableContentGeneration != _jableAccount?.contentGeneration) return;
        if (_details == null) {
          task = _completedDownloadTask ?? task;
        }
        setState(() {
          _downloadedTask = task;
          _details = details;
          _favorite = details.isFavorite ?? false;
          if (!details.streams.contains(_selectedStream)) {
            _selectedStream = details.streams.isEmpty
                ? null
                : details.streams.first;
          }
        });
        if (widget.video.sourceKey == 'missav' && !_isOffline) {
          _startMissavRelated(details.video);
        }
      }

      final details = switch ((widget.video.sourceKey, supplement)) {
        ('missav', final VideoDetails value) => await _client.supplementDetails(
          value,
          onReady: onReady,
          cancelToken: requestToken,
        ),
        ('missav', _) => await _client.details(
          widget.video,
          onReady: onReady,
          cancelToken: requestToken,
        ),
        _ => await _sourceClient.details(widget.video, onReady: onReady),
      };
      if (!await _waitForRouteIdle(generation)) return;
      if (jableContentGeneration != _jableAccount?.contentGeneration) {
        await _finishJableContentChange();
        return;
      }
      if (_details == null) {
        task = _completedDownloadTask ?? task;
      }
      setState(() {
        _downloadedTask = task;
        _details = details;
        _favorite = details.isFavorite ?? false;
        if (!details.streams.contains(_selectedStream)) {
          _selectedStream = details.streams.isEmpty
              ? null
              : details.streams.first;
        }
        _loading = false;
      });
      if (widget.video.sourceKey == 'missav' && !_isOffline) {
        _startMissavRelated(details.video);
      }
    } catch (error) {
      if (!await _waitForRouteIdle(generation)) return;
      if (jableContentGeneration != null &&
          jableContentGeneration != _jableAccount?.contentGeneration) {
        await _finishJableContentChange();
        return;
      }
      final completedDownload = _details == null
          ? _completedDownloadTask
          : null;
      if (completedDownload != null) {
        setState(() {
          _downloadedTask = completedDownload;
          _details = _offlineDetails(completedDownload);
          _loading = false;
          _error = null;
          _verificationError = null;
        });
        return;
      }
      if (_details == null) _discardPreparedPlaybackSession();
      setState(() {
        _loading = false;
        _error = error;
        _verificationError = error is VideoVerificationRequired ? error : null;
      });
    }
  }

  Future<void> _finishJableContentChange() async {
    final details = _details;
    if (details == null) {
      await _initialize();
      return;
    }
    setState(() => _loading = false);
    if (_jableAccount?.isLoggedIn == true) {
      await _refreshJableFavorite(details);
    }
  }

  @override
  void didUpdateWidget(VideoDetailsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.video.sourceKey != widget.video.sourceKey) {
      _client.removeListener(_onMissavClientChanged);
      _jableAccount?.removeListener(_onJableAccountChanged);
      _sourceClient = ref.read(
        videoSourceClientProvider(widget.video.sourceKey),
      );
      _jableAccount?.addListener(_onJableAccountChanged);
      if (widget.video.sourceKey == 'missav') {
        _client.addListener(_onMissavClientChanged);
        _accountWasLoggedIn = _client.isLoggedIn;
        _accountName = _client.accountName;
        _sessionGeneration = _client.sessionGeneration;
      }
    }
    if (oldWidget.video.sourceKey != widget.video.sourceKey ||
        oldWidget.video.storageKey != widget.video.storageKey ||
        oldWidget.downloadedTask != widget.downloadedTask) {
      if (oldWidget.video.sourceKey != widget.video.sourceKey ||
          oldWidget.video.storageKey != widget.video.storageKey) {
        _sourceSwitchGeneration++;
        _switchingSource = false;
        _playerKey = GlobalKey();
        _fullscreen = false;
        _fullscreenTransition.value = 0;
      }
      _resetMissavRelated();
      _loadGeneration++;
      _scheduleInitialize();
    }
  }

  @override
  void dispose() {
    _cancelDetailsRequest();
    _jableAccount?.removeListener(_onJableAccountChanged);
    if (widget.video.sourceKey == 'missav') {
      _client.removeListener(_onMissavClientChanged);
    }
    _routeReadiness.dispose();
    _fullscreenTransition.dispose();
    _portraitDetailsController.dispose();
    _landscapeDetailsController.dispose();
    super.dispose();
  }

  void _cancelDetailsRequest() {
    _discardPreparedPlaybackSession();
    final token = _detailsRequestToken;
    _detailsRequestToken = null;
    if (token != null && !token.isCancelled) {
      token.cancel('Video details request cancelled.');
    }
  }

  Future<void> _openSource([String? url]) async {
    final uri = Uri.tryParse(url ?? widget.video.pageUrl);
    if (uri == null) return;
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) {
      SnackBarUtil.showFromSnackBar(
        context,
        SnackBar(content: Text(S.of(context).videoSourceUnavailable)),
      );
    }
  }

  Future<void> _switchVideoSource(VideoItem video, String sourceKey) async {
    if (_switchingSource || sourceKey == video.sourceKey) return;
    final client = ref.read(videoSourceClientProvider(sourceKey));
    client.setLocale(Localizations.localeOf(context).toLanguageTag());
    final alternate = widget.alternateVideo;
    if (alternate != null &&
        alternate.sourceKey == sourceKey &&
        alternate.localFavoriteId == video.localFavoriteId) {
      await _replaceWithVideoSource(alternate, video);
      return;
    }

    final generation = ++_sourceSwitchGeneration;
    final videoKey = video.storageKey;
    final route = ModalRoute.of(context);
    bool isCurrent() =>
        generation == _sourceSwitchGeneration &&
        _favoriteVideo.storageKey == videoKey &&
        route?.isCurrent != false;

    final source = videoSourceOptions.firstWhere(
      (option) => option.key == sourceKey,
    );
    Future<VideoItem?> lookup() => client.findVideoByCatalogNumber(
      video,
      isCurrent: () => mounted && isCurrent(),
    );
    setState(() => _switchingSource = true);
    VideoItem? match;
    try {
      try {
        match = await lookup();
      } on VideoVerificationRequired catch (error) {
        if (!mounted || !isCurrent()) return;
        final verified = await _verifySourceAccess(error, client.homeUrl);
        if (!verified || !mounted || !isCurrent()) return;
        match = await lookup();
      }
    } catch (_) {
      if (mounted && isCurrent()) {
        SnackBarUtil.showError(
          context,
          S.of(context).workSourceLoadFailed(source.name),
        );
      }
      return;
    } finally {
      if (mounted && generation == _sourceSwitchGeneration) {
        setState(() => _switchingSource = false);
      }
    }
    if (!mounted || !isCurrent()) return;
    if (match == null) {
      SnackBarUtil.showWarning(
        context,
        S.of(context).workSourceNotFound(source.name),
      );
      return;
    }
    await _replaceWithVideoSource(match, video);
  }

  Future<void> _replaceWithVideoSource(VideoItem target, VideoItem current) =>
      replaceWorkDetailRoute(
        context,
        builder: (_) => VideoDetailsScreen(
          video: target,
          downloadedTask: _downloads.forVideo(target.storageKey),
          alternateVideo: current,
          sessionFactory: widget.sessionFactory,
          platformFactory: widget.platformFactory,
          autoPlayVideo: widget.autoPlayVideo,
        ),
      );

  Widget _buildVideoSourceMenu(S s, VideoItem video) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Align(
        alignment: Alignment.centerLeft,
        child: MediaSourceMenu<String>(
          tooltip: s.switchVideoSource,
          current: video.sourceKey,
          sources: {
            for (final source in videoSourceOptions) source.key: source.name,
          },
          loading: _switchingSource,
          onSelected: (sourceKey) =>
              unawaited(_switchVideoSource(video, sourceKey)),
        ),
      ),
    );
  }

  Future<bool> _verifySourceAccess(
    VideoVerificationRequired verification,
    String fallbackUrl,
  ) {
    final url = verification.sourceUrl ?? fallbackUrl;
    return verification.sourceKey == 'jable'
        ? ref.read(jableAccessVerifierProvider)(
            context,
            ref.read(jableVideoClientProvider),
            sourceUrl: url,
          )
        : ref.read(missavAccessVerifierProvider)(
            context,
            _client,
            sourceUrl: url,
          );
  }

  Future<void> _verifyAndRetry({VideoVerificationRequired? reason}) async {
    if (_verifyingAccess) return;
    final verification =
        reason ?? videoVerificationFor(widget.video, _verificationError);
    _verifyingAccess = true;
    var verified = false;
    try {
      verified = await _verifySourceAccess(verification, widget.video.pageUrl);
    } catch (_) {
      verified = false;
    } finally {
      _verifyingAccess = false;
    }
    if (!await _routeReadiness.waitForIdle() || !mounted) return;
    if (_accountChangedDuringVerification) {
      _accountChangedDuringVerification = false;
      _resetMissavRelated();
      if (!verified) {
        setState(() {
          _details = null;
          _favorite = false;
          _selectedStream = null;
          _loading = false;
          _error = verification;
          _verificationError = verification;
        });
        return;
      }
      setState(() {
        _details = null;
        _favorite = false;
        _selectedStream = null;
        _error = null;
        _verificationError = null;
        _loading = true;
      });
    } else if (!verified) {
      return;
    }
    await _initialize();
  }

  Future<void> _sourceFallback([String? url, MissavException? error]) async {
    if (!mounted) return;
    final s = S.of(context);
    final retryAt = error is MissavRateLimitException
        ? error.retryAt?.toLocal()
        : null;
    final message = switch (error) {
      MissavVerificationRequiredException() => s.videoVerificationRequired,
      MissavAccessDeniedException() => s.videoAccessDenied,
      MissavRateLimitException() when retryAt != null =>
        s.videoRateLimitedUntil(
          '${MaterialLocalizations.of(context).formatCompactDate(retryAt)} '
          '${TimeOfDay.fromDateTime(retryAt).format(context)}',
        ),
      MissavRateLimitException() => s.videoRateLimited,
      _ => s.videoSourceUnavailable,
    };
    final verify = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(s.cancel),
          ),
          if (error is MissavVerificationRequiredException)
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(s.videoVerifyAccess),
            ),
          FilledButton.icon(
            onPressed: () {
              Navigator.of(context).pop();
              unawaited(_openSource(url));
            },
            icon: const Icon(Icons.open_in_new),
            label: Text(s.videoOpenSource),
          ),
        ],
      ),
    );
    if (verify == true &&
        mounted &&
        error is MissavVerificationRequiredException) {
      await _verifyAndRetry(reason: error);
    }
  }

  Future<void> _loginRequired() async {
    if (!mounted) return;
    final s = S.of(context);
    final jable = widget.video.sourceKey == 'jable';
    final details = _details;
    final openAccount = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(jable ? s.videoJableLoginRequired : s.videoLoginRequired),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(s.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(s.login),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(context).pop();
              unawaited(_openSource());
            },
            child: Text(s.videoOpenSource),
          ),
        ],
      ),
    );
    if (!mounted || openAccount != true || !identical(details, _details)) {
      return;
    }
    await pushBottomDockRoute(
      context,
      builder: (_) =>
          jable ? const JableAccountScreen() : const VideoAccountScreen(),
    );
    if (jable &&
        mounted &&
        details != null &&
        identical(details, _details) &&
        ref.read(jableVideoClientProvider).account.isLoggedIn) {
      await _refreshJableFavorite(details);
    }
  }

  Future<bool> _restoreMissavAccount() async {
    final bool signedIn;
    try {
      signedIn = await _client.restoreAccount();
    } catch (error) {
      if (mounted && _routeReadiness.isIdle && !_client.isLoggedIn) {
        await pushBottomDockRoute(
          context,
          builder: (_) => VideoAccountScreen(restoreError: error),
        );
      }
      return false;
    }
    if (!mounted || !_routeReadiness.isIdle) return false;
    if (!signedIn) await _loginRequired();
    return signedIn;
  }

  void _onJableAccountChanged() {
    if (!mounted || _isOffline) return;
    if (_jableAccount?.isLoggedIn != true) {
      if (_favorite) setState(() => _favorite = false);
      return;
    }
    final details = _details;
    if (details != null && !_loading && !_savingFavorite && !_verifyingAccess) {
      unawaited(_refreshJableFavorite(details));
    }
  }

  Future<void> _refreshJableFavorite(VideoDetails previous) async {
    final revision = _jableAccount?.revision;
    bool isCurrent() =>
        mounted &&
        identical(_details, previous) &&
        widget.video.storageKey == previous.video.storageKey &&
        _jableAccount?.revision == revision;
    if (!await _routeReadiness.waitForIdle() || !isCurrent()) return;
    late final ({String? id, bool? selected}) favorite;
    try {
      final client = _sourceClient;
      final previousHost = Uri.tryParse(previous.video.pageUrl)?.host;
      if (client is JableClient &&
          (!client.usesAutomaticMirror ||
              previousHost != Uri.parse(JableClient.origin).host)) {
        final marker = await client.account.favoriteStateForVideo(previous);
        if (marker == null) return;
        favorite = marker;
      } else {
        final fresh = await client.details(previous.video);
        favorite = (id: fresh.sourceId, selected: fresh.isFavorite);
      }
    } catch (_) {
      if (isCurrent()) await _sourceFallback();
      return;
    }
    if (!isCurrent()) return;
    setState(() {
      _favorite = favorite.selected ?? false;
      // Account changes must not reopen the active HLS stream.
      _details = VideoDetails(
        video: previous.video,
        description: previous.description,
        metadata: previous.metadata,
        related: previous.related,
        streams: previous.streams,
        sourceId: favorite.id,
        isFavorite: favorite.selected,
      );
    });
  }

  Future<void> _toggleFavorite() async {
    final details = _details;
    if (details == null || _isOffline || _savingFavorite) {
      return;
    }
    final favorite = !_favorite;
    final restoreNeeded =
        widget.video.sourceKey == 'missav' && !_client.isLoggedIn;
    final generation = _client.sessionGeneration;
    setState(() => _savingFavorite = true);
    try {
      if (widget.video.sourceKey == 'jable') {
        final account = ref.read(jableVideoClientProvider).account;
        try {
          await account.setVideoFavorite(details, favorite);
        } on JableVerificationRequiredException catch (error) {
          if (!mounted || !identical(_details, details)) return;
          final verified = await ref.read(jableAccessVerifierProvider)(
            context,
            ref.read(jableVideoClientProvider),
            sourceUrl: error.sourceUrl ?? JableClient.origin,
          );
          if (!verified || !mounted || !identical(_details, details)) return;
          await account.setVideoFavorite(details, favorite);
        }
      } else {
        if (!await _restoreMissavAccount()) return;
        if (generation != _client.sessionGeneration) return;
        await _client.setVideoFavorite(details, favorite);
      }
      if (mounted && identical(_details, details)) {
        setState(() => _favorite = favorite);
      }
    } on JableLoginRequiredException {
      if (mounted && identical(_details, details)) await _loginRequired();
    } on MissavAuthenticationException {
      await _loginRequired();
    } on MissavException catch (error) {
      await _sourceFallback(details.video.pageUrl, error);
    } catch (_) {
      await _sourceFallback(widget.video.pageUrl);
    } finally {
      if (mounted) {
        setState(() => _savingFavorite = false);
        if (restoreNeeded &&
            _client.isLoggedIn &&
            generation == _client.sessionGeneration) {
          _loadGeneration++;
          unawaited(_reloadAfterClientChanged());
        }
      }
    }
  }

  Future<void> _setActorFavorite(VideoLink actor, bool favorite) async {
    if (widget.video.sourceKey != 'missav') return;
    try {
      if (!await _restoreMissavAccount()) return;
      await _client.setActorFavorite(actor, favorite);
    } on MissavAuthenticationException {
      await _loginRequired();
    } on MissavException catch (error) {
      await _sourceFallback(actor.url, error);
    } catch (_) {
      await _sourceFallback(actor.url);
    }
  }

  Widget _actorChip(VideoLink actor) {
    final s = S.of(context);
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      button: true,
      child: PopupMenuButton<String>(
        tooltip: actor.label,
        onSelected: (action) {
          switch (action) {
            case 'open':
              unawaited(_openCatalog(actor));
              break;
            case 'favorite':
              unawaited(_setActorFavorite(actor, true));
              break;
            case 'unfavorite':
              unawaited(_setActorFavorite(actor, false));
              break;
            case 'source':
              unawaited(_openSource(actor.url));
              break;
          }
        },
        itemBuilder: (context) => [
          PopupMenuItem(value: 'open', child: Text(s.videoCatalog)),
          if (widget.video.sourceKey == 'missav') ...[
            PopupMenuItem(
              value: 'favorite',
              enabled: !_loading,
              child: Text(s.videoFavoriteActor),
            ),
            PopupMenuItem(
              value: 'unfavorite',
              enabled: !_loading,
              child: Text(s.videoUnfavoriteActor),
            ),
          ],
          PopupMenuItem(value: 'source', child: Text(s.videoOpenSource)),
        ],
        child: _metadataPill(
          actor.label,
          colors.tertiaryContainer,
          colors.onTertiaryContainer,
        ),
      ),
    );
  }

  List<_VideoMetadataSection> _metadataSections(S s, VideoDetails details) {
    final genres = <VideoLink>[];
    final makers = <VideoLink>[];
    final labels = <VideoLink>[];
    final series = <VideoLink>[];
    for (final link in details.video.tags) {
      switch (link.cardMetadataRoute) {
        case 'makers':
          makers.add(link);
          break;
        case 'labels':
          labels.add(link);
          break;
        case 'series':
          series.add(link);
          break;
        case 'directors':
          break;
        default:
          genres.add(link);
          break;
      }
    }

    List<VideoLink> entries(Iterable<VideoLink> links) {
      final values = <String, VideoLink>{};
      for (final link in links) {
        final label = link.label.trim();
        if (label.isEmpty || link.url.trim().isEmpty) continue;
        values.putIfAbsent(label, () => link);
      }
      return values.values.toList();
    }

    return [
      _VideoMetadataSection(
        s.videoDetailCreators,
        _VideoMetadataTone.secondary,
        [...entries(makers), ...entries(labels), ...entries(series)],
      ),
      _VideoMetadataSection(
        s.videoDetailActors,
        _VideoMetadataTone.tertiary,
        entries(details.video.actors),
        isActors: true,
      ),
      _VideoMetadataSection(
        s.tagLabel,
        _VideoMetadataTone.primary,
        entries(genres),
      ),
    ].where((section) => section.entries.isNotEmpty).toList();
  }

  Widget _metadataChip(VideoLink entry, _VideoMetadataTone tone) {
    final entryTone = entry.cardMetadataRoute == 'series'
        ? _VideoMetadataTone.error
        : tone;
    final colors = Theme.of(context).colorScheme;
    final background = switch (entryTone) {
      _VideoMetadataTone.primary => colors.primaryContainer,
      _VideoMetadataTone.secondary => colors.secondaryContainer,
      _VideoMetadataTone.tertiary => colors.tertiaryContainer,
      _VideoMetadataTone.error => colors.errorContainer,
    };
    final foreground = switch (entryTone) {
      _VideoMetadataTone.primary => colors.onPrimaryContainer,
      _VideoMetadataTone.secondary => colors.onSecondaryContainer,
      _VideoMetadataTone.tertiary => colors.onTertiaryContainer,
      _VideoMetadataTone.error => colors.onErrorContainer,
    };
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(6),
    );
    return TextButton(
      onPressed: () => _openCatalog(entry),
      style: TextButton.styleFrom(
        foregroundColor: foreground,
        minimumSize: Size.zero,
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        shape: shape,
      ),
      child: _metadataPill(entry.label.trim(), background, foreground),
    );
  }

  Widget _metadataPill(String label, Color background, Color foreground) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(6),
        ),
        child: _metadataText(label, foreground),
      );

  Widget _metadataText(String label, Color foreground) => Text(
    label,
    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: foreground,
      fontSize: 12,
      fontWeight: FontWeight.w500,
    ),
  );

  Future<void> _showPlaylists() async {
    if (widget.video.sourceKey != 'missav') return;
    List<VideoLink> playlists;
    try {
      if (!await _restoreMissavAccount()) return;
      playlists = await _client.playlistsFor(widget.video);
    } on MissavAuthenticationException {
      if (!mounted || !_routeReadiness.isIdle) return;
      await _loginRequired();
      return;
    } on MissavException catch (error) {
      if (!mounted || !_routeReadiness.isIdle) return;
      await _sourceFallback(error.sourceUrl ?? widget.video.pageUrl, error);
      return;
    } catch (_) {
      if (!mounted || !_routeReadiness.isIdle) return;
      await _sourceFallback(widget.video.pageUrl);
      return;
    }
    if (!mounted || !_routeReadiness.isIdle) return;
    await showResponsiveBottomSheet<void>(
      context: context,
      builder: (_) => _PlaylistMenu(
        playlists: playlists,
        onMembershipChanged: (playlist, added) =>
            _setPlaylistMembership(playlist, added),
        onCreate: _createPlaylist,
        onOpenSource: () => _openSource(),
      ),
    );
  }

  Future<bool> _setPlaylistMembership(VideoLink playlist, bool added) async {
    try {
      if (added) {
        await _client.addToPlaylist(playlist, widget.video);
      } else {
        await _client.removeFromPlaylist(playlist, widget.video);
      }
      return true;
    } on MissavAuthenticationException {
      await _loginRequired();
    } on MissavException catch (error) {
      await _sourceFallback(error.sourceUrl ?? playlist.url);
    } catch (_) {
      await _sourceFallback(playlist.url);
    }
    return false;
  }

  Future<bool> _createPlaylist() async {
    final s = S.of(context);
    final controller = TextEditingController();
    final title = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.videoCreatePlaylist),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(labelText: s.videoPlaylistName),
          onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: Text(s.confirm),
          ),
        ],
      ),
    );
    controller.dispose();
    if (title == null || title.isEmpty) return false;
    try {
      await _client.createPlaylist(title);
      return true;
    } on MissavUnsupportedException catch (error) {
      await _sourceFallback(error.sourceUrl ?? widget.video.pageUrl);
    } on MissavException catch (error) {
      await _sourceFallback(error.sourceUrl ?? widget.video.pageUrl);
    } catch (_) {
      await _sourceFallback(widget.video.pageUrl);
    }
    return false;
  }

  Future<void> _download() async {
    final stream = _selectedStream;
    if (stream == null) return;
    try {
      await _downloads.add(_details?.video ?? widget.video, stream);
      if (!mounted) return;
      SnackBarUtil.showFromSnackBar(
        context,
        SnackBar(content: Text(S.of(context).videoDownloadQueued)),
      );
    } catch (_) {
      if (mounted) {
        await _sourceFallback(widget.video.pageUrl);
      }
    }
  }

  Future<void> _openCatalog(VideoLink link) => pushBottomDockRoute(
    context,
    builder: (searchContext) => VideoScreen.searchScreen(
      searchContext,
      client: _sourceClient,
      collectionKey: widget.searchCollectionKey,
      initialFilters: [link],
    ),
  );

  Future<void> _openRelated(VideoItem video, {bool autoPlay = false}) {
    Widget builder(BuildContext _) => VideoDetailsScreen(
      video: video,
      sessionFactory: widget.sessionFactory,
      platformFactory: widget.platformFactory,
      autoPlayVideo: autoPlay,
      searchCollectionKey: widget.searchCollectionKey,
    );
    if (autoPlay) {
      return replaceWorkDetailRoute(context, builder: builder);
    }
    return pushWorkDetailRoute(context, builder: builder);
  }

  void _resetMissavRelated() {
    _cancelDetailsRequest();
    _missavRelated = null;
    _missavRelatedVideoKey = null;
    _missavRelatedRequestGeneration++;
    _missavRelatedLoading = false;
    _missavRelatedFailed = false;
  }

  void _startMissavRelated(VideoItem video) {
    if (_missavRelatedVideoKey == video.storageKey) return;
    _missavRelatedVideoKey = video.storageKey;
    unawaited(_loadMissavRelated(video));
  }

  Future<void> _loadMissavRelated(VideoItem video) async {
    final requestToken = _detailsRequestToken;
    if (requestToken == null || requestToken.isCancelled) return;
    final requestGeneration = ++_missavRelatedRequestGeneration;
    final sessionGeneration = _client.sessionGeneration;
    setState(() {
      _missavRelated = null;
      _missavRelatedLoading = true;
      _missavRelatedFailed = false;
    });
    try {
      final related = await _client.loadRelatedRecommendations(
        video,
        cancelToken: requestToken,
      );
      if (!await _routeReadiness.waitForIdle() ||
          !mounted ||
          requestGeneration != _missavRelatedRequestGeneration ||
          sessionGeneration != _client.sessionGeneration ||
          widget.video.storageKey != video.storageKey) {
        return;
      }
      setState(() {
        _missavRelated = related;
        _missavRelatedLoading = false;
      });
    } catch (_) {
      if (!await _routeReadiness.waitForIdle() ||
          !mounted ||
          requestGeneration != _missavRelatedRequestGeneration ||
          sessionGeneration != _client.sessionGeneration ||
          widget.video.storageKey != video.storageKey) {
        return;
      }
      setState(() {
        _missavRelatedLoading = false;
        _missavRelatedFailed = true;
      });
    }
  }

  void _retryMissavRelated() {
    final video = _details?.video;
    if (video != null) unawaited(_loadMissavRelated(video));
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final details = _details;
    final favoriteVideo = _favoriteVideo;
    final alternateVideo = widget.alternateVideo;
    final extendLandscapeDetailsBehindAppBar =
        details != null &&
        MediaQuery.orientationOf(context) == Orientation.landscape;
    ref.watch(videoDownloadsProvider);
    final currentTask = _availableTask;
    final content = AnimatedBuilder(
      animation: _fullscreenTransition,
      builder: (context, child) => GlobalAudioPlayerWrapper(
        showMiniPlayer: !_fullscreen || !_fullscreenTransition.isCompleted,
        miniPlayerHeightFactor: 1 - _fullscreenProgress,
        child: child!,
      ),
      child: Scaffold(
        extendBodyBehindAppBar: extendLandscapeDetailsBehindAppBar,
        appBar: _fullscreen
            ? null
            : AppBar(
                centerTitle: false,
                scrolledUnderElevation: extendLandscapeDetailsBehindAppBar
                    ? 0
                    : null,
                titleSpacing: ModalRoute.of(context)?.canPop == true ? 4 : null,
                title: Text(
                  details?.video.catalogNumber ??
                      widget.video.catalogNumber ??
                      (_loading
                          ? ''
                          : details?.video.title ?? widget.video.title),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
                actions: [
                  if (!_isOffline)
                    IconButton(
                      tooltip: s.download,
                      visualDensity: const VisualDensity(horizontal: -2),
                      onPressed: _loading || _selectedStream == null
                          ? null
                          : _download,
                      icon: Icon(
                        currentTask?.status == VideoDownloadStatus.completed
                            ? Icons.download_done
                            : Icons.download_outlined,
                      ),
                    ),
                  if (!_isOffline && widget.video.sourceKey == 'missav')
                    IconButton(
                      tooltip: s.videoAddToPlaylist,
                      visualDensity: const VisualDensity(horizontal: -2),
                      onPressed: details == null || _loading
                          ? null
                          : _showPlaylists,
                      icon: const Icon(Icons.playlist_add),
                    ),
                  if (!_isOffline)
                    IconButton(
                      tooltip: s.videoFavorites,
                      visualDensity: const VisualDensity(horizontal: -2),
                      onPressed:
                          details == null ||
                              _loading ||
                              _savingFavorite ||
                              (widget.video.sourceKey == 'missav' &&
                                  _client.isLoggedIn &&
                                  details.isFavorite == null)
                          ? null
                          : _toggleFavorite,
                      icon: Icon(
                        _favorite ? Icons.bookmark : Icons.bookmark_outline,
                        color: _favorite
                            ? Theme.of(context).colorScheme.primary
                            : null,
                      ),
                    ),
                  LocalFavoriteButton(
                    type: LocalFavoriteType.video,
                    canAdd:
                        details != null || favoriteVideo.catalogNumber != null,
                    item: LocalMediaItem(
                      id: favoriteVideo.localFavoriteId,
                      details: {
                        ..._videoHistoryDetails(favoriteVideo),
                        if (alternateVideo != null &&
                            alternateVideo.localFavoriteId ==
                                favoriteVideo.localFavoriteId)
                          'alternateVideo': _videoHistoryDetails(
                            alternateVideo,
                          ),
                      },
                    ),
                  ),
                ],
              ),
        body: _loading && details == null
            ? const Center(child: CircularProgressIndicator())
            : _error != null && details == null
            ? ScrollableStateView(child: _buildLoadFailure(s))
            : details == null
            ? const SizedBox.shrink()
            : _buildDetails(s, details, currentTask),
      ),
    );
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _cancelDetailsRequest();
      },
      child: content,
    );
  }

  Widget _buildLoadFailure(S s) {
    final label = _verificationError != null
        ? s.videoVerificationRequired
        : _error is JableLoginRequiredException
        ? s.permissionRequired(s.login)
        : _details != null
        ? s.loadFailed
        : s.videoLoadFailed;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: () => unawaited(_initialize(supplement: _details)),
                  icon: const Icon(Icons.refresh),
                  label: Text(s.retry),
                ),
                if (_verificationError != null)
                  OutlinedButton.icon(
                    onPressed: _verifyAndRetry,
                    icon: const Icon(Icons.verified_user_outlined),
                    label: Text(s.videoVerifyAccess),
                  ),
                if (_error is JableLoginRequiredException)
                  OutlinedButton.icon(
                    onPressed: () async {
                      final error = _error;
                      final videoKey = widget.video.storageKey;
                      await pushBottomDockRoute(
                        context,
                        builder: (_) => const JableAccountScreen(),
                      );
                      if (mounted &&
                          identical(_error, error) &&
                          widget.video.storageKey == videoKey &&
                          _jableAccount?.isLoggedIn == true) {
                        await _initialize();
                      }
                    },
                    icon: const Icon(Icons.account_circle_outlined),
                    label: Text(s.videoJableAccount),
                  ),
                OutlinedButton.icon(
                  onPressed: () => unawaited(_openSource()),
                  icon: const Icon(Icons.open_in_new),
                  label: Text(s.videoOpenSource),
                ),
              ],
            ),
            if (_details == null &&
                _favoriteVideo.catalogNumber != null &&
                videoSourceOptions.any(
                  (source) => source.key == _favoriteVideo.sourceKey,
                ))
              _buildVideoSourceMenu(s, _favoriteVideo),
          ],
        ),
      ),
    );
  }

  Widget _buildDetails(S s, VideoDetails details, VideoDownloadTask? task) {
    final sourceVideo = _favoriteVideo;
    final related = _relatedVideos(details);
    final nextRelated = _firstRelated(details, related);
    final showRelated = widget.video.sourceKey == 'missav'
        ? !_isOffline &&
              (_missavRelatedLoading ||
                  _missavRelatedFailed ||
                  _missavRelated?.isNotEmpty == true)
        : related.isNotEmpty;
    final metadataSections = _metadataSections(s, details);
    final metadata = <String, String>{
      if (details.video.sourceKey == 'jable' &&
          details.video.releaseDate != null)
        s.releaseDateInfo: details.video.releaseDate!,
      ...details.metadata,
    };
    final basicMetadata = metadata.entries.where(
      (entry) => !MissavClient.detailMetadataGroups.containsKey(
        entry.key.trim().toLowerCase(),
      ),
    );
    final detailsContent = <Widget>[
      if (!_loading && _error != null) _buildLoadFailure(s),
      const SizedBox(height: 16),
      WorkTitleHeader(
        title: details.video.title,
        showTranslateButton: false,
        trailing: IconButton(
          tooltip: s.videoOpenSource,
          visualDensity: const VisualDensity(horizontal: -2),
          onPressed: () => unawaited(_openSource()),
          icon: const Icon(Icons.open_in_new),
        ),
      ),
      if (sourceVideo.catalogNumber != null &&
          videoSourceOptions.any(
            (source) => source.key == sourceVideo.sourceKey,
          ))
        _buildVideoSourceMenu(s, sourceVideo),
      if (basicMetadata.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              for (final entry in basicMetadata)
                Text(
                  '${entry.key}: ${entry.value}',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Colors.grey[600],
                    fontSize: 12,
                  ),
                ),
            ],
          ),
        ),
      for (final section in metadataSections) ...[
        const SizedBox(height: 16),
        WorkDetailSectionTitle(section.title),
        const SizedBox(height: 8),
        Wrap(
          spacing: 4,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final entry in section.entries)
              section.isActors
                  ? _actorChip(entry)
                  : _metadataChip(entry, section.tone),
          ],
        ),
      ],
      if (showRelated) ...[
        const SizedBox(height: 16),
        WorkDetailSectionTitle(s.videoRelated),
        const SizedBox(height: 8),
        if (widget.video.sourceKey == 'missav' && _missavRelatedLoading)
          _buildRelatedGrid(related, loading: true)
        else if (widget.video.sourceKey == 'missav' && _missavRelatedFailed)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _retryMissavRelated,
              icon: const Icon(Icons.refresh),
              label: Text(s.loadFailedRetry),
            ),
          )
        else
          _buildRelatedGrid(related),
      ],
    ];
    final player = RepaintBoundary(
      child: VideoPlaybackPanel(
        key: _playerKey,
        videoId: details.video.storageKey,
        title: details.video.title,
        historyDetails: _videoHistoryDetails(details.video),
        autoPlayOnStart: widget.autoPlayVideo,
        onPlayNextRelated: nextRelated == null
            ? null
            : () => _openRelated(nextRelated, autoPlay: true),
        platform: widget.platformFactory?.call(),
        library: _library,
        streams: _isOffline ? const [] : details.streams,
        localPath: _isOffline ? task?.localPath : null,
        initialPosition: _library.positionFor(details.video.storageKey),
        initialVolume: _library.volume,
        sessionFactory: _takePlaybackSession,
        prepareStream: widget.video.sourceKey == 'missav'
            ? (stream, cancellation) =>
                  _client.prepareMediaStreamWithCancellation(
                    details.video,
                    stream,
                    cancellation,
                  )
            : null,
        mediaVerificationError: _mediaVerification,
        onStreamChanged: (stream) => setState(() => _selectedStream = stream),
        onOpenSource: () => unawaited(_openSource()),
        onVerifyAccess: _isOffline ? null : _verifyAndRetry,
        requireVerificationError: widget.video.sourceKey == 'missav',
        onFullscreenChanged: (fullscreen) {
          if (mounted && _fullscreen != fullscreen) {
            final size = View.of(context).physicalSize;
            if (size.width > size.height &&
                _inlineDetailsViewport?.window == MediaQuery.sizeOf(context) &&
                !MediaQuery.disableAnimationsOf(context)) {
              if (fullscreen) {
                _fullscreenTransition.forward();
              } else {
                _fullscreenTransition.reverse();
              }
            } else {
              _fullscreenTransition.value = fullscreen ? 1 : 0;
            }
            setState(() => _fullscreen = fullscreen);
            AppNavigationScope.maybeOf(context)?.setFullscreen(
              ModalRoute.of(context)!,
              fullscreen,
              transition: _fullscreenProgressAnimation,
            );
          }
        },
      ),
    );
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final detailsSliver = SliverList(
      delegate: SliverChildListDelegate([
        for (final child in detailsContent)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: child,
          ),
      ]),
    );
    if (_fullscreen && !isLandscape) {
      return SizedBox.expand(child: player);
    }

    if (_fullscreen || isLandscape) {
      final inlineTop =
          MediaQuery.viewPaddingOf(context).top +
          (AppBarTheme.of(context).toolbarHeight ?? kToolbarHeight);
      final windowSize = MediaQuery.sizeOf(context);
      final landscapeDetails = RepaintBoundary(
        child: CustomScrollView(
          key: PageStorageKey(
            'video-details-landscape-${details.video.storageKey}',
          ),
          controller: _landscapeDetailsController,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(0, 4, 0, 24),
              sliver: detailsSliver,
            ),
          ],
        ),
      );
      return LayoutBuilder(
        builder: (context, constraints) {
          final paneWidth = constraints.maxWidth * .4;
          final inlineHeight = constraints.maxHeight - inlineTop;
          final detailsSize = Size(
            constraints.maxWidth - paneWidth,
            inlineHeight,
          );
          if (!_fullscreen && _fullscreenTransition.isDismissed) {
            _inlineDetailsViewport = (window: windowSize, pane: detailsSize);
          }
          // Keep text and recommendations laid out while the shell resizes.
          final transitionDetailsSize =
              _inlineDetailsViewport?.pane ?? detailsSize;
          final playerWidth = paneWidth < inlineHeight * 16 / 9
              ? paneWidth
              : inlineHeight * 16 / 9;
          final playerHeight = playerWidth * 9 / 16;
          final fullscreenRect = Offset.zero & constraints.biggest;
          final inlineRect = Rect.fromLTWH(
            (paneWidth - playerWidth) / 2,
            inlineTop + (inlineHeight - playerHeight) / 2,
            playerWidth,
            playerHeight,
          );
          return AnimatedBuilder(
            animation: _fullscreenTransition,
            builder: (context, _) {
              final inlineProgress = 1 - _fullscreenProgress;
              return Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  Positioned.fromRect(
                    rect: Rect.lerp(
                      fullscreenRect,
                      inlineRect,
                      inlineProgress,
                    )!,
                    child: player,
                  ),
                  Positioned(
                    left:
                        constraints.maxWidth +
                        (paneWidth - constraints.maxWidth) * inlineProgress,
                    top: inlineTop,
                    width: transitionDetailsSize.width,
                    height: transitionDetailsSize.height,
                    child: Offstage(
                      offstage:
                          _fullscreen && _fullscreenTransition.isCompleted,
                      child: Opacity(
                        opacity: inlineProgress,
                        child: landscapeDetails,
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      );
    }

    return CustomScrollView(
      key: PageStorageKey('video-details-portrait-${details.video.storageKey}'),
      controller: _portraitDetailsController,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(0, 4, 0, 0),
          sliver: SliverToBoxAdapter(child: player),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            0,
            0,
            0,
            24 + MediaQuery.paddingOf(context).bottom,
          ),
          sliver: detailsSliver,
        ),
      ],
    );
  }

  List<VideoItem> _relatedVideos(VideoDetails details) =>
      widget.video.sourceKey == 'missav'
      ? (_missavRelated ?? const [])
      : details.related;

  VideoItem? _firstRelated(
    VideoDetails details,
    List<VideoItem> relatedVideos,
  ) {
    for (final related in relatedVideos) {
      if (related.storageKey != details.video.storageKey) return related;
    }
    return null;
  }

  Widget _buildRelatedGrid(List<VideoItem> related, {bool loading = false}) =>
      LayoutBuilder(
        builder: (context, constraints) {
          final metrics = resolveCollectionGridMetrics(
            context,
            layoutType: LayoutType.bigGrid,
            availableWidth: constraints.maxWidth,
            padding: const EdgeInsets.only(bottom: 16),
          );
          return MasonryGridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: metrics.padding,
            itemCount: loading ? 6 : related.length,
            crossAxisCount: metrics.crossAxisCount,
            crossAxisSpacing: metrics.spacing,
            mainAxisSpacing: metrics.spacing,
            itemBuilder: (context, index) {
              if (!loading) {
                return VideoCard(
                  video: related[index],
                  layoutType: LayoutType.bigGrid,
                  onTap: () => _openRelated(related[index]),
                  onOpenLink: _openCatalog,
                );
              }
              final color = Theme.of(
                context,
              ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AspectRatio(
                    aspectRatio: collectionCoverAspectRatio,
                    child: Container(
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(height: 14, width: 100, color: color),
                  const SizedBox(height: 4),
                  Container(height: 12, width: 60, color: color),
                ],
              );
            },
          );
        },
      );
}

enum _VideoMetadataTone { primary, secondary, tertiary, error }

class _VideoMetadataSection {
  const _VideoMetadataSection(
    this.title,
    this.tone,
    this.entries, {
    this.isActors = false,
  });

  final String title;
  final _VideoMetadataTone tone;
  final List<VideoLink> entries;
  final bool isActors;
}

class _PlaylistMenu extends StatefulWidget {
  const _PlaylistMenu({
    required this.playlists,
    required this.onMembershipChanged,
    required this.onCreate,
    required this.onOpenSource,
  });

  final List<VideoLink> playlists;
  final Future<bool> Function(VideoLink playlist, bool added)
  onMembershipChanged;
  final Future<bool> Function() onCreate;
  final VoidCallback onOpenSource;

  @override
  State<_PlaylistMenu> createState() => _PlaylistMenuState();
}

class _PlaylistMenuState extends State<_PlaylistMenu> {
  late final List<VideoLink> _playlists = List.of(widget.playlists);
  final Set<String> _busy = {};

  Future<void> _setMembership(VideoLink playlist, bool added) async {
    final key = playlist.sourceKey;
    if (key == null || !_busy.add(key)) return;
    setState(() {});
    final succeeded = await widget.onMembershipChanged(playlist, added);
    if (!mounted) return;
    setState(() {
      _busy.remove(key);
      if (succeeded) {
        final index = _playlists.indexWhere((item) => item.sourceKey == key);
        if (index >= 0) {
          _playlists[index] = VideoLink(
            label: playlist.label,
            url: playlist.url,
            kind: playlist.kind,
            sourceKey: key,
            isAdded: added,
          );
        }
      }
    });
  }

  Future<void> _create() async {
    await widget.onCreate();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        BottomSheetHeader(title: s.videoAddToPlaylist),
        if (_playlists.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            child: Text(s.noResults),
          )
        else
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final playlist in _playlists)
                  if (playlist.isAdded != null && playlist.sourceKey != null)
                    CheckboxListTile(
                      value: playlist.isAdded,
                      onChanged: _busy.contains(playlist.sourceKey)
                          ? null
                          : (value) => unawaited(
                              _setMembership(playlist, value ?? false),
                            ),
                      title: Text(playlist.label),
                      controlAffinity: ListTileControlAffinity.leading,
                      secondary: _busy.contains(playlist.sourceKey)
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : null,
                    )
                  else
                    ListTile(
                      title: Text(playlist.label),
                      subtitle: Text(s.videoSourceUnavailable),
                      trailing: IconButton(
                        tooltip: s.videoOpenSource,
                        onPressed: widget.onOpenSource,
                        icon: const Icon(Icons.open_in_new),
                      ),
                    ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          child: OverflowBar(
            alignment: MainAxisAlignment.end,
            spacing: 8,
            children: [
              TextButton.icon(
                onPressed: () => unawaited(_create()),
                icon: const Icon(Icons.add),
                label: Text(s.videoCreatePlaylist),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(s.confirm),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
