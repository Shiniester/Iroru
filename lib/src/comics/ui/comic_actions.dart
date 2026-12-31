import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../../utils/snackbar_util.dart';
import '../comic_models.dart';
import '../comic_providers.dart';
import '../comic_source.dart';

Future<Comic?> findComicSourceFavorite(ComicSource source, Comic comic) async {
  String? cursor;
  do {
    final page = await source.favorites(cursor: cursor);
    final favorite = page.items
        .where((item) => item.id == comic.id)
        .firstOrNull;
    if (favorite != null) return favorite;
    cursor = page.next;
  } while (cursor != null);
  return null;
}

Future<void> setComicSourceFavorite(
  WidgetRef ref,
  Comic comic,
  bool value,
) async {
  final source = ref
      .read(comicSourcesProvider)
      .firstWhere((s) => s.key == comic.source);
  if (!source.isLoggedIn) {
    throw ComicSourceException(
      S.of(ref.context).comicLoginRequired,
      loginRequired: true,
    );
  }
  // Keep successful changes visible after navigation, but do not apply an old
  // account's response to a session that changed while the request was pending.
  final container = ProviderScope.containerOf(ref.context, listen: false);
  final settingsRevision = container.read(comicSettingsRevisionProvider);
  final revision = ref.read(comicRemoteFavoritesRevisionProvider.notifier);
  await source.setFavorite(comic, value);
  if (container.read(comicSettingsRevisionProvider) == settingsRevision) {
    container.read(comicSourceFavoriteStateProvider(comic.key).notifier).state =
        value;
  }
  revision.state++;
}

Future<void> setComicLocalFavorite(
  WidgetRef ref,
  Comic comic,
  bool value, {
  Iterable<Comic> sources = const [],
}) {
  return ref
      .read(comicLibraryProvider)
      .favorite(comic.withoutSourceFavorite(), value, sources: sources);
}

Future<void> downloadComicChapters(
  BuildContext context,
  WidgetRef ref,
  Comic comic, {
  String? initialChapterId,
}) async {
  if (comic.chapters.isEmpty) return;
  final selected = comic.chapters
      .where((c) => initialChapterId == null || c.id == initialChapterId)
      .map((c) => c.id)
      .toSet();
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialog) => AlertDialog(
        title: Text(S.of(context).comicChooseChapters),
        content: SizedBox(
          width: 420,
          height: 340,
          child: ListView(
            children: [
              for (final chapter in comic.chapters)
                CheckboxListTile(
                  title: Text(chapter.title),
                  value: selected.contains(chapter.id),
                  onChanged: (value) => setDialog(() {
                    if (value == true) {
                      selected.add(chapter.id);
                    } else {
                      selected.remove(chapter.id);
                    }
                  }),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(S.of(context).cancel),
          ),
          FilledButton(
            onPressed: selected.isEmpty
                ? null
                : () => Navigator.pop(context, true),
            child: Text(S.of(context).comicDownloadSelected),
          ),
        ],
      ),
    ),
  );
  if (confirmed != true || !context.mounted) return;
  try {
    await ref
        .read(comicDownloadsProvider)
        .enqueue(
          comic,
          comic.chapters.where((c) => selected.contains(c.id)).toList(),
        );
    if (context.mounted) {
      SnackBarUtil.showSuccess(context, S.of(context).comicQueued);
    }
  } catch (e) {
    if (context.mounted) SnackBarUtil.showError(context, e.toString());
  }
}
