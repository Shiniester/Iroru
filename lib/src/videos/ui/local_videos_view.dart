import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../l10n/app_localizations.dart';
import '../../providers/works_provider.dart' show LayoutType;
import '../../utils/snackbar_util.dart';
import '../../widgets/local_history_card.dart';
import '../../widgets/privacy_blur_cover.dart';
import '../local_video_folder.dart';
import '../local_video_thumbnails.dart';
import 'video_collection_view.dart';

class LocalVideosView extends StatefulWidget {
  const LocalVideosView({
    super.key,
    required this.layoutType,
    required this.onOpen,
  });

  final LayoutType layoutType;
  final ValueChanged<LocalVideoFile> onOpen;

  @override
  LocalVideosViewState createState() => LocalVideosViewState();
}

class LocalVideosViewState extends State<LocalVideosView> {
  static const _folderKey = 'local_video_folder';

  final _scrollController = ScrollController();
  final _thumbnails = LocalVideoThumbnails();
  LocalVideoFolder? _folder;
  List<LocalVideoFile> _videos = [];
  Set<String> _duplicateNames = {};
  Set<String> _visiblePaths = {};
  bool _busy = true;
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_openFolder());
  }

  Future<void> _openFolder() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      final stored = prefs.getStringList(_folderKey);
      if (stored == null || stored.length != 2) {
        await _pickFolder(prefs);
      } else {
        _folder = (id: stored[0], name: stored[1]);
        final videos = await listLocalVideoFiles(_folder!);
        if (mounted) _publishVideos(videos);
      }
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> changeFolder() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _pickFolder(await SharedPreferences.getInstance());
    } catch (_) {
      if (mounted) {
        SnackBarUtil.showError(context, S.of(context).localVideoFolderFailed);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickFolder(SharedPreferences prefs) async {
    if (!mounted) return;
    final previous = _folder;
    final selected = await pickLocalVideoFolder();
    if (selected == null) return;

    var saved = false;
    try {
      if (!mounted) return;
      final videos = await listLocalVideoFiles(selected);
      if (!mounted) return;
      saved = await prefs.setStringList(_folderKey, [
        selected.id,
        selected.name,
      ]);
      if (!saved) throw StateError('Failed to save the local video folder.');
      if (mounted) {
        _folder = selected;
        _loadFailed = false;
        if (_scrollController.hasClients) _scrollController.jumpTo(0);
        _publishVideos(videos);
      }
    } finally {
      final unused = saved ? previous : selected;
      if (unused != null && selected.id != previous?.id) {
        await releaseLocalVideoFolder(unused).catchError((Object _) {});
      }
    }
  }

  void _publishVideos(List<LocalVideoFile> videos) {
    final names = <String>{};
    final duplicateNames = <String>{};
    for (final video in videos) {
      final name = video.name.toLowerCase();
      if (!names.add(name)) duplicateNames.add(name);
    }
    setState(() {
      _videos = videos;
      _duplicateNames = duplicateNames;
      _visiblePaths = {};
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _thumbnails.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    if (_busy) return const Center(child: CircularProgressIndicator());
    final folder = _folder;
    if (_loadFailed || folder == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_loadFailed) ...[
                Text(s.localVideoFolderFailed, textAlign: TextAlign.center),
                const SizedBox(height: 12),
              ],
              FilledButton.icon(
                onPressed: changeFolder,
                icon: const Icon(Icons.folder_open_outlined),
                label: Text(s.selectLocalVideoFolder),
              ),
            ],
          ),
        ),
      );
    }
    return VideoCollectionView<LocalVideoFile>(
      items: _videos,
      layoutType: widget.layoutType,
      itemId: (video) => video.path,
      itemBuilder: (context, video, _) => LocalHistoryCard(
        layoutType: widget.layoutType,
        title: video.name,
        sourceLabel: !_duplicateNames.contains(video.name.toLowerCase())
            ? ''
            : video.relativeDirectory.isEmpty
            ? folder.name
            : video.relativeDirectory,
        cover: _LocalVideoCover(
          key: ValueKey((video.path, video.modified, video.size)),
          video: video,
          thumbnails: _thumbnails,
          visible: _visiblePaths.contains(video.path),
        ),
        onOpen: () => widget.onOpen(video),
      ),
      controller: _scrollController,
      pageStorageKey: PageStorageKey<String>('local-video-folder-${folder.id}'),
      onVisibleItemsChanged: (videos, _) {
        final paths = videos.map((video) => video.path).toSet();
        if (!setEquals(_visiblePaths, paths)) {
          setState(() => _visiblePaths = paths);
        }
      },
      emptyBuilder: (_) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(s.noLocalVideos, textAlign: TextAlign.center),
        ),
      ),
    );
  }
}

class _LocalVideoCover extends StatefulWidget {
  const _LocalVideoCover({
    super.key,
    required this.video,
    required this.thumbnails,
    required this.visible,
  });

  final LocalVideoFile video;
  final LocalVideoThumbnails thumbnails;
  final bool visible;

  @override
  State<_LocalVideoCover> createState() => _LocalVideoCoverState();
}

class _LocalVideoCoverState extends State<_LocalVideoCover> {
  Future<Uint8List?>? _image;

  @override
  Widget build(BuildContext context) {
    if (widget.visible) {
      _image ??= widget.thumbnails.load(
        widget.video.path,
        modified: widget.video.modified,
        size: widget.video.size,
      );
    }
    return FutureBuilder<Uint8List?>(
      future: _image,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        final placeholder = ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: const Center(child: Icon(Icons.movie_outlined)),
        );
        return bytes == null
            ? placeholder
            : PrivacyBlurCover(
                child: Image.memory(
                  bytes,
                  fit: BoxFit.cover,
                  excludeFromSemantics: true,
                  errorBuilder: (_, _, _) => placeholder,
                ),
              );
      },
    );
  }
}
