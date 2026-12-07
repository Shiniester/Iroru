import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iroru/src/videos/local_video_folder.dart';

void main() {
  test(
    'lists video files recursively without following directory links',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final root = await Directory.systemTemp.createTemp('iroru-local-videos');
      addTearDown(() => root.delete(recursive: true));
      final folder = await Directory.fromUri(
        root.uri.resolve('Movies/'),
      ).create();
      final nested = await Directory.fromUri(
        folder.uri.resolve('Series/'),
      ).create();
      final outside = await Directory.fromUri(
        root.uri.resolve('Outside/'),
      ).create();
      await File.fromUri(folder.uri.resolve('clip.MKV')).writeAsBytes([0]);
      await File.fromUri(nested.uri.resolve('clip.MKV')).writeAsBytes([0, 1]);
      await File.fromUri(folder.uri.resolve('playlist.m3u8')).create();
      await File.fromUri(nested.uri.resolve('notes.txt')).create();
      await File.fromUri(outside.uri.resolve('outside.mp4')).create();
      if (!Platform.isWindows) {
        await Link.fromUri(folder.uri.resolve('linked')).create(outside.path);
      }

      final videos = await listLocalVideoFiles((
        id: folder.path,
        name: 'Movies',
      ));
      expect(videos.map((video) => video.name), ['clip.MKV', 'clip.MKV']);
      expect(videos.map((video) => video.relativeDirectory), ['', 'Series']);
      expect(videos.map((video) => video.size), [1, 2]);
      expect(videos.every((video) => video.modified > 0), isTrue);
    },
  );
}
