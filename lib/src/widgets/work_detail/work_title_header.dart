import 'package:flutter/material.dart';

import '../translation_toggle_button.dart';

class WorkTitleHeader extends StatelessWidget {
  const WorkTitleHeader({
    super.key,
    required this.title,
    this.translatedTitle,
    this.showTranslation = false,
    this.showTranslateButton = true,
    this.isTranslating = false,
    this.onTranslate,
    this.onCopy,
    this.style,
    this.trailing,
  });

  final String title;
  final String? translatedTitle;
  final bool showTranslation;
  final bool showTranslateButton;
  final bool isTranslating;
  final VoidCallback? onTranslate;
  final ValueChanged<String>? onCopy;
  final TextStyle? style;
  final Widget? trailing;

  String get displayTitle =>
      showTranslation && translatedTitle != null ? translatedTitle! : title;

  @override
  Widget build(BuildContext context) {
    final titleStyle = style ??
        Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
              fontSize: 16,
            );

    final header = GestureDetector(
      onLongPress: onCopy == null ? null : () => onCopy!(displayTitle),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: displayTitle),
            if (showTranslateButton)
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: InlineTranslationButton(
                  isTranslated: showTranslation,
                  isLoading: isTranslating,
                  onPressed: onTranslate,
                ),
              ),
          ],
        ),
        style: titleStyle,
        textAlign: TextAlign.start,
        softWrap: true,
      ),
    );
    if (trailing == null) return header;
    return Row(
      children: [
        Expanded(child: header),
        trailing!,
      ],
    );
  }
}
