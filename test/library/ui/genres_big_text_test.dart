import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/detail_fixture.dart';
import 'support/library_harness.dart';
import 'support/ui_harness.dart';

void main() {
  testWidgets('360 dp, 150 %: the genre grid keeps two columns', (
    tester,
  ) async {
    final h = await pumpLibrary(
      tester,
      initial: '/library/genres',
      width: 360,
      header: (page) => Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.5)),
          child: page,
        ),
      ),
    );
    await addAlbum(h, 'Blue', 'Zed', tracks: 1, genre: 'Pop');
    await addAlbum(h, 'Red', 'Zed', tracks: 1, genre: 'Rock');
    await h.settle(tester);
    final tiles = find.byType(KColorTile);
    expect(tiles, findsNWidgets(2));
    expect(tester.getTopLeft(tiles.first).dy, tester.getTopLeft(tiles.last).dy);
    await unmountApp(tester);
  });
}
