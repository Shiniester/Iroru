import 'dart:async';
import 'dart:io';

import 'package:pool/pool.dart';

import 'remote_asset_cache.dart';

/// Shares request slots across original audio ranges and HLS segments.
abstract final class AudioDownloadSegments {
  static const limit = 32;
  static final _requests = Pool(limit);
  static int _activeFiles = 0;

  static Stream<List<int>> ordered({
    required int count,
    required Future<List<int>> Function(int index) fetch,
    required RemoteAssetCancellation cancellation,
    bool parallel = true,
  }) async* {
    final ready = <int, (PoolResource, List<int>)>{};
    var changed = Completer<void>();
    AsyncError? failure;
    var stopped = false;

    void wake() {
      if (!changed.isCompleted) changed.complete();
    }

    Future<void> load(int index) async {
      final slot = await _requests.request();
      try {
        if (stopped || cancellation.isCancelled || failure != null) return;
        final bytes = await fetch(index);
        // Completed segments also occupy slots until the writer takes them.
        if (!stopped) ready[index] = (slot, bytes);
      } catch (error, stack) {
        failure ??= AsyncError(error, stack);
      } finally {
        if (!ready.containsKey(index)) slot.release();
        wake();
      }
    }

    _activeFiles++;
    unawaited(cancellation.whenCancelled.then((_) => wake()));
    var next = 0;
    try {
      for (var index = 0; index < count; index++) {
        // Keep a bounded window even when the first response is the slowest.
        final window = parallel ? (limit / _activeFiles).ceil() : 1;
        while (next < count &&
            next - index < window &&
            !cancellation.isCancelled &&
            failure == null) {
          unawaited(load(next++));
        }
        while (!ready.containsKey(index) &&
            failure == null &&
            !cancellation.isCancelled) {
          await changed.future;
          changed = Completer<void>();
        }
        if (cancellation.isCancelled) {
          throw const HttpException('Audio download cancelled');
        }
        final error = failure;
        if (error != null) {
          Error.throwWithStackTrace(error.error, error.stackTrace);
        }
        final (slot, bytes) = ready.remove(index)!;
        slot.release();
        yield bytes;
      }
    } finally {
      stopped = true;
      for (final (slot, _) in ready.values) {
        slot.release();
      }
      ready.clear();
      _activeFiles--;
    }
  }
}
