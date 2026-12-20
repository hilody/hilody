import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/collections/k_menu_row.dart';
import 'package:material_ui/material_ui.dart';

import '../support/finders.dart';
import '../support/host.dart';
import '../support/scaled_host.dart';

Future<void> _open(
  WidgetTester t,
  KMenuPage page, {
  double scale = 1,
  bool desktop = false,
}) async {
  useWindow(t, Size(desktop ? 1300 : 400, 800));
  await t.pumpWidget(
    scaledHost(
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showKLayeredMenu(context, root: page),
          child: const Text('open'),
        ),
      ),
      textScale: scale,
    ),
  );
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
}

void main() {
  for (final bar in [false, true]) {
    for (final covered in [false, true]) {
      testWidgets('closing blocks live toggle (bar $bar, covered $covered)', (
        t,
      ) async {
        final liked = ValueNotifier(false);
        addTearDown(liked.dispose);
        var calls = 0;
        await _open(
          t,
          KMenuPage(
            groups: [
              [
                KMenuRow(title: 'Exit', onTap: () {}),
                if (!bar)
                  KMenuRow(title: 'Like', on: liked, onTap: () => calls++),
              ],
            ],
            actions: [
              if (bar)
                KMenuAction(
                  icon: KIcons.heart,
                  label: 'Like',
                  tooltip: 'Favorite',
                  on: liked,
                  onPressed: () => calls++,
                ),
            ],
          ),
        );
        final toggle = t
            .widget<InkWell>(find.widgetWithText(InkWell, 'Like'))
            .onTap!;
        final exit = t
            .widget<InkWell>(find.widgetWithText(InkWell, 'Exit'))
            .onTap!;
        final navigator = Navigator.of(t.element(find.text('Exit')));
        // Under a second route the menu stays active until uncovered. Only
        // the close latch can stop an already queued toggle in that interval.
        if (covered) {
          navigator.push(
            PageRouteBuilder<void>(
              pageBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          );
          await t.pumpAndSettle();
        }
        exit();
        toggle();
        expect(calls, 0);
        if (covered) navigator.pop();
        await t.pumpAndSettle();
        expect(find.byType(BottomSheet), findsNothing);
      });
    }
  }

  testWidgets(
    'back title and arrow share one button and honour the busy lock',
    (t) async {
      final busy = ValueNotifier(false);
      addTearDown(busy.dispose);
      var count = 0;
      await t.pumpWidget(
        host(
          KBusyModalScope(
            busy: busy,
            child: KSheetBackHeader(
              title: 'Child',
              backTooltip: 'Back',
              onBack: () => count++,
              actions: const [Text('Reset')],
            ),
          ),
        ),
      );
      expect(
        find.semantics.byPredicate(
          (n) => n.getSemanticsData().label == 'Child, Back',
        ),
        findsOneWidget,
      );
      expect(
        t.getSemantics(find.text('Child')),
        isSemantics(
          label: 'Child, Back',
          isButton: true,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );
      final button = find.widgetWithText(InkWell, 'Child');
      expect(t.getSize(button).height, 48);
      final headerRect = t.getRect(find.byType(KSheetBackHeader));
      final buttonRect = t.getRect(button);
      expect(buttonRect.left - headerRect.left, KSpace.x3);
      final outerPadding = t.widget<Padding>(
        find
            .descendant(
              of: find.byType(KSheetBackHeader),
              matching: find.byType(Padding),
            )
            .first,
      );
      expect(
        outerPadding.padding,
        const EdgeInsetsDirectional.fromSTEB(
          KSpace.x3,
          0,
          KSpace.x4,
          KSpace.x2,
        ),
      );
      expect(
        find.descendant(of: button, matching: find.byIcon(KIcons.back)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: button, matching: find.text('Reset')),
        findsNothing,
      );
      await t.tap(find.text('Child'));
      await t.pump();
      expect(count, 1);
      busy.value = true;
      await t.pump();
      await t.tap(find.byIcon(KIcons.back));
      await t.pump();
      expect(count, 1);
    },
  );

  for (final desktop in [false, true]) {
    testWidgets(
      'cards merge singletons, preserve headings and inset the tint only on desktop ($desktop)',
      (t) async {
        final groups = [
          [1],
          <int>[],
          [2, 3],
          [4],
          [5, 6],
          [7],
          [8],
        ];
        await _open(
          t,
          KMenuPage(
            groups: [
              for (final group in groups)
                [for (final i in group) KMenuRow(title: 'Row $i')],
            ],
            groupTitles: const ['A', 'Hidden', 'B'],
          ),
          desktop: desktop,
        );
        final scheme = Theme.of(t.element(find.text('Row 1'))).colorScheme;
        final cards = find.byWidgetPredicate(
          (w) =>
              w is Material &&
              w.borderRadius == KRadius.md &&
              w.color ==
                  (desktop
                      ? scheme.surfaceContainerLowest
                      : scheme.surfaceContainerHigh),
        );
        expect(cards, findsNWidgets(2));
        expect(find.text('Hidden'), findsNothing);
        expect(
          find.descendant(of: cards.first, matching: find.text('B')),
          findsOneWidget,
        );
        for (final card in [cards.first, cards.last]) {
          expect(
            find.descendant(of: card, matching: find.byType(KMenuRowTile)),
            findsNWidgets(4),
          );
        }
        final card = t.getRect(cards.first);
        expect(t.getRect(cards.last).top - card.bottom, 8);
        expect(card.width, (desktop ? 440 : 400) - 24);
        final ink = find.widgetWithText(InkWell, 'Row 1');
        expect(t.getRect(ink).left - card.left, desktop ? 8 : 0);
        expect(
          t.widget<InkWell>(ink).borderRadius,
          desktop ? KRadius.md : BorderRadius.zero,
        );
      },
    );
  }

  testWidgets('12-15 selected tint switches instantly with reduced motion', (
    t,
  ) async {
    Future<void> show(bool selected) => t.pumpWidget(
      host(
        SelectionRow(title: const Text('Choice'), selected: selected),
        reduceMotion: true,
      ),
    );
    Color? paintedTint() {
      final tint = find.descendant(
        of: find.byType(SelectionRow),
        matching: find.byWidgetPredicate(
          (w) => w is DecoratedBox && w.decoration is ShapeDecoration,
        ),
      );
      final box = t.widget<DecoratedBox>(tint.first);
      return (box.decoration as ShapeDecoration).color;
    }

    await show(false);
    final color = Theme.of(t.element(find.byType(SelectionRow)))
        .colorScheme
        .secondaryContainer;
    expect(paintedTint(), color.withValues(alpha: 0));
    await show(true);
    expect(paintedTint(), color);
  });

  for (final desktop in [false, true]) {
    testWidgets(
      'fixed slots, disabled reason, live toggle focus and close once ($desktop)',
      (t) async {
        final liked = ValueNotifier(false);
        addTearDown(liked.dispose);
        var calls = 0;
        await _open(
          t,
          KMenuPage(
            groups: const [
              [KMenuRow(title: 'Play')],
            ],
            actions: [
              KMenuAction(
                icon: KIcons.play,
                label: 'Next',
                tooltip: 'Play next',
                onPressed: () => calls++,
              ),
              KMenuAction(
                icon: KIcons.shuffle,
                label: 'Mix',
                tooltip: 'Shuffle',
                disabledReason: 'Unavailable',
                onPressed: () => calls++,
              ),
              KMenuAction(
                icon: KIcons.heart,
                label: 'Like',
                tooltip: 'Add favorite',
                on: liked,
                onIcon: KIcons.heartFilled,
                onLabel: 'Liked',
                onTooltip: 'Remove favorite',
                onPressed: () => liked.value = !liked.value,
              ),
            ],
          ),
          desktop: desktop,
        );
        final next = find.widgetWithText(InkWell, 'Next');
        final mix = find.widgetWithText(InkWell, 'Mix');
        final like = find.widgetWithText(InkWell, 'Like');
        expect(t.getSize(next).height, desktop ? 52 : 60);
        expect(t.getSize(mix), t.getSize(next));
        expect(t.getRect(like).left - t.getRect(mix).right, 8);
        expect(
          t.getSemantics(find.text('Mix')),
          isSemantics(
            label: 'Shuffle, Unavailable',
            isButton: true,
            hasEnabledState: true,
          ),
        );
        await t.tap(mix);
        await t.pumpAndSettle();
        expect(calls, 0);
        final node = Focus.of(t.element(find.text('Like')));
        node.requestFocus();
        await t.pumpAndSettle();
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.pumpAndSettle();
        expect(find.text('Liked'), findsOneWidget);
        expect(bySemanticsSelected('Remove favorite'), findsOneWidget);
        expect(node.hasPrimaryFocus, isTrue);
        expect(
          t
              .widget<KFocusRing>(
                find.ancestor(
                  of: find.text('Liked'),
                  matching: find.byType(KFocusRing),
                ),
              )
              .visible,
          isTrue,
        );
        final press = t.widget<InkWell>(next).onTap!;
        press();
        press();
        await t.pumpAndSettle();
        expect(calls, 1);
        expect(find.byType(KMenuActionBar), findsNothing);
        expect(find.text('open'), findsOneWidget);
      },
    );
  }

  testWidgets('200 percent wraps between words and scales a single long word', (
    t,
  ) async {
    await _open(
      t,
      KMenuPage(
        groups: const [
          [KMenuRow(title: 'Play')],
        ],
        actions: [
          for (final label in [
            'Tiếp theo',
            'Playlist',
            'Chọn',
            'Yêu thích',
            'Cuối hàng',
          ])
            KMenuAction(
              icon: KIcons.play,
              label: label,
              tooltip: label,
              onPressed: () {},
            ),
        ],
      ),
      scale: 2,
    );
    expect(
      t.getCenter(find.text('theo')).dy,
      greaterThan(t.getCenter(find.text('Tiếp')).dy),
    );
    final tile = t.getRect(find.widgetWithText(InkWell, 'Playlist'));
    final fit = find
        .ancestor(of: find.text('Playlist'), matching: find.byType(FittedBox))
        .first;
    expect(t.widget<FittedBox>(fit).fit, BoxFit.scaleDown);
    expect(t.getSize(find.text('Playlist')).width, greaterThan(tile.width));
    expect(t.getSize(fit).width, lessThanOrEqualTo(tile.width));
    expect(
      t.getSize(find.widgetWithText(InkWell, 'Tiếp')).height,
      greaterThan(60),
    );
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'KMenuRow.closesOnTap keeps menu open when false and closes when true',
    (t) async {
      final liked = ValueNotifier<bool>(false);
      addTearDown(liked.dispose);
      var calls = 0;
      await _open(
        t,
        KMenuPage(
          groups: [
            [
              KMenuRow(
                title: 'Add to favorites',
                onTitle: 'Remove from favorites',
                icon: KIcons.heart,
                onIcon: KIcons.heartFilled,
                on: liked,
                closesOnTap: () => liked.value,
                onTap: () {
                  calls++;
                  liked.value = !liked.value;
                },
              ),
            ],
          ],
        ),
      );

      // OFF -> closesOnTap returns false -> stays open and flips in place.
      await t.tap(find.text('Add to favorites'));
      await t.pumpAndSettle();
      expect(calls, 1);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.text('Remove from favorites'), findsOneWidget);

      // ON -> closesOnTap returns true -> closes the menu once before running onTap.
      await t.tap(find.text('Remove from favorites'));
      await t.pumpAndSettle();
      expect(calls, 2);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('Add to favorites'), findsNothing);
      expect(find.text('Remove from favorites'), findsNothing);
      expect(find.text('open'), findsOneWidget);
    },
  );

  testWidgets(
    'KMenuRow.trailingActions renders enabled/disabled buttons in one row',
    (t) async {
      var moved = 0;
      await _open(
        t,
        KMenuPage(
          groups: [
            [
              KMenuRow(
                title: 'Move',
                icon: KIcons.dragHandle,
                trailingActions: [
                  KMenuTrailing(
                    icon: KIcons.arrowUp,
                    tooltip: 'Move up',
                    enabled: false,
                    onPressed: () => moved = -1,
                  ),
                  KMenuTrailing(
                    icon: KIcons.arrowDown,
                    tooltip: 'Move down',
                    enabled: true,
                    onPressed: () => moved = 1,
                  ),
                ],
              ),
            ],
          ],
        ),
      );

      // Tapping the label itself does not close the menu.
      await t.tap(find.text('Move'));
      await t.pumpAndSettle();
      expect(find.text('Move'), findsOneWidget);

      // Disabled up button does nothing.
      final up = find.byWidgetPredicate(
        (w) => w is KIconButton && w.tooltip == 'Move up',
      );
      expect(t.widget<KIconButton>(up).onPressed, isNull);
      await t.tap(up, warnIfMissed: false);
      await t.pumpAndSettle();
      expect(moved, 0);
      expect(find.text('Move'), findsOneWidget);

      // Enabled down button closes menu and fires callback.
      final down = find.byWidgetPredicate(
        (w) => w is KIconButton && w.tooltip == 'Move down',
      );
      await t.tap(down);
      await t.pumpAndSettle();
      expect(moved, 1);
      expect(find.text('Move'), findsNothing);
    },
  );

  testWidgets(
    'KMenuRow.onRunOver keeps menu receded underneath and closes only when it returns true',
    (t) async {
      useWindow(t, const Size(400, 800));
      late BuildContext rootContext;
      var returnDone = false;
      await t.pumpWidget(
        scaledHost(
          Builder(
            builder: (context) {
              rootContext = context;
              return TextButton(
                onPressed: () => showKLayeredMenu(
                  context,
                  root: KMenuPage(
                    groups: [
                      [
                        KMenuRow(
                          title: 'Lyrics source',
                          onRunOver: () async {
                            await showKSheet<void>(
                              rootContext,
                              stacked: true,
                              builder: (_) => const SizedBox(
                                height: 180,
                                child: Center(child: Text('Lyrics sheet')),
                              ),
                            );
                            return returnDone;
                          },
                        ),
                        const KMenuRow(title: 'Other'),
                      ],
                    ],
                  ),
                ),
                child: const Text('open'),
              );
            },
          ),
        ),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();

      final sheets = find.byType(BottomSheet);
      final menuBefore = t.getRect(sheets.first);

      // Returns false -> menu recedes while sheet is open, then restores.
      await t.tap(find.text('Lyrics source'));
      await t.pumpAndSettle();
      expect(sheets, findsNWidgets(2));
      expect(find.text('Lyrics sheet'), findsOneWidget);
      final receded = t.getRect(sheets.first);
      final childRect = t.getRect(sheets.last);
      expect(
        receded.width,
        closeTo(menuBefore.width * KModal.sheetRecedeScale, 0.5),
      );
      expect(receded.top, closeTo(childRect.top - KModal.sheetPeekHeight, 1.0));

      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(sheets, findsOneWidget);
      expect(find.text('Lyrics sheet'), findsNothing);
      expect(t.getRect(sheets.first).width, closeTo(menuBefore.width, 0.5));

      // Returns true -> menu closes too after sheet closes.
      returnDone = true;
      await t.tap(find.text('Lyrics source'));
      await t.pumpAndSettle();
      expect(sheets, findsNWidgets(2));
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(sheets, findsNothing);
      expect(find.text('open'), findsOneWidget);
    },
  );

  testWidgets(
    'M5: standalone KMenuActionBar catches and reports errors from action.onRunOver',
    (t) async {
      final reported = <FlutterErrorDetails>[];
      final previous = FlutterError.onError;
      FlutterError.onError = reported.add;
      try {
        await t.pumpWidget(
          MaterialApp(
            theme: buildHilodyTheme(brightness: Brightness.light),
            home: Scaffold(
              body: KMenuActionBar(
                actions: [
                  KMenuAction(
                    icon: KIcons.playlistAdd,
                    label: 'Playlist',
                    tooltip: 'Add to playlist',
                    onRunOver: () async => throw StateError('boom'),
                  ),
                ],
                onActivate: (_) {},
              ),
            ),
          ),
        );

        await t.tap(find.text('Playlist'));
        await t.pump();
      } finally {
        FlutterError.onError = previous;
      }

      expect(reported, hasLength(1));
      expect(reported.single.exception, isA<StateError>());
      expect(
        reported.single.context.toString(),
        contains('KMenuAction.onRunOver'),
      );
      expect(t.takeException(), isNull);
    },
  );
}
