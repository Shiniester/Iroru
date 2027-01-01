import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:iroru/src/services/audio_download_segments.dart';
import 'package:iroru/src/services/remote_asset_cache.dart';

void main() {
  test(
    'files share slots and a queued cancellation starts no requests',
    () async {
      const limit = AudioDownloadSegments.limit;
      final release = Completer<void>();
      final full = Completer<void>();
      var active = 0;
      var peak = 0;
      final started = <int>[];

      Future<List<int>> download(
        int file,
        RemoteAssetCancellation token,
      ) async {
        final segments = AudioDownloadSegments.ordered(
          count: limit + 1,
          cancellation: token,
          fetch: (index) async {
            started.add(file);
            active++;
            if (active > peak) peak = active;
            if (active == limit && !full.isCompleted) full.complete();
            await (index == 0 ? release.future : full.future);
            active--;
            return [index];
          },
        );
        return segments.expand((bytes) => bytes).toList();
      }

      final first = download(1, RemoteAssetCancellation());
      await full.future;
      final cancel = RemoteAssetCancellation();
      final second = download(2, cancel);
      final third = download(3, RemoteAssetCancellation());
      await pumpEventQueue();
      expect(started, everyElement(1));
      cancel.cancel();
      await expectLater(second, throwsA(isA<HttpException>()));
      release.complete();
      final expected = List.generate(limit + 1, (index) => index);
      expect(await first, expected);
      expect(await third, expected);
      expect(peak, limit);
      expect(started, isNot(contains(2)));
    },
  );

  test(
    'a later error is reported without waiting for a slow first segment',
    () async {
      final slow = Completer<List<int>>();
      final result = AudioDownloadSegments.ordered(
        count: 2,
        cancellation: RemoteAssetCancellation(),
        fetch: (index) async {
          if (index == 0) return slow.future;
          throw const FormatException('Invalid segment');
        },
      ).drain<void>();
      try {
        await expectLater(
          result.timeout(const Duration(seconds: 5)),
          throwsFormatException,
        );
      } finally {
        slow.complete([0]);
      }
    },
  );
}
