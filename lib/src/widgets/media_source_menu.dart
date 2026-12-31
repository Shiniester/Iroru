import 'package:flutter/material.dart';

class MediaSourceMenu<T extends Object> extends StatelessWidget {
  const MediaSourceMenu({
    super.key,
    required this.tooltip,
    required this.current,
    required this.sources,
    required this.loading,
    required this.onSelected,
  });

  final String tooltip;
  final T current;
  final Map<T, String> sources;
  final bool loading;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => PopupMenuButton<T>(
    tooltip: tooltip,
    enabled: !loading,
    onSelected: onSelected,
    itemBuilder: (_) => [
      for (final source in sources.entries)
        CheckedPopupMenuItem<T>(
          value: source.key,
          checked: current == source.key,
          child: Text(source.value),
        ),
    ],
    child: Chip(
      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              sources[current]!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (loading)
            const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            const Icon(Icons.arrow_drop_down, size: 18),
        ],
      ),
      visualDensity: VisualDensity.compact,
    ),
  );
}
