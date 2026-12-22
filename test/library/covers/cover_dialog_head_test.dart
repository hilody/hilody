import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/ui/covers/cover_dialog_head.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The "Ảnh bìa" header: the pick button always shows all its words.
void main() {
  setUpAll(() async {
    // The test font is as wide as it is tall: load the real face.
    final loader = FontLoader('Nunito');
    for (final face in ['Regular', 'Medium', 'Bold']) {
      final bytes = File('assets/fonts/Nunito-$face.ttf').readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  });

  const name = 'Greatest hits collected from every road trip since 2010';

  for (final (lang, pick, heading) in [
    ('vi', 'Chọn ảnh từ máy…', 'Ảnh bìa'),
    ('en', 'Choose image from device…', 'Cover'),
  ])
    for (final width in [360.0, 393.0]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        testWidgets('$lang $width dp at ${scale}x: the button is whole', (
          tester,
        ) async {
          tester.view.physicalSize = Size(width, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            MaterialApp(
              theme: buildHilodyTheme(brightness: Brightness.light),
              locale: Locale(lang),
              localizationsDelegates: [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, app) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: app!,
              ),
              home: Scaffold(
                body: Column(
                  children: [CoverDialogHead(itemName: name, onPick: () {})],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final label = tester.renderObject<RenderParagraph>(find.text(pick));
          expect(label.didExceedMaxLines, isFalse);
          final button = tester.getRect(
            find.ancestor(
              of: find.text(pick),
              matching: find.byWidgetPredicate((w) => w is FilledButton),
            ),
          );
          // At the right edge, inside the padding.
          expect(button.right, closeTo(width - KSpace.x6, 0.5));
          final title = tester.getRect(find.text(heading));
          final item = tester.getRect(find.text(name));
          expect(title.left, KSpace.x6);
          // The heading stays on one line.
          expect(title.height, lessThan(36 * scale));
          if (scale == 1) {
            // Beside the titles, on one line; the name takes the rest.
            expect(button.left, greaterThanOrEqualTo(item.right + KSpace.x3));
            expect(label.size.height, lessThan(30));
            expect(
              button.center.dy,
              closeTo((title.top + item.bottom) / 2, 0.5),
            );
          } else if (scale == 2) {
            // No room for both: under the titles.
            expect(button.top, greaterThanOrEqualTo(item.bottom));
          } else {
            // Either place is right; they never overlap.
            expect(button.overlaps(title), isFalse);
            expect(button.overlaps(item), isFalse);
          }
        });
      }
    }
}
