import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/small_player.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/shell/ui/minimised_layer.dart';
import 'package:hilody/src/shell/ui/mobile_dock.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/minimised_support.dart';
import 'support/wide_dock_support.dart';

BuildContext _overlay(ProviderContainer c) => c
    .read(routerProvider)
    .routerDelegate
    .navigatorKey
    .currentState!
    .overlay!
    .context;

/// The calculated place is where the dock has put the button.
void _expectPlace(WidgetTester tester, BuildContext context) => expect(
  minimisedRectOf(context, minimisedPlaceOf(context)),
  rectMoreOrLessEquals(tester.getRect(buttonSlot), epsilon: 0.01),
);

void main() {
  for (final style in SmallPlayer.values) {
    for (final width in [400.0, 700.0]) {
      testWidgets('the place of the button is calculated, ${style.name}, '
          '$width wide', (tester) async {
        final rig = await MinimisedRig.pump(tester, style, width);
        await rig.minimiseChat();
        _expectPlace(tester, _overlay(rig.app.container));
        // Side and bottom insets.
        setView(tester, Size(width, 800), left: 48, right: 24, bottom: 48);
        await settleFrames(tester);
        _expectPlace(tester, _overlay(rig.app.container));
        await rig.end();
      });
    }
  }

  testWidgets('on iOS the home indicator counts for less', (tester) async {
    final rig = await MinimisedRig.pump(tester, SmallPlayer.card, 400);
    await rig.minimiseChat();
    setView(tester, const Size(400, 800), bottom: 34);
    await settleFrames(tester);
    _expectPlace(tester, _overlay(rig.app.container));
    await rig.end();
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('right to left, the place is at the other end', (tester) async {
    setView(tester, const Size(400, 800), left: 12, right: 30);
    const button = ValueKey('button');
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        builder: (_, child) =>
            Directionality(textDirection: TextDirection.rtl, child: child!),
        home: const Scaffold(
          extendBody: true,
          bottomNavigationBar: MobileDock(
            bottomBar: SizedBox(height: KLayout.bottomBar),
            minimised: SizedBox.expand(key: button),
          ),
        ),
      ),
    );
    final context = tester.element(find.byType(Scaffold));
    expect(
      minimisedRectOf(context, minimisedPlaceOf(context)),
      tester.getRect(find.byKey(button)),
    );
  });
}
