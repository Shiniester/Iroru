import 'package:flutter_test/flutter_test.dart';
import 'package:iroru/src/models/audio_tap_playlist_mode.dart';
import 'package:iroru/src/models/work.dart';
import 'package:iroru/src/services/audio_playback_plan_builder.dart';

Map<String, dynamic> audioItem(String title, {String? hash}) {
  return {'type': 'audio', 'title': title, if (hash != null) 'hash': hash};
}

Map<String, dynamic> folderItem(String title, List<dynamic> children) {
  return {'type': 'folder', 'title': title, 'children': children};
}

const _work = Work(
  id: 123456,
  title: 'Work Title',
  vas: [
    Va(id: '1', name: 'Alice'),
    Va(id: '2', name: 'Bob'),
  ],
);

void main() {
  test(
    'downloaded JP-ASMR tracks prefer local artwork and fall back to the work cover',
    () async {
      const work = Work(
        id: -31,
        title: 'Work',
        coverUrl: 'https://jp.example/cover.jpg',
      );
      final file = audioItem('chapter.aac', hash: 'jp-31-chapter-5000');
      for (final cover in [null, 'file:///downloads/cover.jpg']) {
        final plan = await const AudioPlaybackPlanBuilder().build(
          fileTree: [file],
          parentPath: '',
          selectedFile: file,
          resolveUrl: (_) async => 'file:///downloads/chapter.aac',
          work: work,
          unknownTitle: 'Unknown',
          artworkUrl: cover,
        );
        expect(plan.queue!.tracks.single.artworkUrl, cover ?? work.coverUrl);
      }
    },
  );

  test('queues translated names without changing original audio identity', () async {
    final first = audioItem('original.wav');
    final second = audioItem('untranslated.wav');
    for (final mode in AudioTapPlaylistMode.values) {
      final plan = await const AudioPlaybackPlanBuilder().build(
        fileTree: [first, second],
        parentPath: '',
        selectedFile: first,
        resolveUrl: (file) async => 'file:///downloads/${file['title']}',
        work: _work,
        unknownTitle: 'Unknown',
        translatedTitles: {'original.wav': 'translated.wav'},
        translatedAlbumTitle: 'Translated work',
        playlistMode: mode,
      );

      final track = plan.queue!.tracks.first;
      expect(track.id, 'original.wav');
      expect(track.title, 'original.wav');
      expect(track.album, 'Work Title');
      expect(track.sourcePath, '/downloads/original.wav');
      expect(track.displayTitle, 'translated.wav');
      expect(track.displayAlbum, 'Translated work');
      if (mode == AudioTapPlaylistMode.replaceQueue) {
        expect(plan.queue!.tracks.last.displayTitle, 'untranslated.wav');
      }
    }
  });

  test('explicit audio list builds an ordered cross-directory queue', () async {
    final first = audioItem('track01.wav', hash: 'h1');
    final second = audioItem('track02.wav', hash: 'h2');
    final subtitle = {
      'type': 'text',
      'title': 'track01.srt',
      'hash': 'subtitle',
    };
    final tree = [
      folderItem('A', [first, subtitle]),
      folderItem('B', [second]),
    ];
    for (final mode in AudioTapPlaylistMode.values) {
      final plan = await const AudioPlaybackPlanBuilder().build(
        fileTree: tree,
        parentPath: 'B',
        audioFiles: [first, subtitle, second],
        selectedFile: second,
        resolveUrl: (file) async => 'file://${file['hash']}',
        work: _work,
        unknownTitle: 'Unknown',
        playlistMode: mode,
      );
      expect(plan.status, AudioPlaybackPlanStatus.ready);
      expect(
        plan.queue!.tracks.map((track) => track.id),
        mode == AudioTapPlaylistMode.replaceQueue ? ['h1', 'h2'] : ['h2'],
      );
      expect(
        plan.queue!.startIndex,
        mode == AudioTapPlaylistMode.replaceQueue ? 1 : 0,
      );
    }
  });

  test(
    'explicit list cannot play a file outside the visible audio selection',
    () async {
      final selected = audioItem('hidden.mp3', hash: 'hidden');
      final visible = audioItem('visible.wav', hash: 'visible');
      final plan = await const AudioPlaybackPlanBuilder().build(
        fileTree: [selected, visible],
        parentPath: '',
        audioFiles: [visible],
        selectedFile: selected,
        resolveUrl: (_) async => 'file://ok',
        work: _work,
        unknownTitle: 'Unknown',
      );
      expect(plan.status, AudioPlaybackPlanStatus.selectedFileMissing);
    },
  );

  test(
    'returns missing when selected file is outside the parent directory',
    () async {
      final fileTree = [
        folderItem('Disc 1', [audioItem('track01.mp3', hash: 'h1')]),
        folderItem('Disc 2', [audioItem('track02.mp3', hash: 'h2')]),
      ];

      final plan = await const AudioPlaybackPlanBuilder().build(
        fileTree: fileTree,
        parentPath: 'Disc 1',
        selectedFile: audioItem('track02.mp3', hash: 'h2'),
        resolveUrl: (_) async => 'file://ok',
        work: _work,
        unknownTitle: 'Unknown',
      );

      expect(plan.status, AudioPlaybackPlanStatus.selectedFileMissing);
      expect(plan.selectedTitle, 'track02.mp3');
      expect(plan.queue, isNull);
    },
  );

  test('returns empty when no queue items have playable urls', () async {
    final selectedFile = audioItem('track01.mp3', hash: 'h1');

    final plan = await const AudioPlaybackPlanBuilder().build(
      fileTree: [selectedFile],
      parentPath: '',
      selectedFile: selectedFile,
      resolveUrl: (_) async => null,
      work: _work,
      unknownTitle: 'Unknown',
    );

    expect(plan.status, AudioPlaybackPlanStatus.emptyQueue);
    expect(plan.selectedTitle, 'track01.mp3');
    expect(plan.queue, isNull);
  });

  test('builds a ready queue with work metadata', () async {
    final fileTree = [
      audioItem('track01.mp3', hash: 'h1'),
      audioItem('track02.mp3', hash: 'h2'),
    ];

    final plan = await const AudioPlaybackPlanBuilder().build(
      fileTree: fileTree,
      parentPath: '',
      selectedFile: fileTree.last,
      resolveUrl: (file) async => 'file://${file['title']}',
      work: _work,
      unknownTitle: 'Unknown',
      artworkUrl: 'cover.jpg',
      subtitleWorkDirPath: '/downloads/123456',
    );

    expect(plan.status, AudioPlaybackPlanStatus.ready);
    expect(plan.selectedTitle, 'track02.mp3');
    expect(plan.queue!.tracks, hasLength(2));
    expect(plan.queue!.startIndex, 1);
    expect(plan.queue!.tracks.first.artist, 'Alice, Bob');
    expect(plan.queue!.tracks.first.album, 'Work Title');
    expect(plan.queue!.tracks.first.artworkUrl, 'cover.jpg');
    expect(plan.queue!.tracks.first.subtitleWorkDirPath, '/downloads/123456');
  });

  test(
    'add-to-queue mode only resolves and queues the selected audio',
    () async {
      final fileTree = [
        audioItem('track01.mp3', hash: 'h1'),
        audioItem('track02.mp3', hash: 'h2'),
        audioItem('track03.mp3', hash: 'h3'),
      ];
      final resolvedTitles = <String>[];

      final plan = await const AudioPlaybackPlanBuilder().build(
        fileTree: fileTree,
        parentPath: '',
        selectedFile: fileTree[1],
        resolveUrl: (file) async {
          resolvedTitles.add(file['title'] as String);
          return 'file://${file['title']}';
        },
        work: _work,
        unknownTitle: 'Unknown',
        playlistMode: AudioTapPlaylistMode.addToQueue,
      );

      expect(plan.status, AudioPlaybackPlanStatus.ready);
      expect(plan.queue!.tracks.map((track) => track.id), ['h2']);
      expect(plan.queue!.startIndex, 0);
      expect(resolvedTitles, ['track02.mp3']);
    },
  );

  test('play-next mode only resolves the selected audio', () async {
    final fileTree = [
      audioItem('track01.mp3', hash: 'h1'),
      audioItem('track02.mp3', hash: 'h2'),
    ];
    final resolvedTitles = <String>[];

    final plan = await const AudioPlaybackPlanBuilder().build(
      fileTree: fileTree,
      parentPath: '',
      selectedFile: fileTree.last,
      resolveUrl: (file) async {
        resolvedTitles.add(file['title'] as String);
        return 'file://${file['title']}';
      },
      work: _work,
      unknownTitle: 'Unknown',
      playlistMode: AudioTapPlaylistMode.playNext,
    );

    expect(plan.status, AudioPlaybackPlanStatus.ready);
    expect(plan.queue!.tracks.map((track) => track.id), ['h2']);
    expect(resolvedTitles, ['track02.mp3']);
  });

  test('honors requireHash for local playback queues', () async {
    final fileTree = [
      audioItem('missing_hash.mp3'),
      audioItem('track01.mp3', hash: 'h1'),
    ];

    final plan = await const AudioPlaybackPlanBuilder().build(
      fileTree: fileTree,
      parentPath: '',
      selectedFile: fileTree.first,
      resolveUrl: (file) async => 'file://${file['title']}',
      work: _work,
      unknownTitle: 'Unknown',
      requireHash: true,
    );

    expect(plan.status, AudioPlaybackPlanStatus.ready);
    expect(plan.queue!.tracks, hasLength(1));
    expect(plan.queue!.tracks.single.hash, 'h1');
    expect(plan.queue!.startIndex, 0);
  });
}
