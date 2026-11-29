import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/tables.dart' show PluginRow;
import 'package:kanaru/src/online/ui/online_root/online_source_root.dart';
import 'package:kanaru/src/online/ui/sheet/sources_sheet_empty.dart';
import 'package:kanaru/src/online/ui/states/online_plugin_links.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../../screens/plugins/support/page_fixtures.dart';
import 'online_ui_support.dart';

const _secondId = 'id-second';
const _searchTip = 'Tìm trên Audius hoặc dán link';
const _sourcesTip = 'Tiện ích: Audius';
const _noSourceTitle = 'Chưa có nguồn trực tuyến nào.';

PluginRow _row(String id, String name) =>
    pageRow(name: name, kind: 'streaming').copyWith(installId: id);

final _audius = _row(sourceId, 'Audius');
final _second = _row(_secondId, 'Jamendo');

/// The root under a shell-like header scope that offers its own ✦ and ⚙.
Widget _root(BuildContext _) => const PageHeaderScope(
  trailing: [Text('ai-chat-action')],
  rootTrailing: [Text('settings-action')],
  child: OnlineSourceRoot(),
);

class _Env {
  _Env(this.harness, this.installed);

  final OnlineHarness harness;
  final StreamController<List<PluginRow>> installed;
}

Future<_Env> _pump(
  WidgetTester tester, {
  List<PluginRow>? sources,
  Stream<List<PluginRow>>? stream,
  String? current,
  double width = 412,
  double textScale = 1,
  List<String> history = const [],
}) async {
  final installed = StreamController<List<PluginRow>>()
    ..add(sources ?? [_audius]);
  addTearDown(() {
    unawaited(installed.close());
  });
  final harness = await pumpOnline(
    tester,
    location: '/online',
    width: width,
    textScale: textScale,
    history: history,
    rootBody: _root,
    store: {'plugins.streamingSlot': ?current},
    installed: stream ?? installed.stream,
  );
  return _Env(harness, installed);
}

Finder _button(String tooltip) =>
    find.byWidgetPredicate((w) => w is KIconButton && w.tooltip == tooltip);

/// Also finds the button while another page covers the root.
FocusNode _focusOf(WidgetTester tester, String tooltip) => tester
    .widget<KIconButton>(
      find.byWidgetPredicate(
        (w) => w is KIconButton && w.tooltip == tooltip,
        skipOffstage: false,
      ),
    )
    .focusNode!;

void main() {
  group('while the list is not known', () {
    testWidgets('loading shows the title and nothing else', (tester) async {
      await _pump(tester, stream: const Stream.empty());
      expect(find.text('Trực tuyến'), findsOneWidget);
      expect(find.text(_noSourceTitle), findsNothing);
      expect(find.byType(KIconButton), findsNothing);
    });

    testWidgets('a failed read shows the same', (tester) async {
      await _pump(tester, stream: Stream.error(Exception('read failed')));
      expect(find.text('Trực tuyến'), findsOneWidget);
      expect(find.text(_noSourceTitle), findsNothing);
      expect(find.byType(KIconButton), findsNothing);
    });
  });

  group('no source', () {
    testWidgets('empty state, store button, sheet button, no search', (
      tester,
    ) async {
      final env = await _pump(tester, sources: const []);
      expect(find.text('Trực tuyến'), findsOneWidget);
      expect(find.text(_noSourceTitle), findsOneWidget);
      expect(find.textContaining('Cài một plugin nguồn nhạc'), findsOneWidget);
      expect(iconButton(KIcons.search), findsNothing);
      expect(find.text('ai-chat-action'), findsNothing);

      await tester.tap(find.text('Thêm nguồn nhạc'));
      await tester.pumpAndSettle();
      expect(env.harness.location, onlineStreamingStoreLocation);
    });

    testWidgets('the extension button opens the sheet empty state', (
      tester,
    ) async {
      await _pump(tester, sources: const []);
      expect(iconButton(KIcons.extension), findsOneWidget);
      await tester.tap(_button('Tiện ích: chưa có nguồn'));
      await tester.pumpAndSettle();
      expect(find.byType(SourcesSheetEmpty), findsOneWidget);
    });

    testWidgets('removing the last source while on the root', (tester) async {
      final env = await _pump(tester, current: sourceId);
      expect(find.text('Audius'), findsOneWidget);
      env.installed.add(const []);
      await tester.pumpAndSettle();
      expect(find.text(_noSourceTitle), findsOneWidget);
      expect(find.text('Audius'), findsNothing);
    });
  });

  group('one source', () {
    testWidgets('title is the plugin name, body the recent searches', (
      tester,
    ) async {
      await _pump(tester, current: sourceId, history: ['Shape of You']);
      expect(find.text('Audius'), findsOneWidget);
      expect(find.text('Shape of You'), findsOneWidget);
      expect(find.text(_noSourceTitle), findsNothing);
      // Neither the shell's ✦ nor its ⚙.
      expect(find.text('ai-chat-action'), findsNothing);
      expect(find.text('settings-action'), findsNothing);
    });

    testWidgets('search opens the input page of the source', (tester) async {
      final env = await _pump(tester, current: sourceId);
      await tester.tap(_button(_searchTip));
      await tester.pumpAndSettle();
      expect(env.harness.location, '/online/search/$sourceId');
    });

    testWidgets('the sources button opens the sheet', (tester) async {
      await _pump(tester, current: sourceId);
      await tester.tap(_button(_sourcesTip));
      await tester.pumpAndSettle();
      expect(find.text('Tiện ích · 1'), findsOneWidget);
    });
  });

  group('switching the source', () {
    testWidgets('title and body follow, the body is back at the top', (
      tester,
    ) async {
      await _pump(
        tester,
        sources: [_audius, _second],
        current: sourceId,
        history: [for (var i = 0; i < 40; i++) 'Song number $i'],
      );
      final scrollable = find.descendant(
        of: find.byType(OnlineSourceRoot),
        matching: find.byType(Scrollable),
      );
      await tester.drag(scrollable.first, const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(
        tester.state<ScrollableState>(scrollable.first).position.pixels,
        greaterThan(0),
      );

      await tester.tap(_button(_sourcesTip));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Jamendo'));
      await tester.pumpAndSettle();

      expect(find.text('Jamendo'), findsOneWidget);
      expect(find.text('Audius'), findsNothing);
      expect(_button('Tiện ích: Jamendo'), findsOneWidget);
      expect(
        tester.state<ScrollableState>(scrollable.first).position.pixels,
        0,
      );
    });
  });

  group('focus after the sheet', () {
    testWidgets('closing the sheet refocuses the header button', (
      tester,
    ) async {
      await _pump(tester, current: sourceId);
      await tester.tap(_button(_sourcesTip));
      await tester.pumpAndSettle();
      await tester.tap(_button('Đóng'));
      await tester.pumpAndSettle();
      expect(_focusOf(tester, _sourcesTip).hasFocus, isTrue);
    });

    testWidgets('leaving through a sheet link does not take focus back', (
      tester,
    ) async {
      final env = await _pump(tester, current: sourceId);
      await tester.tap(_button(_sourcesTip));
      await tester.pumpAndSettle();
      await tester.tap(_button('Mở kho plugin'));
      await tester.pumpAndSettle();
      expect(env.harness.location, onlineStreamingStoreLocation);
      expect(_focusOf(tester, _sourcesTip).hasFocus, isFalse);
    });
  });

  group('layout', () {
    testWidgets('320 wide at 200 % text does not overflow', (tester) async {
      await _pump(
        tester,
        sources: [_row(sourceId, 'Nhạc Của Tui — Tuyển tập nhạc trẻ hay nhất')],
        current: sourceId,
        width: 320,
        textScale: 2,
        history: ['Blinding Lights'],
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the no-source page fits 320 wide at 200 % text', (
      tester,
    ) async {
      await _pump(tester, sources: const [], width: 320, textScale: 2);
      expect(tester.takeException(), isNull);
    });
  });
}
