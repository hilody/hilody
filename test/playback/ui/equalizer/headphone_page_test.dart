import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/autoeq_source.dart';
import 'package:hilody/src/playback/domain/equalizer.dart';
import 'package:hilody/src/playback/state/headphone_providers.dart';
import 'package:hilody/src/playback/ui/equalizer/equalizer_page.dart';
import 'package:hilody/src/playback/ui/equalizer/headphone_page.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/async_settle.dart';
import '../../support/fake_autoeq.dart';
import 'equalizer_test_host.dart';

const _entry = 'Headphone correction';
const _desc =
    'Pick your headphones, the app sets the 10 bands to even them out';
const _offline = 'A connection is needed to load the headphone list.';
const _hd600 = 'Sennheiser HD 600';
const _earpods = 'Apple EarPods';

Finder _row(String name) => find.ancestor(
  of: find.descendant(
    of: find.byType(HeadphoneList),
    matching: find.text(name),
  ),
  matching: find.byType(SelectionRow),
);

Future<EqualizerHost> _open(
  WidgetTester tester,
  FakeAutoEqFetcher fetcher, {
  List<EqualizerUserPreset> presets = const [],
  Size size = phone,
  double textScale = 1,
}) => openEqualizer(
  tester,
  presets: presets,
  size: size,
  textScale: textScale,
  overrides: [autoEqSourceProvider.overrideWithValue(AutoEqSource(fetcher))],
);

/// Opens the headphone page and waits for the list or its failure (the list is
/// read on another isolate).
Future<void> _openList(WidgetTester tester) async {
  await tapShown(tester, find.text(_entry));
  await _listed(tester);
}

final _anyRow = find.descendant(
  of: find.byType(HeadphoneList),
  matching: find.byType(SelectionRow),
);

Future<void> _listed(WidgetTester tester) async {
  // Not what is on screen: at large text the list may be out of view.
  final container = ProviderScope.containerOf(
    tester.element(find.byType(HeadphoneList)),
  );
  await pumpUntil(
    tester,
    () => !container.read(headphoneListProvider).isLoading,
    what: 'headphone list',
  );
  await settle(tester);
}

Future<void> _pick(WidgetTester tester, String name) async {
  await tester.tap(_row(name));
  await settle(tester);
}

Future<void> _back(WidgetTester tester) async {
  await tester.tap(
    find.byWidgetPredicate((w) => w is KIconButton && w.tooltip == 'Back').last,
  );
  await settle(tester);
}

bool _inRow(WidgetTester tester, String text) => find
    .descendant(of: find.byType(EqualizerPage), matching: find.text(text))
    .evaluate()
    .isNotEmpty;

void main() {
  testWidgets('a pick saves the preset first, applies it and goes back', (
    tester,
  ) async {
    final mine = EqualizerUserPreset(
      id: 'me',
      name: 'Mine',
      gains: const [1, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    );
    final host = await _open(tester, FakeAutoEqFetcher(), presets: [mine]);
    await tester.ensureVisible(find.text(_entry));
    expect(_inRow(tester, _desc), isTrue);
    await _openList(tester);
    await _pick(tester, _hd600);

    expect(find.byType(HeadphoneList), findsNothing);
    final id = '${equalizerHeadphoneIdPrefix}oratory1990/over-ear/$_hd600';
    expect(host.saved.preset, id);
    expect(host.saved.gains, hd600Levels);
    expect(host.heard.gains, hd600Levels);
    expect([for (final p in host.presets) p.id], [id, 'me']);
    await tester.ensureVisible(find.text(_entry));
    // The row's second line, and the preset card.
    expect(_inRow(tester, _desc), isFalse);

    await _openList(tester);
    expect(tester.widget<SelectionRow>(_row(_hd600)).selected, isTrue);
    expect(tester.widget<SelectionRow>(_row(_earpods)).selected, isFalse);
    await _pick(tester, _earpods);
    expect([for (final p in host.presets) p.name], [_earpods, 'Mine']);
  });

  for (final (name, size) in [('phone', phone), ('desktop', desktopSize)]) {
    testWidgets('$name: the entry row is in line with the row below it', (
      tester,
    ) async {
      await _open(tester, FakeAutoEqFetcher(), size: size);
      await tester.ensureVisible(find.text(_entry));
      await tester.pump();
      expect(
        tester.getTopLeft(find.byIcon(KIcons.outputDevice)).dx,
        tester.getTopLeft(find.byIcon(KIcons.headroom)).dx,
      );
      final title = tester.getRect(find.text(_entry));
      final desc = tester.getRect(find.text(_desc));
      expect(desc.left, title.left);
      expect(desc.top, greaterThanOrEqualTo(title.bottom));
      expect(find.byIcon(KIcons.chevronRight), findsOneWidget);
    });
  }

  for (final (name, size) in [('phone', phone), ('desktop', desktopSize)]) {
    testWidgets('$name: rows share the search field edge and tint inside it', (
      tester,
    ) async {
      await _open(tester, FakeAutoEqFetcher(), size: size);
      await _openList(tester);
      final edges = KRowEdgesScope.maybeOf(tester.element(_row(_hd600)));
      expect(edges, size == phone ? KRowEdges.card : KRowEdges.inset);
      expect(
        tester
            .getTopLeft(
              find.descendant(
                of: _row(_hd600),
                matching: find.byIcon(KIcons.outputDevice),
              ),
            )
            .dx,
        tester.getTopLeft(find.byType(KFilterField)).dx,
      );
    });
  }

  testWidgets('two entries that look alike say what measured them', (
    tester,
  ) async {
    await _open(
      tester,
      FakeAutoEqFetcher(
        index:
            '- [Zero](./c/711%20in-ear/Zero) by c on 711\n'
            '- [Zero](./c/4620%20in-ear/Zero) by c on 4620\n',
      ),
    );
    await _openList(tester);
    expect(find.text('In-ear · c · 711'), findsOneWidget);
    expect(find.text('In-ear · c · 4620'), findsOneWidget);
  });

  testWidgets('undoing a delete leaves one headphone preset', (tester) async {
    final host = await _open(tester, FakeAutoEqFetcher());
    await _openList(tester);
    await _pick(tester, _hd600);
    await tapShown(tester, find.byType(KMoreButton));
    await tester.tap(find.text('Delete preset'));
    await settle(tester);
    // Kept now: the bar closes by itself while the list is used.
    final undo = tester
        .widget<SnackBarAction>(find.byType(SnackBarAction))
        .onPressed;
    await _openList(tester);
    await _pick(tester, _earpods);
    undo();
    await settle(tester);
    expect([for (final p in host.presets) p.name], [_hd600]);
    expect(host.saved.preset, host.presets.single.id);
  });

  testWidgets('a screen reader is told of loading and failure', (tester) async {
    final semantics = tester.ensureSemantics();
    final answer = Completer<String?>();
    final fetcher = FakeAutoEqFetcher()..numbers[_hd600] = answer;
    await _open(tester, fetcher);
    await _openList(tester);
    bool live() => tester
        .getSemantics(
          find.descendant(of: _row(_hd600), matching: find.text(_hd600)),
        )
        .getSemanticsData()
        .flagsCollection
        .isLiveRegion;
    expect(live(), isFalse);
    await _pick(tester, _hd600);
    expect(live(), isTrue);
    answer.complete(null);
    await settle(tester);
    expect(find.textContaining('Could not load the numbers'), findsOneWidget);
    expect(live(), isTrue);
    semantics.dispose();
  });

  testWidgets('an older pick that fails leaves the newer one loading', (
    tester,
  ) async {
    final first = Completer<String?>(), second = Completer<String?>();
    final fetcher = FakeAutoEqFetcher()
      ..numbers[_earpods] = first
      ..numbers[_hd600] = second;
    await _open(tester, fetcher);
    await _openList(tester);
    await _pick(tester, _earpods);
    await _pick(tester, _hd600);
    first.complete(null);
    await settle(tester);
    expect(find.textContaining('Loading numbers'), findsOneWidget);
    expect(find.textContaining('Could not load'), findsNothing);
  });

  testWidgets('picking another headphone clears the failure', (tester) async {
    final fetcher = FakeAutoEqFetcher()
      ..numbers[_earpods] = 'nonsense'
      ..numbers[_hd600] = Completer<String?>();
    await _open(tester, fetcher);
    await _openList(tester);
    await _pick(tester, _earpods);
    expect(find.textContaining('Could not load'), findsOneWidget);
    await _pick(tester, _hd600);
    expect(find.textContaining('Could not load'), findsNothing);
  });

  testWidgets('numbers that arrive under another route close nothing', (
    tester,
  ) async {
    final answer = Completer<String?>();
    final fetcher = FakeAutoEqFetcher()..numbers[_hd600] = answer;
    final host = await _open(tester, fetcher);
    await _openList(tester);
    await _pick(tester, _hd600);
    unawaited(
      showDialog<void>(
        context: tester.element(find.byType(HeadphoneList)),
        builder: (_) => const Text('on top'),
      ),
    );
    await settle(tester);
    answer.complete(hd600Eq);
    await settle(tester);
    expect(find.text('on top'), findsOneWidget);
    expect(host.saved.gains, hd600Levels);
  });

  testWidgets('opening the page drops a band that is still held', (
    tester,
  ) async {
    final host = await _open(
      tester,
      FakeAutoEqFetcher(),
      size: const Size(400, 1800),
    );
    final band = await dragUp(tester, dotOf(tester, 5), 40);
    await tester.tap(find.text(_entry));
    await settle(tester);
    await _listed(tester);
    expect(host.heard.gains, EqualizerState().gains);
    await _pick(tester, _hd600);
    await band.up();
    await settle(tester);
    expect(host.saved.gains, hd600Levels);
  });

  testWidgets('typing while the numbers load drops the pick', (tester) async {
    final answer = Completer<String?>();
    final fetcher = FakeAutoEqFetcher()..numbers[_hd600] = answer;
    final host = await _open(tester, fetcher);
    await _openList(tester);
    await _pick(tester, _hd600);
    await tester.enterText(find.byType(TextField), 'apple');
    await tester.pump();
    answer.complete(hd600Eq);
    await settle(tester);
    expect(find.byType(HeadphoneList), findsOneWidget);
    expect(find.textContaining('Loading numbers'), findsNothing);
    expect(host.presets, isEmpty);
    expect(host.writes, 0);
  });

  testWidgets('a long name that another preset has is kept', (tester) async {
    const long = 'Sennheiser HD 600 with the worn velour pads of the year 2003';
    final fetcher = FakeAutoEqFetcher(
      index:
          '- [$long](./a/over-ear/long) by a\n'
          '- [$_hd600](./oratory1990/over-ear/Sennheiser%20HD%20600) by o\n',
    );
    final mine = EqualizerUserPreset(
      id: 'me',
      name: _hd600,
      gains: const [1, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    );
    final host = await _open(tester, fetcher, presets: [mine]);
    await _openList(tester);
    await _pick(tester, _hd600);
    expect([for (final p in host.presets) p.name], [_hd600, _hd600]);
    await _openList(tester);
    await _pick(tester, long);
    expect([for (final p in host.presets) p.name], [long, _hd600]);
  });

  testWidgets('of two quick picks the last one wins', (tester) async {
    final first = Completer<String?>(), second = Completer<String?>();
    final fetcher = FakeAutoEqFetcher()
      ..numbers[_earpods] = first
      ..numbers[_hd600] = second;
    final host = await _open(tester, fetcher);
    await _openList(tester);
    await _pick(tester, _earpods);
    expect(find.textContaining('Loading numbers'), findsOneWidget);
    await _pick(tester, _hd600);
    // The older answer arrives first, while the page still waits.
    first.complete(hd600Eq.replaceFirst('Gain 6.9', 'Gain 1.0'));
    await settle(tester);
    expect(host.presets, isEmpty);
    expect(find.textContaining('Loading numbers'), findsOneWidget);
    second.complete(hd600Eq);
    await settle(tester);
    expect([for (final p in host.presets) p.name], [_hd600]);
    expect(host.saved.gains, hd600Levels);
  });

  for (final (name, size) in [('phone', phone), ('desktop', desktopSize)]) {
    testWidgets('$name: closing while the numbers load applies nothing', (
      tester,
    ) async {
      final answer = Completer<String?>();
      final fetcher = FakeAutoEqFetcher()..numbers[_hd600] = answer;
      final host = await _open(tester, fetcher, size: size);
      await _openList(tester);
      await _pick(tester, _hd600);
      if (size == phone) {
        await tester.tap(
          find
              .byWidgetPredicate((w) => w is KIconButton && w.tooltip == 'Back')
              .last,
        );
      } else {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      }
      // Answered while the page is still on its way out.
      await tester.pump();
      answer.complete(hd600Eq);
      await settle(tester);
      expect(find.byType(HeadphoneList), findsNothing);
      expect(host.presets, isEmpty);
      expect(host.saved.preset, 'flat');
      expect(host.writes, 0);
    });
  }

  testWidgets('no network: says so, and Retry loads the list', (tester) async {
    final fetcher = FakeAutoEqFetcher()..offline = true;
    await _open(tester, fetcher);
    await _openList(tester);
    expect(find.text(_offline), findsOneWidget);
    // Not asked again on its own.
    expect(fetcher.asked, hasLength(1));
    fetcher.offline = false;
    await tester.tap(find.text('Try again'));
    await _listed(tester);
    expect(_row(_hd600), findsOneWidget);
    expect(find.text(_offline), findsNothing);
  });

  testWidgets('the list is kept; a failed one is asked for on the next visit', (
    tester,
  ) async {
    final fetcher = FakeAutoEqFetcher()..offline = true;
    await _open(tester, fetcher);
    await _openList(tester);
    await _back(tester);
    fetcher.offline = false;
    await _openList(tester);
    expect(_row(_hd600), findsOneWidget);
    await _back(tester);
    await _openList(tester);
    expect(fetcher.asked, hasLength(2));
  });

  testWidgets('bad numbers: nothing applied, the row says so and retries', (
    tester,
  ) async {
    final fetcher = FakeAutoEqFetcher()..numbers[_hd600] = 'nonsense';
    final host = await _open(tester, fetcher);
    await _openList(tester);
    await _pick(tester, _hd600);
    expect(find.textContaining('Could not load the numbers'), findsOneWidget);
    expect(host.presets, isEmpty);
    expect(host.writes, 0);
    fetcher.numbers.remove(_hd600);
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(host.saved.gains, hd600Levels);
  });

  testWidgets('typing filters the list; no match says what was typed', (
    tester,
  ) async {
    await _open(tester, FakeAutoEqFetcher());
    await _openList(tester);
    await tester.enterText(find.byType(TextField), '600 senn');
    await tester.pump();
    expect(_row(_hd600), findsOneWidget);
    expect(_row(_earpods), findsNothing);
    await tester.enterText(find.byType(TextField), 'R60i');
    await tester.pump();
    expect(_anyRow, findsNothing);
    expect(
      find.text('Nothing called “R60i”. Try a shorter name, or pick a preset.'),
      findsOneWidget,
    );
  });

  testWidgets('desktop: the field has focus, ↓ ↑ walk the rows, Enter picks', (
    tester,
  ) async {
    final host = await _open(tester, FakeAutoEqFetcher(), size: desktopSize);
    await _openList(tester);
    bool focusIn(Finder finder) {
      final context = FocusManager.instance.primaryFocus!.context!;
      return finder.evaluate().any((target) {
        var found = context == target;
        context.visitAncestorElements((e) {
          if (e == target) found = true;
          return !found;
        });
        return found;
      });
    }

    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await settle(tester);
    }

    expect(focusIn(find.byType(KFilterField)), isTrue);
    await press(LogicalKeyboardKey.arrowDown);
    expect(focusIn(_row('1Custom SA02')), isTrue);
    await press(LogicalKeyboardKey.arrowDown);
    expect(focusIn(_row('1MORE Aero (ANC On)')), isTrue);
    await press(LogicalKeyboardKey.arrowUp);
    expect(focusIn(_row('1Custom SA02')), isTrue);
    await press(LogicalKeyboardKey.arrowUp);
    expect(focusIn(find.byType(KFilterField)), isTrue);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.enter);
    expect([for (final p in host.presets) p.name], ['1Custom SA02']);
  });

  testWidgets('a screen reader finds the entry row and each headphone as a '
      'button of its own', (tester) async {
    final semantics = tester.ensureSemantics();
    await _open(tester, FakeAutoEqFetcher());
    await tester.ensureVisible(find.text(_entry));
    await tester.pump();
    final entry = tester.getSemantics(
      find
          .ancestor(
            of: find.text(_entry),
            matching: find.byType(MergeSemantics),
          )
          .first,
    );
    expect(entry.getSemanticsData().label, '$_entry\n$_desc');
    expect(entry.getSemanticsData().flagsCollection.isButton, isTrue);
    await _openList(tester);
    final row = tester.getSemantics(find.text(_hd600));
    expect(row.label, '$_hd600\nOver-ear · oratory1990');
    expect(row.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    final other = tester.getSemantics(find.text(_earpods));
    expect(other.label, '$_earpods\nEarbud · Super Review');
    semantics.dispose();
  });

  testWidgets('200 % text on a small phone does not overflow', (tester) async {
    const long = 'Sennheiser HD 600 with the worn velour pads of the year 2003';
    final fetcher = FakeAutoEqFetcher(
      index: '$headphoneIndex- [$long](./a/over-ear/long) by a\n',
    )..numbers['long'] = 'nonsense';
    await _open(tester, fetcher, size: const Size(320, 568), textScale: 2);
    await _openList(tester);
    await tester.scrollUntilVisible(
      _row(long),
      200,
      scrollable: find
          .descendant(
            of: find.byType(HeadphoneList),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    // With its failure line and Retry.
    await tester.ensureVisible(_row(long));
    await tester.pump();
    await tester.tapAt(tester.getTopLeft(_row(long)) + const Offset(40, 40));
    await settle(tester);
    await tester.ensureVisible(find.text('Try again'));
    expect(find.text('Try again'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
