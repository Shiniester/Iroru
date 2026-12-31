import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../services/local_history_database.dart';
import 'comic_models.dart';

class ComicLibrary extends ChangeNotifier {
  ComicLibrary({this.databaseOpener, LocalHistoryDatabase? historyDatabase})
    : _history = historyDatabase ?? LocalHistoryDatabase.instance;

  static const _historyType = LocalHistoryType.comic;

  final Future<Database> Function()? databaseOpener;
  final LocalHistoryDatabase _history;
  Future<Database>? _database;
  bool _disposed = false;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<Database> get database =>
      _database ??= databaseOpener?.call() ?? _openDatabase();
  Future<Database> _openDatabase() async {
    final dir = await getApplicationSupportDirectory();
    await Directory(dir.path).create(recursive: true);
    return openDatabase(
      p.join(dir.path, 'comics.db'),
      version: 3,
      onCreate: createSchema,
      onUpgrade: upgradeSchema,
    );
  }

  static Future<void> createSchema(Database db, int version) async {
    await db.execute('''
      CREATE TABLE favorites (
        id TEXT PRIMARY KEY, comic TEXT NOT NULL, updated INTEGER NOT NULL,
        normalized_title TEXT, author_key TEXT
      )
    ''');
    await db.execute(
      'CREATE INDEX favorites_by_title ON favorites (normalized_title)',
    );
    await db.execute(
      'CREATE TABLE downloads (id TEXT PRIMARY KEY, task TEXT NOT NULL)',
    );
    await _createFavoriteSources(db);
  }

  static Future<void> _createFavoriteSources(Database db) async {
    await db.execute('''
      CREATE TABLE favorite_sources (
        source TEXT NOT NULL, comic_id TEXT NOT NULL, favorite_id TEXT NOT NULL,
        title TEXT NOT NULL, normalized_title TEXT, cover TEXT NOT NULL, authors TEXT,
        PRIMARY KEY (source, comic_id)
      )
    ''');
    await db.execute(
      'CREATE INDEX favorite_sources_by_id ON favorite_sources (favorite_id, source)',
    );
    await db.execute(
      'CREATE INDEX favorite_sources_by_title ON favorite_sources (normalized_title)',
    );
  }

  static Future<void> upgradeSchema(Database db, int from, int to) async {
    await db.execute('ALTER TABLE favorites ADD COLUMN normalized_title TEXT');
    await db.execute('ALTER TABLE favorites ADD COLUMN author_key TEXT');
    await db.execute(
      'CREATE INDEX favorites_by_title ON favorites (normalized_title)',
    );
    final rows = await db.query('favorites', orderBy: 'updated, rowid');
    if (from == 1) {
      await _createFavoriteSources(db);
      await db.delete('favorites');
    } else {
      await db.execute('ALTER TABLE favorite_sources ADD COLUMN authors TEXT');
    }
    for (final row in rows) {
      final comic = Comic.fromJson(jsonDecode(row['comic'] as String));
      if (from == 1) {
        // Process oldest first so the last saved source remains the default.
        await _saveFavorite(db, comic, row['updated'] as int);
      } else {
        // Version 2 already grouped titles. Keep its page IDs and alternate names.
        await db.update(
          'favorites',
          {
            'normalized_title': comic.favoriteTitle,
            'author_key': comic.favoriteAuthorKey,
          },
          where: 'id = ?',
          whereArgs: [row['id']],
        );
        if (comic.favoriteAuthorKey != null) {
          await db.update(
            'favorite_sources',
            {'authors': jsonEncode(comic.authors)},
            where: 'source = ? AND comic_id = ?',
            whereArgs: [comic.source, comic.id],
          );
        }
      }
    }
  }

  static Map<String, Object?> _sourcePage(Comic comic, String favoriteId) => {
    'source': comic.source,
    'comic_id': comic.id,
    'favorite_id': favoriteId,
    'title': comic.title,
    'normalized_title': comic.favoriteTitle,
    'cover': comic.cover,
    'authors': comic.favoriteAuthorKey == null
        ? null
        : jsonEncode(comic.authors),
  };

  static Comic _readPage(Map<String, Object?> page) {
    final authors = page['authors'] as String?;
    return Comic(
      source: page['source'] as String,
      id: page['comic_id'] as String,
      title: page['title'] as String,
      cover: page['cover'] as String,
      extra: {if (authors != null) 'authors': jsonDecode(authors)},
    );
  }

  static Future<String?> _pageOwner(DatabaseExecutor db, Comic comic) async {
    final rows = await db.query(
      'favorite_sources',
      columns: ['favorite_id'],
      where: 'source = ? AND comic_id = ?',
      whereArgs: [comic.source, comic.id],
    );
    return rows.firstOrNull?['favorite_id'] as String?;
  }

  // A page saved without credits can later turn out to belong to another author.
  static Future<void> _moveDefaultPage(
    DatabaseExecutor db,
    Comic page,
    String oldId,
  ) async {
    final old = await db.query(
      'favorites',
      where: 'id = ?',
      whereArgs: [oldId],
    );
    final current = Comic.fromJson(jsonDecode(old.single['comic'] as String));
    if (current.key != page.key) return;
    final others = await db.query(
      'favorite_sources',
      where: 'favorite_id = ? AND NOT (source = ? AND comic_id = ?)',
      whereArgs: [oldId, page.source, page.id],
      orderBy: 'authors IS NOT NULL DESC, rowid DESC',
      limit: 1,
    );
    if (others.isEmpty) {
      // The same single page is being saved with its corrected metadata.
      await db.delete('favorites', where: 'id = ?', whereArgs: [oldId]);
      return;
    }
    final replacement = _readPage(others.single);
    await db.update(
      'favorites',
      {
        'comic': jsonEncode(replacement.toJson()),
        'normalized_title': replacement.favoriteTitle,
      },
      where: 'id = ?',
      whereArgs: [oldId],
    );
  }

  static Future<void> _saveFavorite(
    DatabaseExecutor db,
    Comic comic,
    int updated, {
    Iterable<Comic> sources = const [],
  }) async {
    final lookup = comic.withSourceAuthors(sources);
    final existing = await _findFavorite(db, lookup);
    final id = existing?.id ?? lookup.localFavoriteId;
    final owner = await _pageOwner(db, comic);
    if (owner != null && owner != id) await _moveDefaultPage(db, comic, owner);
    final authorKey = lookup.favoriteAuthorKey ?? existing?.authorKey;
    final batch = db.batch();
    batch.insert('favorites', {
      'id': id,
      'comic': jsonEncode(comic.withoutSourceFavorite().toJson()),
      'updated': updated,
      'normalized_title': comic.favoriteTitle,
      'author_key': authorKey,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    batch.insert(
      'favorite_sources',
      _sourcePage(comic, id),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    for (final page in sources) {
      if (page.key == comic.key) continue;
      final other = page.favoriteAuthorKey;
      if (other != null && authorKey != null && other != authorKey) continue;
      batch.insert(
        'favorite_sources',
        _sourcePage(page, id),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
    await batch.commit(noResult: true);
  }

  // Missing credits can match one title, but cannot join two known authors.
  static Future<({String id, String? authorKey})?> _findFavorite(
    DatabaseExecutor db,
    Comic comic,
  ) async {
    final author = comic.favoriteAuthorKey;
    final title = comic.favoriteTitle;
    final rows = await db.rawQuery(
      '''
      WITH matches(id, same_page) AS (
        SELECT favorite_id, 1 FROM favorite_sources WHERE source = ? AND comic_id = ?
        UNION ALL SELECT id, 0 FROM favorites WHERE id = ? OR normalized_title = ?
        UNION ALL SELECT favorite_id, 0 FROM favorite_sources WHERE normalized_title = ?
      )
      SELECT f.id, f.author_key FROM matches m JOIN favorites f ON f.id = m.id
      WHERE ? IS NULL OR f.author_key IS NULL OR f.author_key = ?
      ORDER BY m.same_page DESC, f.author_key = ? DESC, f.updated DESC, f.rowid DESC
      LIMIT 1
    ''',
      [
        comic.source,
        comic.id,
        comic.localFavoriteId,
        title,
        title,
        author,
        author,
        author,
      ],
    );
    final row = rows.firstOrNull;
    if (row == null) return null;
    return (id: row['id'] as String, authorKey: row['author_key'] as String?);
  }

  Future<List<Comic>> favorites() async =>
      (await (await database).query(
            'favorites',
            orderBy: 'updated DESC, rowid DESC',
          ))
          .map(
            (r) => Comic.fromJson(
              jsonDecode(r['comic'] as String),
            ).withoutSourceFavorite(),
          )
          .toList();

  Future<bool> isFavorite(Comic comic) async =>
      await _findFavorite(await database, comic) != null;

  // Keep inferred credits out of the default page's display and saved metadata.
  Future<Comic> withFavoriteAuthors(Comic comic) async {
    if (comic.favoriteAuthorKey != null) return comic;
    final authorKey = (await _findFavorite(await database, comic))?.authorKey;
    if (authorKey == null) return comic;
    return Comic.fromJson({
      ...comic.toJson(),
      'extra': {...comic.extra, 'authors': jsonDecode(authorKey)},
    });
  }

  Future<void> favorite(
    Comic comic,
    bool value, {
    Iterable<Comic> sources = const [],
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      if (value) {
        return _saveFavorite(
          txn,
          comic,
          DateTime.now().millisecondsSinceEpoch,
          sources: sources,
        );
      }
      final id = (await _findFavorite(
        txn,
        comic.withSourceAuthors(sources),
      ))?.id;
      if (id == null) return;
      final batch = txn.batch();
      batch.delete(
        'favorite_sources',
        where: 'favorite_id = ?',
        whereArgs: [id],
      );
      batch.delete('favorites', where: 'id = ?', whereArgs: [id]);
      await batch.commit(noResult: true);
    });
    _notify();
  }

  Future<Comic?> favoriteSource(Comic comic, String sourceKey) async {
    final db = await database;
    final id = (await _findFavorite(db, comic))?.id;
    if (id == null) return null;
    final rows = await db.query(
      'favorite_sources',
      where: 'favorite_id = ? AND source = ?',
      whereArgs: [id, sourceKey],
      orderBy: 'rowid DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : _readPage(rows.first);
  }

  Future<bool> rememberFavoriteSource(Comic favorite, Comic match) async {
    final samePage = favorite.key == match.key;
    if (!favorite.hasCompatibleAuthors(match) ||
        match.favoriteTitle == null ||
        (!samePage && favorite.favoriteTitle != match.favoriteTitle)) {
      return false;
    }
    final db = await database;
    return db.transaction((txn) async {
      final saved = await _findFavorite(txn, favorite);
      if (saved == null) return false;
      final author = favorite.favoriteAuthorKey ?? match.favoriteAuthorKey;
      if (saved.authorKey != null &&
          author != null &&
          saved.authorKey != author) {
        return false;
      }
      final owner = await _pageOwner(txn, match);
      if (owner != null && owner != saved.id) return false;
      if (saved.authorKey == null && author != null) {
        await txn.update(
          'favorites',
          {'author_key': author},
          where: 'id = ?',
          whereArgs: [saved.id],
        );
      }
      // The detail title is another known name for the same source page.
      await txn.insert(
        'favorite_sources',
        _sourcePage(match, saved.id),
        conflictAlgorithm: samePage || match.favoriteAuthorKey != null
            ? ConflictAlgorithm.replace
            : ConflictAlgorithm.ignore,
      );
      return true;
    });
  }

  Future<void> saveProgress(
    Comic comic,
    String chapter,
    int page, {
    int? pageCount,
    DateTime? readAt,
  }) async {
    final exactPageCount = pageCount != null && pageCount > 0
        ? pageCount
        : null;
    await _history.save(
      _historyType,
      LocalHistoryEntry(
        id: comic.key,
        position: page,
        updatedAt: readAt ?? DateTime.now(),
        details: {
          'comic': comic.withoutSourceFavorite().toJson(),
          'chapter': chapter,
          if (exactPageCount != null) 'pageCount': exactPageCount,
        },
      ),
    );
    _notify();
  }

  ComicProgress _progress(LocalHistoryEntry entry) => ComicProgress(
    Comic.fromJson(
      entry.details['comic'] as Map<String, dynamic>,
    ).withoutSourceFavorite(),
    entry.details['chapter'] as String,
    entry.position,
    entry.updatedAt,
    pageCount: switch (entry.details['pageCount']) {
      final int value when value > 0 => value,
      _ => null,
    },
  );

  Future<ComicProgress?> progress(Comic comic) async {
    final entry = await _history.get(_historyType, comic.key);
    return entry == null ? null : _progress(entry);
  }

  Future<List<ComicProgress>> history() async =>
      (await _history.list(_historyType)).map(_progress).toList();

  Future<void> removeHistory(Comic comic) async {
    await _history.delete(_historyType, comic.key);
    _notify();
  }

  Future<List<Map<String, dynamic>>> loadTasks() async =>
      (await (await database).query('downloads'))
          .map(
            (r) => Map<String, dynamic>.from(jsonDecode(r['task'] as String)),
          )
          .toList();
  Future<void> saveTask(String id, Map<String, dynamic> task) async {
    await (await database).insert('downloads', {
      'id': id,
      'task': jsonEncode(task),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteTask(String id) async {
    await (await database).delete(
      'downloads',
      where: 'id = ?',
      whereArgs: [id],
    );
    _notify();
  }
}
