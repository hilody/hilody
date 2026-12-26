import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

const _slot = Key('slot');

void main() {
  late Completer<Future<bool> Function()?> load;
  var loads = 0;
  var others = 0;
  var overs = 0;

  Future<void> open(WidgetTester tester) async {
    load = Completer();
    loads = others = overs = 0;
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late BuildContext host;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) {
              host = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    unawaited(
      showKLayeredMenu(
        host,
        root: KMenuPage(
          groups: [
            [
              for (final title in ['One', 'Two', 'Three'])
                KMenuRow(title: title, icon: KIcons.play, onTap: () {}),
            ],
          ],
          actions: [
            KMenuAction(
              icon: KIcons.queueMusic,
              label: 'Queue',
              tooltip: 'Add to queue',
              onPressed: () => others++,
            ),
            KMenuAction(
              icon: KIcons.playlistAdd,
              label: 'Playlist',
              tooltip: 'Add to playlist',
              busyLabel: 'Loading songs',
              loadFailedLabel: 'Could not add',
              onLoad: () {
                loads++;
                return load.future;
              },
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder tile(String name) => find.byWidgetPredicate(
    (w) => w is Tooltip && w.message == name,
    description: name,
  );

  Future<bool> over() async {
    overs++;
    return true;
  }

  testWidgets('a loading slot spins in place, keeps its size, says so and '
      'takes no second tap', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    final size = tester.getSize(tile('Add to playlist'));
    await tester.tap(tile('Add to playlist'));
    await tester.pump();
    final busy = tile('Add to playlist, Loading songs');
    expect(
      find.bySemanticsLabel('Add to playlist, Loading songs'),
      findsOneWidget,
    );
    expect(find.byType(KSpinner), findsOneWidget);
    expect(tester.getSize(busy), size);
    await tester.tap(busy);
    await tester.pump();
    expect(loads, 1);
    load.complete(over);
    await tester.pumpAndSettle();
    expect(overs, 1);
    // The step said it did its job: the menu closed.
    expect(find.byType(KMenuActionBar), findsNothing);
    semantics.dispose();
  });

  testWidgets('a menu closed while loading runs no step', (tester) async {
    await open(tester);
    await tester.tap(tile('Add to playlist'));
    await tester.pump();
    // The other slot stays usable, and closes the menu.
    await tester.tap(tile('Add to queue'));
    await tester.pump(const Duration(seconds: 1));
    expect(others, 1);
    load.complete(over);
    await tester.pumpAndSettle();
    expect(overs, 0);
  });

  testWidgets('a failed load is said over the menu, which stays open', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(tile('Add to playlist'));
    await tester.pump();
    load.completeError(const KMenuLoadFailed());
    await tester.pumpAndSettle();
    expect(find.text('Could not add').hitTestable(), findsOneWidget);
    expect(tile('Add to playlist'), findsOneWidget);
    expect(find.byType(KSpinner), findsNothing);
    // The words leave the bar free: the slot can be tried again at once.
    expect(
      tester.getRect(find.text('Could not add')).bottom,
      lessThanOrEqualTo(tester.getRect(find.byType(KMenuActionBar)).top),
    );
    load = Completer();
    await tester.tap(tile('Add to playlist'));
    await tester.pump();
    expect(loads, 2);
  });
}
