import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/ui/menus/menu_header.dart';
import 'package:hilody/src/online/domain/source/source_list.dart';
import 'package:hilody/src/online/domain/source/source_prefs.dart';
import 'package:hilody/src/online/state/source/online_sources_provider.dart';
import 'package:hilody/src/online/ui/sheet/online_sources_sheet.dart';
import 'package:hilody/src/online/ui/sheet/source_hold.dart';
import 'package:hilody/src/online/ui/sheet/source_row.dart';
import 'package:hilody/src/platform/state/web_view_provider.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/icon_button_finders.dart';
import 'online_source_root_support.dart';
import 'online_ui_support.dart';
import 'sources_sheet_support.dart';

const _web = 'https://www.audius.co/trending';
const _audius = TestSource('id-audius', 'Audius', webPage: _web);
const _youtube = TestSource(
  'id-youtube',
  'YouTube',
  webPage: 'https://www.youtube.com',
);
const _radio = TestSource('id-radio', 'Radio Browser');

/// Records the web pages asked for, and whether the page under the sheet was on
/// top again by then.
class _Web {
  final opened = <(String, String)>[];
  var openerOnTop = false;

  List<Override> overrides({bool supported = true}) => [
    webViewSupportedProvider.overrideWithValue(supported),
    onlineWebPageProvider.overrideWithValue((
      context, {
      required installId,
      required url,
    }) {
      openerOnTop = ModalRoute.of(context)?.isCurrent ?? false;
      opened.add((installId, '$url'));
    }),
  ];
}

Future<SheetEnv> _sheet(
  WidgetTester tester,
  _Web web, {
  List<TestSource> sources = const [_audius, _youtube, _radio],
  bool unlocked = true,
  bool supported = true,
  double width = 412,
}) async {
  final env = await pumpSheet(
    tester,
    sources: sources,
    unlocked: unlocked,
    preferred: sources.first.id,
    width: width,
    overrides: web.overrides(supported: supported),
  );
  await env.open(tester);
  return env;
}

Future<void> _hold(WidgetTester tester, Finder finder) async {
  await tester.longPress(finder);
  await tester.pumpAndSettle();
}

/// Holds the left button past the long press time, then lets go.
Future<void> _mouseHold(WidgetTester tester, Finder finder) async {
  final gesture = await tester.startGesture(
    tester.getCenter(finder),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
  await gesture.up();
  await tester.pumpAndSettle();
}

Finder _row(String name) => find.widgetWithText(SourceRow, name);

Future<void> _root(
  WidgetTester tester,
  _Web web, {
  String? webPage = _web,
  bool none = false,
  bool supported = true,
  double width = 412,
}) async {
  final view = buildSourceList(
    entries: [
      if (!none)
        SourceEntry(
          installId: sourceId,
          name: 'Audius',
          webPage: webPage == null ? null : Uri.parse(webPage),
        ),
    ],
    missing: const {},
    unlocked: true,
    prefs: const OnlineSourcePrefs(),
  );
  await pumpRoot(
    tester,
    width: width,
    extraRoutes: pluginPageRoutes(),
    extraOverrides: [
      onlineSourcesProvider.overrideWithValue(AsyncData(view)),
      ...web.overrides(supported: supported),
    ],
  );
}

final _icon = byIconButton('Plugin: Audius');

List<String?> _actions(WidgetTester tester) => [
  for (final a
      in tester.widget<KIconButton>(_icon).customSemanticsActions!.keys)
    a.label,
];

void main() {
  group('header icon', () {
    testWidgets('a hold opens the web page of the source', (tester) async {
      final web = _Web();
      await _root(tester, web);
      expect(_actions(tester), ['Mở trang web của Audius']);
      await _hold(tester, _icon);
      expect(web.opened, [(sourceId, _web)]);
      expect(find.byType(SourceRow), findsNothing);
    });

    testWidgets('a held mouse button is still a press', (tester) async {
      final web = _Web();
      await _root(tester, web);
      await _mouseHold(tester, _icon);
      expect(web.opened, isEmpty);
      expect(find.byType(SourceRow), findsOneWidget);
    });

    testWidgets('the Menu key does what a hold does', (tester) async {
      final web = _Web();
      await _root(tester, web);
      tester.widget<KIconButton>(_icon).focusNode!.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
      await tester.pumpAndSettle();
      expect(web.opened, [(sourceId, _web)]);
    });

    for (final (name, webPage, supported) in [
      ('no web page', null, true),
      ('no web view', _web, false),
    ]) {
      testWidgets('with $name a hold opens the plugin page', (tester) async {
        final web = _Web();
        await _root(tester, web, webPage: webPage, supported: supported);
        expect(_actions(tester), ['Cài đặt Audius']);
        await _hold(tester, _icon);
        expect(web.opened, isEmpty);
        expect(find.text('plugin page $sourceId'), findsOneWidget);
      });
    }

    testWidgets('with no source a hold does nothing', (tester) async {
      await _root(tester, _Web(), none: true);
      final button = tester.widget<KIconButton>(
        byIconButton('Plugin: chưa có nguồn'),
      );
      expect(button.onLongPress, isNull);
      expect(button.customSemanticsActions, isNull);
    });

    testWidgets('desktop has no hold on the icon', (tester) async {
      await _root(tester, _Web(), width: 1400, supported: false);
      expect(tester.widget<KIconButton>(_icon).onLongPress, isNull);
    });
  });

  group('the settings button', () {
    const sources = [
      _audius,
      _youtube,
      TestSource('id-config', 'Zing', missingField: 'Cookie'),
      TestSource('id-broken', 'Broken', broken: true),
    ];
    const names = ['Audius', 'YouTube', 'Zing', 'Broken'];

    testWidgets('phone: in use and failing rows only', (tester) async {
      await _sheet(tester, _Web(), sources: sources);
      expect(
        [for (final n in names) byIconButton('Cài đặt $n').evaluate().length],
        [1, 0, 1, 1],
      );
    });

    testWidgets('phone: a locked row keeps it', (tester) async {
      await _sheet(
        tester,
        _Web(),
        sources: const [_audius, _youtube, TestSource('id-third', 'Jamendo')],
        unlocked: false,
      );
      expect(byIconButton('Cài đặt YouTube'), findsNothing);
      expect(byIconButton('Cài đặt Jamendo'), findsOneWidget);
    });

    testWidgets('desktop: every row keeps it', (tester) async {
      await _sheet(tester, _Web(), sources: sources, width: 1400);
      for (final n in names) {
        expect(byIconButton('Cài đặt $n'), findsOneWidget);
      }
    });
  });

  group('row menu', () {
    testWidgets('a hold lists web page, settings and pin, and is not a tap', (
      tester,
    ) async {
      final haptics = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            haptics.add(call.arguments);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final env = await _sheet(tester, _Web());
      await _hold(tester, _row('YouTube'));
      expect(haptics, contains('HapticFeedbackType.selectionClick'));
      expect(find.text('Mở trang web'), findsOneWidget);
      // The row and the head of its menu name the site too.
      expect(
        find.descendant(
          of: find
              .ancestor(
                of: find.text('Mở trang web'),
                matching: find.byType(InkWell),
              )
              .first,
          matching: find.text('youtube.com'),
        ),
        findsOneWidget,
      );
      expect(find.text('Cài đặt'), findsOneWidget);
      expect(find.text('Ghim'), findsOneWidget);
      expect(env.current, _audius.id);
      expect(env.results, isEmpty);
    });

    testWidgets('a tap still picks the source', (tester) async {
      final env = await _sheet(tester, _Web());
      await tester.tap(_row('YouTube'));
      await tester.pumpAndSettle();
      expect(env.current, _youtube.id);
    });

    testWidgets('a held mouse button picks the row, without a menu', (
      tester,
    ) async {
      final env = await _sheet(tester, _Web());
      await _mouseHold(tester, _row('YouTube'));
      expect(find.byType(MenuHeaderView), findsNothing);
      expect(env.current, _youtube.id);
    });

    testWidgets('no web page: no web item', (tester) async {
      await _sheet(tester, _Web());
      await _hold(tester, _row('Radio Browser'));
      expect(find.text('Cài đặt'), findsOneWidget);
      expect(find.text('Mở trang web'), findsNothing);
    });

    testWidgets('Free: no pin', (tester) async {
      await _sheet(tester, _Web(), unlocked: false);
      await _hold(tester, _row('YouTube'));
      expect(find.text('Cài đặt'), findsOneWidget);
      expect(find.text('Ghim'), findsNothing);
    });

    testWidgets('pin keeps the sheet open and moves the row up', (
      tester,
    ) async {
      final env = await _sheet(tester, _Web());
      await _hold(tester, _row('Radio Browser'));
      await tester.tap(find.text('Ghim'));
      await tester.pumpAndSettle();
      expect(env.results, isEmpty);
      expect(rowOrder(tester, ['YouTube', 'Radio Browser']), [
        'Radio Browser',
        'YouTube',
      ]);
      await _hold(tester, _row('Radio Browser'));
      expect(find.text('Bỏ ghim'), findsOneWidget);
    });

    testWidgets('web page: the sheet closes first', (tester) async {
      final web = _Web();
      final env = await _sheet(tester, web);
      await _hold(tester, _row('YouTube'));
      await tester.tap(find.text('Mở trang web'));
      await tester.pumpAndSettle();
      expect(web.opened, [(_youtube.id, 'https://www.youtube.com')]);
      expect(web.openerOnTop, isTrue);
      expect(env.results, [SourcesSheetResult.navigated]);
      expect(find.byType(SourceRow), findsNothing);
    });

    testWidgets('settings: closes the sheet and opens the plugin page', (
      tester,
    ) async {
      final env = await _sheet(tester, _Web());
      await _hold(tester, _row('YouTube'));
      await tester.tap(find.text('Cài đặt'));
      await tester.pumpAndSettle();
      expect(env.results, [SourcesSheetResult.navigated]);
      expect(env.location, '/settings/plugins/p/${_youtube.id}');
    });

    for (final gesture in ['right click', 'Shift+F10']) {
      testWidgets('desktop $gesture: the menu has no web page', (tester) async {
        await _sheet(tester, _Web(), supported: false, width: 1400);
        if (gesture == 'right click') {
          await tester.tap(_row('YouTube'), buttons: kSecondaryMouseButton);
        } else {
          Focus.of(tester.element(find.text('YouTube'))).requestFocus();
          await tester.pump();
          await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.f10);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        }
        await tester.pumpAndSettle();
        expect(find.text('Cài đặt'), findsOneWidget);
        expect(find.text('Mở trang web'), findsNothing);
      });
    }

    testWidgets('a screen reader action opens it', (tester) async {
      final handle = tester.ensureSemantics();
      await _sheet(tester, _Web());
      final node = tester.getSemantics(find.text('YouTube'));
      final ids = node.getSemanticsData().customSemanticsActionIds!;
      expect(
        [for (final id in ids) CustomSemanticsAction.getAction(id)!.label],
        ['Tùy chọn khác'],
      );
      tester.binding.renderViews.single.owner!.semanticsOwner!.performAction(
        node.id,
        SemanticsAction.customAction,
        ids.single,
      );
      await tester.pumpAndSettle();
      expect(find.text('Cài đặt'), findsOneWidget);
      handle.dispose();
    });
  });

  group('cloud rows', () {
    final subsonic = find.byKey(const ValueKey('cloud-kind-subsonic'));

    Future<SheetEnv> cloud(
      WidgetTester tester, {
      required bool unlocked,
    }) async {
      final env = await _sheet(tester, _Web(), unlocked: unlocked);
      await tester.tap(find.widgetWithText(KChip, 'Đám mây'));
      await tester.pumpAndSettle();
      return env;
    }

    testWidgets('Pro: the menu only pins', (tester) async {
      final env = await cloud(tester, unlocked: true);
      await _hold(tester, subsonic);
      expect(find.byType(MenuHeaderView), findsOneWidget);
      expect(find.text('Cài đặt'), findsNothing);
      await tester.tap(find.text('Ghim'));
      await tester.pumpAndSettle();
      expect((prefsOf(env)! as Map)['pins'], ['cloud:subsonic']);
      expect(env.results, isEmpty);
    });

    testWidgets('Free: a held mouse button picks the row', (tester) async {
      final env = await cloud(tester, unlocked: false);
      await _mouseHold(tester, subsonic);
      expect(env.results, hasLength(1));
    });

    testWidgets('Free and coming soon: a hold does nothing', (tester) async {
      final env = await cloud(tester, unlocked: false);
      for (final row in [subsonic, find.text('Google Drive')]) {
        await _hold(tester, row);
        expect(find.byType(MenuHeaderView), findsNothing);
        expect(env.results, isEmpty);
      }
    });
  });
}
