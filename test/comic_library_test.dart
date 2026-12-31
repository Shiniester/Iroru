import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqlite3/open.dart' as sqlite;
import 'package:iroru/src/comics/comic_library.dart';
import 'package:iroru/src/comics/comic_models.dart';
import 'package:iroru/src/comics/comic_downloads.dart';
import 'package:iroru/src/services/local_history_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final native = Platform.environment['KIKOFLU_TEST_SQLITE'];
  if (native != null) {
    sqlite.open.overrideFor(
      sqlite.OperatingSystem.windows,
      () => DynamicLibrary.open(native),
    );
  }
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  late Database db;
  late Directory historyDirectory;
  late LocalHistoryDatabase historyDatabase;
  late ComicLibrary library;
  setUp(() async {
    db = await databaseFactoryFfiNoIsolate.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 3,
        onCreate: ComicLibrary.createSchema,
      ),
    );
    historyDirectory = await Directory.systemTemp.createTemp('comic-history-');
    historyDatabase = LocalHistoryDatabase(
      path: p.join(historyDirectory.path, 'local_history.db'),
    );
    library = ComicLibrary(
      databaseOpener: () => Future.value(db),
      historyDatabase: historyDatabase,
    );
  });
  tearDown(() async {
    library.dispose();
    await (await historyDatabase.database).close();
    await db.close();
    await historyDirectory.delete(recursive: true);
  });
  test('comic history sorts by reading time across delayed saves', () async {
    const a = Comic(source: 'fixture', id: 'a', title: 'A');
    const b = Comic(source: 'fixture', id: 'b', title: 'B');
    final first = DateTime(2026, 12, 30, 23, 59);
    final second = DateTime(2026, 12, 31, 0, 1);
    await library.saveProgress(a, '1', 0, readAt: first);
    await library.saveProgress(b, '1', 3, readAt: second);
    await library.saveProgress(a, '1', 0, readAt: first);

    final history = await library.history();
    expect(history.map((entry) => entry.comic.id), ['b', 'a']);
    expect(history.map((entry) => entry.updatedAt), [second, first]);
  });

  test(
    'same IDs from different sources keep independent favorites and progress',
    () async {
      const a = Comic(source: 'picacg', id: '42', title: 'A');
      const b = Comic(source: 'nhentai', id: '42', title: 'B');
      await library.favorite(a, true);
      await library.favorite(b, true);
      await library.saveProgress(a, '2', 7, pageCount: 20);
      await library.saveProgress(b, '42', 18);
      expect((await library.favorites()).length, 2);
      expect((await library.progress(a))!.page, 7);
      expect((await library.progress(a))!.pageCount, 20);
      expect((await library.progress(b))!.page, 18);
      expect((await library.progress(b))!.pageCount, isNull);
      await library.favorite(a, false);
      expect(await library.isFavorite(b), true);
      final restarted = ComicLibrary(historyDatabase: historyDatabase);
      expect((await restarted.progress(a))!.chapterId, '2');
      expect((await restarted.progress(a))!.pageCount, 20);
      restarted.dispose();
    },
  );
  test(
    'matching titles share one local favorite but separate progress',
    () async {
      const a = Comic(source: 'a', id: '10', title: '  Book　 One  ');
      const b = Comic(source: 'b', id: '35', title: 'BOOK one');
      const partTwo = Comic(source: 'b', id: '10', title: 'Book One Vol. 2');
      await library.favorite(a, true);
      expect(await library.isFavorite(b), isTrue);
      expect(await library.isFavorite(partTwo), isFalse);
      await library.favorite(b, true);
      expect((await library.favorites()).single.key, b.key);
      expect((await db.query('favorites')).length, 1);
      expect((await library.favoriteSource(b, 'a'))?.id, '10');
      await library.saveProgress(a, '1', 2);
      await library.saveProgress(b, '2', 7);
      await library.favorite(a, false);
      expect(await library.isFavorite(b), isFalse);
      expect(await library.favoriteSource(b, 'a'), isNull);
      expect((await db.query('favorite_sources')), isEmpty);
      expect((await library.progress(a))?.page, 2);
      expect((await library.progress(b))?.page, 7);
    },
  );

  test(
    'switching remembers the page even if the detail title changes',
    () async {
      const original = Comic(source: 'a', id: '1', title: 'Same title');
      const listing = Comic(source: 'b', id: '10', title: 'Same title');
      const detail = Comic(source: 'b', id: '10', title: '作品原名');
      const other = Comic(source: 'c', id: '10', title: 'Same title 2');
      await library.favorite(original, true);
      await library.rememberFavoriteSource(original, listing);
      await library.rememberFavoriteSource(original, other);
      expect((await library.favorites()).single.key, original.key);
      expect(await library.isFavorite(detail), isTrue);
      expect((await library.favoriteSource(detail, 'a'))?.key, original.key);
      expect(await library.favoriteSource(original, 'c'), isNull);
      await library.favorite(detail, false);
      await library.rememberFavoriteSource(original, listing);
      expect(await library.isFavorite(original), isFalse);
      expect((await db.query('favorite_sources')), isEmpty);
    },
  );

  const artA = Comic(
    source: 'a',
    id: '4',
    title: 'Book',
    extra: {
      'authors': ['Artist A', 'Second Artist'],
    },
  );
  const alsoA = Comic(
    source: 'b',
    id: '8',
    title: ' BOOK ',
    extra: {
      'authors': ['second　Artist', ' ARTIST A ', '', 'artist a'],
    },
  );
  const artB = Comic(
    source: 'c',
    id: '4',
    title: 'Book',
    extra: {
      'authors': ['Artist B'],
    },
  );
  const unknown = Comic(
    source: 'd',
    id: '2',
    title: 'book',
    extra: {
      'authors': ['', '　'],
    },
  );
  test(
    'same title matches the full set of authors regardless of order',
    () async {
      expect(artA.localFavoriteId, alsoA.localFavoriteId);
      expect(artA.localFavoriteId, isNot(artB.localFavoriteId));
      await library.favorite(artA, true);
      expect(await library.isFavorite(alsoA), isTrue);
      expect(await library.isFavorite(artB), isFalse);
      expect(await library.isFavorite(unknown), isTrue);
      const oneCredit = Comic(
        source: 'b',
        id: '9',
        title: 'Book',
        extra: {
          'authors': ['Artist A'],
        },
      );
      expect(await library.isFavorite(oneCredit), isFalse);
      await library.favorite(alsoA, true);
      await library.favorite(artB, true);
      expect((await library.favorites()).map((c) => c.key), [
        artB.key,
        alsoA.key,
      ]);
      expect((await library.favoriteSource(alsoA, 'a'))?.authors, artA.authors);
      expect(await library.favoriteSource(artB, 'a'), isNull);
      await library.favorite(artA, false);
      expect((await library.favorites()).single.key, artB.key);
      expect(await library.isFavorite(alsoA), isFalse);
    },
  );

  test(
    'missing authors match by title without joining different authors',
    () async {
      await library.favorite(unknown, true);
      expect(await library.isFavorite(artA), isTrue);
      await library.favorite(artA, true);
      await library.favorite(unknown, true);
      expect(await library.isFavorite(artB), isFalse);
      await library.favorite(artB, true);
      expect(await library.favorites(), hasLength(2));
      expect((await library.favoriteSource(unknown, 'a'))?.key, artA.key);
      const other = Comic(source: 'e', id: '8', title: 'Book');
      expect((await library.favoriteSource(other, 'c'))?.key, artB.key);
      await library.favorite(unknown, false);
      expect((await library.favorites()).single.key, artB.key);
      expect(await library.isFavorite(artA), isFalse);
    },
  );

  test(
    'a new author cannot use another author’s cached page or alias',
    () async {
      await library.favorite(artA, true, sources: [artB, unknown]);
      expect(await library.favoriteSource(artA, 'c'), isNull);
      expect(await library.rememberFavoriteSource(artA, artB), isFalse);
      const detail = Comic(
        source: 'd',
        id: '2',
        title: 'Book',
        extra: {
          'authors': ['Artist B'],
        },
      );
      expect(await library.rememberFavoriteSource(unknown, detail), isFalse);
      expect(await library.isFavorite(detail), isFalse);
      await library.favorite(detail, false);
      expect(await library.isFavorite(artA), isTrue);
      await library.favorite(detail, true);
      expect(await library.favorites(), hasLength(2));
      expect(await library.isFavorite(artB), isTrue);
      expect(await library.favoriteSource(artA, 'd'), isNull);
    },
  );

  test(
    'reopening an uncredited favorite keeps its saved authors for lookup only',
    () async {
      await library.favorite(unknown, true, sources: [artA]);
      final reopened = (await library.favorites()).single;
      expect(reopened.favoriteAuthorKey, isNull);
      final lookup = await library.withFavoriteAuthors(reopened);
      expect(lookup.key, unknown.key);
      expect(lookup.matchesFavorite(alsoA), isTrue);
      expect(lookup.matchesFavorite(artB), isFalse);
      expect((await library.favorites()).single.favoriteAuthorKey, isNull);
    },
  );

  test(
    'learning missing credits keeps other authors out of the group',
    () async {
      await library.favorite(unknown, true);
      expect(await library.rememberFavoriteSource(unknown, artA), isTrue);
      final lookup = await library.withFavoriteAuthors(unknown);
      expect(lookup.matchesFavorite(artB), isFalse);
      expect(await library.isFavorite(alsoA), isTrue);
      expect(await library.isFavorite(artB), isFalse);
      expect(await library.rememberFavoriteSource(unknown, artB), isFalse);
      expect(await library.favoriteSource(unknown, 'c'), isNull);
      await library.favorite(artB, true);
      expect(await library.rememberFavoriteSource(unknown, artB), isFalse);
      expect(await library.favoriteSource(unknown, 'c'), isNull);
      expect(await library.rememberFavoriteSource(artB, unknown), isFalse);
    },
  );

  test(
    'a conflicting detail keeps each saved author on a separate page',
    () async {
      await library.favorite(unknown, true);
      await library.rememberFavoriteSource(unknown, artA);
      const changed = Comic(
        source: 'd',
        id: '2',
        title: 'Book',
        extra: {
          'authors': ['Artist B'],
        },
      );
      await library.favorite(changed, true);
      final cards = await library.favorites();
      expect(cards.map((c) => c.key), [changed.key, artA.key]);
      expect(cards.last.authors, artA.authors);
      await library.favorite(cards.last, false);
      expect((await library.favorites()).single.key, changed.key);
      expect(await library.isFavorite(alsoA), isFalse);
      await library.favorite(changed, false);
      expect(await library.favorites(), isEmpty);
    },
  );

  test('saving after a switch binds the previously visited pages', () async {
    const original = Comic(source: 'a', id: '1', title: 'Same title');
    const listing = Comic(source: 'b', id: '10', title: 'Same title');
    const detail = Comic(source: 'b', id: '10', title: '作品原名');
    await library.favorite(detail, true, sources: [original, listing]);
    expect((await library.favorites()).single.key, detail.key);
    expect((await library.favoriteSource(detail, 'a'))?.key, original.key);
    expect(await library.isFavorite(original), isTrue);
    expect(await library.isFavorite(listing), isTrue);
    const third = Comic(source: 'c', id: '42', title: 'same TITLE');
    expect(await library.isFavorite(third), isTrue);
    await library.favorite(original, false);
    expect(await library.favorites(), isEmpty);
    expect(await library.isFavorite(third), isFalse);

    await library.favorite(original, true);
    expect(await library.rememberFavoriteSource(listing, detail), isTrue);
    expect(await library.isFavorite(detail), isTrue);
    const translated = Comic(source: 'c', id: '43', title: '作品原名');
    expect(await library.isFavorite(translated), isTrue);
    expect(await library.isFavorite(third), isTrue);
    expect((await library.favorites()).single.key, original.key);
  });

  test(
    'missing and placeholder titles do not merge unrelated comics',
    () async {
      for (final title in ['', '42']) {
        final a = Comic(source: 'a', id: '42', title: title);
        final b = Comic(source: 'b', id: '42', title: title);
        await library.favorite(a, true);
        expect(await library.isFavorite(b), isFalse);
        await library.favorite(a, false);
      }
    },
  );

  test(
    'upgrading v1 merges titles and keeps source pages and downloads',
    () async {
      final path = p.join(historyDirectory.path, 'comics.db');
      final old = await databaseFactoryFfiNoIsolate.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, _) async {
            await db.execute(
              'CREATE TABLE favorites (id TEXT PRIMARY KEY, comic TEXT NOT NULL, updated INTEGER NOT NULL)',
            );
            await db.execute(
              'CREATE TABLE downloads (id TEXT PRIMARY KEY, task TEXT NOT NULL)',
            );
          },
        ),
      );
      const first = Comic(
        source: 'ehentai',
        id: '42/abc123',
        title: 'Book A',
        cover: 'first-cover',
        extra: {'isFavorite': true, 'favoriteId': 'old'},
      );
      const newest = Comic(
        source: 'htmanga',
        id: '90',
        title: 'book   A',
        extra: {'isFavorite': true, 'favoriteId': 'old'},
      );
      const other = Comic(source: 'nhentai', id: '90', title: 'Book B');
      for (final (comic, time) in [
        (newest, 3),
        (other, 2),
        (first, 1),
        (artA, 4),
        (artB, 5),
        (alsoA, 6),
      ]) {
        await old.insert('favorites', {
          'id': comic.key,
          'comic': jsonEncode(comic.toJson()),
          'updated': time,
        });
      }
      await old.insert('downloads', {
        'id': first.key,
        'task': '{"chapter":"old"}',
      });
      await old.close();
      Future<Database> open() => databaseFactoryFfiNoIsolate.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 3,
          onUpgrade: ComicLibrary.upgradeSchema,
        ),
      );
      final upgraded = ComicLibrary(databaseOpener: open);
      final comics = await upgraded.favorites();
      expect(comics.map((comic) => comic.key), [
        alsoA.key,
        artB.key,
        newest.key,
        other.key,
      ]);
      expect(comics[2].extra, isEmpty);
      expect((await upgraded.favoriteSource(alsoA, 'a'))?.key, artA.key);
      final source = await upgraded.favoriteSource(newest, first.source);
      expect(source?.key, first.key);
      expect(source?.cover, 'first-cover');
      expect(source?.extra, isEmpty);
      expect((await upgraded.loadTasks()).single['chapter'], 'old');
      await (await upgraded.database).close();
      upgraded.dispose();
      final reopened = ComicLibrary(databaseOpener: open);
      expect(await reopened.isFavorite(first), isTrue);
      await reopened.favorite(first, false);
      await reopened.favorite(artA, false);
      expect((await reopened.favorites()).map((comic) => comic.key), [
        artB.key,
        other.key,
      ]);
      await (await reopened.database).close();
      reopened.dispose();
    },
  );

  test(
    'upgrading v2 preserves source pages and uses saved author credits',
    () async {
      final path = p.join(historyDirectory.path, 'by-title.db');
      final old = await databaseFactoryFfiNoIsolate.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 2,
          onCreate: (db, _) async {
            await db.execute(
              'CREATE TABLE favorites (id TEXT PRIMARY KEY, comic TEXT NOT NULL, updated INTEGER NOT NULL)',
            );
            await db.execute('''CREATE TABLE favorite_sources (
            source TEXT NOT NULL, comic_id TEXT NOT NULL, favorite_id TEXT NOT NULL,
            title TEXT NOT NULL, normalized_title TEXT, cover TEXT NOT NULL,
            PRIMARY KEY (source, comic_id)
          )''');
          },
        ),
      );
      await old.insert('favorites', {
        'id': 'title:book',
        'comic': jsonEncode(artA.toJson()),
        'updated': 18,
      });
      for (final item in [artA, unknown]) {
        await old.insert('favorite_sources', {
          'source': item.source,
          'comic_id': item.id,
          'favorite_id': 'title:book',
          'title': item.title,
          'normalized_title': item.favoriteTitle,
          'cover': item.cover,
        });
      }
      await old.close();
      final migrated = await databaseFactoryFfiNoIsolate.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 3,
          onUpgrade: ComicLibrary.upgradeSchema,
        ),
      );
      final upgraded = ComicLibrary(databaseOpener: () async => migrated);
      expect((await upgraded.favorites()).single.key, artA.key);
      expect(await upgraded.isFavorite(alsoA), isTrue);
      expect(await upgraded.isFavorite(artB), isFalse);
      expect(
        (await upgraded.favoriteSource(unknown, 'a'))?.authors,
        artA.authors,
      );
      expect((await upgraded.favoriteSource(alsoA, 'd'))?.key, unknown.key);
      await upgraded.favorite(artB, true);
      expect(await upgraded.favorites(), hasLength(2));
      await upgraded.favorite(unknown, false);
      expect((await upgraded.favorites()).single.key, artB.key);
      upgraded.dispose();
      await migrated.close();
    },
  );

  test(
    'local favorites and history drop cached source favorite markers',
    () async {
      const comic = Comic(
        source: 'htmanga',
        id: '42',
        title: 'Saved book',
        extra: {
          'isFavorite': true,
          'favoriteId': 'old-record',
          'sourceDate': '2026-01-01',
        },
      );
      await db.insert('favorites', {
        'id': comic.localFavoriteId,
        'comic': jsonEncode(comic.toJson()),
        'updated': 1,
      });
      final restored = (await library.favorites()).single;
      expect(await library.isFavorite(comic), isTrue);
      expect(restored.extra, {'sourceDate': '2026-01-01'});
      await library.favorite(comic, true);
      final saved = jsonDecode(
        (await db.query('favorites')).single['comic'] as String,
      );
      expect(saved['extra'], {'sourceDate': '2026-01-01'});
      await library.saveProgress(comic, 'one', 3);
      expect((await library.progress(comic))!.comic.extra, {
        'sourceDate': '2026-01-01',
      });
    },
  );
  test(
    'download caches remove source favorite markers without losing metadata',
    () {
      const comic = Comic(
        source: 'htmanga',
        id: '42',
        title: 'Downloaded book',
        extra: {
          'isFavorite': true,
          'favoriteId': 'old-record',
          'localCover': 'cover.jpg',
        },
      );
      final task = ComicDownloadTask(
        comic: comic,
        chapter: const ComicChapter('one', 'Chapter 1'),
        directory: 'unused',
      );
      expect(task.toJson()['comic']['extra'], {'localCover': 'cover.jpg'});
      final legacy = task.toJson()..['comic'] = comic.toJson();
      expect(ComicDownloadTask.fromJson(legacy).comic.extra, {
        'localCover': 'cover.jpg',
      });
    },
  );
  test(
    'restoring an interrupted download pauses it instead of calling it complete',
    () async {
      final task = ComicDownloadTask(
        comic: const Comic(source: 'nhentai', id: '42', title: 'A'),
        chapter: const ComicChapter('42', '1'),
        directory: 'unused',
        status: ComicDownloadStatus.downloading,
        pages: const [ComicPage('https://example/1')],
        completed: 0,
      );
      await library.saveTask(task.id, task.toJson());
      final downloads = ComicDownloads(
        library,
        (_) => throw StateError('offline restore must not request a source'),
      );
      await downloads.ready;
      expect(downloads.tasks.single.status, ComicDownloadStatus.paused);
      expect(downloads.completedComics, isEmpty);
      downloads.dispose();
    },
  );
}
