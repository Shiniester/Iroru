import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../models/local_media_item.dart';
import '../models/work.dart';
import '../videos/video_models.dart';

export '../models/local_media_item.dart';

enum LocalFavoriteType { audio, video }

class LocalFavoritesDatabase {
  LocalFavoritesDatabase({this._path});

  static const _table = 'local_favorites';
  static const _byItem = 'media_type = ? AND item_id = ?';
  final String? _path;
  Future<Database>? _database;

  Future<Database> get database =>
      _database ??= _open().onError<Object>((error, stackTrace) {
        _database = null;
        Error.throwWithStackTrace(error, stackTrace);
      });

  Future<Database> _open() async {
    final path =
        _path ??
        p.join(
          (await getApplicationSupportDirectory()).path,
          'local_favorites.db',
        );
    return openDatabase(
      path,
      version: 3,
      onCreate: (db, _) => db.execute('''
        CREATE TABLE local_favorites (
          media_type TEXT NOT NULL,
          item_id TEXT NOT NULL,
          details TEXT NOT NULL,
          PRIMARY KEY (media_type, item_id)
        )
      '''),
      onUpgrade: (db, oldVersion, _) async {
        if (oldVersion < 2) await _mergeAudioFavorites(db);
        if (oldVersion < 3) await _mergeVideoFavorites(db);
      },
    );
  }

  // Earlier favorites used server keys or JP-ASMR page IDs.
  Future<void> _mergeAudioFavorites(Database db) async {
    final type = LocalFavoriteType.audio.name;
    final rows = await db.query(
      _table,
      where: 'media_type = ?',
      whereArgs: [type],
      orderBy: 'rowid',
    );
    final releases = <String, String>{};
    for (final row in rows) {
      final data = row['details'] as String;
      final work = Work.fromJson(jsonDecode(data) as Map<String, dynamic>);
      final key = work.localFavoriteId;
      if (work.isJapaneseAsmr && releases.containsKey(key)) continue;
      releases[key] = data;
    }
    final batch = db.batch();
    batch.delete(_table, where: 'media_type = ?', whereArgs: [type]);
    for (final entry in releases.entries) {
      batch.insert(_table, {
        'media_type': type,
        'item_id': entry.key,
        'details': entry.value,
      });
    }
    await batch.commit(noResult: true);
  }

  Future<void> _mergeVideoFavorites(Database db) async {
    final rows = await db.query(
      _table,
      columns: ['rowid', 'details'],
      where: 'media_type = ?',
      whereArgs: [LocalFavoriteType.video.name],
      orderBy: 'rowid DESC',
    );
    final latest = <String, ({int rowId, Map<String, dynamic> details})>{};
    final batch = db.batch();
    for (final row in rows) {
      final details =
          jsonDecode(row['details'] as String) as Map<String, dynamic>;
      final source = details['sourceKey'];
      if (source != 'missav' && source != 'jable') continue;
      final video = VideoItem(
        id: (details['videoId'] ?? details['id']) as String,
        sourceKey: source as String,
        title: details['title'] as String,
        pageUrl: details['pageUrl'] as String? ?? '',
      );
      if (video.catalogNumber == null) continue;
      details['videoId'] = video.id;
      details['storageKey'] = video.storageKey;
      final key = video.localFavoriteId;
      final rowId = row['rowid'] as int;
      final saved = latest[key];
      if (saved == null) {
        latest[key] = (rowId: rowId, details: details);
        continue;
      }
      if (saved.details['sourceKey'] != source) {
        saved.details['alternateVideo'] ??= details;
      }
      batch.delete(_table, where: 'rowid = ?', whereArgs: [rowId]);
    }
    // Updating the newest row in place preserves its position among local files.
    for (final entry in latest.entries) {
      batch.update(
        _table,
        {'item_id': entry.key, 'details': jsonEncode(entry.value.details)},
        where: 'rowid = ?',
        whereArgs: [entry.value.rowId],
      );
    }
    await batch.commit(noResult: true);
  }

  Future<List<LocalMediaItem>> list(LocalFavoriteType type) async {
    final db = await database;
    final rows = await db.query(
      _table,
      where: 'media_type = ?',
      whereArgs: [type.name],
      orderBy: 'rowid DESC',
    );
    return [
      for (final row in rows)
        LocalMediaItem(
          id: row['item_id'] as String,
          details: jsonDecode(row['details'] as String) as Map<String, Object?>,
        ),
    ];
  }

  Future<bool> contains(LocalFavoriteType type, String id) async {
    final db = await database;
    final rows = await db.query(
      _table,
      columns: ['item_id'],
      where: _byItem,
      whereArgs: [type.name, id],
    );
    return rows.isNotEmpty;
  }

  Future<void> save(LocalFavoriteType type, LocalMediaItem item) async {
    final db = await database;
    await db.insert(_table, {
      'media_type': type.name,
      'item_id': item.id,
      'details': jsonEncode(item.details),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> remove(LocalFavoriteType type, String id) async {
    final db = await database;
    await db.delete(_table, where: _byItem, whereArgs: [type.name, id]);
  }
}
