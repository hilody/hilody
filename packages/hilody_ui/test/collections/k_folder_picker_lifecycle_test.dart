import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';
import '../support/scaled_host.dart';
import 'k_folder_picker_support.dart';

/// Inputs a host can change while the picker stays on screen.
class _Inputs {
  _Inputs(this.source, {this.openAt});
  KFolderPickerSource source;
  String? openAt;
}

Future<ValueNotifier<_Inputs>> _pumpHost(
  WidgetTester t,
  _Inputs inputs, {
  Listenable? reload,
}) async {
  useWindow(t, const Size(400, 800));
  final box = ValueNotifier(inputs);
  addTearDown(box.dispose);
  await t.pumpWidget(
    host(
      ValueListenableBuilder<_Inputs>(
        valueListenable: box,
        builder: (_, v, _) => KFolderPickerBody(
          source: v.source,
          texts: folderTexts,
          primaryLabel: (l) => 'Use ${l.title}',
          primaryEnabled: (l) => l.id != 'all',
          onChosen: (_) {},
          onDismiss: () {},
          openAt: v.openAt,
          reload: reload,
        ),
      ),
    ),
  );
  await t.pump();
  return box;
}

void _change(ValueNotifier<_Inputs> box, void Function(_Inputs) edit) {
  edit(box.value);
  box.value = _Inputs(box.value.source, openAt: box.value.openAt);
}

void main() {
  group('inputs that change', () {
    testWidgets('a new source is asked for the level on screen', (t) async {
      final box = await _pumpHost(t, _Inputs(SyncSource()));
      await t.tap(tapRow('Music'));
      await t.pump();
      expect(find.text('Pop'), findsOneWidget);
      final asked = <String?>[];
      _change(box, (v) {
        v.source = FnSource((id) {
          asked.add(id);
          return KFolderLevel(
            id: id,
            title: 'Other account',
            parentId: 'all',
            entries: [folder('x', 'Elsewhere')],
          );
        });
      });
      await t.pump();
      await t.pump();
      expect(asked, ['music']);
      expect(find.text('Elsewhere'), findsOneWidget);
      expect(find.text('Pop'), findsNothing);
    });

    testWidgets('openAt moves the picker when it changes, once', (t) async {
      final reload = ChangeNotifier();
      addTearDown(reload.dispose);
      final box = await _pumpHost(t, _Inputs(SyncSource()), reload: reload);
      expect(find.text('Hi-Res'), findsOneWidget);
      _change(box, (v) => v.openAt = 'music');
      await t.pump();
      expect(find.text('Pop'), findsOneWidget);
      // The user goes on; a reload keeps that level, it does not go back.
      await t.tap(tapRow('Pop'));
      await t.pump();
      expect(find.text('The Weeknd'), findsOneWidget);
      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      reload.notifyListeners();
      await t.pump();
      expect(find.text('The Weeknd'), findsOneWidget);
    });

    testWidgets('retry after a failed load asks for the failed level', (
      t,
    ) async {
      var failMusic = true;
      final asked = <String?>[];
      final box = await _pumpHost(
        t,
        _Inputs(
          FnSource((id) {
            asked.add(id);
            if (id == 'music' && failMusic) throw StateError('offline');
            return tree[id ?? 'all']!;
          }),
        ),
      );
      expect(box.value.openAt, isNull);
      await t.tap(tapRow('Music'));
      await t.pump();
      expect(find.text('Could not load folders'), findsOneWidget);
      failMusic = false;
      await t.tap(find.text('Try again'));
      await t.pump();
      expect(asked.last, 'music');
      expect(find.text('Pop'), findsOneWidget);
    });
  });

  group('sheet', () {
    testWidgets('a tap outside the sheet closes it with null at any level', (
      t,
    ) async {
      final result = await openSheet(t, SyncSource());
      await t.tap(tapRow('Music'));
      await t.pumpAndSettle();
      await t.tap(tapRow('Pop'));
      await t.pumpAndSettle();
      await t.tapAt(const Offset(200, 20));
      await t.pumpAndSettle();
      expect(find.byType(KFolderPickerBody), findsNothing);
      expect(await result, isNull);
    });

    testWidgets('a tap outside the dialog closes it with null', (t) async {
      final result = await openSheet(
        t,
        SyncSource(),
        size: const Size(1300, 800),
      );
      expect(find.byType(Dialog), findsOneWidget);
      await t.tap(tapRow('Music'));
      await t.pumpAndSettle();
      await t.tapAt(const Offset(10, 10));
      await t.pumpAndSettle();
      expect(find.byType(KFolderPickerBody), findsNothing);
      expect(await result, isNull);
    });

    testWidgets('Back still goes up one level after a tap inside', (t) async {
      final result = await openSheet(t, SyncSource());
      await t.tap(tapRow('Music'));
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Hi-Res'), findsOneWidget);
      expect(find.byType(KFolderPickerBody), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(await result, isNull);
    });

    testWidgets(
      'a write still running when the sheet is dismissed is awaited',
      (t) async {
        final write = Completer<bool>();
        var calls = 0;
        final result = await openSheet(
          t,
          SyncSource(),
          onChosen: (context, level) {
            calls++;
            return write.future;
          },
        );
        var returned = false;
        unawaited(result.then((_) => returned = true));
        await t.tap(tapRow('Music'));
        await t.pumpAndSettle();
        await t.tap(find.text('Use Music'));
        await t.pump();
        // A second tap while the write runs starts nothing.
        await t.tap(find.text('Use Music'));
        await t.pump();
        expect(calls, 1);
        await t.fling(find.text('Pick a folder'), const Offset(0, 700), 1500);
        await t.pumpAndSettle();
        expect(find.byType(KFolderPickerBody), findsNothing);
        expect(returned, isFalse);
        write.complete(true);
        expect(await result, 'music');
        expect(returned, isTrue);
      },
    );

    testWidgets('the write guard survives a rebuild of the sheet', (t) async {
      final write = Completer<bool>();
      var calls = 0;
      final result = await openSheet(
        t,
        SyncSource(),
        onChosen: (context, level) {
          calls++;
          // A SnackBar rebuilds the sheet's scaffold.
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('Saving')));
          return write.future;
        },
      );
      await t.tap(tapRow('Music'));
      await t.pumpAndSettle();
      await t.tap(find.text('Use Music'));
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.text('Use Music'), warnIfMissed: false);
      await t.pump();
      expect(calls, 1);
      write.complete(false);
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 6));
      await t.pumpAndSettle();
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(await result, isNull);
    });

    testWidgets(
      'dismissal started mid-await does not pop the underlying route on finish',
      (t) async {
        useWindow(t, const Size(400, 800));
        final write = Completer<bool>();
        late BuildContext rootContext;
        late BuildContext pageContext;
        await t.pumpWidget(
          scaledHost(
            Builder(
              builder: (c) {
                rootContext = c;
                return const Text('Base route');
              },
            ),
          ),
        );
        Navigator.of(rootContext).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              body: Builder(
                builder: (c) {
                  pageContext = c;
                  return const Text('Settings route');
                },
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        final result = showKFolderPicker(
          pageContext,
          source: SyncSource(),
          texts: folderTexts,
          primaryLabel: (l) => 'Use ${l.title}',
          primaryEnabled: (l) => l.id != 'all',
          onChosen: (_, _) => write.future,
        );
        await t.pumpAndSettle();
        await t.tap(tapRow('Music'));
        await t.pumpAndSettle();
        await t.tap(find.text('Use Music'));
        await t.pump();
        // Start dismissing the sheet via a real scrim tap while onChosen is
        // still awaiting; pump a short frame so the closing sheet stays
        // mounted during its transition.
        await t.tapAt(const Offset(200, 20));
        await t.pump(const Duration(milliseconds: 20));
        write.complete(true);
        await t.pumpAndSettle();
        expect(find.text('Settings route'), findsOneWidget);
        expect(await result, 'music');
      },
    );

    testWidgets(
      'dismiss button after Back in the same frame does not pop the route below',
      (t) async {
        useWindow(t, const Size(400, 800));
        late BuildContext rootContext;
        late BuildContext pageContext;
        await t.pumpWidget(
          scaledHost(
            Builder(
              builder: (c) {
                rootContext = c;
                return const Text('Base route');
              },
            ),
          ),
        );
        Navigator.of(rootContext).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              body: Builder(
                builder: (c) {
                  pageContext = c;
                  return const Text('Settings route');
                },
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        final result = showKFolderPicker(
          pageContext,
          source: SyncSource(),
          texts: folderTexts,
          primaryLabel: (l) => 'Use ${l.title}',
          primaryEnabled: (l) => l.id != 'all',
        );
        await t.pumpAndSettle();
        // Real Back at top level begins closing the sheet; a Cancel activation
        // arriving in the same frame must not pop the Settings route underneath.
        final cancel = t.widget<TextButton>(
          find.widgetWithText(TextButton, 'Cancel'),
        );
        await t.binding.handlePopRoute();
        cancel.onPressed!();
        await t.pumpAndSettle();
        expect(find.text('Settings route'), findsOneWidget);
        expect(await result, isNull);
      },
    );

    testWidgets(
      'covered mid-await then uncovered closes once and returns the id',
      (t) async {
        useWindow(t, const Size(400, 800));
        final write = Completer<bool>();
        late BuildContext rootContext;
        await t.pumpWidget(
          scaledHost(
            Builder(
              builder: (c) {
                rootContext = c;
                return const Text('Base route');
              },
            ),
          ),
        );
        final result = showKFolderPicker(
          rootContext,
          source: SyncSource(),
          texts: folderTexts,
          primaryLabel: (l) => 'Use ${l.title}',
          primaryEnabled: (l) => l.id != 'all',
          onChosen: (_, _) => write.future,
        );
        await t.pumpAndSettle();
        await t.tap(tapRow('Music'));
        await t.pumpAndSettle();
        await t.tap(find.text('Use Music'));
        await t.pump();
        // A covering route (e.g. a permission dialog) opens above the sheet.
        Navigator.of(rootContext).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Cover route')),
          ),
        );
        await t.pumpAndSettle();
        expect(find.text('Cover route'), findsOneWidget);

        write.complete(true);
        await t.pumpAndSettle();
        expect(
          find.text('Cover route'),
          findsOneWidget,
          reason: 'completing while covered must not pop the cover',
        );

        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(find.text('Cover route'), findsNothing);
        expect(find.byType(KFolderPickerBody), findsNothing);
        expect(await result, 'music');
      },
    );
  });

  group('focus and reveal', () {
    testWidgets('back at the top level keeps keyboard focus in the picker', (
      t,
    ) async {
      await pumpBody(t, SyncSource());
      await t.tap(tapRow('Music'));
      await t.pump();
      await t.pump();
      await t.tap(headerFinder);
      await t.pump();
      await t.pump();
      final focused = FocusManager.instance.primaryFocus;
      expect(focused, isNotNull);
      expect(focused, isNot(FocusManager.instance.rootScope));
      expect(focused!.context, isNotNull);
      expect(
        find.descendant(
          of: find.byType(KFolderPickerBody),
          matching: find.byElementPredicate((e) => e == focused.context),
        ),
        findsOneWidget,
      );
    });

    testWidgets('the row left is found by equal ids that are not identical', (
      t,
    ) async {
      String copy(String s) => String.fromCharCodes(s.codeUnits);
      // Two-line names make the rows taller than any fixed guess.
      final names = [
        for (var i = 0; i < 80; i++)
          'Folder $i with a long name that wraps in a narrow window, and then '
              'wraps once more because the name goes on and on',
      ];
      final source = FnSource((id) {
        if (id == null || id == 'all') {
          return KFolderLevel(
            id: copy('all'),
            title: 'All folders',
            entries: [
              for (final n in names) folder(copy(n), n, detail: '3 songs'),
            ],
          );
        }
        return KFolderLevel(
          id: copy(id),
          title: id,
          parentId: copy('all'),
          entries: [folder(copy('child'), 'Child')],
        );
      });
      await pumpBody(t, source, size: const Size(400, 500));
      await t.dragUntilVisible(
        find.textContaining('Folder 25 '),
        find.byType(CustomScrollView),
        const Offset(0, -200),
      );
      await t.tap(find.textContaining('Folder 25 '));
      await t.pump();
      await t.tap(headerFinder);
      await t.pump();
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      final row = t.getRect(find.textContaining('Folder 25 '));
      expect(row.top, greaterThanOrEqualTo(0));
      expect(row.bottom, lessThanOrEqualTo(500));
    });
  });
}
