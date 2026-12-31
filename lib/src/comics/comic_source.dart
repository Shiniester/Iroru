import 'comic_models.dart';
import 'comic_http.dart';

abstract class ComicSource {
  ComicSource(this.http);
  final ComicHttp http;
  String get key;
  String get name;
  String get website;
  bool get hasAccount => true;
  bool get hasRemoteFavorites => true;
  bool get hasPasswordLogin => false;
  bool get hasComments => false;
  List<String> get searchSorts => const [];
  Future<ComicResult> search(String query, {String? cursor, String? sort});
  Future<ComicResult> explore({String? cursor}) => search('', cursor: cursor);
  Future<List<ComicCategory>> categories() async => const [];
  Future<ComicResult> category(ComicCategory category, {String? cursor}) =>
      search(category.id, cursor: cursor);
  Future<Comic> details(String id);
  Future<List<ComicChapter>> chapters(Comic comic) async => comic.chapters;
  Future<List<ComicPage>> pages(Comic comic, ComicChapter chapter);
  Future<List<ComicComment>> comments(Comic comic) async => const [];
  Future<ComicResult> favorites({String? cursor}) async =>
      throw const ComicSourceException(
        'This source does not support online favorites.',
      );
  Future<void> setFavorite(Comic comic, bool value) async =>
      throw const ComicSourceException(
        'This source does not support online favorites.',
      );
  Future<void> login(String username, String password) async =>
      throw const ComicSourceException('Use the source website to sign in.');
  bool get isLoggedIn => http.hasSession;
  Future<void> logout() => http.clearSession();
}

extension ComicSourceLookup on ComicSource {
  Future<Comic?> verifyFavoriteAuthors(Comic comic, Comic candidate) async {
    if (candidate.source != key || !comic.hasCompatibleAuthors(candidate)) {
      return null;
    }
    if (comic.favoriteAuthorKey == null ||
        candidate.favoriteAuthorKey != null) {
      return candidate;
    }
    // Some catalogs only expose artist names on the detail page.
    final detail = await details(candidate.id);
    if (!comic.hasCompatibleAuthors(detail)) return null;
    return candidate.withFallbackAuthors(detail);
  }

  Future<Comic?> findByTitle(Comic comic, {bool Function()? isCurrent}) async {
    final query = comic.lookupTitle;
    if (query == null) return null;
    final author = comic.favoriteAuthorKey;
    final visited = <String>{};
    String? cursor;
    do {
      if (isCurrent?.call() == false) return null;
      final result = await search(query, cursor: cursor);
      if (isCurrent?.call() == false) return null;
      final missingAuthors = <Comic>[];
      for (final item in result.items) {
        if (item.source != key || !comic.matchesFavorite(item)) continue;
        if (author == null || item.favoriteAuthorKey != null) return item;
        missingAuthors.add(item);
      }
      for (final item in missingAuthors) {
        final match = await verifyFavoriteAuthors(comic, item);
        if (isCurrent?.call() == false) return null;
        if (match != null) return match;
      }
      cursor = result.next;
    } while (cursor != null && cursor.isNotEmpty && visited.add(cursor));
    return null;
  }
}
