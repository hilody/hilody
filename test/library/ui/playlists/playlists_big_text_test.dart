import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/rendering.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/playlists_page_support.dart';

void main() {
  // The hub tiles "Favorites" and "History" share a row below 150 % and not
  // from there on; the count and the sort group are never squeezed.
  for (final locale in const [Locale('vi'), Locale('en')]) {
    for (final scale in [1.3, 1.5, 2.0]) {
      pageTest('360 dp, ${locale.languageCode}, ${scale}x: hub columns and '
          'count row', (t) async {
        final h = await pumpPlaylistsPage(
          t,
          width: 360,
          textScale: scale,
          locale: locale,
        );
        await seedPlaylists(t, h, ['Alpha', 'Bravo']);
        expect(t.takeException(), isNull);
        final l10n = pageL10n(t);
        final first = t.getTopLeft(find.text(l10n.libraryNavFavorites));
        final second = t.getTopLeft(find.text('History'));
        if (scale < 1.5) {
          expect(second.dy, first.dy);
        } else {
          expect(second.dy, greaterThan(first.dy));
          expect(second.dx, first.dx);
        }
        // A filter makes the count long ("1 / 2 playlists"): too long to
        // stay whole on one line beside the sort group.
        await t.tap(find.byType(KTonalToggleButton));
        await settlePage(t);
        await t.enterText(find.byType(TextField), 'Alp');
        await settlePage(t);
        final count = find.text(
          l10n.libraryCountOf(1, 2, l10n.plScreensUnitPlaylists),
        );
        final painted = t.renderObject<RenderParagraph>(
          find.descendant(of: count, matching: find.byType(RichText)),
        );
        // Below 150 % the row is left as it was.
        if (scale >= 1.5) {
          expect(painted.didExceedMaxLines, isFalse);
          expect(
            t.getTopLeft(find.byType(KTonalToggleButton)).dy,
            greaterThanOrEqualTo(t.getBottomLeft(count).dy),
          );
        }
        final bar = find.byType(KListSortFilterBar);
        if (scale < 1.5) {
          expect(t.getSize(bar).height, KListSortFilterBar.height);
        }
        // The bar holds both lines, whatever it took.
        expect(
          t.getRect(bar).bottom,
          greaterThanOrEqualTo(t.getRect(count).bottom),
        );
      });
    }
  }
}
