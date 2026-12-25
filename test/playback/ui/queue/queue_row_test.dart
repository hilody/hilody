import 'dart:async';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/media/domain/track_lines.dart';
import 'package:hilody/src/playback/ui/queue/queue_list.dart';
import 'package:hilody/src/playback/ui/queue/queue_locate_button.dart';
import 'package:hilody/src/playback/ui/queue/queue_row.dart';
import 'package:hilody/src/playback/ui/queue/queue_row_hooks.dart';
import 'package:hilody/src/playback/ui/track_cover.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/async_settle.dart';
import '../../support/ui_host.dart';
import 'queue_test_support.dart';

const _desktopWindow = Size(1280, 800);

/// One call of the row menu hook.
typedef _MenuCall = ({Offset? at, bool viaKeyboard});

/// The [KMediaCard] of [row].
KMediaCard _card(WidgetTester tester, Finder row) => tester.widget<KMediaCard>(
  find.descendant(of: row, matching: find.byType(KMediaCard)),
);

Color _iconColor(WidgetTester tester, Finder icon) =>
    IconTheme.of(tester.element(icon.first)).color!;

/// A stand-in for the app's selection: the tracks picked so far.
class _Picked extends Notifier<Set<TrackId>> {
  @override
  Set<TrackId> build() => {};

  void toggle(TrackId id) =>
      state = state.contains(id) ? ({...state}..remove(id)) : {...state, id};
}

final _picked = NotifierProvider<_Picked, Set<TrackId>>(_Picked.new);

void main() {
  final menuCalls = <_MenuCall>[];
  setUp(menuCalls.clear);

  QueueList list(QueueRowSize size, {QueueRowFavorite? favorite}) => QueueList(
    size: size,
    favorite: favorite,
    menu: (context, item, info, at, {viaKeyboard = false}) =>
        menuCalls.add((at: at, viaKeyboard: viaKeyboard)),
  );

  Future<void> pump(
    WidgetTester tester, {
    bool playing = true,
    QueueRowSize size = QueueRowSize.mobile,
    Size? window,
    QueueRowFavorite? favorite,
    ValueNotifier<double>? textScale,
    CountingLoader? loader,
    int rows = 6,
    int current = 2,
  }) => pumpFakeQueue(
    tester,
    list(size, favorite: favorite),
    view: fakeView(rows, current: current),
    playing: playing,
    size: window ?? const Size(400, 800),
    textScale: textScale,
    loader: loader,
  );

  Rect rectIn(WidgetTester tester, Finder row, Finder what) =>
      tester.getRect(find.descendant(of: row, matching: what).first);

  group('layout', () {
    testWidgets('desktop: handle right of the ♥ column, left of ⋮, flat', (
      tester,
    ) async {
      await pump(
        tester,
        size: QueueRowSize.desktop,
        window: _desktopWindow,
        favorite: (context, item) => KIconButton(
          tooltip: 'Heart',
          size: KIconSize.sm,
          padding: const EdgeInsets.all(KSpace.x2),
          onPressed: () {},
          icon: KIcons.heart,
        ),
      );
      final row = find.byType(QueueRow).first;
      final handle = rectIn(
        tester,
        row,
        find.byType(ReorderableDragStartListener),
      );
      final cover = rectIn(tester, row, find.byType(TrackCover));
      // The whole ♥ button box, not just its icon.
      final heart = rectIn(
        tester,
        row,
        find.widgetWithIcon(KIconButton, KIcons.heart),
      );
      final more = rectIn(tester, row, find.byIcon(KIcons.moreVert));
      expect(handle.size, const Size.square(KIconSize.sm + 2 * KSpace.x2));
      expect(heart.right, lessThanOrEqualTo(handle.left));
      expect(heart.overlaps(handle), isFalse);
      expect(handle.right, lessThanOrEqualTo(more.left));
      // The cover sits at the row padding, like a songs-list row.
      expect(cover.left - tester.getTopLeft(row).dx, KMediaCard.sidePadding);
      expect(more.left, greaterThan(cover.right));
      // Visible without hover: not wrapped in a transparent AnimatedOpacity
      // and a pointer at its centre reaches it.
      // Checked on an upcoming row (the first one is played, so dimmed): no
      // layer above ⋮ is below full opacity.
      final upcoming = find.byType(QueueRow).at(3);
      final fades = find
          .ancestor(
            of: find.descendant(
              of: upcoming,
              matching: find.byIcon(KIcons.moreVert),
            ),
            matching: find.byType(AnimatedOpacity),
          )
          .evaluate();
      // The card's own dim fade is always there, so the loop never runs empty.
      expect(fades, isNotEmpty);
      for (final e in fades) {
        expect((e.widget as AnimatedOpacity).opacity, 1);
      }
      expect(
        find
            .descendant(of: row, matching: find.byIcon(KIcons.moreVert))
            .hitTestable(),
        findsOneWidget,
      );
      expect(find.text('3:20'), findsWidgets);
    });

    testWidgets('desktop: the host favourite widget sits under the duration', (
      tester,
    ) async {
      await pump(
        tester,
        size: QueueRowSize.desktop,
        window: _desktopWindow,
        favorite: (context, item) => KIconButton(
          tooltip: 'Heart',
          size: KIconSize.sm,
          padding: const EdgeInsets.all(KSpace.x2),
          onPressed: () {},
          icon: KIcons.heart,
        ),
      );
      final row = find.byType(QueueRow).first;
      final heart = rectIn(tester, row, find.byIcon(KIcons.heart));
      final time = rectIn(tester, row, find.text('3:20'));
      expect(time.bottom, lessThanOrEqualTo(heart.top + 1));
      expect(heart.center.dx, closeTo(time.center.dx, 30));
    });

    testWidgets('mobile: cover, duration, handle, ⋮ from left to right', (
      tester,
    ) async {
      await pump(tester);
      final row = find.byType(QueueRow).first;
      final cover = rectIn(tester, row, find.byType(TrackCover));
      final time = rectIn(tester, row, find.text('3:20'));
      final handle = rectIn(
        tester,
        row,
        find.byType(ReorderableDragStartListener),
      );
      final more = rectIn(tester, row, find.byIcon(KIcons.moreVert));
      expect(cover.right, lessThan(time.left));
      expect(time.right, lessThanOrEqualTo(handle.left));
      expect(handle.right, lessThanOrEqualTo(more.left));
      expect(handle.size, const Size.square(KIconSize.sm + 2 * KSpace.x2));
    });

    testWidgets('flat on both shells: no radius, the tint spans the row', (
      tester,
    ) async {
      for (final (size, window) in [
        (QueueRowSize.mobile, const Size(400, 800)),
        (QueueRowSize.desktop, _desktopWindow),
      ]) {
        await pump(tester, size: size, window: window);
        final row = find.byType(QueueRow).at(2);
        final card = find.descendant(
          of: row,
          matching: find.byType(KMediaCard),
        );
        final material = tester.widget<Material>(
          find.descendant(of: card, matching: find.byType(Material)).first,
        );
        expect(
          (material.shape! as RoundedRectangleBorder).borderRadius,
          BorderRadius.zero,
        );
        final tinted = find.descendant(
          of: card,
          matching: find.byWidgetPredicate(
            (w) => w is Material && w.color == material.color,
          ),
        );
        expect(
          tester.getSize(tinted.first).width,
          tester.getSize(row).width,
          reason: '$size',
        );
      }
      // Lets go of what the rows of the first shell watched.
      await tester.pump();
    });
  });

  group('state', () {
    testWidgets('current row: equalizer and normal icon colours', (
      tester,
    ) async {
      await pump(tester);
      final scheme = Theme.of(tester.element(find.byType(QueueList)))
          .colorScheme;
      final rows = find.byType(QueueRow);
      // Only the playing row is current; the others carry the row fill.
      expect(_card(tester, rows.at(2)).current, isTrue);
      expect(_card(tester, rows.at(3)).current, isFalse);
      expect(_card(tester, rows.at(3)).filled, isTrue);
      expect(
        find.descendant(of: rows.at(2), matching: find.byType(KEqualizerIcon)),
        findsOneWidget,
      );
      expect(find.byType(KEqualizerIcon), findsOneWidget);
      final mark = tester.widget<KEqualizerIcon>(find.byType(KEqualizerIcon));
      expect(mark.mark, KPlayMark.playing);
      // The mark is the shared playing overlay: white on the scrim.
      expect(mark.color, Colors.white);
      final soft = scheme.onSurfaceVariant;
      final handle = find.descendant(
        of: rows.at(2),
        matching: find.byIcon(KIcons.dragHandle),
      );
      final more = find.descendant(
        of: rows.at(2),
        matching: find.byIcon(KIcons.moreVert),
      );
      expect(_iconColor(tester, handle), soft);
      final button = tester.widget<KIconButton>(
        find.ancestor(of: more, matching: find.byType(KIconButton)).first,
      );
      // The button reads the row's ink through KIconButtonColors, and its
      // glyph is drawn with it.
      expect(KIconButtonColors.maybeOf(tester.element(more))?.rest, soft);
      expect(_iconColor(tester, more), soft);
      expect(button.onPressed, isNotNull);
    });

    testWidgets('a paused current row shows the paused mark', (tester) async {
      await pump(tester, playing: false);
      expect(
        tester.widget<KEqualizerIcon>(find.byType(KEqualizerIcon)).mark,
        KPlayMark.paused,
      );
    });

    testWidgets('played rows are at half opacity, the others are not', (
      tester,
    ) async {
      await pump(tester);
      double opacityOf(int i) {
        final o = find.descendant(
          of: find.byType(QueueRow).at(i),
          matching: find.byType(AnimatedOpacity),
        );
        return tester.widget<AnimatedOpacity>(o.first).opacity;
      }

      expect(opacityOf(0), 0.5);
      expect(opacityOf(1), 0.5);
      expect(opacityOf(2), 1);
      expect(opacityOf(4), 1);
    });

    testWidgets('a row without its info is a skeleton of the same height', (
      tester,
    ) async {
      final never = _NeverLoader();
      await pump(tester, loader: never);
      final card = tester.widget<KMediaCard>(
        find.descendant(
          of: find.byType(QueueRow).first,
          matching: find.byType(KMediaCard),
        ),
      );
      expect(card.loading, isTrue);
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(QueueRow).first).height, rowExtent());
    });
  });

  group('handle and menu', () {
    for (final (name, size, window) in [
      ('mobile', QueueRowSize.mobile, const Size(400, 800)),
      ('desktop', QueueRowSize.desktop, _desktopWindow),
    ]) {
      testWidgets('$name: a tap on the handle does not play the row', (
        tester,
      ) async {
        final host = await pumpWithPlayer(tester, list(size), size: window);
        final entries = [for (final i in host.h.c.queueState.items) i.entryId];
        final before = host.h.engine.loads.length;
        await host.tap(
          tester,
          find.descendant(
            of: find.byType(QueueRow).at(3),
            matching: find.byType(ReorderableDragStartListener),
          ),
        );
        expect(host.h.c.queueState.currentItem!.entryId, entries[0]);
        expect(host.h.engine.loads.length, before);
        expect(menuCalls, isEmpty);
      });

      testWidgets('$name: hold the handle, then move: the row reorders', (
        tester,
      ) async {
        final host = await pumpWithPlayer(tester, list(size), size: window);
        final before = [for (final i in host.h.c.queueState.items) i.entryId];
        final handle = find.descendant(
          of: find.byType(QueueRow).at(3),
          matching: find.byType(ReorderableDragStartListener),
        );
        // The drop starts controller work: run it in the real zone.
        await tester.runAsync(() async {
          final g = await tester.startGesture(tester.getCenter(handle));
          await tester.pump(const Duration(milliseconds: 600));
          for (var i = 0; i < 10; i++) {
            await g.moveBy(Offset(0, -rowExtent() / 5));
            await tester.pump(const Duration(milliseconds: 16));
          }
          await g.up();
          for (var i = 0; i < 8; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          await host.h.settle();
        });
        await tester.pump();
        await settleIo(tester);
        expect(menuCalls, isEmpty);
        final after = [for (final i in host.h.c.queueState.items) i.entryId];
        expect(after, [
          before[0],
          before[3],
          before[1],
          before[2],
          before[4],
          before[5],
        ]);
      });
    }

    testWidgets(
      'desktop: a sideways mouse drag on the handle removes nothing',
      (tester) async {
        final host = await pumpWithPlayer(
          tester,
          list(QueueRowSize.desktop),
          size: _desktopWindow,
        );
        final before = [for (final i in host.h.c.queueState.items) i.entryId];
        final handle = find.descendant(
          of: find.byType(QueueRow).at(3),
          matching: find.byType(ReorderableDragStartListener),
        );
        await tester.runAsync(() async {
          final g = await tester.startGesture(
            tester.getCenter(handle),
            kind: PointerDeviceKind.mouse,
          );
          for (var i = 0; i < 10; i++) {
            await g.moveBy(const Offset(-60, 0));
            await tester.pump(const Duration(milliseconds: 16));
          }
          await g.up();
          for (var i = 0; i < 8; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          await host.h.settle();
        });
        await tester.pump();
        await settleIo(tester);
        final after = [for (final i in host.h.c.queueState.items) i.entryId];
        expect(after, before);
        expect(menuCalls, isEmpty);
      },
    );

    testWidgets('the mobile row exposes a long-press semantics action', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pump(tester);
      final node = tester.getSemantics(find.text('Song 3'));
      expect(
        node.getSemanticsData().hasAction(SemanticsAction.longPress),
        isTrue,
      );
      tester.semantics.performAction(
        find.semantics.byPredicate((n) => n.id == node.id),
        SemanticsAction.longPress,
      );
      await tester.pump();
      expect(menuCalls, hasLength(1));
      handle.dispose();
    });

    testWidgets('a long press on the row (mobile) opens the menu', (
      tester,
    ) async {
      await pump(tester);
      await tester.longPress(find.text('Song 3'));
      expect(menuCalls, hasLength(1));
      expect(menuCalls.single.at, isNotNull);
      expect(menuCalls.single.viaKeyboard, isFalse);
    });

    testWidgets('a long press on the handle does not open the menu', (
      tester,
    ) async {
      await pump(tester);
      await tester.longPress(
        find.descendant(
          of: find.byType(QueueRow).at(3),
          matching: find.byType(ReorderableDragStartListener),
        ),
      );
      expect(menuCalls, isEmpty);
    });

    group('desktop long press', () {
      Future<ProviderContainer> pumpDesktop(
        WidgetTester tester, {
        required bool withSelection,
      }) async {
        late ProviderContainer container;
        container = await pumpFakeQueue(
          tester,
          QueueList(
            size: QueueRowSize.desktop,
            menu: (context, item, info, at, {viaKeyboard = false}) =>
                menuCalls.add((at: at, viaKeyboard: viaKeyboard)),
            selection: withSelection
                ? QueueRowSelection(
                    isSelected: (id) => Provider<bool>(
                      (ref) => ref.watch(_picked.select((s) => s.contains(id))),
                    ),
                    selecting: Provider<bool>(
                      (ref) => ref.watch(_picked.select((s) => s.isNotEmpty)),
                    ),
                    onSelect: (item, {range = false}) =>
                        container.read(_picked.notifier).toggle(item.trackId),
                  )
                : null,
          ),
          view: fakeView(6, current: 2),
          size: _desktopWindow,
        );
        return container;
      }

      Future<void> mouseLongPress(WidgetTester tester, Finder at) async {
        final g = await tester.startGesture(
          tester.getCenter(at),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump(const Duration(milliseconds: 600));
        await g.up();
        await tester.pump();
      }

      testWidgets('selects, then toggles off, and opens no menu', (
        tester,
      ) async {
        final c = await pumpDesktop(tester, withSelection: true);
        await mouseLongPress(tester, find.text('Song 3'));
        expect(c.read(_picked), {TrackId(3)});
        await mouseLongPress(tester, find.text('Song 3'));
        expect(c.read(_picked), isEmpty);
        expect(menuCalls, isEmpty);
      });

      testWidgets('on the handle selects nothing', (tester) async {
        final c = await pumpDesktop(tester, withSelection: true);
        await mouseLongPress(
          tester,
          find.descendant(
            of: find.byType(QueueRow).at(3),
            matching: find.byType(ReorderableDragStartListener),
          ),
        );
        expect(c.read(_picked), isEmpty);
        expect(menuCalls, isEmpty);
      });

      testWidgets('without a selection hook does nothing', (tester) async {
        final c = await pumpDesktop(tester, withSelection: false);
        // Releasing in place would be a tap (it plays, and no player is
        // wired here): drag away after the hold so only the hold is tested.
        final g = await tester.startGesture(
          tester.getCenter(find.text('Song 3')),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump(const Duration(milliseconds: 600));
        await g.moveBy(const Offset(0, 300));
        await g.up();
        await tester.pump();
        expect(c.read(_picked), isEmpty);
        expect(menuCalls, isEmpty);
        expect(tester.takeException(), isNull);
      });
    });

    testWidgets('⋮ opens the menu at the button', (tester) async {
      await pump(tester);
      final more = find.descendant(
        of: find.byType(QueueRow).at(3),
        matching: find.byIcon(KIcons.moreVert),
      );
      await tester.tap(more);
      expect(menuCalls.single.viaKeyboard, isFalse);
      expect(menuCalls.single.at, tester.getCenter(more));
    });

    testWidgets('Enter on the focused ⋮ opens the menu with viaKeyboard', (
      tester,
    ) async {
      await pump(tester, size: QueueRowSize.desktop, window: _desktopWindow);
      // Row card, then ⋮.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(menuCalls.single.viaKeyboard, isTrue);
    });
  });

  group('text scale', () {
    for (final scale in [1.0, 1.5, 2.0]) {
      testWidgets('row height is the card extent at ×$scale', (tester) async {
        await pump(tester, textScale: ValueNotifier(scale));
        expect(
          tester.getSize(find.byType(QueueRow).first).height,
          rowExtent(scale),
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('no overflow at ×2 on a 360 dp wide window', (tester) async {
      await pump(
        tester,
        window: const Size(360, 640),
        textScale: ValueNotifier(2),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a scale change re-anchors the list and loads the window', (
      tester,
    ) async {
      final scale = ValueNotifier<double>(1);
      final loader = CountingLoader();
      await pump(
        tester,
        textScale: scale,
        loader: loader,
        rows: 200,
        current: 100,
      );
      ScrollController controller() => tester
          .widget<ReorderableListView>(find.byType(ReorderableListView))
          .scrollController!;
      expect(controller().offset, queueOffsetFor(100, rowExtent()));
      scale.value = 2;
      await tester.pump();
      await tester.pump();
      expect(controller().offset, queueOffsetFor(100, rowExtent(2)));
      final first = tester.getTopLeft(find.byType(QueueRow).first).dy;
      expect(first, lessThan(rowExtent(2)));
      expect(loader.loaded, contains(const TrackId(100)));
      final ids = [
        for (final e in find.byType(QueueRow).evaluate())
          (e.widget as QueueRow).item.entryId,
      ];
      expect(ids, contains(101));

      // The locate button targets the right row at the new scale.
      controller().jumpTo(0);
      await tester.pump(const Duration(milliseconds: 500));
      final locate = find.descendant(
        of: find.byType(QueueLocateButton),
        matching: find.byType(IconButton),
      );
      expect(locate, findsOneWidget);
      await tester.tap(locate);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(controller().offset, queueOffsetFor(100, rowExtent(2)));
    });
  });

  testWidgets('a track without an artist tag shows the unknown artist', (
    tester,
  ) async {
    await pump(tester, loader: _NoArtistLoader());
    expect(
      tester.widget<KMediaCard>(find.byType(KMediaCard).first).line2,
      'Unknown artist',
    );
  });

  group('lines', () {
    TrackInfo info({
      List<String> artists = const [],
      String artist = 'Solo',
      String? album,
      int? year,
    }) => TrackInfo(
      id: const TrackId(1),
      title: 't',
      artist: artist,
      artists: artists,
      album: album,
      year: year,
      status: TrackAvailability.present,
      relPath: 'a.mp3',
    );

    test('the artist line joins all artists', () {
      expect(trackArtistLine(info(artists: ['A', 'B', 'C'])), 'A, B, C');
      expect(trackArtistLine(info()), 'Solo');
    });

    test('no artist at all gives the unknown text, empty by default', () {
      final none = info(artist: '');
      expect(trackArtistLine(none), '');
      expect(trackArtistLine(none, unknown: 'Unknown'), 'Unknown');
      expect(trackArtistLine(info(), unknown: 'Unknown'), 'Solo');
    });

    test('an empty album gives no leading separator', () {
      expect(trackAlbumLine(info(album: '')), '');
      expect(trackAlbumLine(info(album: 'Al', year: 2020)), 'Al • 2020');
    });
  });
}

/// A loader whose infos never arrive: rows stay in their skeleton.
class _NeverLoader extends CountingLoader {
  @override
  Future<List<TrackInfo>> call(List<TrackId> ids) =>
      Completer<List<TrackInfo>>().future;
}

/// Loads tracks that carry no artist tag.
class _NoArtistLoader extends CountingLoader {
  @override
  Future<List<TrackInfo>> call(List<TrackId> ids) async => [
    for (final id in ids)
      TrackInfo(
        id: id,
        title: 'Song ${id.value}',
        status: TrackAvailability.present,
        relPath: 'a.mp3',
      ),
  ];
}
