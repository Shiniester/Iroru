import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:iroru/src/videos/local_video_thumbnails.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final libmpv = Platform.environment['KIKOFLU_AUDIO_LIBMPV'];
  final samplePath = Platform.environment['IRORU_THUMBNAIL_TEST_VIDEO'];

  test(
    'libmpv generates a thumbnail from a local video',
    () async {
      MediaKit.ensureInitialized(libmpv: libmpv);
      final root = await Directory.systemTemp.createTemp(
        'iroru-thumbnail-test-',
      );
      final originalPaths = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Paths(root.path);
      addTearDown(() {
        PathProviderPlatform.instance = originalPaths;
        return root.delete(recursive: true);
      });
      final video = File(samplePath!);
      final thumbnails = LocalVideoThumbnails();
      addTearDown(thumbnails.dispose);
      final stat = await video.stat();
      final bytes = await thumbnails.load(
        video.path,
        modified: stat.modified.millisecondsSinceEpoch,
        size: stat.size,
      );
      expect(bytes, isNotNull);
      final frame = image.decodeJpg(bytes!);
      expect(frame, isNotNull);
      expect(frame!.width, lessThanOrEqualTo(320));
      expect(frame.height, lessThanOrEqualTo(320));
      final next = await thumbnails.load(
        video.path,
        modified: stat.modified.millisecondsSinceEpoch,
        size: stat.size,
      );
      expect(next, bytes);
    },
    skip: libmpv == null || samplePath == null
        ? 'Set KIKOFLU_AUDIO_LIBMPV and IRORU_THUMBNAIL_TEST_VIDEO to test libmpv.'
        : false,
  );
}

class _Paths extends PathProviderPlatform {
  _Paths(this.directory);

  final String directory;

  @override
  Future<String?> getTemporaryPath() async => directory;

  @override
  Future<String?> getApplicationCachePath() async => directory;
}
