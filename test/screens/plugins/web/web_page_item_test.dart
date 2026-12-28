import 'dart:async';

import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/screens/plugins/web/web_page_host.dart';

import '../../../support/icon_button_finders.dart';
import 'web_page_support.dart';

const _host = 'music.example.com';

/// What the host reported, and whether the page was in the tree by then.
typedef _Seen = ({WebPageItem? item, bool built});

Future<(WebRig, List<_Seen>)> _open(
  WidgetTester tester, {
  void Function(WebRig rig, WebPageItem? item)? then,
}) async {
  final rig = WebRig(tester);
  final seen = <_Seen>[];
  await rig.open(
    canMinimise: true,
    onChanged: (item) {
      seen.add((item: item, built: rig.screenOpen));
      then?.call(rig, item);
    },
  );
  return (rig, seen);
}

WebPageHostState _state(WidgetTester tester) =>
    tester.state<WebPageHostState>(find.byType(WebPageHost));

Future<void> _title(WebRig rig, String title) async {
  rig.view.params.onTitleChanged!(rig.view.controller, title);
  await rig.settle();
}

void main() {
  testWidgets('reported from the first frame of the page', (tester) async {
    final (_, seen) = await _open(tester);

    expect(seen.first, (
      item: (
        installId: 'id-demo',
        name: _host,
        detail: null,
        dead: false,
        minimised: false,
      ),
      built: false,
    ));
  });

  testWidgets('minimised, then only a change is told', (tester) async {
    final (rig, seen) = await _open(tester);
    await rig.menu('Minimise');
    expect(seen.last.item!.minimised, isTrue);

    await _title(rig, 'Shape of You');
    expect(seen.last.item!.name, 'Shape of You');
    expect(seen.last.item!.detail, _host);

    final told = seen.length;
    await _title(rig, 'Shape of You');
    rig.view.params.onProgressChanged!(rig.view.controller, 40);
    await rig.settle();
    expect(seen, hasLength(told));
  });

  testWidgets('a page that dies minimised is dead until opened', (
    tester,
  ) async {
    final (rig, seen) = await _open(tester);
    await _title(rig, 'Blinding Lights');
    await rig.menu('Minimise');

    rig.view.params.onRenderProcessGone!(
      rig.view.controller,
      RenderProcessGoneDetail(didCrash: false),
    );
    await rig.settle();
    expect(seen.last.item, (
      installId: 'id-demo',
      name: 'Blinding Lights',
      detail: _host,
      dead: true,
      minimised: true,
    ));

    _state(tester).expand();
    await rig.settle();
    expect(seen.last.item!.dead, isFalse);
    expect(seen.last.item!.minimised, isFalse);
  });

  testWidgets('another plugin\'s page is reported under its own id', (
    tester,
  ) async {
    final (rig, seen) = await _open(tester);
    await rig.menu('Minimise');
    final told = seen.length;

    final opening = _state(tester).open('id-other', Uri.parse(homeUrl));
    // Already, while the old page is still being closed.
    expect(seen.last.item!.installId, 'id-other');
    await rig.settle();
    await opening;

    final ids = {for (final s in seen.skip(told)) s.item?.installId};
    expect(ids, {'id-other'});
    expect(seen.last.item!.minimised, isFalse);
  });

  testWidgets('closing: null at once, and the page cannot be opened again', (
    tester,
  ) async {
    final (rig, seen) = await _open(
      tester,
      then: (rig, item) {
        if (item == null) _state(rig.tester).expand();
      },
    );
    await rig.menu('Minimise');

    await tester.tap(byIconButton('Close the web page'));
    expect(seen.last.item, isNull);
    await tester.pump(const Duration(milliseconds: 16));
    // Still closing: the view takes its time to empty.
    expect(rig.screenOpen, isTrue);
    expect(find.byType(WebPageView), findsNothing);
    _state(tester).expand();
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.byType(WebPageView), findsNothing);

    await rig.settle();
    await tester.pump(const Duration(seconds: 2));
    await rig.settle();
    expect(rig.screenOpen, isFalse);
    expect(seen.last.item, isNull);
  });

  testWidgets('closing a shrinking page is told before it has slid away', (
    tester,
  ) async {
    final (rig, seen) = await _open(tester);
    await rig.tap('Options');
    await tester.tap(find.text('Minimise'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final closed = _state(tester).close();
    expect(seen.last.item, isNull);
    await tester.pump(const Duration(seconds: 2));
    await rig.settle();
    await closed;
  });

  testWidgets('while its data is cleared the page has no title', (
    tester,
  ) async {
    final (rig, seen) = await _open(tester);
    await _title(rig, 'Blinding Lights');
    rig.clearHeld = Completer<void>();

    await rig.menu('Clear website data');
    await tester.tap(find.text('Clear'));
    await rig.settle();
    expect(seen.last.item!.name, _host);

    rig.clearHeld!.complete();
    await rig.settle();
  });

  testWidgets('expand leaves a page that is still shrinking alone', (
    tester,
  ) async {
    final (rig, seen) = await _open(tester);
    await rig.tap('Options');
    await tester.tap(find.text('Minimise'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    _state(tester).expand();
    await rig.settle();

    expect(seen.last.item!.minimised, isTrue);
  });
}
