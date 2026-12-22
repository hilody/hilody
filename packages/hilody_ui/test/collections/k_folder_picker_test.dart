import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/finders.dart';
import 'k_folder_picker_support.dart';

void main() {
  group('levels', () {
    testWidgets('top level shows title, caption, header and rows', (t) async {
      await pumpBody(t, SyncSource());
      expect(find.text('Pick a folder'), findsOneWidget);
      expect(find.text('One folder at a time.'), findsOneWidget);
      expect(find.text('All folders'), findsOneWidget);
      expect(find.text('Music'), findsOneWidget);
      expect(find.text('4 songs · 2 folders'), findsOneWidget);
      expect(find.text('Hi-Res'), findsOneWidget);
    });

    testWidgets('row tap opens that level, header tap goes up', (t) async {
      await pumpBody(t, SyncSource());
      await t.tap(tapRow('Music'));
      await t.pump();
      expect(find.text('Pop'), findsOneWidget);
      expect(find.text('All folders'), findsOneWidget); // parent path
      await t.tap(headerFinder);
      await t.pump();
      expect(find.text('Hi-Res'), findsOneWidget);
    });

    testWidgets('wide window: breadcrumb crumb jumps to that level', (t) async {
      await pumpBody(t, SyncSource(), size: const Size(1400, 900));
      await t.tap(tapRow('Music'));
      await t.pump();
      await t.tap(tapRow('Pop'));
      await t.pump();
      expect(headerFinder, findsNothing);
      expect(find.byType(KBreadcrumb), findsOneWidget);
      await t.tap(
        find.descendant(
          of: find.byType(KBreadcrumb),
          matching: find.text('Music'),
        ),
      );
      await t.pump();
      expect(find.text('Rock'), findsOneWidget);
      // Full path of the open folder sits beside the buttons.
      expect(find.text('/storage/Music'), findsOneWidget);
    });

    testWidgets('narrow window shows no full path', (t) async {
      await pumpBody(t, SyncSource());
      await t.tap(tapRow('Music'));
      await t.pump();
      expect(find.text('/storage/Music'), findsNothing);
    });

    testWidgets('openAt opens there', (t) async {
      await pumpBody(t, SyncSource(), openAt: 'pop');
      expect(find.text('The Weeknd'), findsOneWidget);
    });

    testWidgets('an unknown openAt falls back to the source\'s level', (
      t,
    ) async {
      await pumpBody(t, SyncSource(), openAt: 'nope');
      expect(find.text('Hi-Res'), findsOneWidget);
    });

    testWidgets('level without entries shows the empty text', (t) async {
      await pumpBody(t, SyncSource(), openAt: 'weeknd');
      expect(find.text('No sub-folders.'), findsOneWidget);
    });

    testWidgets('blocked row is disabled and does not open', (t) async {
      final handle = t.ensureSemantics();
      await pumpBody(t, SyncSource());
      expect(
        byEnabledState('Ringtones, Excluded', enabled: false),
        findsOneWidget,
      );
      expect(byEnabledState('Hi-Res', enabled: true), findsOneWidget);
      await t.tap(tapRow('Ringtones'), warnIfMissed: false);
      await t.pump();
      expect(find.text('All folders'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('1000 entries build lazily', (t) async {
      final many = KFolderLevel(
        id: 'all',
        title: 'Big',
        entries: [for (var i = 0; i < 1000; i++) folder('f$i', 'Folder $i')],
      );
      await pumpBody(t, FnSource((_) => many));
      expect(rowFinder.evaluate().length, lessThan(30));
      expect(rowFinder, findsWidgets);
    });

    testWidgets('rows are 56 dp in a sheet and 48 dp in a desktop dialog', (
      t,
    ) async {
      await openSheet(t, SyncSource());
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(t.getSize(rowFinder.at(1)).height, 56);
      Navigator.of(t.element(find.byType(KFolderPickerBody))).pop();
      await t.pumpAndSettle();
      await openSheet(t, SyncSource(), size: const Size(800, 900));
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(t.getSize(rowFinder.at(1)).height, 56);
      Navigator.of(t.element(find.byType(KFolderPickerBody))).pop();
      await t.pumpAndSettle();
      await openSheet(t, SyncSource(), size: const Size(1300, 900));
      expect(find.byType(Dialog), findsOneWidget);
      expect(t.getSize(rowFinder.at(1)).height, 48);
    });
  });

  group('footer', () {
    testWidgets('primary label and enabled follow the level', (t) async {
      final handle = t.ensureSemantics();
      final probe = await pumpBody(t, SyncSource());
      expect(byEnabledState('Use All folders', enabled: false), findsOneWidget);
      await t.tap(tapRow('Music'));
      await t.pump();
      expect(byEnabledState('Use Music', enabled: true), findsOneWidget);
      await t.tap(find.text('Use Music'));
      expect(probe.chosen.single.id, 'music');
      handle.dispose();
    });

    testWidgets('dismiss label is the caller\'s and reports', (t) async {
      final probe = await pumpBody(t, SyncSource());
      await t.tap(find.text('Cancel'));
      expect(probe.dismissed, 1);
    });

    test('label cut keeps 20 characters then an ellipsis', () {
      expect(kFolderPickerLabelName('Hi-Res'), 'Hi-Res');
      expect(
        kFolderPickerLabelName('Original Motion Picture Soundtrack'),
        'Original Motion Pict…',
      );
      expect(
        kFolderPickerLabelName('12345678901234567890'),
        '12345678901234567890',
      );
    });

    testWidgets('large text: buttons stack with the primary on top', (t) async {
      await pumpBody(
        t,
        SyncSource(),
        textScale: 2,
        size: const Size(400, 700),
        openAt: 'music',
      );
      final dismiss = t.getTopLeft(find.text('Cancel'));
      final primary = t.getTopLeft(find.text('Use Music'));
      expect(primary.dy, lessThan(dismiss.dy));
    });

    testWidgets(
      'large text: title and header scroll with the rows, footer stays',
      (t) async {
        final many = KFolderLevel(
          id: 'all',
          title: 'Big',
          entries: [for (var i = 0; i < 60; i++) folder('f$i', 'Folder $i')],
        );
        await pumpBody(
          t,
          FnSource((_) => many),
          textScale: 2,
          size: const Size(400, 700),
        );
        final titleBefore = t.getTopLeft(find.text('Pick a folder')).dy;
        final footerBefore = t.getTopLeft(find.text('Cancel')).dy;
        await t.drag(find.text('Folder 1'), const Offset(0, -150));
        await t.pump();
        expect(
          t.getTopLeft(find.text('Pick a folder')).dy,
          lessThan(titleBefore),
        );
        expect(t.getTopLeft(find.text('Cancel')).dy, footerBefore);
      },
    );

    testWidgets('normal text: title stays while rows scroll', (t) async {
      final many = KFolderLevel(
        id: 'all',
        title: 'Big',
        entries: [for (var i = 0; i < 60; i++) folder('f$i', 'Folder $i')],
      );
      await pumpBody(t, FnSource((_) => many));
      final before = t.getTopLeft(find.text('Pick a folder')).dy;
      await t.drag(find.text('Folder 1'), const Offset(0, -150));
      await t.pump();
      expect(t.getTopLeft(find.text('Pick a folder')).dy, before);
    });
  });

  group('reveal', () {
    testWidgets('a level that replaces the parent before its row is found '
        'stays at the top', (t) async {
      KFolderLevel long(String id, {String? parentId}) => KFolderLevel(
        id: id,
        title: 'Level $id',
        parentId: parentId,
        parentPath: parentId == null ? null : 'Up',
        entries: [for (var i = 0; i < 60; i++) folder('f$i', 'Folder $i')],
      );
      final source = FnSource(
        (id) => switch (id) {
          'f50' => long('f50', parentId: 'all'),
          'other' => long('other', parentId: 'x'),
          _ => long('all'),
        },
      );
      await pumpBody(t, source, openAt: 'f50');
      // Up: the search for row f50 is queued for the next frame ...
      await t.tap(headerFinder);
      // ... and that frame brings another level.
      await pumpBody(t, source, openAt: 'other');
      await t.pumpAndSettle();
      expect(find.text('Level other'), findsOneWidget);
      expect(
        t.state<ScrollableState>(find.byType(Scrollable).first).position.pixels,
        0,
      );
    });
  });

  group('sheet', () {
    testWidgets('Back goes up one level at a time, then closes with null', (
      t,
    ) async {
      final result = await openSheet(t, SyncSource());
      await t.tap(tapRow('Music'));
      await t.pumpAndSettle();
      await t.tap(tapRow('Pop'));
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Rock'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Hi-Res'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byType(KFolderPickerBody), findsNothing);
      expect(await result, isNull);
    });

    testWidgets('Esc closes with null', (t) async {
      final result = await openSheet(t, SyncSource());
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(await result, isNull);
    });

    testWidgets('dragging the sheet down closes with null', (t) async {
      final result = await openSheet(t, SyncSource());
      await t.fling(find.text('Pick a folder'), const Offset(0, 700), 1500);
      await t.pumpAndSettle();
      expect(find.byType(KFolderPickerBody), findsNothing);
      expect(await result, isNull);
    });

    testWidgets('primary returns the id of the open level', (t) async {
      final result = await openSheet(t, SyncSource());
      await t.tap(tapRow('Music'));
      await t.pumpAndSettle();
      await t.tap(find.text('Use Music'));
      await t.pumpAndSettle();
      expect(await result, 'music');
    });

    testWidgets('a refusal stays open and its SnackBar shows over the sheet', (
      t,
    ) async {
      final result = await openSheet(
        t,
        SyncSource(),
        onChosen: (context, level) async {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('Could not save')));
          return false;
        },
      );
      await t.tap(tapRow('Music'));
      await t.pumpAndSettle();
      await t.tap(find.text('Use Music'));
      await t.pumpAndSettle();
      expect(find.byType(KFolderPickerBody), findsOneWidget);
      expect(find.text('Could not save'), findsOneWidget);
      await t.pump(const Duration(seconds: 6));
      await t.pumpAndSettle();
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(await result, isNull);
    });
  });

  group('focus and reveal', () {
    testWidgets('focus moves to the header after a level change', (t) async {
      await pumpBody(t, SyncSource());
      await t.tap(tapRow('Music'));
      await t.pump();
      await t.pump();
      final focused = FocusManager.instance.primaryFocus?.context;
      expect(focused, isNotNull);
      expect(
        find.descendant(
          of: headerFinder,
          matching: find.byElementPredicate((e) => e == focused),
        ),
        findsOneWidget,
      );
    });

    testWidgets('header is a live region that names the level', (t) async {
      final handle = t.ensureSemantics();
      await pumpBody(t, SyncSource(), openAt: 'pop');
      expect(
        find.semantics.byPredicate((n) {
          final d = n.getSemanticsData();
          return d.flagsCollection.isLiveRegion &&
              d.label.contains('Pop, All folders, Music');
        }),
        findsOneWidget,
      );
      handle.dispose();
    });

    Color? tintOf(WidgetTester t, String name) {
      final row = find.ancestor(of: find.text(name), matching: rowFinder);
      return t
          .widget<Material>(
            find.descendant(of: row, matching: find.byType(Material)).first,
          )
          .color;
    }

    testWidgets('moving up tints the folder just left, then fades', (t) async {
      await pumpBody(t, SyncSource());
      await t.tap(tapRow('Music'));
      await t.pump();
      await t.tap(headerFinder);
      await t.pump();
      expect(tintOf(t, 'Music')!.a, greaterThan(0.9));
      await t.pump(const Duration(milliseconds: 1500));
      expect(tintOf(t, 'Music')!.a, lessThan(0.9));
      await t.pump(const Duration(seconds: 3));
      expect(tintOf(t, 'Music')!.a, 0);
    });

    testWidgets('reduced motion holds the tint, then switches it off', (
      t,
    ) async {
      await pumpBody(t, SyncSource(), reduceMotion: true);
      await t.tap(tapRow('Music'));
      await t.pump();
      await t.tap(headerFinder);
      await t.pump();
      await t.pump(const Duration(milliseconds: 900));
      expect(tintOf(t, 'Music')!.a, 1);
      await t.pump(const Duration(milliseconds: 300));
      expect(tintOf(t, 'Music')!.a, 0);
    });

    testWidgets('tapping another row clears the tint at once', (t) async {
      await pumpBody(t, SyncSource());
      await t.tap(tapRow('Music'));
      await t.pump();
      await t.tap(headerFinder);
      await t.pump();
      expect(tintOf(t, 'Music')!.a, greaterThan(0.9));
      await t.tap(tapRow('Hi-Res'));
      await t.pump();
      expect(tintOf(t, 'Music')!.a, 0);
    });
  });

  testWidgets(
    'KFolderPickerLoading.spinner renders a bare 24 dp spinner with live-region label',
    (t) async {
      await t.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: KFolderPickerLoading.spinner(
                semanticLabel: 'Loading folder',
              ),
            ),
          ),
        ),
      );

      expect(find.text('Loading folder'), findsNothing);
      final label = find.bySemanticsLabel('Loading folder');
      expect(label, findsOneWidget);
      expect(
        t.getSemantics(label),
        isSemantics(label: 'Loading folder', isLiveRegion: true),
      );
      final indicator = find.byType(CircularProgressIndicator);
      expect(indicator, findsOneWidget);
      expect(t.getSize(indicator), const Size(KSpace.x6, KSpace.x6));
    },
  );

  testWidgets('KFolderPickerLoading stays still when animations are off', (
    t,
  ) async {
    await t.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: Center(
              child: KFolderPickerLoading.spinner(semanticLabel: 'Loading'),
            ),
          ),
        ),
      ),
    );
    // A spinning indicator keeps scheduling frames; a still one does not.
    await t.pump(const Duration(milliseconds: 100));
    expect(t.binding.hasScheduledFrame, isFalse);
  });
}
