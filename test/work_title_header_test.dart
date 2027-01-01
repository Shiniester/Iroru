import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iroru/src/widgets/translation_toggle_button.dart';
import 'package:iroru/src/widgets/work_detail/work_title_header.dart';

Widget _host(Widget child) {
  return MaterialApp(
    home: Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: child,
      ),
    ),
  );
}

Finder _richTextContaining(String text) {
  return find.byWidgetPredicate(
    (widget) => widget is RichText && widget.text.toPlainText().contains(text),
    description: 'RichText containing "$text"',
  );
}

void main() {
  for (final translate in [false, true]) {
    testWidgets(
      'source icon follows the title inline (translation: $translate)',
      (tester) async {
        const title = 'Short';
        const translated = 'A translated title with a short end';
        final visible = translate ? translated : title;
        var opened = false;
        await tester.pumpWidget(
          _host(
            SizedBox(
              width: 240,
              child: WorkTitleHeader(
                title: title,
                translatedTitle: translated,
                showTranslation: translate,
                showTranslateButton: translate,
                trailing: IconButton(
                  tooltip: 'Open source',
                  visualDensity: const VisualDensity(horizontal: -2),
                  onPressed: () => opened = true,
                  icon: const Icon(Icons.open_in_new),
                ),
              ),
            ),
          ),
        );

        final text = tester.renderObject<RenderParagraph>(
          _richTextContaining(visible),
        );
        final last = text
            .getBoxesForSelection(
              TextSelection(
                baseOffset: visible.length - 1,
                extentOffset: visible.length,
              ),
            )
            .single
            .toRect()
            .shift(text.localToGlobal(Offset.zero));
        if (translate) {
          expect(
            last.top,
            greaterThan(text.localToGlobal(Offset.zero).dy + 16),
          );
        }
        final before = translate
            ? tester.getRect(find.byIcon(Icons.g_translate))
            : last;
        final icon = tester.getRect(find.byIcon(Icons.open_in_new));
        expect(icon.left, closeTo(before.right + 6, 1));
        expect(icon.center.dy, closeTo(last.center.dy, 1));
        expect(icon.size, const Size.square(18));
        await tester.tap(find.byTooltip('Open source'));
        expect(opened, isTrue);
      },
    );
  }

  testWidgets('renders original title and triggers translate action',
      (tester) async {
    var translateCount = 0;

    await tester.pumpWidget(
      _host(
        WorkTitleHeader(
          title: 'Original Title',
          showTranslateButton: true,
          onTranslate: () => translateCount++,
        ),
      ),
    );

    expect(_richTextContaining('Original Title'), findsOneWidget);
    expect(find.byType(InlineTranslationButton), findsOneWidget);

    await tester.tap(find.byType(InlineTranslationButton));

    expect(translateCount, 1);
  });

  testWidgets('renders translated title and copies visible title',
      (tester) async {
    String? copiedTitle;

    await tester.pumpWidget(
      _host(
        WorkTitleHeader(
          title: 'Original Title',
          translatedTitle: 'Translated Title',
          showTranslation: true,
          onCopy: (title) => copiedTitle = title,
        ),
      ),
    );

    expect(_richTextContaining('Translated Title'), findsOneWidget);
    expect(_richTextContaining('Original Title'), findsNothing);

    await tester.longPress(_richTextContaining('Translated Title'));

    expect(copiedTitle, 'Translated Title');
  });

  testWidgets('can hide translate button', (tester) async {
    await tester.pumpWidget(
      _host(
        const WorkTitleHeader(
          title: 'Original Title',
          showTranslateButton: false,
        ),
      ),
    );

    expect(_richTextContaining('Original Title'), findsOneWidget);
    expect(find.byType(InlineTranslationButton), findsNothing);
  });
}
