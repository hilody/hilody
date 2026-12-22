import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/src/widgets/collections/k_folder_picker_reveal.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

void main() {
  for (final end in ['stop', 'another start']) {
    testWidgets('a search still queued does not scroll after $end', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        host(
          ListView.builder(
            controller: scroll,
            itemCount: 100,
            itemExtent: 50,
            itemBuilder: (_, i) => Text('row $i'),
          ),
        ),
      );
      final reveal = KFolderPickerReveal(vsync: tester);
      addTearDown(reveal.dispose);
      void start(String id, int index) => reveal.start(
        id: id,
        index: index,
        count: 100,
        reduceMotion: false,
        scroll: scroll,
        mounted: () => true,
      );
      // Every move: a stale jump undone in the same frame still counts.
      final moves = <double>[];
      scroll.addListener(() => moves.add(scroll.offset));
      start('old', 90);
      if (end == 'stop') {
        reveal.stop();
      } else {
        start('new', 0);
      }
      // The list of the level now on screen scrolls nowhere by itself.
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(moves, isEmpty);
      reveal.stop();
      await tester.pumpAndSettle();
    });
  }
}
