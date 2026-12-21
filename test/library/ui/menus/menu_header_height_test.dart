import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/ui/menus/menu_header.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('all menu header kinds keep one height at 100 and 200 percent', (
    tester,
  ) async {
    for (final scale in [1.0, 2.0]) {
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: ProviderScope(
            child: MaterialApp(
              theme: buildHilodyTheme(brightness: Brightness.light),
              home: Scaffold(
                body: SizedBox(
                  width: 360,
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        for (final image in MenuImage.values)
                          MenuHeaderView(
                            header: MenuHeader(
                              image: image,
                              title:
                                  'A very long title that is safely ellipsized',
                              // Blank lines keep their place.
                              subtitle: image == MenuImage.artist
                                  ? ''
                                  : 'subtitle',
                              note: image == MenuImage.album ? '' : 'note',
                              noteNames: image == MenuImage.tile
                                  ? (
                                      titles: const [
                                        'Shape of You (Deluxe Edition)',
                                        'Blinding Lights',
                                      ],
                                      total: 12,
                                    )
                                  : null,
                              leadingBuilder: (_, side) =>
                                  SizedBox.square(dimension: side),
                              tileIcon: KIcons.songs,
                              autoCovers: const [],
                            ),
                          ),
                        MenuHeaderView(
                          header: MenuHeader(
                            image: MenuImage.album,
                            title: 'With edit action',
                            subtitle: 'subtitle',
                            note: 'note',
                            leadingBuilder: (_, side) =>
                                SizedBox.square(dimension: side),
                            action: MenuTrailingSpec(
                              icon: KIcons.imageEdit,
                              tooltip: 'Edit',
                              action: MenuAction.run((_) async {}),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final names = find.textContaining('+1');
      expect(names, findsOneWidget);
      expect(
        tester.renderObject<RenderParagraph>(names).didExceedMaxLines,
        isFalse,
        reason: 'the count is never cut',
      );
      expect(tester.getRect(names).right, lessThanOrEqualTo(360));
      final headers = find
          .byType(MenuHeaderView)
          .evaluate()
          .map((element) => (element.renderObject! as RenderBox).size)
          .toList(growable: false);
      expect(headers, hasLength(MenuImage.values.length + 1));
      expect(headers.map((size) => size.height).toSet(), hasLength(1));
      expect(tester.takeException(), isNull);
    }
  });
}
