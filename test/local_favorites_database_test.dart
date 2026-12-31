import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:iroru/src/models/work.dart';
import 'package:iroru/src/services/local_favorites_database.dart';
import 'package:iroru/src/videos/video_models.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfi, sqfliteFfiInit;

Future<Database> _openPreviousVersion(String path, int version) => openDatabase(
  path,
  version: version,
  onCreate: (db, _) => db.execute('''
    CREATE TABLE local_favorites (
      media_type TEXT NOT NULL, item_id TEXT NOT NULL, details TEXT NOT NULL,
      PRIMARY KEY (media_type, item_id)
    )
  '''),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test(
    'merges earlier audio favorites by release code and retains video and unrelated JP posts',
    () async {
      final root = await Directory.systemTemp.createTemp('saved-releases-');
      final path = p.join(root.path, 'favorites.db');
      final old = await _openPreviousVersion(path, 1);
      for (final (id, work) in const [
        ('https://server/audio|8', Work(id: 8, title: 'Shared')),
        ('8', Work(id: 8, title: 'ASMR.ONE')),
        ('-81', Work(id: -81, title: 'JP release', sourceId: 'rj000008')),
        ('-8', Work(id: -8, title: 'Different page')),
        ('-92', Work(id: -92, title: 'Other prefix', sourceId: 'VJ000008')),
      ]) {
        await old.insert('local_favorites', {
          'media_type': 'audio',
          'item_id': id,
          'details': jsonEncode(work.toJson()),
        });
      }
      await old.insert('local_favorites', {
        'media_type': 'video',
        'item_id': '8',
        'details': '{}',
      });
      await old.close();
      final db = LocalFavoritesDatabase(path: path);
      addTearDown(() async {
        await (await db.database).close();
        await root.delete(recursive: true);
      });
      final merged = await db.list(LocalFavoriteType.audio);
      expect(merged.map((item) => item.id), ['VJ000008', '-8', '8']);
      expect(merged.last.details['title'], 'ASMR.ONE');
      expect(await db.contains(LocalFavoriteType.video, '8'), isTrue);
    },
  );

  test('video upgrade keeps one star and the newest page per source', () async {
    final root = await Directory.systemTemp.createTemp('saved-videos-');
    final path = p.join(root.path, 'favorites.db');
    final old = await _openPreviousVersion(path, 2);
    const missav = VideoItem(
      id: 'abc-123-chinese-subtitle',
      title: 'ABC-123 Subtitle',
      pageUrl: 'https://missav.example/abc-123-chinese-subtitle',
    );
    const jable = VideoItem(
      id: 'listing',
      sourceKey: 'jable',
      title: 'ABC123 Title',
      pageUrl: 'https://jable.example/videos/listing/',
    );
    for (final video in const [
      VideoItem(id: 'abc-123', title: 'Earlier', pageUrl: ''),
      VideoItem(id: 'other', title: 'No number', pageUrl: ''),
      missav,
      VideoItem(id: 'abc-123-2', title: 'Part two', pageUrl: ''),
      jable,
    ]) {
      await old.insert('local_favorites', {
        'media_type': 'video',
        'item_id': video.storageKey,
        'details': jsonEncode({
          'videoId': video.id,
          'storageKey': video.storageKey,
          'sourceKey': video.sourceKey,
          'title': video.title,
          'pageUrl': video.pageUrl,
        }),
      });
    }
    for (final source in ['local-file', 'work']) {
      await old.insert('local_favorites', {
        'media_type': 'video',
        'item_id': '$source:path',
        'details': jsonEncode({'sourceKey': source, 'title': 'ABC-123'}),
      });
    }
    await old.insert('local_favorites', {
      'media_type': 'audio',
      'item_id': '42',
      'details': '{"id":42,"title":"ABC-123"}',
    });
    await old.close();
    const type = LocalFavoriteType.video;
    var db = LocalFavoritesDatabase(path: path);
    addTearDown(() async {
      await (await db.database).close();
      await root.delete(recursive: true);
    });
    final items = await db.list(type);
    expect(items.map((item) => item.id), [
      'work:path',
      'local-file:path',
      missav.localFavoriteId,
      'catalog:ABC-123-2',
      'other',
    ]);
    final saved = items[2].details;
    expect(saved['videoId'], jable.id);
    expect(saved['storageKey'], jable.storageKey);
    expect(saved['pageUrl'], jable.pageUrl);
    final alternate = saved['alternateVideo'] as Map;
    expect(alternate['videoId'], missav.id);
    expect(alternate['pageUrl'], missav.pageUrl);
    expect(await db.contains(type, missav.storageKey), isFalse);
    expect(await db.contains(type, jable.localFavoriteId), isTrue);
    await (await db.database).close();
    db = LocalFavoritesDatabase(path: path);
    expect((await db.list(type))[2].details, saved);
    await db.remove(type, missav.localFavoriteId);
    expect(await db.contains(type, jable.localFavoriteId), isFalse);
    expect(await db.contains(LocalFavoriteType.audio, '42'), isTrue);
  });

  test('favorites survive reopening and isolate media and sources', () async {
    final root = await Directory.systemTemp.createTemp('local-favorites-');
    final path = p.join(root.path, 'favorites.db');
    var db = LocalFavoritesDatabase(path: path);
    addTearDown(() async {
      await (await db.database).close();
      await root.delete(recursive: true);
    });
    const audio = LocalFavoriteType.audio;
    const video = LocalFavoriteType.video;
    for (final id in [42, -42, 42]) {
      await db.save(
        audio,
        LocalMediaItem(id: '$id', details: {'id': id, 'title': 'Audio $id'}),
      );
    }
    for (final source in ['missav', 'jable']) {
      final item = VideoItem(
        id: '42',
        title: 'Video $source',
        sourceKey: source,
        pageUrl: 'https://$source.example/42',
      );
      await db.save(
        video,
        LocalMediaItem(id: item.storageKey, details: item.toJson()),
      );
    }
    await (await db.database).close();
    db = LocalFavoritesDatabase(path: path);
    expect((await db.list(audio)).map((item) => item.id), ['42', '-42']);
    expect((await db.list(video)).map((item) => item.id), ['jable:42', '42']);
    expect((await db.list(video)).first.details['title'], 'Video jable');
    await db.remove(video, '42');
    await db.remove(audio, '-42');
    expect(await db.contains(video, '42'), isFalse);
    expect(await db.contains(video, 'jable:42'), isTrue);
    expect(await db.contains(audio, '42'), isTrue);
    expect(await db.contains(audio, '-42'), isFalse);
  });
}
