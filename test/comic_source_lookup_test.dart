import 'package:flutter_test/flutter_test.dart';
import 'package:iroru/src/comics/comic_models.dart';
import 'package:iroru/src/comics/comic_source.dart';

class _Catalog extends Fake implements ComicSource {
  _Catalog(this.results);

  final List<ComicResult> results;
  final requests = <(String, String?)>[];
  final metadata = <String, Comic>{};
  final detailRequests = <String>[];

  @override
  Future<Comic> details(String id) async {
    detailRequests.add(id);
    return metadata[id]!;
  }

  @override
  String get key => 'target';

  @override
  Future<ComicResult> search(
    String query, {
    String? cursor,
    String? sort,
  }) async {
    requests.add((query, cursor));
    return results[requests.length - 1];
  }
}

void main() {
  const comic = Comic(source: 'original', id: '1', title: ' Book　 One  ');
  const match = Comic(source: 'target', id: '2', title: 'BOOK one');

  test('title lookup follows source cursors until an exact match', () async {
    const next = 'https://example.com/search?page=2';
    final source = _Catalog(const [
      ComicResult([
        comic,
        Comic(source: 'target', id: '1', title: 'Book One Vol. 2'),
        Comic(source: 'target', id: '3', title: 'Book One [edition]'),
      ], next: next),
      ComicResult([match], next: 'more'),
    ]);
    expect(await source.findByTitle(comic), same(match));
    expect(source.requests, [('Book One', null), ('Book One', next)]);
  });

  const credited = Comic(
    source: 'original',
    id: '1',
    title: 'Book One',
    extra: {
      'authors': ['Artist'],
    },
  );
  const other = Comic(
    source: 'target',
    id: '4',
    title: 'BOOK one',
    extra: {
      'authors': ['Other'],
    },
  );
  const sameArtist = Comic(
    source: 'target',
    id: '5',
    title: 'Book One',
    extra: {
      'authors': ['artist'],
    },
  );

  test(
    'search skips another author and prefers an exact credit over an unknown one',
    () async {
      final source = _Catalog(const [
        ComicResult([other], next: '2'),
        ComicResult([match, sameArtist]),
      ]);
      expect(await source.findByTitle(credited), sameArtist);
      expect(source.detailRequests, isEmpty);
      expect(await source.verifyFavoriteAuthors(credited, other), isNull);
    },
  );

  test(
    'a listing without credits is checked before switching sources',
    () async {
      final source =
          _Catalog(const [
              ComicResult([match], next: '2'),
              ComicResult([sameArtist]),
            ])
            ..metadata[match.id] = const Comic(
              source: 'target',
              id: '2',
              title: 'Original title',
              extra: {
                'authors': ['Other'],
              },
            );
      expect(await source.findByTitle(credited), sameArtist);
      expect(source.detailRequests, ['2']);
      expect(await source.verifyFavoriteAuthors(credited, match), isNull);
    },
  );

  test('missing author on either side falls back to title', () async {
    final source = _Catalog(const [
      ComicResult([match]),
      ComicResult([other]),
    ])..metadata[match.id] = match;
    expect(await source.findByTitle(credited), match);
    expect(await source.findByTitle(comic), other);
    expect(source.detailRequests, ['2']);
  });

  test('a repeated cursor ends the lookup', () async {
    final source = _Catalog(const [
      ComicResult([], next: '25'),
      ComicResult([], next: '25'),
    ]);
    expect(await source.findByTitle(comic), isNull);
    expect(source.requests, [('Book One', null), ('Book One', '25')]);
  });

  test('discarding a lookup ignores its result and stops pagination', () async {
    final source = _Catalog(const [
      ComicResult([match], next: '2'),
    ]);
    expect(
      await source.findByTitle(comic, isCurrent: () => source.requests.isEmpty),
      isNull,
    );
    expect(source.requests, hasLength(1));
  });

  test('an ID placeholder is never sent as a title query', () async {
    final source = _Catalog(const []);
    const placeholder = Comic(source: 'original', id: '42', title: '42');
    expect(await source.findByTitle(placeholder), isNull);
    expect(source.requests, isEmpty);
  });
}
