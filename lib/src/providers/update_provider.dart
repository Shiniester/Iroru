import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/update_service.dart';

export '../services/update_service.dart'
    show UpdateChannel, UpdateInfo, UpdateService;

/// Provider for the update service singleton
final updateServiceProvider = Provider<UpdateService>((ref) {
  return UpdateService();
});

final updateInfoProvider = Provider<UpdateInfo?>(
  (ref) => ref.watch(
    updateCheckControllerProvider.select((state) => state.updateInfo),
  ),
);

final showUpdateRedDotProvider = Provider<bool>(
  (ref) => ref.watch(
    updateCheckControllerProvider.select((state) => state.showRedDot),
  ),
);

final hasNewVersionProvider = Provider<bool>(
  (ref) => ref.watch(updateInfoProvider) != null,
);

enum UpdateCheckOutcome { available, upToDate, noBetaRelease, failed, stale }

class UpdateCheckResult {
  const UpdateCheckResult(this.outcome, [this.updateInfo]);

  final UpdateCheckOutcome outcome;
  final UpdateInfo? updateInfo;
}

enum _UpdateCheckPhase { idle, automatic, manual, savingChannel }

class UpdateCheckState {
  const UpdateCheckState._({
    this._phase = _UpdateCheckPhase.idle,
    this.selectedChannel,
    this.updateInfo,
    this.showRedDot = false,
  });

  final _UpdateCheckPhase _phase;
  final UpdateChannel? selectedChannel;
  final UpdateInfo? updateInfo;
  final bool showRedDot;

  bool get isChecking =>
      _phase == _UpdateCheckPhase.automatic || isCheckingManually;
  bool get isCheckingManually => _phase == _UpdateCheckPhase.manual;

  UpdateCheckState _copyWith({
    _UpdateCheckPhase? phase,
    UpdateChannel? selectedChannel,
    bool? showRedDot,
  }) => UpdateCheckState._(
    phase: phase ?? _phase,
    selectedChannel: selectedChannel ?? this.selectedChannel,
    updateInfo: updateInfo,
    showRedDot: showRedDot ?? this.showRedDot,
  );
}

class UpdateCheckController extends StateNotifier<UpdateCheckState> {
  UpdateCheckController(this._updateService, this._resetDownload)
    : super(const UpdateCheckState._());

  final UpdateService _updateService;
  final void Function() _resetDownload;

  int _operation = 0;
  bool _checkMarkedRead = false;
  bool _skipCheckAfterSave = false;

  Future<UpdateChannel> loadSelectedChannel({String? currentVersion}) async {
    final current = mounted ? state.selectedChannel : null;
    if (current != null) return current;
    final saved = await _updateService.getUpdateChannel(
      currentVersion: currentVersion,
    );
    if (!mounted) return saved;
    if (state.selectedChannel case final channel?) return channel;
    if (state._phase != _UpdateCheckPhase.savingChannel) {
      state = state._copyWith(selectedChannel: saved);
    }
    return saved;
  }

  Future<UpdateCheckResult> checkForUpdates({
    bool force = false,
    bool autoCheck = false,
  }) async {
    if (!mounted ||
        state._phase == _UpdateCheckPhase.savingChannel ||
        (autoCheck && state.isCheckingManually)) {
      return const UpdateCheckResult(UpdateCheckOutcome.stale);
    }
    final operation = ++_operation;
    _checkMarkedRead = false;
    state = state._copyWith(
      phase: autoCheck ? _UpdateCheckPhase.automatic : _UpdateCheckPhase.manual,
    );
    try {
      final channel = await loadSelectedChannel();
      if (!_isCurrent(operation)) {
        return const UpdateCheckResult(UpdateCheckOutcome.stale);
      }

      final updateInfo = await _updateService.checkForUpdates(
        force: force,
        channel: channel,
      );
      if (!_isCurrent(operation)) {
        return const UpdateCheckResult(UpdateCheckOutcome.stale);
      }

      final available = updateInfo?.hasNewVersion == true;
      final showRedDot =
          autoCheck &&
          available &&
          await _updateService.shouldShowRedDot(channel: channel);
      if (!_isCurrent(operation)) {
        return const UpdateCheckResult(UpdateCheckOutcome.stale);
      }

      state = UpdateCheckState._(
        phase: state._phase,
        selectedChannel: channel,
        updateInfo: available ? updateInfo : null,
        showRedDot: showRedDot && !_checkMarkedRead,
      );
      if (!_isCurrent(operation)) {
        return const UpdateCheckResult(UpdateCheckOutcome.stale);
      }
      if (available && (!autoCheck || _checkMarkedRead)) {
        await _markAsNotified(channel);
        if (!_isCurrent(operation)) {
          return const UpdateCheckResult(UpdateCheckOutcome.stale);
        }
      }

      if (available) {
        return UpdateCheckResult(UpdateCheckOutcome.available, updateInfo);
      }
      return UpdateCheckResult(
        channel == UpdateChannel.beta && updateInfo == null
            ? UpdateCheckOutcome.noBetaRelease
            : UpdateCheckOutcome.upToDate,
      );
    } catch (_) {
      return UpdateCheckResult(
        _isCurrent(operation)
            ? UpdateCheckOutcome.failed
            : UpdateCheckOutcome.stale,
      );
    } finally {
      if (_isCurrent(operation)) {
        state = state._copyWith(phase: _UpdateCheckPhase.idle);
      }
    }
  }

  Future<UpdateCheckResult> selectUpdateChannel(UpdateChannel channel) async {
    if (!mounted) return const UpdateCheckResult(UpdateCheckOutcome.stale);
    final operation = ++_operation;
    _skipCheckAfterSave = false;
    state = UpdateCheckState._(
      phase: _UpdateCheckPhase.savingChannel,
      selectedChannel: state.selectedChannel,
    );
    _resetDownload();

    try {
      await _updateService.setUpdateChannel(channel);
    } catch (_) {
      if (!_isCurrent(operation)) {
        return const UpdateCheckResult(UpdateCheckOutcome.stale);
      }
      UpdateChannel? savedChannel;
      try {
        savedChannel = await _updateService.getUpdateChannel();
      } catch (_) {}
      if (!_isCurrent(operation)) {
        return const UpdateCheckResult(UpdateCheckOutcome.stale);
      }
      final skipCheck = _skipCheckAfterSave;
      state = state._copyWith(
        phase: _UpdateCheckPhase.idle,
        selectedChannel: savedChannel,
      );
      return UpdateCheckResult(
        skipCheck ? UpdateCheckOutcome.stale : UpdateCheckOutcome.failed,
      );
    }
    if (!_isCurrent(operation)) {
      return const UpdateCheckResult(UpdateCheckOutcome.stale);
    }
    final skipCheck = _skipCheckAfterSave;
    state = state._copyWith(
      phase: _UpdateCheckPhase.idle,
      selectedChannel: channel,
    );
    if (skipCheck) return const UpdateCheckResult(UpdateCheckOutcome.stale);
    return checkForUpdates(force: true);
  }

  void cancelManualCheck() {
    if (!mounted) return;
    if (state._phase == _UpdateCheckPhase.savingChannel) {
      _skipCheckAfterSave = true;
    } else if (state.isCheckingManually) {
      final cancellation = ++_operation;
      scheduleMicrotask(() {
        if (_isCurrent(cancellation)) {
          state = state._copyWith(phase: _UpdateCheckPhase.idle);
        }
      });
    }
  }

  void markUpdatesRead() {
    if (state.showRedDot) state = state._copyWith(showRedDot: false);
    if (state.isChecking) {
      _checkMarkedRead = true;
    } else if (state._phase != _UpdateCheckPhase.savingChannel) {
      unawaited(_markAsNotified(state.selectedChannel));
    }
  }

  Future<void> _markAsNotified(UpdateChannel? channel) async {
    try {
      await _updateService.markAsNotified(channel: channel);
    } catch (_) {
      // Notification persistence must not fail an update check.
    }
  }

  bool _isCurrent(int operation) => mounted && operation == _operation;
}

/// Status of update download and installation
enum UpdateStatus { idle, downloading, readyToInstall, installing, failed }

/// State of the current update download and installation operation
class UpdateState {
  final UpdateStatus status;
  final double progress; // 0.0 to 1.0
  final int receivedBytes;
  final int totalBytes;
  final String? downloadedFilePath;
  final String? errorMessage;

  const UpdateState({
    this.status = UpdateStatus.idle,
    this.progress = 0.0,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.downloadedFilePath,
    this.errorMessage,
  });

  UpdateState copyWith({
    UpdateStatus? status,
    double? progress,
    int? receivedBytes,
    int? totalBytes,
    String? downloadedFilePath,
    String? errorMessage,
  }) {
    return UpdateState(
      status: status ?? this.status,
      progress: progress ?? this.progress,
      receivedBytes: receivedBytes ?? this.receivedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      downloadedFilePath: downloadedFilePath ?? this.downloadedFilePath,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }
}

/// Controller for downloading and installing app updates
class UpdateController extends StateNotifier<UpdateState> {
  final UpdateService _updateService;
  CancelToken? _cancelToken;

  UpdateController(this._updateService) : super(const UpdateState());

  /// Start downloading the update asset specified in [info].
  Future<void> startDownload(UpdateInfo info) async {
    _cancelToken?.cancel('Another update download started');
    _cancelToken = null;
    final downloadUrl = info.downloadUrl;
    if (downloadUrl == null) {
      state = const UpdateState(
        status: UpdateStatus.failed,
        errorMessage: '未找到适用于当前系统的安装包',
      );
      return;
    }

    final cancelToken = CancelToken();
    _cancelToken = cancelToken;
    state = UpdateState(
      status: UpdateStatus.downloading,
      progress: 0.0,
      receivedBytes: 0,
      totalBytes: info.assetSize ?? 0,
    );

    try {
      final fileName = info.assetName ?? 'Iroru_update';
      final file = await _updateService.downloadUpdate(
        downloadUrl: downloadUrl,
        fileName: fileName,
        assetDigest: info.assetDigest,
        cancelToken: cancelToken,
        onProgress: (received, total) {
          if (!_isCurrentDownload(cancelToken) || cancelToken.isCancelled) {
            return;
          }
          final progress = total > 0 ? (received / total).clamp(0.0, 1.0) : 0.0;
          state = state.copyWith(
            status: UpdateStatus.downloading,
            progress: progress,
            receivedBytes: received,
            totalBytes: total > 0 ? total : (info.assetSize ?? 0),
          );
        },
      );

      if (!_isCurrentDownload(cancelToken) || cancelToken.isCancelled) {
        return;
      }
      state = state.copyWith(
        status: UpdateStatus.readyToInstall,
        progress: 1.0,
        downloadedFilePath: file.path,
      );

      // Automatically trigger installation after download finishes
      await _install(cancelToken: cancelToken);
    } catch (e) {
      if (!_isCurrentDownload(cancelToken)) return;
      if (cancelToken.isCancelled) {
        state = const UpdateState(status: UpdateStatus.idle);
      } else {
        state = state.copyWith(
          status: UpdateStatus.failed,
          errorMessage: e.toString(),
        );
      }
    }
  }

  /// Cancel any active download.
  void cancelDownload() {
    _cancelToken?.cancel('User cancelled download');
    _cancelToken = null;
    state = const UpdateState(status: UpdateStatus.idle);
  }

  /// Launch the installer for the downloaded update.
  Future<bool> install() {
    final cancelToken = _cancelToken;
    if (cancelToken == null) return Future.value(false);
    return _install(cancelToken: cancelToken);
  }

  Future<bool> _install({required CancelToken cancelToken}) async {
    final path = state.downloadedFilePath;
    if (path == null || !_isCurrentDownload(cancelToken)) return false;

    state = state.copyWith(status: UpdateStatus.installing);
    final success = await _updateService.installUpdate(path);
    if (!_isCurrentDownload(cancelToken) || state.downloadedFilePath != path) {
      return false;
    }
    state = state.copyWith(
      status: UpdateStatus.readyToInstall,
      errorMessage: success ? null : '打开安装程序失败',
    );
    return success;
  }

  /// Reset the controller to idle state.
  void reset() {
    _cancelToken?.cancel();
    _cancelToken = null;
    state = const UpdateState(status: UpdateStatus.idle);
  }

  bool _isCurrentDownload(CancelToken token) => identical(_cancelToken, token);

  @override
  void dispose() {
    _cancelToken?.cancel();
    _cancelToken = null;
    super.dispose();
  }
}

/// Provider for update download/install state and actions
final updateControllerProvider =
    StateNotifierProvider<UpdateController, UpdateState>((ref) {
      final updateService = ref.watch(updateServiceProvider);
      return UpdateController(updateService);
    });

final updateCheckControllerProvider =
    StateNotifierProvider<UpdateCheckController, UpdateCheckState>((ref) {
      final updateService = ref.watch(updateServiceProvider);
      return UpdateCheckController(
        updateService,
        () => ref.read(updateControllerProvider.notifier).reset(),
      );
    });
