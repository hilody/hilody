import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/ui/collections/album_tile.dart';
import 'package:hilody/src/library/ui/songs/song_tile.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/bottom_bar_finders.dart';
import '../../support/icon_button_finders.dart';
import 'search_test_support.dart';

Future<void> _back(SearchHost h) async {
  h.container.read(routerProvider).pop();
  await h.tester.pumpAndSettle();
}

void main() {
  for (final (shell, width, location) in [
    ('desktop', 1280.0, '/search'),
    ('mobile', 400.0, '/search'),
  ]) {
    testWidgets('$shell: back from an album keeps query, chip and place', (
      tester,
    ) async {
      final h = await pumpSearch(
        tester,
        width: width,
        songs: 30,
        location: location,
      );
      h.search.albumCount = 60;
      await h.type('song');
      await tester.ensureVisible(find.widgetWithText(KChip, 'Album 60'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(KChip, 'Album 60'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
      await tester.pumpAndSettle();
      double offset() => tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(CustomScrollView),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position
          .pixels;
      final before = offset();
      expect(before, greaterThan(0));
      await tester.tap(find.byType(AlbumCard).hitTestable().first);
      await tester.pumpAndSettle();
      expect(find.byType(KChip), findsNothing);
      await _back(h);
      expect(offset(), before);
      expect(h.fieldFocus.hasFocus, isFalse);
      expect(
        tester.widget<KChip>(find.widgetWithText(KChip, 'Album 60')).selected,
        isTrue,
      );
      await h.end();
    });

    testWidgets('$shell: album tapped right after typing, then back', (
      tester,
    ) async {
      final h = await pumpSearch(tester, width: width, location: location);
      await h.type('song');
      expect(h.fieldFocus.hasFocus, isTrue);
      await tester.tap(find.text('Album song'));
      await tester.pumpAndSettle();
      await _back(h);
      expect(h.fieldFocus.hasFocus, isFalse);
      expect(tester.testTextInput.isVisible, isFalse);
      await h.end();
    });

    testWidgets('$shell: ⋮ opened right after typing, then closed', (
      tester,
    ) async {
      final h = await pumpSearch(tester, width: width, location: location);
      await h.type('song');
      expect(h.fieldFocus.hasFocus, isTrue);
      await tester.tap(
        find.descendant(
          of: find.byType(SongTile).first,
          matching: find.byIcon(KIcons.moreVert),
        ),
      );
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(h.fieldFocus.hasFocus, isFalse);
      expect(tester.testTextInput.isVisible, isFalse);
      await h.end();
    });
  }

  testWidgets('mobile: 🔍 again focuses the field and selects the old text', (
    tester,
  ) async {
    final h = await pumpSearch(tester, width: 400, location: '/');
    await tester.tap(byIconButton('Tìm kiếm'));
    await tester.pumpAndSettle();
    await h.type('song');
    // Android's first Back closes the keyboard and leaves the focus.
    tester.testTextInput.hide();
    await tester.tap(bottomBarButton('Trang chủ'));
    await tester.pumpAndSettle();
    await tester.tap(byIconButton('Tìm kiếm'));
    await tester.pumpAndSettle();
    expect(h.fieldFocus.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
    final text = tester.widget<TextField>(h.field).controller!;
    expect(text.text, 'song');
    expect(text.selection, const TextSelection(baseOffset: 0, extentOffset: 4));
    await h.end();
  });

  testWidgets('mobile: 🔍 back to an album left open brings no keyboard', (
    tester,
  ) async {
    final h = await pumpSearch(tester, width: 400);
    await h.type('song');
    await tester.tap(find.text('Album song'));
    await tester.pumpAndSettle();
    await tester.tap(bottomBarButton('Trang chủ'));
    await tester.pumpAndSettle();
    await tester.tap(byIconButton('Tìm kiếm'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(tester.testTextInput.isVisible, isFalse);
    await h.end();
  });

  for (final system in [false, true]) {
    testWidgets('mobile: ${system ? 'system Back' : '←'} goes Home', (
      tester,
    ) async {
      final h = await pumpSearch(tester, width: 400, location: '/');
      await tester.tap(byIconButton('Tìm kiếm'));
      await tester.pumpAndSettle();
      if (system) {
        await tester.binding.handlePopRoute();
      } else {
        await tester.tap(find.byIcon(KIcons.back));
      }
      await tester.pumpAndSettle();
      expect(h.location, '/');
      expect(tester.testTextInput.isVisible, isFalse);
      await h.end();
    });
  }
}
