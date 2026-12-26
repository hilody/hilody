import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/ui/style/lyrics_row_geometry.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

void main() {
  final list = ListController();
  final scroll = ScrollController();
  final built = <int, BuildContext>{};
  final frame = GlobalKey();

  Future<void> pump(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      home: Padding(
        key: frame,
        padding: const EdgeInsets.only(top: 50),
        child: SuperListView.builder(
          controller: scroll,
          listController: list,
          itemCount: 100,
          itemBuilder: (_, i) => Builder(
            builder: (context) {
              built[i] = context;
              return const SizedBox(height: 40);
            },
          ),
        ),
      ),
    ),
  );

  LyricsRowPlace place(int i) => lyricsRowPlace(
    i,
    built: built,
    list: list,
    frame: frame.currentContext!.findRenderObject()! as RenderBox,
  );

  testWidgets('a built row is measured inside the frame, after a scroll too', (
    tester,
  ) async {
    await pump(tester);
    expect(place(2).rect!.top, 50 + 80);
    expect(place(2).rect!.height, 40);
    scroll.jumpTo(30);
    await tester.pump();
    expect(place(2).rect!.top, 50 + 80 - 30);
  });

  testWidgets('a row that is not built says which side it is on', (
    tester,
  ) async {
    await pump(tester);
    expect(place(90).rect, isNull);
    expect(place(90).side, KLocateSide.below);
    scroll.jumpTo(2000);
    await tester.pump();
    built.remove(0);
    expect(place(0).side, KLocateSide.above);
  });
}
