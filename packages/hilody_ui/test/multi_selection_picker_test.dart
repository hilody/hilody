import 'dart:async';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/k_sheet_grip.dart';
import 'package:material_ui/material_ui.dart';

import 'support/finders.dart';
import 'support/host.dart';
import 'support/scaled_host.dart';

SelectionOption<String> _opt(
  String value,
  String filterText, {
  bool icon = true,
  bool enabled = true,
  String? hint,
}) => SelectionOption<String>(
  value: value,
  title: Text(value),
  leading: icon ? const Icon(KIcons.folders) : null,
  filterText: filterText,
  enabled: enabled,
  hint: hint,
);

final _options = [
  _opt('Rock', 'Rock'),
  _opt('Jazz', 'Jazz'),
  _opt('Chill', 'Chill'),
];
final _favorites = _opt('Favorites', 'Yêu thích');

/// A filter whose matcher is a plain case-insensitive substring test; every
/// query it is given lands in [queries].
MultiSelectionFilter _filter([List<String>? queries]) => MultiSelectionFilter(
  hint: 'Filter',
  noMatch: 'No match',
  matcher: (query) {
    queries?.add(query);
    return (text) => text.toLowerCase().contains(query.toLowerCase());
  },
);

/// Opens the picker; `result` is the future the picker returned.
class _Run {
  Future<Set<String>?>? result;
}

Widget _opener(
  _Run run, {
  List<SelectionOption<String>>? options,
  List<SelectionOption<String>> pinned = const [],
  Set<String> initial = const {},
  MultiSelectionAction<String>? headerAction,
  MultiSelectionFilter? filter,
  Future<bool> Function(Set<String>)? confirm,
  Duration? confirmTimeout = const Duration(seconds: 10),
  bool Function(Set<String>)? canConfirm,
  String? selectAllLabel,
  Widget title = const Text('Add to playlist'),
  String? note,
  String? confirmText,
  Future<bool> Function(BuildContext)? askDiscard,
}) => Builder(
  builder: (context) => TextButton(
    onPressed: () => run.result = showMultiSelectionPicker<String>(
      context,
      title: title,
      subtitle: const Text('3 songs'),
      options: options ?? _options,
      pinned: pinned,
      initial: initial,
      headerAction: headerAction,
      filter: filter,
      selectAllLabel: selectAllLabel,
      selectedCountLabel: selectAllLabel == null ? null : (n, t) => '$n / $t',
      footerNote: (context, s) =>
          Text(note != null && s.isNotEmpty ? note : '${s.length} chosen'),
      cancelLabel: 'Cancel',
      confirmLabel: (s) => confirmText ?? 'Add ${s.length}',
      confirm: confirm,
      confirmTimeout: confirmTimeout,
      canConfirm: canConfirm,
      askDiscard: askDiscard,
    ),
    child: const Text('open'),
  ),
);

const _phone = Size(360, 800);
const _desktop = Size(1300, 900);

Future<_Run> _show(
  WidgetTester tester, {
  Size size = _phone,
  List<SelectionOption<String>>? options,
  List<SelectionOption<String>> pinned = const [],
  Set<String> initial = const {},
  MultiSelectionAction<String>? headerAction,
  MultiSelectionFilter? filter,
  Future<bool> Function(Set<String>)? confirm,
  Duration? confirmTimeout = const Duration(seconds: 10),
  bool Function(Set<String>)? canConfirm,
  String? selectAllLabel,
  Widget title = const Text('Add to playlist'),
  double textScale = 1,
  String? note,
  String? confirmText,
  Future<bool> Function(BuildContext)? askDiscard,
}) async {
  useWindow(tester, size);
  final run = _Run();
  await tester.pumpWidget(
    scaledHost(
      _opener(
        run,
        options: options,
        pinned: pinned,
        initial: initial,
        headerAction: headerAction,
        filter: filter,
        confirm: confirm,
        confirmTimeout: confirmTimeout,
        canConfirm: canConfirm,
        selectAllLabel: selectAllLabel,
        title: title,
        note: note,
        confirmText: confirmText,
        askDiscard: askDiscard,
      ),
      textScale: textScale,
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return run;
}

Finder _row(String text) => find.widgetWithText(SelectionRow, text);

bool _checked(WidgetTester tester, String text) =>
    tester
        .widget<KCheckMark>(
          find.descendant(of: _row(text), matching: find.byType(KCheckMark)),
        )
        .state ==
    KCheckState.on;

Finder get _confirmButton =>
    find.byWidgetPredicate((w) => w.runtimeType == FilledButton);

Finder get _button => find.ancestor(
  of: find.text('New playlist'),
  matching: find.bySubtype<ButtonStyleButton>(),
);

bool _confirmEnabled(WidgetTester tester) =>
    tester.widget<FilledButton>(_confirmButton).onPressed != null;

double _y(WidgetTester tester, Finder f) => tester.getTopLeft(f).dy;

/// While confirm runs the button keeps its label but is reported disabled.
void _expectBusy(WidgetTester tester) => expect(
  tester.getSemantics(find.byType(FilledButton)),
  isSemantics(
    label: 'Add 1',
    isButton: true,
    hasEnabledState: true,
    isEnabled: false,
  ),
);

void _expectIdle(WidgetTester tester) => expect(
  tester.getSemantics(find.byType(FilledButton)),
  isSemantics(
    label: 'Add 1',
    isButton: true,
    hasEnabledState: true,
    isEnabled: true,
    hasTapAction: true,
  ),
);

MultiSelectionAction<String> _action(List<String> created) =>
    MultiSelectionAction<String>(
      title: const Text('New playlist'),
      onPressed: (context) async {
        final name = 'New${created.length}';
        created.add(name);
        return _opt(name, name);
      },
    );

void main() {
  group('ticks and result', () {
    testWidgets('initial values are ticked, others are not', (tester) async {
      await _show(tester, initial: {'Jazz'});
      expect(_checked(tester, 'Jazz'), isTrue);
      expect(_checked(tester, 'Rock'), isFalse);
    });

    testWidgets('tapping toggles; confirm returns the set', (tester) async {
      final run = await _show(tester);
      await tester.tap(_row('Rock'));
      await tester.tap(_row('Chill'));
      await tester.pumpAndSettle();
      expect(_checked(tester, 'Rock'), isTrue);
      await tester.tap(_row('Rock'));
      await tester.pumpAndSettle();
      expect(_checked(tester, 'Rock'), isFalse);
      expect(find.text('Add 1'), findsOneWidget);
      expect(find.text('1 chosen'), findsOneWidget);
      await tester.tap(find.text('Add 1'));
      await tester.pumpAndSettle();
      expect(await run.result, {'Chill'});
      expect(find.text('Add to playlist'), findsNothing);
    });

    testWidgets('rows have checkbox semantics', (tester) async {
      final handle = tester.ensureSemantics();
      await _show(
        tester,
        initial: {'Jazz'},
        options: [
          _opt('Rock', 'Rock', hint: 'Hint text'),
          _opt('Jazz', 'Jazz'),
        ],
      );
      expect(
        tester.getSemantics(_row('Jazz')),
        isSemantics(
          label: 'Jazz',
          hasCheckedState: true,
          isChecked: true,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
          isFocusable: true,
        ),
      );
      expect(tester.getSemantics(_row('Rock')).hint, 'Hint text');
      handle.dispose();
    });

    testWidgets('confirm is off at 0, cancel returns null', (tester) async {
      final run = await _show(tester);
      expect(_confirmEnabled(tester), isFalse);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await run.result, isNull);
    });

    testWidgets('canConfirm false disables confirm', (tester) async {
      await _show(tester, canConfirm: (s) => !s.contains('Jazz'));
      await tester.tap(_row('Rock'));
      await tester.pump();
      expect(_confirmEnabled(tester), isTrue);
      await tester.tap(_row('Jazz'));
      await tester.pump();
      expect(_confirmEnabled(tester), isFalse);
    });

    testWidgets('a disabled option is never counted or returned', (
      tester,
    ) async {
      final run = await _show(
        tester,
        initial: {'Jazz'},
        options: [_opt('Rock', 'Rock'), _opt('Jazz', 'Jazz', enabled: false)],
      );
      expect(_confirmEnabled(tester), isFalse);
      await tester.tap(_row('Rock'));
      await tester.pump();
      await tester.tap(find.text('Add 1'));
      await tester.pumpAndSettle();
      expect(await run.result, {'Rock'});
    });
  });

  group('row order', () {
    testWidgets(
      'button in the header, then pinned, divider, added row, options',
      (tester) async {
        final created = <String>[];
        await _show(
          tester,
          pinned: [_favorites],
          headerAction: _action(created),
        );
        await tester.tap(find.text('New playlist'));
        await tester.pumpAndSettle();
        final ys = [
          _y(tester, find.text('New playlist')),
          _y(tester, _row('Favorites')),
          _y(tester, find.byType(Divider)),
          _y(tester, _row('New0')),
          _y(tester, _row('Rock')),
        ];
        expect(ys, orderedEquals([...ys]..sort()));
        expect(ys.toSet().length, ys.length);
        expect(_checked(tester, 'New0'), isTrue, reason: 'inserted, selected');
      },
    );

    testWidgets('a second added row goes above the first', (tester) async {
      final created = <String>[];
      await _show(tester, headerAction: _action(created));
      await tester.tap(find.text('New playlist'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New playlist'));
      await tester.pumpAndSettle();
      expect(_y(tester, _row('New1')), lessThan(_y(tester, _row('New0'))));
      expect(_y(tester, _row('New0')), lessThan(_y(tester, _row('Rock'))));
    });

    testWidgets('an action that returns null adds nothing', (tester) async {
      await _show(
        tester,
        headerAction: MultiSelectionAction<String>(
          title: const Text('New playlist'),
          onPressed: (_) async => null,
        ),
      );
      await tester.tap(find.text('New playlist'));
      await tester.pumpAndSettle();
      expect(find.byType(SelectionRow), findsNWidgets(3));
    });

    testWidgets('the header action is a button', (tester) async {
      final handle = tester.ensureSemantics();
      await _show(tester, headerAction: _action([]));
      expect(
        tester.getSemantics(find.text('New playlist')),
        isSemantics(
          label: 'New playlist',
          isButton: true,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
          isFocusable: true,
        ),
      );
      handle.dispose();
    });

    testWidgets('no divider without a pinned row', (tester) async {
      await _show(tester, headerAction: _action([]));
      expect(find.byType(Divider), findsNothing);
    });

    testWidgets('the divider is not in the semantics tree', (tester) async {
      final handle = tester.ensureSemantics();
      await _show(tester, pinned: [_favorites]);
      expect(find.byType(Divider), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ExcludeSemantics),
          matching: find.byType(Divider),
        ),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('pinned only: no divider (nothing follows)', (tester) async {
      await _show(tester, pinned: [_favorites], options: const []);
      expect(find.byType(Divider), findsNothing);
      expect(_row('Favorites'), findsOneWidget);
    });

    testWidgets('a pinned row ticks like the others', (tester) async {
      final run = await _show(tester, pinned: [_favorites]);
      await tester.tap(_row('Favorites'));
      await tester.pumpAndSettle();
      expect(_checked(tester, 'Favorites'), isTrue);
      await tester.tap(find.text('Add 1'));
      await tester.pumpAndSettle();
      expect(await run.result, {'Favorites'});
    });
  });

  group('filter', () {
    testWidgets('no field without a filter', (tester) async {
      await _show(tester);
      expect(find.byType(KFilterField), findsNothing);
    });

    testWidgets('the field does not take focus on open', (tester) async {
      await _show(tester, filter: _filter());
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isFalse,
      );
    });

    testWidgets('hides rows but keeps their ticks', (tester) async {
      final run = await _show(tester, filter: _filter());
      await tester.tap(_row('Rock'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'jazz');
      await tester.pumpAndSettle();
      expect(_row('Rock'), findsNothing);
      expect(_row('Jazz'), findsOneWidget);
      expect(find.text('Add 1'), findsOneWidget, reason: 'hidden pick counts');
      await tester.tap(byIconButton('Close'));
      await tester.pumpAndSettle();
      expect(_row('Rock'), findsOneWidget);
      expect(_checked(tester, 'Rock'), isTrue);
      await tester.tap(find.text('Add 1'));
      await tester.pumpAndSettle();
      expect(await run.result, {'Rock'});
    });

    testWidgets('the cross clears the text and the applied filter', (
      tester,
    ) async {
      await _show(tester, filter: _filter());
      await tester.enterText(find.byType(TextField), 'jazz');
      await tester.pumpAndSettle();
      expect(find.byType(SelectionRow), findsOneWidget);
      await tester.tap(byIconButton('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(SelectionRow), findsNWidgets(3));
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
    });

    testWidgets('Esc in the filter clears it, then closes the picker', (
      tester,
    ) async {
      final run = await _show(tester, filter: _filter(), size: _desktop);
      await tester.enterText(find.byType(TextField), 'jazz');
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      expect(find.byType(SelectionRow), findsNWidgets(3));
      expect(find.text('Add to playlist'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      // Checked before the await: a picker left open would hang the test.
      expect(find.text('Add to playlist'), findsNothing);
      expect(await run.result, isNull);
    });

    testWidgets('the cross shows only while the filter has text', (
      tester,
    ) async {
      await _show(tester, filter: _filter());
      expect(byIconButton('Close'), findsNothing);
      await tester.enterText(find.byType(TextField), 'jazz');
      await tester.pumpAndSettle();
      expect(byIconButton('Close'), findsOneWidget);
    });

    testWidgets('matches filterText with the given matcher, never the title '
        'widget', (tester) async {
      final queries = <String>[];
      await _show(
        tester,
        filter: _filter(queries),
        options: [
          const SelectionOption<String>(
            value: 'a',
            title: Text('Rock'),
            filterText: 'Metal Band',
          ),
          const SelectionOption<String>(value: 'b', title: Text('Always')),
        ],
      );
      await tester.enterText(find.byType(TextField), 'rock');
      await tester.pumpAndSettle();
      expect(find.text('Rock'), findsNothing, reason: 'title is not searched');
      expect(find.text('Always'), findsOneWidget, reason: 'no filterText');
      await tester.enterText(find.byType(TextField), 'metal');
      await tester.pumpAndSettle();
      expect(find.text('Rock'), findsOneWidget);
      expect(queries.last, 'metal', reason: 'the typed text reaches the rule');
      expect(queries, contains('rock'));
    });

    testWidgets('pinned rows filter; divider goes when none is visible', (
      tester,
    ) async {
      await _show(tester, filter: _filter(), pinned: [_favorites]);
      expect(find.byType(Divider), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'thích');
      await tester.pumpAndSettle();
      expect(_row('Favorites'), findsOneWidget);
      expect(find.byType(Divider), findsNothing, reason: 'nothing follows');
      await tester.enterText(find.byType(TextField), 'jazz');
      await tester.pumpAndSettle();
      expect(_row('Favorites'), findsNothing);
      expect(find.byType(Divider), findsNothing, reason: 'no pinned row left');
    });

    testWidgets('no match leaves no rows and no error', (tester) async {
      await _show(tester, filter: _filter());
      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pumpAndSettle();
      expect(find.byType(SelectionRow), findsNothing);
      expect(find.text('No match'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('no match also shows once Favorites is hidden too', (
      tester,
    ) async {
      await _show(
        tester,
        filter: _filter(),
        pinned: [_favorites],
        headerAction: _action([]),
      );
      await tester.enterText(find.byType(TextField), 'thích');
      await tester.pumpAndSettle();
      expect(find.text('No match'), findsNothing, reason: 'Favorites shows');
      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pumpAndSettle();
      expect(find.byType(SelectionRow), findsNothing);
      expect(find.text('No match'), findsOneWidget);
    });
  });

  group('header action', () {
    final many = [for (var i = 0; i < 30; i++) _opt('Item $i', 'Item $i')];

    testWidgets('stays put while the list scrolls', (tester) async {
      await _show(tester, options: many, headerAction: _action([]));
      final before = tester.getRect(_button);
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(_row('Item 0'), findsNothing, reason: 'the list did scroll');
      expect(
        tester.getRect(_button).top -
            tester.getRect(find.byType(BottomSheet)).top,
        before.top - 320,
      );
      expect(_button.hitTestable(), findsOneWidget);
    });

    testWidgets('a created row clears the filter and scrolls to the top', (
      tester,
    ) async {
      await _show(
        tester,
        size: _desktop,
        options: many,
        filter: _filter(),
        headerAction: _action([]),
      );
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.enterText(find.byType(TextField), 'Item 2');
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -200));
      await tester.pumpAndSettle();
      await tester.tap(_button);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      expect(_row('New0').hitTestable(), findsOneWidget);
      expect(_checked(tester, 'New0'), isTrue);
    });

    testWidgets('is off while confirm runs', (tester) async {
      final gate = Completer<bool>();
      await _show(
        tester,
        confirm: (_) => gate.future,
        headerAction: _action([]),
      );
      bool enabled() =>
          tester.widget<ButtonStyleButton>(_button).onPressed != null;
      await tester.tap(_row('Rock'));
      await tester.pump();
      expect(enabled(), isTrue);
      await tester.tap(find.text('Add 1'));
      await tester.pump();
      expect(enabled(), isFalse);
      gate.complete(false);
      await tester.pumpAndSettle();
      expect(enabled(), isTrue);
    });

    testWidgets('Tab goes button, close, filter, first row', (tester) async {
      await _show(
        tester,
        size: _desktop,
        filter: _filter(),
        headerAction: _action([]),
      );
      bool focused(Finder f) {
        final context = FocusManager.instance.primaryFocus!.context!;
        final targets = f.evaluate().toSet();
        var found = targets.contains(context);
        context.visitAncestorElements((e) {
          found = found || targets.contains(e);
          return !found;
        });
        return found;
      }

      for (final target in [
        _button,
        byIconButton('Close'),
        find.byType(TextField),
        _row('Rock'),
      ]) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(focused(target), isTrue, reason: '$target');
      }
    });
  });

  group('confirm', () {
    testWidgets('false keeps it open with the same ticks', (tester) async {
      var calls = 0;
      final run = await _show(tester, confirm: (s) async => ++calls > 1);
      await tester.tap(_row('Rock'));
      await tester.pump();
      await tester.tap(find.text('Add 1'));
      await tester.pumpAndSettle();
      expect(find.text('Add to playlist'), findsOneWidget);
      expect(_checked(tester, 'Rock'), isTrue);
      expect(_confirmEnabled(tester), isTrue);
      await tester.tap(find.text('Add 1'));
      await tester.pumpAndSettle();
      expect(await run.result, {'Rock'});
    });

    testWidgets('while it runs: busy ring, buttons and pop blocked', (
      tester,
    ) async {
      final gate = Completer<bool>();
      final run = await _show(tester, confirm: (_) => gate.future);
      await tester.tap(_row('Rock'));
      await tester.pump();
      await tester.tap(find.text('Add 1'));
      await tester.pump();
      _expectBusy(tester);
      expect(
        tester.getSemantics(find.text('Cancel')),
        isSemantics(
          label: 'Cancel',
          isButton: true,
          hasEnabledState: true,
          isEnabled: false,
        ),
      );
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Add to playlist'), findsOneWidget, reason: 'Back');
      // A tap on a row does not change the ticks while it runs.
      await tester.tap(_row('Jazz'), warnIfMissed: false);
      await tester.pump();
      expect(_checked(tester, 'Jazz'), isFalse);
      gate.complete(true);
      await tester.pumpAndSettle();
      expect(await run.result, {'Rock'});
    });

    testWidgets('a tap outside does not close it while it runs (dialog)', (
      tester,
    ) async {
      final gate = Completer<bool>();
      await _show(tester, size: _desktop, confirm: (_) => gate.future);
      await tester.tap(_row('Rock'));
      await tester.pump();
      await tester.tap(find.text('Add 1'));
      await tester.pump();
      await tester.tapAt(const Offset(5, 5));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Add to playlist'), findsOneWidget);
      _expectBusy(tester);
      gate.complete(false);
      await tester.pumpAndSettle();
      expect(find.text('Add to playlist'), findsOneWidget);
      _expectIdle(tester);
    });

    testWidgets('past confirmTimeout it counts as false and unblocks', (
      tester,
    ) async {
      final gate = Completer<bool>();
      await _show(
        tester,
        confirm: (_) => gate.future,
        confirmTimeout: const Duration(seconds: 3),
      );
      await tester.tap(_row('Rock'));
      await tester.pump();
      await tester.tap(find.text('Add 1'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      _expectBusy(tester);
      await tester.pump(const Duration(seconds: 2));
      _expectIdle(tester);
      expect(_checked(tester, 'Rock'), isTrue);
      expect(_confirmEnabled(tester), isTrue);
      // The late answer is ignored: it must not close the picker.
      gate.complete(true);
      await tester.pumpAndSettle();
      expect(find.text('Add to playlist'), findsOneWidget);
    });

    testWidgets('confirmTimeout: null never times out', (tester) async {
      final gate = Completer<bool>();
      final run = await _show(
        tester,
        confirm: (_) => gate.future,
        confirmTimeout: null,
      );
      await tester.tap(_row('Rock'));
      await tester.pump();
      await tester.tap(find.text('Add 1'));
      await tester.pump();
      await tester.pump(const Duration(minutes: 5));
      _expectBusy(tester);
      gate.complete(true);
      await tester.pumpAndSettle();
      expect(await run.result, {'Rock'});
    });

    testWidgets('a throwing confirm is reported and unblocks', (tester) async {
      await _show(
        tester,
        confirm: (_) async => throw StateError('write failed'),
      );
      await tester.tap(_row('Rock'));
      await tester.pump();
      await tester.tap(find.text('Add 1'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isA<StateError>());
      _expectIdle(tester);
      expect(find.text('Add to playlist'), findsOneWidget);
    });
  });

  group('confirm guards', () {
    testWidgets('two activations before the next frame confirm once', (
      tester,
    ) async {
      var calls = 0;
      final gate = Completer<bool>();
      await _show(
        tester,
        confirm: (_) {
          calls++;
          return gate.future;
        },
      );
      await tester.tap(_row('Rock'));
      await tester.pump();
      final onPressed = tester
          .widget<FilledButton>(find.byType(FilledButton))
          .onPressed!;
      onPressed();
      onPressed();
      await tester.pump();
      expect(calls, 1);
      gate.complete(false);
      await tester.pumpAndSettle();
    });

    testWidgets('the busy button keeps its label for screen readers', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final gate = Completer<bool>();
      await _show(tester, confirm: (_) => gate.future);
      await tester.tap(_row('Rock'));
      await tester.pump();
      await tester.tap(find.text('Add 1'));
      await tester.pump();
      _expectBusy(tester);
      gate.complete(false);
      await tester.pumpAndSettle();
      _expectIdle(tester);
      handle.dispose();
    });
  });

  group('focus', () {
    testWidgets('a false answer gives focus back to the confirm button', (
      tester,
    ) async {
      final gate = Completer<bool>();
      await _show(tester, confirm: (_) => gate.future);
      await tester.tap(_row('Rock'));
      await tester.pump();
      final node = tester.widget<FilledButton>(_confirmButton).focusNode!;
      node.requestFocus();
      await tester.pump();
      expect(node.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 50));
      expect(node.hasFocus, isFalse, reason: 'disabled while it runs');
      gate.complete(false);
      await tester.pumpAndSettle();
      expect(node.hasFocus, isTrue);
    });
  });

  group('frame', () {
    final sheet = find.byType(BottomSheet);
    SelectionOption<String> playlist(String name) => SelectionOption.media(
      value: name,
      mediaTitle: name,
      filterText: name,
      cover: SizedBox.expand(key: ValueKey('cover $name')),
    );

    testWidgets('mobile: two playlists fit and creating grows the sheet', (
      tester,
    ) async {
      final run = await _show(
        tester,
        options: [playlist('Rock'), playlist('Jazz')],
        filter: _filter(),
        initial: {'Jazz'},
        headerAction: MultiSelectionAction(
          title: const Text('New playlist'),
          onPressed: (_) async => playlist('Chill'),
        ),
      );
      final before = tester.getRect(sheet).height;
      expect(before, 428);
      await tester.tap(find.text('New playlist'));
      await tester.pumpAndSettle();
      final after = tester.getRect(sheet).height;

      expect(after, greaterThan(before));
      expect(after, _phone.height * .6);
      await tester.tap(find.text('Add 2'));
      await tester.pumpAndSettle();
      expect(await run.result, {'Jazz', 'Chill'});
    });

    testWidgets('mobile: cover aligns with title, button with the edge', (
      tester,
    ) async {
      await _show(
        tester,
        options: [playlist('Rock')],
        initial: {'Rock'},
        headerAction: _action([]),
      );
      final left = tester.getRect(find.text('Add to playlist')).left;
      final cover = tester
          .getRect(find.byKey(const ValueKey('cover Rock')))
          .left;

      expect(cover, left);
      expect(tester.getRect(_button).right, _phone.width - KSpace.x6);
      // The tint and the tap area still run from edge to edge.
      final row = tester.getRect(find.byType(KMediaCard));
      expect((row.left, row.right), (0, tester.view.physicalSize.width));
    });

    testWidgets('mobile: filtering holds height and footer above keyboard', (
      tester,
    ) async {
      await _show(tester, filter: _filter(), initial: {'Jazz'});
      final before = tester.getRect(sheet);
      final bottom = tester.getRect(_confirmButton).bottom;
      await tester.enterText(find.byType(KFilterField), 'Jazz');
      await tester.pumpAndSettle();
      expect(find.byType(SelectionRow), findsOneWidget);
      expect(tester.getRect(sheet), before);
      expect(tester.getRect(_confirmButton).bottom, bottom);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(tester.getRect(_confirmButton).bottom, bottom - 300);
      expect(tester.getRect(sheet).top, before.top - 300);
      expect(find.text('Cancel').hitTestable(), findsOneWidget);
      expect(find.text('Add 1').hitTestable(), findsOneWidget);
    });

    testWidgets('mobile: both stops keep actions and last row reachable', (
      tester,
    ) async {
      await _show(
        tester,
        options: List.generate(50, (i) => playlist('Item $i')),
        filter: _filter(),
        initial: {'Item 0'},
      );
      for (final height in [480.0, 768.0]) {
        expect(tester.getRect(sheet).height, height);
        expect(find.text('Cancel').hitTestable(), findsOneWidget);
        expect(find.text('Add 1').hitTestable(), findsOneWidget);
        if (height == 480) {
          await tester.dragFrom(
            tester.getCenter(find.byType(KSheetGrip)),
            const Offset(0, -360),
          );
          await tester.pumpAndSettle();
        }
      }
      await tester.scrollUntilVisible(
        find.text('Item 49'),
        450,
        scrollable: find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Item 49').hitTestable(), findsOneWidget);
      await tester.enterText(find.byType(KFilterField), 'Item 49');
      await tester.pumpAndSettle();
      expect(tester.getRect(sheet).height, 768);
      expect(tester.getRect(_confirmButton).bottom, greaterThan(776));
    });

    testWidgets('mobile: the footer stays at the bottom with few rows', (
      tester,
    ) async {
      await _show(tester);
      final sheet = tester.getRect(find.byType(BottomSheet));
      expect(
        tester.getRect(_confirmButton).bottom,
        greaterThan(sheet.bottom - 24),
      );
    });

    testWidgets('desktop: dialog 440 wide, at most 620 tall', (tester) async {
      await _show(
        tester,
        size: _desktop,
        options: [for (var i = 0; i < 1000; i++) _opt('Item $i', 'Item $i')],
      );
      final surface = find
          .descendant(of: find.byType(Dialog), matching: find.byType(Material))
          .first;
      expect(tester.getSize(surface).width, 440);
      expect(tester.getSize(surface).height, 620);
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets('desktop: few rows make a shorter dialog', (tester) async {
      await _show(tester, size: _desktop);
      final surface = find
          .descendant(of: find.byType(Dialog), matching: find.byType(Material))
          .first;
      expect(tester.getSize(surface).height, lessThan(620));
    });

    testWidgets('1000 options scroll; the last one is reachable', (
      tester,
    ) async {
      await _show(
        tester,
        options: [for (var i = 0; i < 1000; i++) _opt('Item $i', 'Item $i')],
      );
      await tester.scrollUntilVisible(
        find.text('Item 999'),
        2000,
        scrollable: find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ),
        maxScrolls: 200,
      );
      expect(find.text('Item 999'), findsOneWidget);
    });

    testWidgets('no options: renders the header and footer', (tester) async {
      await _show(tester, options: const []);
      expect(find.text('Add to playlist'), findsOneWidget);
      expect(find.byType(SelectionRow), findsNothing);
      expect(_confirmEnabled(tester), isFalse);
    });

    testWidgets('select-all row only with selectAllLabel', (tester) async {
      await _show(tester);
      expect(find.text('Select all'), findsNothing);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    });

    testWidgets('select-all row appears with its label and chooses all', (
      tester,
    ) async {
      final run = await _show(tester, selectAllLabel: 'Select all');
      expect(find.text('Select all'), findsOneWidget);
      expect(find.text('0 / 3'), findsOneWidget);
      await tester.tap(find.text('Select all'));
      await tester.pumpAndSettle();
      expect(find.text('3 / 3'), findsOneWidget);
      await tester.tap(find.text('Add 3'));
      await tester.pumpAndSettle();
      expect(await run.result, {'Rock', 'Jazz', 'Chill'});
    });

    for (final size in [_phone, _desktop]) {
      testWidgets('long title at 200 % text does not overflow ($size)', (
        tester,
      ) async {
        await _show(
          tester,
          size: size,
          textScale: 2,
          filter: _filter(),
          pinned: [_favorites],
          headerAction: _action([]),
          title: const Text(
            'Thêm vào danh sách phát với một cái tên thật là dài dòng',
          ),
        );
        expect(tester.takeException(), isNull);
      });
    }

    for (final c in [(_phone, 1.0), (_phone, 2.0), (_desktop, 1.0)]) {
      testWidgets(
        'footer: note and both buttons on one row (${c.$1}, x${c.$2})',
        (tester) async {
          await _show(tester, size: c.$1, textScale: c.$2, initial: {'Rock'});
          expect(tester.takeException(), isNull);
          final note = tester.getRect(find.text('1 chosen'));
          final cancel = tester.getRect(
            find.widgetWithText(TextButton, 'Cancel'),
          );
          final confirm = tester.getRect(
            find.widgetWithText(FilledButton, 'Add 1'),
          );
          expect(cancel.center.dy, closeTo(confirm.center.dy, 0.5));
          expect(note.center.dy, closeTo(confirm.center.dy, 0.5));
          expect(cancel.right, lessThanOrEqualTo(confirm.left));
          expect(note.right, lessThanOrEqualTo(cancel.left));
        },
      );
    }

    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'footer: long note wraps, buttons stay on one row (x$scale)',
        (tester) async {
          const long = 'Không thể thêm vào danh sách. Hãy thử lại sau.';
          await _show(
            tester,
            // Taller window at 2x: the test font is twice as wide as the real
            // one, and the note gets 30 % of the row once the buttons are at
            // their cap, so it needs many lines.
            size: Size(360, 800.0 * scale),
            textScale: scale,
            note: long,
            confirmText: 'Thêm vào 3 playlist',
          );
          // The note is long once something is ticked (it opens short).
          await tester.tap(find.text('Rock'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final noteFinder = find.text(long);
          expect(noteFinder, findsOneWidget);
          final text = tester.widget<Text>(noteFinder);
          expect(text.maxLines, isNull);
          expect(text.overflow, isNull);
          final noteBox = tester.getRect(noteFinder);
          final style = DefaultTextStyle.of(tester.element(noteFinder)).style;
          final oneLine = (style.fontSize ?? 12) * scale;
          expect(noteBox.height, greaterThan(oneLine * 1.5));
          final cancel = tester.getRect(
            find.widgetWithText(TextButton, 'Cancel'),
          );
          final confirm = tester.getRect(
            find.widgetWithText(FilledButton, 'Thêm vào 3 playlist'),
          );
          expect(cancel.center.dy, closeTo(confirm.center.dy, 0.5));
          expect(cancel.right, lessThanOrEqualTo(confirm.left));
          expect(noteBox.right, lessThanOrEqualTo(cancel.left));
        },
      );
    }

    testWidgets('footer: confirm label stays on one line at 360 dp x1', (
      tester,
    ) async {
      await _show(
        tester,
        // The test font (Ahem) is about twice as wide as the real one, so
        // 0.5 gives the real label width at 1x.
        textScale: 0.5,
        note: '3 đã chọn',
        confirmText: 'Thêm vào 3 playlist',
        initial: {'Rock'},
      );
      expect(tester.takeException(), isNull);
      final label = find.descendant(
        of: find.widgetWithText(FilledButton, 'Thêm vào 3 playlist'),
        matching: find.text('Thêm vào 3 playlist'),
      );
      final box = tester.renderObject<RenderParagraph>(label);
      final line = box.text.style!.fontSize! * (box.text.style!.height ?? 1.5);
      expect(box.size.height, lessThan(line * 1.5));
    });
  });

  testWidgets('a created row asks before a drag drops it, ticked or not', (
    tester,
  ) async {
    var asks = 0;
    await _show(
      tester,
      options: [_opt('Rock', 'Rock')],
      headerAction: _action([]),
      askDiscard: (_) async {
        asks++;
        return false;
      },
    );
    await tester.tap(find.text('New playlist'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New0'));
    await tester.pumpAndSettle();
    expect(_checked(tester, 'New0'), isFalse);
    await tester.fling(
      find.text('Add to playlist'),
      const Offset(0, 200),
      1500,
    );
    await tester.pumpAndSettle();
    expect(asks, 1);
    expect(find.text('Add to playlist'), findsOneWidget);
  });

  group('live and anchored', () {
    testWidgets('live creation reports the newly selected option', (
      tester,
    ) async {
      useWindow(tester, _phone);
      final seen = <Set<String>>[];
      final created = <String>[];
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showMultiSelectionPicker<String>(
                context,
                title: const Text('Add to playlist'),
                options: _options,
                headerAction: _action(created),
                onChanged: seen.add,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New playlist'));
      await tester.pumpAndSettle();
      expect(seen, [
        <String>{'New0'},
      ]);
    });

    testWidgets('desktop: panel under the anchor, right edges aligned', (
      tester,
    ) async {
      useWindow(tester, const Size(1400, 900));
      final key = GlobalKey();
      final seen = <Set<String>>[];
      await tester.pumpWidget(
        host(
          Align(
            alignment: Alignment.topRight,
            child: Padding(
              padding: const EdgeInsets.only(right: 200),
              child: Builder(
                builder: (context) => TextButton(
                  key: key,
                  onPressed: () => showMultiSelectionPicker<String>(
                    context,
                    title: const Text('Formats'),
                    options: _options,
                    initial: const {'Rock'},
                    minSelected: 1,
                    minSelectedNote: 'keep one',
                    onChanged: seen.add,
                    anchor: key,
                    anchorAlign: KAnchorAlign.end,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      // No footer in live mode.
      expect(find.byType(FilledButton), findsNothing);
      final panel = tester.getRect(
        find.byWidgetPredicate((w) => w is Material && w.elevation == 3),
      );
      expect(panel.right, closeTo(tester.getRect(find.byKey(key)).right, 1));
      // Dense rows (40 dp), like the sort dropdown.
      expect(
        tester
            .getSize(
              find.ancestor(
                of: find.text('Jazz'),
                matching: find.byType(SelectionRow),
              ),
            )
            .height,
        40,
      );
      await tester.tap(find.text('Jazz'));
      await tester.pump();
      expect(seen, [
        {'Rock', 'Jazz'},
      ]);
    });

    testWidgets(
      'dragging, flinging and Back do not dismiss the sheet while saving',
      (tester) async {
        final gate = Completer<bool>();
        final run = await _show(tester, confirm: (_) => gate.future);
        await tester.tap(_row('Rock'));
        await tester.pump();
        await tester.tap(find.text('Add 1'));
        await tester.pump();
        _expectBusy(tester);

        await tester.drag(find.text('Add to playlist'), const Offset(0, 400));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Add to playlist'), findsOneWidget, reason: 'drag');

        await tester.fling(
          find.text('Add to playlist'),
          const Offset(0, 600),
          1800,
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Add to playlist'), findsOneWidget, reason: 'fling');

        await tester.binding.handlePopRoute();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Add to playlist'), findsOneWidget, reason: 'Back');

        gate.complete(true);
        await tester.pumpAndSettle();
        expect(await run.result, {'Rock'});
        expect(find.text('Add to playlist'), findsNothing);
      },
    );

    testWidgets(
      'landscape 800x392 with 200 dp keyboard and filter field has no layout '
      'error',
      (tester) async {
        useWindow(tester, const Size(800, 392));
        tester.view.viewInsets = const FakeViewPadding(bottom: 200);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpWidget(
          scaledHost(
            Builder(
              builder: (context) => TextButton(
                onPressed: () => showMultiSelectionPicker<String>(
                  context,
                  title: const Text('Add to playlist'),
                  options: _options,
                  filter: _filter(),
                  cancelLabel: 'Cancel',
                  confirmLabel: (s) => s.isEmpty ? 'Add' : 'Add ${s.length}',
                ),
                child: const Text('open'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(BottomSheet), findsOneWidget);
        final field = find.byType(KFilterField);
        expect(field, findsOneWidget);
        expect(
          tester.getRect(field).bottom,
          lessThanOrEqualTo(392 - 200 + 1),
          reason: 'filter field remains visible above the keyboard',
        );
        await tester.enterText(field, 'Ja');
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(
          find.text('Jazz'),
          50,
          scrollable: find
              .descendant(
                of: find.byType(CustomScrollView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(find.text('Jazz'), findsOneWidget);
        expect(find.text('Jazz').hitTestable(), findsOneWidget);
        expect(find.text('Cancel').hitTestable(), findsOneWidget);
        expect(tester.getRect(_confirmButton).bottom, lessThanOrEqualTo(192));
      },
    );
  });

  group('close-once', () {
    testWidgets(
      'confirm completing while covered waits until uncovered and returns picks',
      (tester) async {
        useWindow(tester, _phone);
        final gate = Completer<bool>();
        late BuildContext rootContext;
        late Future<Set<String>?> result;
        await tester.pumpWidget(
          scaledHost(
            Builder(
              builder: (context) {
                rootContext = context;
                return TextButton(
                  onPressed: () {
                    result = showMultiSelectionPicker<String>(
                      context,
                      title: const Text('Add to playlist'),
                      options: _options,
                      cancelLabel: 'Cancel',
                      confirmLabel: (s) =>
                          s.isEmpty ? 'Add' : 'Add ${s.length}',
                      confirm: (_) => gate.future,
                    );
                  },
                  child: const Text('open'),
                );
              },
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        await tester.tap(_row('Rock'));
        await tester.pump();
        await tester.tap(find.text('Add 1'));
        await tester.pump();
        _expectBusy(tester);

        Navigator.of(rootContext).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Cover route')),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Cover route'), findsOneWidget);

        gate.complete(true);
        await tester.pumpAndSettle();
        expect(
          find.text('Cover route'),
          findsOneWidget,
          reason: 'confirm finishing while covered must not pop the cover',
        );

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Cover route'), findsNothing);
        expect(find.text('Add to playlist'), findsNothing);
        expect(await result, {'Rock'});
      },
    );
  });
}
