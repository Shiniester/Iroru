import 'dart:convert';

import 'package:iroru/src/services/local_favorites_database.dart';

export 'package:iroru/src/services/local_favorites_database.dart';

class FakeLocalFavoritesDatabase extends LocalFavoritesDatabase {
  final _items = <(LocalFavoriteType, String), LocalMediaItem>{};

  @override
  Future<List<LocalMediaItem>> list(LocalFavoriteType type) async => [
    for (final key in _items.keys.toList().reversed)
      if (key.$1 == type) _items[key]!,
  ];

  @override
  Future<bool> contains(LocalFavoriteType type, String id) async =>
      _items.containsKey((type, id));

  @override
  Future<void> save(LocalFavoriteType type, LocalMediaItem item) async {
    _items.remove((type, item.id));
    _items[(type, item.id)] = LocalMediaItem(
      id: item.id,
      details: jsonDecode(jsonEncode(item.details)) as Map<String, Object?>,
    );
  }

  @override
  Future<void> remove(LocalFavoriteType type, String id) async {
    _items.remove((type, id));
  }
}
