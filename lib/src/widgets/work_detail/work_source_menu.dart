import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../../models/audio_source.dart';
import '../../models/work.dart';
import '../../providers/auth_provider.dart';
import '../../utils/snackbar_util.dart';
import '../media_source_menu.dart';

class WorkSourceMenu extends ConsumerStatefulWidget {
  const WorkSourceMenu({
    super.key,
    required this.work,
    required this.onSelected,
    this.alternateWork,
  });

  final Work work;
  final Work? alternateWork;
  final ValueChanged<Work> onSelected;

  @override
  ConsumerState<WorkSourceMenu> createState() => _WorkSourceMenuState();
}

class _WorkSourceMenuState extends ConsumerState<WorkSourceMenu> {
  CancelToken? _lookup;

  @override
  void dispose() {
    _lookup?.cancel();
    super.dispose();
  }

  Future<void> _switchTo(AudioSource source) async {
    final work = widget.work;
    if (source == work.audioSource || _lookup != null) return;
    final alternate = widget.alternateWork;
    if (alternate != null &&
        alternate.audioSource == source &&
        alternate.localFavoriteId == work.localFavoriteId) {
      widget.onSelected(alternate);
      return;
    }
    final token = CancelToken();
    setState(() => _lookup = token);
    Work? match;
    try {
      match = await ref
          .read(kikoeruApiServiceProvider)
          .findWorkOnSource(work, source, cancelToken: token);
    } catch (_) {
      if (mounted) {
        SnackBarUtil.showError(
          context,
          S.of(context).workSourceLoadFailed(source.label),
        );
      }
      return;
    } finally {
      if (mounted) setState(() => _lookup = null);
    }
    if (!mounted) return;
    if (match == null) {
      SnackBarUtil.showWarning(
        context,
        S.of(context).workSourceNotFound(source.label),
      );
      return;
    }
    widget.onSelected(match);
  }

  @override
  Widget build(BuildContext context) => MediaSourceMenu<AudioSource>(
    tooltip: S.of(context).switchWorkSource,
    current: widget.work.audioSource,
    sources: {for (final source in AudioSource.values) source: source.label},
    loading: _lookup != null,
    onSelected: _switchTo,
  );
}
