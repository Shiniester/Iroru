import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../providers/local_favorites_provider.dart';
import '../utils/snackbar_util.dart';

class LocalFavoriteButton extends ConsumerStatefulWidget {
  const LocalFavoriteButton({
    super.key,
    required this.type,
    required this.item,
    this.inCollection = false,
    this.canAdd = true,
  });

  final LocalFavoriteType type;
  final LocalMediaItem item;
  final bool inCollection;
  final bool canAdd;

  @override
  ConsumerState<LocalFavoriteButton> createState() =>
      _LocalFavoriteButtonState();
}

class _LocalFavoriteButtonState extends ConsumerState<LocalFavoriteButton> {
  bool _saving = false;

  Future<void> _toggle(bool saved) async {
    if (_saving) return;
    final type = widget.type;
    final item = widget.item;
    final container = ProviderScope.containerOf(context, listen: false);
    final db = ref.read(localFavoritesDatabaseProvider);
    setState(() => _saving = true);
    try {
      if (saved) {
        await db.remove(type, item.id);
      } else {
        await db.save(type, item);
      }
      container.invalidate(isLocalFavoriteProvider((type, item.id)));
      container.invalidate(localFavoritesProvider(type));
    } catch (_) {
      if (mounted) {
        SnackBarUtil.showError(context, S.of(context).localFavoriteSaveFailed);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final status = isLocalFavoriteProvider((widget.type, widget.item.id));
    final state = widget.inCollection
        ? const AsyncData(true)
        : ref.watch(status);
    if (state.hasError) {
      return IconButton(
        visualDensity: const VisualDensity(horizontal: -2),
        tooltip: s.localFavoritesLoadFailed,
        onPressed: () => ref.invalidate(status),
        icon: const Icon(Icons.refresh),
      );
    }
    final saved = state.valueOrNull == true;
    return IconButton(
      visualDensity: const VisualDensity(horizontal: -2),
      tooltip: saved ? s.removeLocalFavorite : s.addLocalFavorite,
      onPressed: _saving || state.isLoading || (!saved && !widget.canAdd)
          ? null
          : () => _toggle(saved),
      icon: Icon(
        saved ? Icons.star : Icons.star_outline,
        color: saved ? Theme.of(context).colorScheme.primary : null,
      ),
    );
  }
}
