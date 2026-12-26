import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/extension/state/registry_entries.dart';
import 'package:hilody/src/library/domain/info/song_details.dart';
import 'package:hilody/src/library/ui/info/song_info_hero.dart';
import 'package:hilody/src/library/ui/info/song_info_skeleton.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/icon_button_finders.dart';
import 'song_info_fixtures.dart';
import 'song_info_harness.dart';

Finder get _page => find.byType(KOverlayPageScope);

/// Opens the info with a lyrics-like section above Audio whose height is
/// [lyricsHeight]; returns the page's scroll position.
Future<(InfoHarness, ValueNotifier<double>)> _openAt(
  WidgetTester tester, {
  String? group = 'audio',
  Size size = const Size(390, 600),
}) async {
  final height = ValueNotifier<double>(120);
  addTearDown(height.dispose);
  final h = await pumpInfo(tester, openIt: false, size: size, group: group);
  h.registry.addSongDetailSection(
    SongDetailSection(
      id: 'lyrics',
      order: 1,
      build: (_, id) => ValueListenableBuilder<double>(
        valueListenable: height,
        builder: (_, value, _) => SizedBox(height: value),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pump();
  h.details.add(fullDetails(id: 7));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return (h, height);
}

/// A few frames: each realignment lands on a frame, and a layout that
/// follows can ask for the next.
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump();
  }
}

ScrollPosition _scroll(WidgetTester tester) =>
    tester.state<ScrollableState>(find.byType(Scrollable).first).position;

/// Distance of the Audio title under the top of the list.
double _audioFromTop(WidgetTester tester) =>
    tester.getTopLeft(find.text('Audio')).dy -
    tester.getTopLeft(find.byType(ListView)).dy;

SemanticsOwner _semanticsOwner(WidgetTester tester) =>
    tester.renderObject(find.byType(Scrollable).first).owner!.semanticsOwner!;

/// The semantics node that offers scrolling down: what a screen reader drives.
SemanticsNode _scrollableNode(WidgetTester tester) {
  SemanticsNode? found;
  void visit(SemanticsNode n) {
    if (found != null) return;
    if (n.getSemanticsData().hasAction(SemanticsAction.scrollDown)) {
      found = n;
      return;
    }
    n.visitChildren((c) {
      visit(c);
      return found == null;
    });
  }

  visit(_semanticsOwner(tester).rootSemanticsNode!);
  return found!;
}

void main() {
  group('opening at a group', () {
    testWidgets(
      'stands at Audio and stays there while lyrics above fill late',
      (tester) async {
        final (_, height) = await _openAt(tester);
        expect(_scroll(tester).pixels, greaterThan(0));
        expect(_audioFromTop(tester), lessThan(40));
        height.value = 600;
        await _frames(tester);
        expect(_audioFromTop(tester), lessThan(40));
        // Much later: no timer ends it.
        await tester.pump(const Duration(seconds: 5));
        height.value = 1400;
        await _frames(tester);
        expect(_audioFromTop(tester), lessThan(40));
      },
    );

    testWidgets('a finger on the list ends it for good', (tester) async {
      final (_, height) = await _openAt(tester);
      final at = _scroll(tester).pixels;
      final g = await tester.startGesture(const Offset(200, 300));
      await g.up();
      await tester.pump();
      height.value = 900;
      await _frames(tester);
      expect(_scroll(tester).pixels, at);
    });

    testWidgets('a touchpad scroll is the user and is not undone', (
      tester,
    ) async {
      await _openAt(tester);
      final before = _scroll(tester).pixels;
      final g = await tester.createGesture(kind: PointerDeviceKind.trackpad);
      await g.panZoomStart(const Offset(200, 300));
      await g.panZoomUpdate(const Offset(200, 300), pan: const Offset(0, 150));
      await g.panZoomEnd();
      await _frames(tester);
      expect(_scroll(tester).pixels, lessThan(before));
    });

    testWidgets('a screen reader scroll is the user and is not undone', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _openAt(tester);
      final before = _scroll(tester).pixels;
      final node = _scrollableNode(tester);
      _semanticsOwner(tester)
          .performAction(node.id, SemanticsAction.scrollDown);
      await _frames(tester);
      expect(_scroll(tester).pixels, lessThan(before));
      semantics.dispose();
    });

    testWidgets('a key press ends it for good', (tester) async {
      final (_, height) = await _openAt(tester);
      final at = _scroll(tester).pixels;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      height.value = 900;
      await _frames(tester);
      final after = _scroll(tester).pixels;
      await _frames(tester);
      height.value = 1500;
      await _frames(tester);
      expect(_scroll(tester).pixels, after);
      expect(after, greaterThanOrEqualTo(at));
    });

    testWidgets('an unknown group stays at the top', (tester) async {
      final (_, height) = await _openAt(tester, group: 'nope');
      height.value = 900;
      await _frames(tester);
      expect(_scroll(tester).pixels, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('no group given stays at the top', (tester) async {
      await _openAt(tester, group: null);
      expect(_scroll(tester).pixels, 0);
    });

    testWidgets('in the desktop box it stands at the group too', (
      tester,
    ) async {
      final (_, height) = await _openAt(tester, size: const Size(1300, 600));
      final scope = tester.widget<KOverlayPageScope>(_page);
      expect(scope.kind, KOverlayKind.box);
      height.value = 900;
      await _frames(tester);
      expect(_audioFromTop(tester), lessThan(40));
    });
  });

  group('loading, gone and error', () {
    testWidgets('loading shows six still bars', (tester) async {
      await pumpInfo(tester);
      expect(find.byType(SongInfoSkeleton), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(SongInfoSkeleton),
          matching: find.byType(DecoratedBox),
        ),
        findsNWidgets(SongInfoSkeleton.bars),
      );
      // A bar that kept moving would time pumpAndSettle out.
      await tester.pumpAndSettle();
      // The eye is dimmed until the details are there.
      expect(
        iconButtonAround(tester, find.byIcon(KIcons.eye)).enabled,
        isFalse,
      );
    });

    testWidgets('the bars grow with the text size', (tester) async {
      await pumpInfo(tester);
      double height() =>
          tester.getSize(find.byType(KSkeletonLine).first).height;
      final before = height();
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      await tester.pump();
      expect(height(), moreOrLessEquals(before * 2));
    });

    testWidgets('the bars fit a low window at 200 % text', (tester) async {
      await pumpInfo(tester, size: const Size(590, 360), textScale: 2);
      expect(find.byType(SongInfoSkeleton), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a song that is gone says so and Back closes the page', (
      tester,
    ) async {
      final h = await pumpInfo(tester);
      h.details.add(null);
      await tester.pump();
      expect(find.text('This is no longer in your library.'), findsOneWidget);
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(_page, findsNothing);
      await h.opened;
    });

    testWidgets('a read error shows the load-failed message', (tester) async {
      final h = await pumpInfo(tester);
      h.details.addError(StateError('boom'));
      await tester.pump();
      expect(find.text('Could not read the song info'), findsOneWidget);
      // The mockup draws no Back button for a failed read.
      expect(find.text('Back'), findsNothing);
    });

    testWidgets('a song that goes away while open turns into the message', (
      tester,
    ) async {
      final h = await pumpInfo(tester, initial: fullDetails(id: 7));
      expect(find.text('Ballad'), findsOneWidget);
      h.details.add(null);
      await tester.pump();
      expect(find.text('Ballad'), findsNothing);
      expect(find.text('This is no longer in your library.'), findsOneWidget);
    });
  });

  group('a full song', () {
    testWidgets('page: bar title, hero first, groups in order', (tester) async {
      await pumpInfo(tester, initial: fullDetails(id: 7));
      expect(find.text('Song info'), findsWidgets);
      expect(find.byType(SongInfoHero), findsOneWidget);
      final heading = find.descendant(
        of: find.byType(SongInfoHero),
        matching: find.text('Ngày chưa giông bão'),
      );
      expect(
        tester.widget<Text>(heading).style!.fontSize,
        Theme.of(tester.element(heading)).textTheme.titleLarge!.fontSize,
      );
      for (final t in ['Tags', 'Audio', 'File', 'Yours']) {
        expect(find.text(t), findsOneWidget);
      }
      expect(find.text('Ngày chưa giông bão'), findsWidgets);
      expect(link('Bùi Lan Hương'), findsNWidgets(2)); // artist + album artist
      expect(link('Phan Mạnh Quỳnh'), findsOneWidget);
      expect(link('Ballad'), findsOneWidget);
      // No edit button anywhere.
      expect(find.byIcon(KIcons.edit), findsNothing);
    });

    for (final inset in [0.0, 24.0, 48.0]) {
      testWidgets('page: the end of the list clears a $inset dp system bar', (
        tester,
      ) async {
        tester.view.padding = FakeViewPadding(bottom: inset);
        tester.view.viewPadding = FakeViewPadding(bottom: inset);
        await pumpInfo(
          tester,
          initial: fullDetails(id: 7),
          size: const Size(390, 600),
        );
        final list = find.byType(ListView);
        final position = tester
            .state<ScrollableState>(
              find.descendant(of: list, matching: find.byType(Scrollable)),
            )
            .position;
        // The extent is an estimate until the rows near the end are built.
        for (var i = 0; i < 3; i++) {
          position.jumpTo(position.maxScrollExtent);
          await tester.pumpAndSettle();
        }
        final listBottom = tester.getRect(list).bottom;
        final lastRow = tester.getRect(find.byType(KInfoGroup).last).bottom;
        // 24 dp of its own plus the system bar.
        expect(lastRow, closeTo(listBottom - 24 - inset, 0.5));
      });
    }

    testWidgets('a wide window shows a box with the hero in its head', (
      tester,
    ) async {
      await pumpInfo(
        tester,
        initial: fullDetails(id: 7),
        size: const Size(800, 2600),
      );
      final scope = tester.widget<KOverlayPageScope>(_page);
      expect(scope.kind, KOverlayKind.box);
      expect(find.byType(SongInfoHero), findsOneWidget);
      final heading = find.descendant(
        of: find.byType(SongInfoHero),
        matching: find.text('Ngày chưa giông bão'),
      );
      final style = tester.widget<Text>(heading).style!;
      expect(
        style.fontSize,
        Theme.of(tester.element(heading)).textTheme.titleMedium!.fontSize,
      );
      expect(style.fontWeight, FontWeight.w700);
    });

    testWidgets('a section from the registry sits right after Tags', (
      tester,
    ) async {
      final h = await pumpInfo(tester, openIt: false);
      h.registry.addSongDetailSection(
        SongDetailSection(
          id: 'lyrics',
          order: 1,
          build: (_, id) => Text('section for $id'),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      h.details.add(fullDetails(id: 7));
      await tester.pump(const Duration(milliseconds: 300));
      final section = tester.getTopLeft(find.text('section for 7')).dy;
      expect(section, greaterThan(tester.getTopLeft(find.text('Tags')).dy));
      expect(section, lessThan(tester.getTopLeft(find.text('Audio')).dy));
    });

    testWidgets('200 % text does not overflow', (tester) async {
      await pumpInfo(tester, initial: fullDetails(id: 7), textScale: 2);
      await tester.drag(find.byType(ListView), const Offset(0, -3000));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('empty fields and the eye', () {
    testWidgets('hidden by default, shown on toggle, remembered', (
      tester,
    ) async {
      final h = await pumpInfo(tester, initial: bareDetails());
      expect(find.text('Composer'), findsNothing);
      expect(find.text('Unknown'), findsNothing);
      final eye = byIconButton('Show 20 empty fields');
      expect(eye, findsOneWidget);
      await tester.tap(eye);
      await tester.pump();
      expect(find.text('Composer'), findsOneWidget);
      expect(find.text('Unknown'), findsWidgets);
      expect(byIconButton('Hide empty fields'), findsOneWidget);
      expect(h.settings.read('library.song_info_show_empty'), isTrue);
    });

    testWidgets('a full song has nothing to show: the eye is dimmed', (
      tester,
    ) async {
      await pumpInfo(tester, initial: fullDetails(id: 7));
      final eye = iconButtonAround(tester, find.byIcon(KIcons.eye));
      expect(eye.enabled, isFalse);
      expect(eye.tooltip, 'No empty fields');
    });
  });

  group('notices', () {
    testWidgets('a file with no tags says so', (tester) async {
      await pumpInfo(tester, initial: bareDetails());
      expect(find.text('This file has almost no tags'), findsOneWidget);
      expect(find.textContaining('Edit tags in the song menu'), findsOneWidget);
    });

    testWidgets('a tag read error', (tester) async {
      await pumpInfo(
        tester,
        initial: fullDetails(id: 7, scanError: 'bad frame'),
      );
      expect(find.text('Tags could not be read'), findsOneWidget);
      // The reader's own message is not shown to the user.
      expect(find.textContaining('bad frame'), findsNothing);
      expect(find.textContaining('damaged'), findsOneWidget);
    });

    testWidgets(
      'a missing file: notice, struck path, folder buttons dimmed, copy works',
      (tester) async {
        final h = await pumpInfo(
          tester,
          initial: fullDetails(
            id: 7,
            status: SongFileStatus.missing,
            missingSince: DateTime(2026, 11, 12, 8, 30).millisecondsSinceEpoch,
          ),
          size: const Size(1300, 2600),
        );
        expect(find.text('File not found'), findsNWidgets(2)); // notice + path
        expect(find.textContaining('Missing since'), findsOneWidget);
        final path = tester.widget<SelectableText>(
          find.byWidgetPredicate(
            (w) => w is SelectableText && w.data!.endsWith('01 - Song.flac'),
          ),
        );
        expect(path.style!.decoration, TextDecoration.lineThrough);
        expect(
          iconButtonAround(tester, find.byIcon(KIcons.folders)).enabled,
          isFalse,
        );
        expect(
          iconButtonAround(tester, find.byIcon(KIcons.folderOpen)).enabled,
          isFalse,
        );
        expect(
          iconButtonAround(tester, find.byIcon(KIcons.copy).first).enabled,
          isTrue,
        );
        expect(h.fileManager.revealed, isEmpty);
      },
    );

    testWidgets('the file goes missing while the page is open', (tester) async {
      final h = await pumpInfo(tester, initial: fullDetails(id: 7));
      expect(find.text('File not found'), findsNothing);
      h.details.add(
        fullDetails(id: 7, status: SongFileStatus.missing, missingSince: 5),
      );
      await tester.pump();
      expect(find.text('File not found'), findsNWidgets(2));
    });
  });

  testWidgets('Esc closes the page', (tester) async {
    final h = await pumpInfo(tester, initial: fullDetails(id: 7));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_page, findsNothing);
    await h.opened;
  });
}
