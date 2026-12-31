import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../models/work.dart';
import '../../providers/local_favorites_provider.dart';
import '../local_favorite_button.dart';

class WorkLocalFavoriteButton extends StatelessWidget {
  const WorkLocalFavoriteButton({
    super.key,
    required this.work,
    required this.ready,
    this.offline = false,
  });

  final Work work;
  final ValueListenable<bool> ready;
  final bool offline;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: ready,
      builder: (context, isReady, _) {
        if (!isReady) return const SizedBox(width: 40, height: 48);
        final details = work.toJson()
          ..remove('children')
          ..remove('progress')
          ..remove('userRating')
          ..remove('images')
          ..remove('description')
          ..['offline'] = offline
          ..['tags'] = work.tags
              ?.map((tag) => tag.toJson()..remove('myVote'))
              .toList();
        return LocalFavoriteButton(
          type: LocalFavoriteType.audio,
          item: LocalMediaItem(id: work.localFavoriteId, details: details),
        );
      },
    );
  }
}
