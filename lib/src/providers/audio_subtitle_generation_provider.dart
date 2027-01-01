import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/audio_track.dart';
import '../models/work.dart';
import '../services/audio_file_url_resolver.dart';
import '../services/audio_subtitle_generation_service.dart';
import '../services/audio_track_queue_builder.dart';
import '../services/cache_service.dart';
import '../services/download_file_path_service.dart';
import '../services/download_service.dart';
import '../services/generated_subtitle_store.dart';
import '../services/generated_subtitle_translation_service.dart';
import '../services/player_audio_variant_classifier.dart';
import '../utils/file_tree_utils.dart';
import '../utils/local_file_url.dart';
import 'audio_provider.dart';
import 'auth_provider.dart';
import 'lyric_provider.dart';
import 'player_work_details_provider.dart';
import 'settings_provider.dart';

export '../services/audio_subtitle_generation_service.dart'
    show AudioSubtitleRequest, AudioSubtitleGenerationStatus;

class AudioSubtitleJob {
  const AudioSubtitleJob({
    required this.request,
    this.status = AudioSubtitleGenerationStatus.queued,
    this.progress = 0,
    this.path,
    this.failureStage,
  });

  final AudioSubtitleRequest request;
  final AudioSubtitleGenerationStatus status;
  final double progress;
  final String? path;
  final AudioSubtitleGenerationStatus? failureStage;

  String get identity => request.identity;
}

class AudioSubtitleGenerationController
    extends StateNotifier<List<AudioSubtitleJob>> {
  AudioSubtitleGenerationController(
    this._runner, {
    this.onCompleted,
    this.translationRunner,
    this.onTranslated,
  }) : super(const []);

  final AudioSubtitleRunner _runner;
  final FutureOr<void> Function(AudioSubtitleRequest request, String path)?
  onCompleted;
  final GeneratedSubtitleTranslationRunner? translationRunner;
  final FutureOr<void> Function(
    AudioSubtitleRequest request,
    String originalPath,
    GeneratedSubtitleTranslation translation,
  )?
  onTranslated;

  // Each transcription loads a separate native recognizer.
  static const _maxConcurrentJobs = 2;
  final _activeTokens = <String, CancelToken>{};

  void retryTranslation(String identity) {
    final job = state.where((job) => job.identity == identity).firstOrNull;
    if (job?.status != AudioSubtitleGenerationStatus.translationFailed ||
        job?.path == null) {
      return;
    }
    _update(job!, AudioSubtitleGenerationStatus.queued, path: job.path);
    _schedule();
  }

  void enqueue(
    Iterable<AudioSubtitleRequest> requests, {
    Set<String> skipped = const {},
  }) {
    final incoming = requests.toList(growable: false);
    if (incoming.isEmpty) return;
    // Reopening a failed translation from the audio row keeps its retry action.
    if (incoming.length == 1 &&
        skipped.contains(incoming.single.identity) &&
        state.any(
          (job) =>
              job.identity == incoming.single.identity &&
              job.status == AudioSubtitleGenerationStatus.translationFailed,
        )) {
      return;
    }
    final jobs = state.any((job) => !job.status.isFinished)
        ? List<AudioSubtitleJob>.of(state)
        : <AudioSubtitleJob>[];
    final identities = jobs
        .where((job) => !job.status.isFinished)
        .map((job) => job.identity)
        .toSet();
    for (final request in incoming) {
      if (identities.add(request.identity)) {
        jobs.removeWhere((job) => job.identity == request.identity);
        jobs.add(
          AudioSubtitleJob(
            request: request,
            status: skipped.contains(request.identity)
                ? AudioSubtitleGenerationStatus.skipped
                : AudioSubtitleGenerationStatus.queued,
          ),
        );
      }
    }
    state = List.unmodifiable(jobs);
    _schedule();
  }

  void cancel(String identity) {
    final job = state.where((job) => job.identity == identity).firstOrNull;
    if (job?.status == AudioSubtitleGenerationStatus.queued) {
      _update(job!, AudioSubtitleGenerationStatus.cancelled, path: job.path);
    } else {
      _activeTokens[identity]?.cancel();
    }
  }

  void cancelAll() {
    for (final token in _activeTokens.values) {
      token.cancel();
    }
    state = List.unmodifiable([
      for (final job in state)
        if (job.status == AudioSubtitleGenerationStatus.queued)
          AudioSubtitleJob(
            request: job.request,
            status: AudioSubtitleGenerationStatus.cancelled,
            path: job.path,
          )
        else
          job,
    ]);
  }

  void _update(
    AudioSubtitleJob job,
    AudioSubtitleGenerationStatus status, {
    double progress = 0,
    String? path,
    AudioSubtitleGenerationStatus? failureStage,
  }) {
    if (!mounted) return;
    state = List.unmodifiable([
      for (final current in state)
        if (current.identity == job.identity)
          AudioSubtitleJob(
            request: job.request,
            status: status,
            progress: progress.clamp(0.0, 1.0),
            path: path,
            failureStage: failureStage,
          )
        else
          current,
    ]);
  }

  void _schedule() {
    while (mounted && _activeTokens.length < _maxConcurrentJobs) {
      final job = state
          .where(
            (job) =>
                job.status == AudioSubtitleGenerationStatus.queued &&
                !_activeTokens.containsKey(job.identity),
          )
          .firstOrNull;
      if (job == null) return;
      final token = CancelToken();
      _activeTokens[job.identity] = token;
      unawaited(
        _run(job, token).whenComplete(() {
          _activeTokens.remove(job.identity);
          _schedule();
        }),
      );
    }
  }

  Future<void> _run(AudioSubtitleJob job, CancelToken token) async {
    var stage = AudioSubtitleGenerationStatus.checking;
    String? originalPath = job.path;
    _update(job, stage, path: originalPath);
    try {
      if (originalPath == null) {
        final result = await _runner(job.request, token, (status, progress) {
          if (token.isCancelled) return;
          stage = status;
          _update(job, status, progress: progress);
        });
        originalPath = result.path;
        if (token.isCancelled) throw token.cancelError!;
        if (mounted && originalPath != null) {
          await onCompleted?.call(job.request, originalPath);
        }
        if (result.status != AudioSubtitleGenerationStatus.completed ||
            originalPath == null ||
            translationRunner == null) {
          _update(job, result.status, progress: 1, path: originalPath);
          return;
        }
      }
      if (token.isCancelled) throw token.cancelError!;
      stage = AudioSubtitleGenerationStatus.translating;
      _update(job, stage, path: originalPath);
      final translation = await Future.any([
        translationRunner!(originalPath, token, (progress) {
          if (!token.isCancelled) {
            _update(job, stage, progress: progress, path: originalPath);
          }
        }),
        token.whenCancel.then<GeneratedSubtitleTranslation>(
          (error) => throw error,
        ),
      ]);
      if (token.isCancelled) throw token.cancelError!;
      if (mounted) {
        await onTranslated?.call(job.request, originalPath, translation);
      }
      _update(
        job,
        AudioSubtitleGenerationStatus.completed,
        progress: 1,
        path: originalPath,
      );
    } catch (_) {
      _update(
        job,
        token.isCancelled
            ? AudioSubtitleGenerationStatus.cancelled
            : stage == AudioSubtitleGenerationStatus.translating
            ? AudioSubtitleGenerationStatus.translationFailed
            : AudioSubtitleGenerationStatus.failed,
        path: originalPath,
        failureStage: stage,
      );
    }
  }

  @override
  void dispose() {
    for (final token in _activeTokens.values) {
      token.cancel();
    }
    super.dispose();
  }
}

final audioSubtitleGenerationServiceProvider =
    Provider<AudioSubtitleGenerationService>((ref) {
      return AudioSubtitleGenerationService();
    });

final generatedSubtitleTranslationServiceProvider =
    Provider<GeneratedSubtitleTranslationService>((ref) {
      return GeneratedSubtitleTranslationService();
    });

final audioSubtitleGenerationProvider =
    StateNotifierProvider<
      AudioSubtitleGenerationController,
      List<AudioSubtitleJob>
    >((ref) {
      final displayRequests = <String, int>{};
      return AudioSubtitleGenerationController(
        ref.read(audioSubtitleGenerationServiceProvider).generate,
        translationRunner: (path, token, progress) async {
          final targetLocale = await ref.read(
            effectiveSubtitleTranslationTargetLocaleProvider.future,
          );
          final save = await ref
              .read(autoSaveTranslatedLyricsProvider.notifier)
              .resolvedEnabled();
          return ref
              .read(generatedSubtitleTranslationServiceProvider)
              .translate(
                path,
                saveTranslation: save,
                targetLocale: targetLocale,
                cancelToken: token,
                onProgress: progress,
              );
        },
        onTranslated: (request, path, translation) {
          return ref
              .read(lyricControllerProvider.notifier)
              .showGeneratedTranslation(
                request.track,
                path,
                translation,
                expectedLoadRequestId: displayRequests.remove(path),
              );
        },
        onCompleted: (request, path) async {
          final current = ref.read(currentTrackProvider).valueOrNull;
          if (current != null &&
              GeneratedSubtitleStore.audioIdentity(current) ==
                  request.identity) {
            final lyrics = ref.read(lyricControllerProvider);
            if (lyrics.isLoading || lyrics.lyrics.isNotEmpty) return;
            final controller = ref.read(lyricControllerProvider.notifier);
            final load = controller.loadLyricFromLocalFile(path);
            displayRequests[path] = controller.loadRequestId;
            await load;
          }
        },
      );
    });

class AudioSubtitleActions {
  AudioSubtitleActions(this.ref);

  final Ref ref;

  /// Returns false for the subtitle picker and null when generation is declined.
  Future<bool?> startCurrentTrack({
    Future<bool> Function()? beforeGenerate,
  }) async {
    final track = ref.read(currentTrackProvider).valueOrNull;
    if (track == null) return false;
    final details = ref.read(playerWorkDetailsProvider).valueOrNull;
    final work =
        details != null &&
            GeneratedSubtitleStore.audioIdentity(details.track) ==
                GeneratedSubtitleStore.audioIdentity(track)
        ? details.work
        : Work(id: track.workId ?? 0, title: track.album ?? track.title);
    final auth = ref.read(authProvider);
    final fileList = ref.read(fileListControllerProvider);
    final loader = ref.read(playbackLyricFileTreeLoaderProvider);
    var files = fileList.matches(track) ? fileList.files : <dynamic>[];
    if (files.isEmpty &&
        ((track.workId ?? 0) < 0 ||
            canLoadPlayerWorkFileTree(
              track: track,
              isLoggedIn: auth.isLoggedIn,
              host: auth.host,
            ))) {
      try {
        files = await loader(track);
      } catch (_) {
        // Local files and complete caches can still be transcribed offline.
      }
    }
    final variants = const PlayerAudioVariantClassifier().scan(files);
    final matches = variants
        .where((variant) {
          final hash = FileTreeUtils.property(
            variant.source,
            'hash',
          )?.toString();
          if (track.hash != null) return hash == track.hash;
          final local = FileTreeUtils.property(
            variant.source,
            'localPath',
          )?.toString();
          final sourcePath =
              track.sourcePath ?? LocalFileUrl.pathFromUrl(track.url);
          if (sourcePath != null && local != null) return sourcePath == local;
          return variant.title == track.title;
        })
        .toList(growable: false);
    final variant = matches.length == 1 ? matches.single : null;
    final metadata = Map<String, dynamic>.from(work.toJson());
    metadata['children'] =
        DownloadFilePathService.annotateFileTreeWithLocalPaths(
          files.isNotEmpty
              ? files
              : [
                  {'type': 'audio', 'title': track.title, 'hash': track.hash},
                ],
        );
    final request = _request(
      track: track,
      files: files,
      variant: variant,
      host: auth.host ?? '',
      token: auth.token ?? '',
      metadata: metadata,
    );
    final active = ref
        .read(audioSubtitleGenerationProvider)
        .any(
          (job) => job.identity == request.identity && !job.status.isFinished,
        );
    if (active) return true;
    if (await ref
        .read(audioSubtitleGenerationServiceProvider)
        .hasUsableSubtitle(request, CancelToken())) {
      return false;
    }
    if (beforeGenerate != null && !await beforeGenerate()) return null;
    ref.read(audioSubtitleGenerationProvider.notifier).enqueue([request]);
    return true;
  }

  Future<bool> startWork({
    required Work work,
    required List<dynamic> fileTree,
    required List<PlayerAudioVariant> variants,
    String? workDirPath,
    Map<String, bool> downloadedFiles = const {},
    Map<String, String> fileRelativePaths = const {},
    Future<bool> Function()? beforeGenerate,
  }) async {
    if (variants.isEmpty) return false;
    final auth = ref.read(authProvider);
    final host = auth.host ?? '';
    final token = auth.token ?? '';
    final resolver = AudioFileUrlResolver(
      resolveDownloadedPath: DownloadService.instance.getDownloadedFilePath,
      downloadRootPath: () async =>
          (await DownloadService.instance.getDownloadDirectory()).path,
      resolveCachedAudioPath: CacheService.getCachedAudioFile,
    );
    final requests = <AudioSubtitleRequest>[];
    final metadata = Map<String, dynamic>.from(work.toJson());
    metadata['children'] =
        DownloadFilePathService.annotateFileTreeWithLocalPaths(fileTree);
    for (final variant in variants) {
      final queue = await const AudioTrackQueueBuilder().build(
        audioFiles: [variant.source],
        selectedFile: variant.source,
        workId: work.id,
        albumTitle: work.title,
        artworkUrl: work.coverUrl,
        unknownTitle: variant.title,
        subtitleWorkDirPath: workDirPath,
        resolveUrl: (file) => workDirPath != null
            ? resolver.resolveOffline(
                file: file,
                workDir: workDirPath,
                parentPath: variant.parentPath,
              )
            : resolver.resolveOnline(
                file: file,
                workId: work.id,
                host: host,
                token: token,
                downloadedFiles: downloadedFiles,
                fileRelativePaths: fileRelativePaths,
              ),
      );
      final track =
          queue.tracks.firstOrNull ??
          AudioTrack(
            id: variant.fullPath,
            title: variant.title,
            url: '',
            album: work.title,
            artworkUrl: work.coverUrl,
            workId: work.id,
            hash: FileTreeUtils.property(variant.source, 'hash')?.toString(),
            startTimeMs:
                (FileTreeUtils.property(variant.source, 'startTimeMs') as num?)
                    ?.toInt(),
            endTimeMs:
                (FileTreeUtils.property(variant.source, 'endTimeMs') as num?)
                    ?.toInt(),
            subtitleWorkDirPath: workDirPath,
          );
      requests.add(
        _request(
          track: track,
          files: fileTree,
          variant: variant,
          host: host,
          token: token,
          metadata: metadata,
        ),
      );
    }
    final skipped = <String>{};
    if (beforeGenerate != null) {
      final service = ref.read(audioSubtitleGenerationServiceProvider);
      final active = ref
          .read(audioSubtitleGenerationProvider)
          .where((job) => !job.status.isFinished)
          .map((job) => job.identity)
          .toSet();
      for (final request in requests) {
        if (active.contains(request.identity)) continue;
        if (await service.hasUsableSubtitle(request, CancelToken())) {
          skipped.add(request.identity);
          continue;
        }
        if (!await beforeGenerate()) return false;
        break;
      }
    }
    ref
        .read(audioSubtitleGenerationProvider.notifier)
        .enqueue(requests, skipped: skipped);
    return true;
  }

  AudioSubtitleRequest _request({
    required AudioTrack track,
    required List<dynamic> files,
    PlayerAudioVariant? variant,
    required String host,
    required String token,
    Map<String, dynamic>? metadata,
  }) {
    final original = variant?.source;
    final source = original is AudioFile ? original.toJson() : original;
    var url =
        FileTreeUtils.property(source, 'mediaDownloadUrl')?.toString() ?? '';
    final isJapaneseAsmr = (track.workId ?? 0) < 0;
    final normalizedHost = host.isEmpty || isJapaneseAsmr
        ? ''
        : AudioFileUrlResolver.normalizeMediaHost(host);
    if (url.startsWith('/')) url = '$normalizedHost$url';
    if (url.isEmpty && normalizedHost.isNotEmpty && track.hash != null) {
      url =
          '$normalizedHost/api/media/download/${track.hash}/'
          '${Uri.encodeComponent(track.title)}';
    }
    if (!isJapaneseAsmr &&
        url.isNotEmpty &&
        token.isNotEmpty &&
        !url.contains('token=')) {
      url += '${url.contains('?') ? '&' : '?'}token=$token';
    }
    final size = FileTreeUtils.property(source, 'size');
    return AudioSubtitleRequest(
      track: track,
      fileTree: List.unmodifiable(files),
      parentPath: variant?.parentPath,
      downloadUrl: url.isEmpty ? null : url,
      originalDownloadUrl:
          FileTreeUtils.property(source, 'originalDownloadUrl') as String?,
      totalBytes: size is num ? size.toInt() : null,
      workMetadata: metadata,
      host: host,
      token: token,
    );
  }
}

final audioSubtitleActionsProvider = Provider<AudioSubtitleActions>((ref) {
  return AudioSubtitleActions(ref);
});
