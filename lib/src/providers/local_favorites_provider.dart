import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/local_favorites_database.dart';

export '../services/local_favorites_database.dart';

final localFavoritesDatabaseProvider = Provider(
  (ref) => LocalFavoritesDatabase(),
);

final localFavoritesProvider = FutureProvider.autoDispose
    .family<List<LocalMediaItem>, LocalFavoriteType>(
      (ref, type) => ref.watch(localFavoritesDatabaseProvider).list(type),
    );

final isLocalFavoriteProvider = FutureProvider.autoDispose
    .family<bool, (LocalFavoriteType, String)>(
      (ref, key) =>
          ref.watch(localFavoritesDatabaseProvider).contains(key.$1, key.$2),
    );
