import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';
import 'package:hilody/src/online/state/link/link_targets_provider.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/icon_button_finders.dart';
import '../support/page_fixtures.dart';
import 'web_page_support.dart';

const _album = '${homeUrl}album/divide';
const _open = 'Open in Hilody';
const _cannot = 'Hilody cannot open this page';

LinkTarget _target(String id, {bool ownSite = true, bool locked = false}) =>
    (installId: id, name: 'Source $id', ownSite: ownSite, locked: locked);

/// The answer for [_album]; every other address has none.
List<Override> _answers(List<LinkTarget> targets, [List<String>? asked]) => [
  linkTargetsProvider.overrideWith((ref, key) async {
    asked?.add(key.url);
    return key.url == _album ? targets : const [];
  }),
];

bool _lit(WidgetTester tester, String tooltip) => iconButtonAround(
  tester,
  find.descendant(of: byIconButton(tooltip), matching: find.byType(Icon)),
).enabled;

void main() {
  testWidgets('dimmed on a page no plugin takes and while loading', (
    tester,
  ) async {
    final rig = WebRig(tester);
    await rig.open(overrides: _answers([_target('id-demo')]));
    expect(_lit(tester, _cannot), isFalse);
    await rig.commit(homeUrl);
    expect(_lit(tester, _cannot), isFalse);
    await rig.commit(_album);
    expect(_lit(tester, _open), isTrue);
  });

  testWidgets('dimmed while the next page loads and when it failed', (
    tester,
  ) async {
    final rig = WebRig(tester);
    await rig.open(overrides: _answers([_target('id-demo')]));
    await rig.commit(_album);
    rig.view.params.onLoadStart!(rig.view.controller, WebUri(_album));
    await rig.settle();
    expect(_lit(tester, _cannot), isFalse);

    await rig.commit(_album);
    expect(_lit(tester, _open), isTrue);
    await rig.fail(_album, WebResourceErrorType.HOST_LOOKUP);
    expect(_lit(tester, _cannot), isFalse);
  });

  testWidgets('two plugins: listed in order, the second one opens', (
    tester,
  ) async {
    final rig = WebRig(tester);
    await rig.openRouted(
      overrides: _answers([_target('id-demo'), _target('id-two')]),
    );
    rig.rows.add([pageRow(), pageRow().copyWith(installId: 'id-two')]);
    await rig.commit(_album);
    await rig.tap(_open);

    expect(find.text('2 installed plugins take this link'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Source id-demo')).dy,
      lessThan(tester.getTopLeft(find.text('Source id-two')).dy),
    );
    await tester.tap(find.text('Source id-two'));
    await rig.settle();

    expect(rig.opened, ['id-two $_album']);
  });

  testWidgets('the address has to stay 300 ms before it is asked about', (
    tester,
  ) async {
    final asked = <String>[];
    final rig = WebRig(tester);
    await rig.open(overrides: _answers(const [], asked));
    for (final path in ['a', 'b']) {
      rig.view.controller.back = false;
      await rig.commit('$homeUrl$path');
    }
    asked.clear();
    await tester.binding.runAsync(() async {});
    final view = rig.view;
    view.params.onUpdateVisitedHistory!(
      view.controller,
      WebUri('${homeUrl}c'),
      false,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    view.params.onUpdateVisitedHistory!(
      view.controller,
      WebUri('${homeUrl}d'),
      false,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 299));
    expect(asked, isEmpty);
    await tester.pump(const Duration(milliseconds: 2));
    expect(asked, ['${homeUrl}d']);
  });

  testWidgets('a locked source only says why', (tester) async {
    final rig = WebRig(tester);
    await rig.open(overrides: _answers([_target('id-demo', locked: true)]));
    await rig.commit(_album);
    expect(_lit(tester, 'This source is locked in the Free version'), isFalse);
  });

  testWidgets('one plugin of this site: closed first, then opened once', (
    tester,
  ) async {
    final rig = WebRig(tester);
    await rig.openRouted(overrides: _answers([_target('id-demo')]));
    await rig.commit(_album);
    rig.web.log.clear();

    await rig.tap(_open);

    expect(rig.screenOpen, isFalse);
    expect(rig.web.log, contains('dispose'));
    expect(rig.opened, ['id-demo $_album']);
    expect(rig.disposedWhenOpened, isTrue);
  });

  testWidgets('one plugin of another site is asked about first', (
    tester,
  ) async {
    final rig = WebRig(tester);
    await rig.openRouted(
      overrides: _answers([_target('id-demo', ownSite: false)]),
    );
    await rig.commit(_album);
    await rig.tap(_open);

    expect(find.text('Open with which plugin?'), findsOneWidget);
    expect(find.text('1 installed plugin takes this link'), findsOneWidget);
    expect(rig.screenOpen, isTrue);
    await tester.tap(find.text('Source id-demo'));
    await rig.settle();
    expect(rig.opened, ['id-demo $_album']);
  });

  testWidgets('leaving the list opens nothing', (tester) async {
    final rig = WebRig(tester);
    await rig.openRouted(
      overrides: _answers([_target('id-demo', ownSite: false)]),
    );
    await rig.commit(_album);
    await rig.tap(_open);
    await rig.systemBack();

    expect(rig.screenOpen, isTrue);
    expect(rig.opened, isEmpty);
  });
}
