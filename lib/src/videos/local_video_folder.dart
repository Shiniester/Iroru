import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

const localVideoExtensions = {
  '3gp',
  'avi',
  'flv',
  'm2ts',
  'm4v',
  'mkv',
  'mov',
  'mp4',
  'mpeg',
  'mpg',
  'mts',
  'ogv',
  'ts',
  'webm',
  'wmv',
};

bool isLocalVideoFile(String path) {
  final extension = p.extension(path).toLowerCase();
  return extension.isNotEmpty &&
      localVideoExtensions.contains(extension.substring(1));
}

typedef LocalVideoFolder = ({String id, String name});

typedef LocalVideoFile = ({
  String name,
  String path,
  String relativeDirectory,
  int modified,
  int size,
});

const _folderChannel = MethodChannel(
  'com.meteor.kikoeruflutter/local_video_folder',
);

bool get _usesPlatformFolderAccess => switch (defaultTargetPlatform) {
  TargetPlatform.android || TargetPlatform.iOS || TargetPlatform.macOS => true,
  _ => false,
};

Future<LocalVideoFolder?> pickLocalVideoFolder() async {
  if (_usesPlatformFolderAccess) {
    final folder = await _folderChannel.invokeMapMethod<String, Object?>(
      'pickFolder',
    );
    return folder == null
        ? null
        : (id: folder['id'] as String, name: folder['name'] as String);
  }
  final path = await FilePicker.platform.getDirectoryPath(
    lockParentWindow: true,
  );
  if (path == null) return null;
  final name = p.basename(path);
  return (id: path, name: name.isEmpty ? path : name);
}

Future<List<LocalVideoFile>> listLocalVideoFiles(
  LocalVideoFolder folder,
) async {
  final videos = <LocalVideoFile>[];
  if (_usesPlatformFolderAccess) {
    final listed = await _folderChannel.invokeListMethod<Map<Object?, Object?>>(
      'listVideos',
      {'id': folder.id, 'extensions': localVideoExtensions.toList()},
    );
    for (final file in listed!) {
      videos.add((
        name: file['name'] as String,
        path: file['path'] as String,
        relativeDirectory: file['relativeDirectory'] as String,
        modified: file['modified'] as int,
        size: file['size'] as int,
      ));
    }
  } else {
    await for (final entry in Directory(
      folder.id,
    ).list(recursive: true, followLinks: false)) {
      if (entry is! File || !isLocalVideoFile(entry.path)) continue;
      final stat = await entry.stat();
      if (stat.type != FileSystemEntityType.file) continue;
      final parent = p.relative(p.dirname(entry.path), from: folder.id);
      videos.add((
        name: p.basename(entry.path),
        path: entry.path,
        relativeDirectory: parent == '.' ? '' : p.split(parent).join('/'),
        modified: stat.modified.millisecondsSinceEpoch,
        size: stat.size,
      ));
    }
  }
  return videos..sort((left, right) {
    final byName = left.name.toLowerCase().compareTo(right.name.toLowerCase());
    if (byName != 0) return byName;
    final byDirectory = left.relativeDirectory.compareTo(
      right.relativeDirectory,
    );
    return byDirectory != 0 ? byDirectory : left.path.compareTo(right.path);
  });
}

Future<void> releaseLocalVideoFolder(LocalVideoFolder folder) async {
  if (_usesPlatformFolderAccess) {
    await _folderChannel.invokeMethod<void>('releaseFolder', {'id': folder.id});
  }
}
