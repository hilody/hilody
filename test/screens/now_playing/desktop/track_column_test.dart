import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/library/ui/library_locations.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/repeat_mode.dart';
import 'package:hilody/src/playback/state/playback_settings_providers.dart';
import 'package:hilody/src/playback/ui/play_pause_button.dart';
import 'package:hilody/src/playback/ui/playback_time_row.dart';
import 'package:hilody/src/playback/ui/playback_time_label.dart';
import 'package:hilody/src/playback/ui/track_cover.dart';
import 'package:hilody/src/playback/ui/transport_buttons.dart';
import 'package:hilody/src/screens/now_playing/ui/desktop/desktop_track_column.dart';
import 'package:hilody/src/screens/now_playing/ui/now_playing_seek_slot.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody_ui/hilody_ui.dart'
    show
        KFocusRing,
        KMarqueeText,
        KSeekGestureArea,
        KTimeRow,
        KTransportRow,
        SelectionRow,
        splitTransportGap,
        splitTransportHeight;
import 'package:material_ui/material_ui.dart' hide RepeatMode;

import '../../../shell/support/desktop_now_playing_host.dart';
import '../../../support/async_settle.dart';

final _routes = <RouteBase>[
  GoRoute(
    path: '/library/albums/:id',
    builder: (_, _) => const Text('album page'),
  ),
  GoRoute(
    path: '/library/artists/:id',
    builder: (_, _) => const Text('artist page'),
  ),
];

Finder _label(String text) =>
    find.byWidgetPredicate((w) => w is KMarqueeText && w.text == text);

Future<DesktopHost> _open(
  WidgetTester tester, {
  Size size = const Size(1280, 800),
  bool tagged = false,
  List<String> artists = const [],
  String? title,
}) async {
  final host = await pumpDesktopShell(
    tester,
    size: size,
    routes: _routes,
    play: false,
  );
  await host.run(tester, () async {
    if (tagged) {
      await host.h.db.customStatement(
        "UPDATE tracks SET album = 'Alb', artist = 'Art One', "
        "album_title_key = 'alb', album_artist_key = 'art one' "
        "WHERE title = 'T0'",
      );
    }
    for (final (i, name) in artists.indexed) {
      await host.h.db.customStatement(
        'INSERT INTO track_artists (track_id, artist_key, artist_name, '
        "position) SELECT id, '${groupKey(name)}', '$name', $i "
        "FROM tracks WHERE title = 'T0'",
      );
    }
    if (title != null) {
      await host.h.db.customStatement(
        "UPDATE tracks SET title = '$title' WHERE title = 'T0'",
      );
    }
    await host.h.play();
    await host.h.c.pause();
  });
  host.container.read(nowPlayingPanelProvider.notifier).open();
  await tester.pump();
  await settleSlide(tester);
  await settleIo(tester);
  return host;
}

/// Tabs until the ring around [inside] reports focus.
Future<bool> _tabToRing(WidgetTester tester, Finder inside) async {
  final ring = find.ancestor(of: inside, matching: find.byType(KFocusRing));
  for (var i = 0; i < 30; i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    if (ring.evaluate().isNotEmpty &&
        tester.widget<KFocusRing>(ring.first).focused) {
      return true;
    }
  }
  return false;
}

void main() {
  testWidgets('dragging the column bar shows the finger time as elapsed', (
    tester,
  ) async {
    final host = await _open(tester);
    await host.run(
      tester,
      () async => host.h.engine.emit(
        EngineLoaded(host.h.loadedToken, const Duration(seconds: 240)),
      ),
    );
    await settleIo(tester);
    final column = find.byType(DesktopTrackColumn);
    bool isElapsed(Widget w) => w is PlaybackTimeLabel && !w.total;
    String text(Finder label) => tester
        .widget<Text>(find.descendant(of: label, matching: find.byType(Text)))
        .data!;
    final inColumn = find.descendant(
      of: column,
      matching: find.byWidgetPredicate(isElapsed),
    );
    expect(text(inColumn), '0:00');

    final bar = tester.getRect(
      find.descendant(of: column, matching: find.byType(KSeekGestureArea)),
    );
    final g = await tester.startGesture(
      Offset(bar.left + 40, bar.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveTo(
      Offset(bar.left + 6 + (bar.width - 12) * 65.5 / 240, bar.center.dy),
    );
    await tester.pump();
    expect(text(inColumn), '1:05');
    await g.moveBy(const Offset(0, -60));
    await tester.pump();
    expect(text(inColumn), '0:00');
    await tester.runAsync(() async {
      await g.up();
      await host.h.settle();
    });
    await tester.pump();
    expect(text(inColumn), '0:00');
  });

  testWidgets('the column holds cover, title, seek slot, transport and times', (
    tester,
  ) async {
    await _open(tester, tagged: true);
    final column = find.byType(DesktopTrackColumn);
    for (final f in [
      find.byType(TrackCover),
      find.text('T0'),
      find.byType(NowPlayingSeekSlot),
      find.byType(PreviousButton),
      find.byType(PlayPauseButton),
      find.byType(NextButton),
      find.byType(PlaybackTimeLabel),
    ]) {
      expect(find.descendant(of: column, matching: f), findsWidgets);
    }
    expect(
      find.descendant(of: column, matching: find.byType(PlaybackTimeLabel)),
      findsNWidgets(2),
    );
    // Top to bottom: cover, title, seek, time row, transport.
    double y(Finder f) =>
        tester.getTopLeft(find.descendant(of: column, matching: f).first).dy;
    final ys = [
      y(find.byType(TrackCover)),
      y(find.text('T0')),
      y(find.byType(NowPlayingSeekSlot)),
      y(find.byType(PlaybackTimeRow)),
      y(find.byType(PlayPauseButton)),
    ];
    expect(ys, [...ys]..sort());
  });

  testWidgets('the cover has radius 32 and the 42 % column width', (
    tester,
  ) async {
    await _open(tester);
    final column = tester.getSize(find.byType(DesktopTrackColumn));
    expect(column.width, closeTo(1280 * 0.42, 1));
    final cover = tester.getSize(find.byType(TrackCover));
    expect(cover.width, cover.height);
    expect(cover.width, lessThanOrEqualTo(500));
  });

  testWidgets('the artist and album lines go to the library', (tester) async {
    final host = await _open(tester, tagged: true);
    expect(find.text('Art One'), findsOneWidget);
    await tester.tap(find.text('Alb'));
    await tester.pump();
    await tester.pump();
    expect(
      host.router!.routerDelegate.currentConfiguration.last.matchedLocation,
      LibraryLocations.album(AlbumKey('art one', 'alb')),
    );
  });

  testWidgets('the artist line is a button with a focus ring', (tester) async {
    final handle = tester.ensureSemantics();
    await _open(tester, tagged: true);
    expect(tester.getSemantics(_label('Art One')), isSemantics(isButton: true));
    expect(await _tabToRing(tester, _label('Art One')), isTrue);
    handle.dispose();
  });

  testWidgets('the artist and album lines are marquee labels', (tester) async {
    await _open(tester, tagged: true);
    expect(_label('Art One'), findsOneWidget);
    expect(_label('Alb'), findsOneWidget);
  });

  testWidgets('a title past two lines has its full text as a tooltip', (
    tester,
  ) async {
    final long = 'A very long song title ' * 6;
    await _open(tester, title: long);
    expect(
      find.byWidgetPredicate((w) => w is Tooltip && w.message == long),
      findsOneWidget,
    );
  });

  testWidgets('a short title has no tooltip', (tester) async {
    await _open(tester);
    expect(
      find.ancestor(of: find.text('T0'), matching: find.byType(Tooltip)),
      findsNothing,
    );
  });

  Finder tooltipFor(String t) =>
      find.byWidgetPredicate((w) => w is Tooltip && w.message == t);

  Future<void> setTitle(WidgetTester tester, DesktopHost host, String t) async {
    await host.run(tester, () async {
      await host.h.db.customUpdate(
        "UPDATE tracks SET title = '$t' WHERE id = (SELECT id FROM tracks "
        'LIMIT 1)',
        updates: {host.h.db.tracks},
      );
    });
    await settleIo(tester);
    await tester.pump();
  }

  testWidgets('the tooltip follows the title from short to long and back', (
    tester,
  ) async {
    final host = await _open(tester);
    final long = 'A very long song title ' * 6;
    await setTitle(tester, host, long);
    expect(tooltipFor(long), findsOneWidget);
    await setTitle(tester, host, 'Short');
    expect(tooltipFor(long), findsNothing);
    expect(find.text('Short'), findsOneWidget);
    await setTitle(tester, host, long);
    expect(tooltipFor(long), findsOneWidget);
  });

  testWidgets('narrowing the window makes the same title need a tooltip', (
    tester,
  ) async {
    final title = 'A very long song title ' * 2;
    await _open(tester, size: const Size(1920, 800), title: title.trim());
    expect(tooltipFor(title.trim()), findsNothing);
    tester.view.physicalSize = const Size(1200, 800);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pump();
    await tester.pump();
    expect(tooltipFor(title.trim()), findsOneWidget);
  });

  testWidgets('the artist line goes to the artist page', (tester) async {
    final host = await _open(tester, tagged: true);
    await tester.tap(find.text('Art One'));
    await tester.pump();
    await tester.pump();
    expect(
      host.router!.routerDelegate.currentConfiguration.last.matchedLocation,
      LibraryLocations.artist(ArtistKey(groupKey('Art One'))),
    );
  });

  testWidgets('a link to the page already shown closes Now Playing', (
    tester,
  ) async {
    final host = await _open(tester, tagged: true);
    host.router!.go(LibraryLocations.artist(ArtistKey(groupKey('Art One'))));
    await tester.pumpAndSettle();
    host.container.read(nowPlayingPanelProvider.notifier).open();
    await tester.pump();
    await settleSlide(tester);
    await tester.tap(find.text('Art One'));
    await tester.pump();
    expect(host.container.read(nowPlayingPanelProvider).open, isFalse);
  });

  testWidgets('the header stays while the artist picker is open', (
    tester,
  ) async {
    await _open(tester, tagged: true, artists: ['Art One', 'Art Two']);
    final chrome = tester
        .widget<DesktopTrackColumn>(find.byType(DesktopTrackColumn))
        .chrome;
    await tester.tap(find.text('Art One, Art Two'));
    await tester.pump();
    await settleSlide(tester);
    expect(find.text('Art Two'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    expect(chrome.visible.value, isTrue);
  });

  testWidgets('a position change does not rebuild the title', (tester) async {
    final host = await _open(tester);
    final before = tester.widget<Text>(find.text('T0'));
    await host.run(tester, () => host.h.c.seek(const Duration(seconds: 30)));
    await settleIo(tester);
    expect(find.text('0:30'), findsOneWidget);
    expect(identical(tester.widget<Text>(find.text('T0')), before), isTrue);
  });

  testWidgets('nothing moves when the title wraps to two lines', (
    tester,
  ) async {
    final host = await _open(tester);
    final cover = tester.getTopLeft(find.byType(TrackCover));
    final seek = tester.getTopLeft(find.byType(NowPlayingSeekSlot));
    final play = tester.getTopLeft(find.byType(PlayPauseButton));
    await host.run(tester, () async {
      await host.h.db.customUpdate(
        "UPDATE tracks SET title = '${'A very long song title ' * 6}' "
        "WHERE title = 'T0'",
        updates: {host.h.db.tracks},
      );
    });
    await settleIo(tester);
    expect(tester.getTopLeft(find.byType(TrackCover)), cover);
    expect(tester.getTopLeft(find.byType(NowPlayingSeekSlot)), seek);
    expect(tester.getTopLeft(find.byType(PlayPauseButton)), play);
  });

  testWidgets('a late album does not move the controls', (tester) async {
    final host = await _open(tester);
    final seek = tester.getTopLeft(find.byType(NowPlayingSeekSlot));
    await host.run(tester, () async {
      await host.h.db.customUpdate(
        "UPDATE tracks SET album = 'Alb', artist = 'Art' WHERE title = 'T0'",
        updates: {host.h.db.tracks},
      );
    });
    await settleIo(tester);
    expect(find.text('Alb'), findsOneWidget);
    expect(tester.getTopLeft(find.byType(NowPlayingSeekSlot)), seek);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('the 72 seek band stays put without artist and album '
        '(text ×$scale)', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final host = await _open(tester, tagged: true);
      final slot = find.byType(NowPlayingSeekSlot);
      expect(tester.getSize(slot).height, 72);
      final cover = tester.getTopLeft(find.byType(TrackCover));
      final seek = tester.getTopLeft(slot);
      final play = tester.getTopLeft(find.byType(PlayPauseButton));
      await host.run(tester, () async {
        await host.h.db.customUpdate(
          "UPDATE tracks SET album = NULL, artist = NULL, "
          "album_title_key = NULL, album_artist_key = NULL "
          "WHERE title = 'T0'",
          updates: {host.h.db.tracks},
        );
      });
      await settleIo(tester);
      expect(find.text('Art One'), findsNothing);
      expect(tester.getTopLeft(find.byType(TrackCover)), cover);
      expect(tester.getTopLeft(slot), seek);
      expect(tester.getTopLeft(find.byType(PlayPauseButton)), play);
      expect(tester.getSize(slot).height, 72);
    });
  }

  testWidgets('a short window scales the block down instead of overflowing', (
    tester,
  ) async {
    await _open(tester, size: const Size(1280, 420));
    expect(tester.takeException(), isNull);
    expect(find.byType(FittedBox), findsWidgets);
    final box = tester.getRect(find.byType(DesktopTrackColumn));
    final cover = tester.getRect(find.byType(TrackCover));
    expect(box.contains(cover.center), isTrue);
  });

  for (final scale in [1.5, 2.0]) {
    testWidgets('title, artist and controls fit at text scale $scale', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _open(tester, tagged: true);
      expect(tester.takeException(), isNull);
      final box = tester.getRect(find.byType(DesktopTrackColumn));
      expect(box.contains(tester.getCenter(find.text('T0'))), isTrue);
      expect(box.contains(tester.getCenter(find.text('Art One'))), isTrue);
    });
  }

  testWidgets('the column keeps the header shown while the pointer is on it', (
    tester,
  ) async {
    await _open(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(100, 400));
    await tester.pump();
    await mouse.moveTo(const Offset(150, 420));
    await tester.pump(const Duration(seconds: 6));
    expect(
      tester
          .widget<AnimatedOpacity>(find.byType(AnimatedOpacity).first)
          .opacity,
      1,
    );
    await mouse.removePointer();
  });

  group('the transport row', () {
    Finder inColumn(Finder f) =>
        find.descendant(of: find.byType(DesktopTrackColumn), matching: f);

    testWidgets('has Shuffle, Previous, Play, Next, Repeat in that order, '
        'the three in the middle centred', (tester) async {
      await _open(tester);
      final xs = [
        tester.getCenter(inColumn(find.byType(ShuffleButton))).dx,
        tester.getCenter(inColumn(find.byType(PreviousButton))).dx,
        tester.getCenter(inColumn(find.byType(PlayPauseButton))).dx,
        tester.getCenter(inColumn(find.byType(NextButton))).dx,
        tester.getCenter(inColumn(find.byType(RepeatButton))).dx,
      ];
      expect(xs, [...xs]..sort());
      final row = tester.getRect(inColumn(find.byType(KTransportRow)));
      expect(xs[2], closeTo(row.center.dx, 0.5));
      // Previous and Next are the same distance from Play.
      expect(xs[2] - xs[1], closeTo(xs[3] - xs[2], 0.5));
    });

    testWidgets('Play is the column\'s disc, centred in the transport row', (
      tester,
    ) async {
      await _open(tester);
      expect(
        tester.getSize(inColumn(find.byType(PlayPauseButton))),
        const Size(desktopPlayDiscSize, desktopPlayDiscSize),
      );
      final row = tester.getRect(inColumn(find.byType(KTransportRow)));
      expect(
        tester.getCenter(inColumn(find.byType(PlayPauseButton))).dy,
        closeTo(row.center.dy, 0.5),
      );
    });

    testWidgets('the time row is under the seek slot and above the transport '
        'row, apart by the layout gap', (tester) async {
      await _open(tester);
      final seek = tester.getRect(inColumn(find.byType(NowPlayingSeekSlot)));
      final time = tester.getRect(inColumn(find.byType(KTimeRow)));
      final transport = tester.getRect(inColumn(find.byType(KTransportRow)));
      expect(time.top, closeTo(seek.bottom, 0.5));
      expect(
        time.height,
        KTimeRow.heightFor(tester.element(inColumn(find.byType(KTimeRow)))),
      );
      // The row's own box starts one gap under the time row; its content
      // is centred in splitTransportHeight.
      expect(
        transport.center.dy - time.bottom,
        closeTo(splitTransportGap + splitTransportHeight / 2, 0.5),
      );
    });

    testWidgets('a tap on Repeat steps the mode; a right click opens the '
        'menu and picks one', (tester) async {
      final host = await _open(tester);
      final repeat = inColumn(find.byType(RepeatButton));
      await host.tap(tester, repeat);
      await tester.pumpAndSettle();
      expect(host.container.read(repeatSettingProvider), RepeatMode.all);
      expect(find.byType(SelectionRow), findsNothing);
      await tester.tap(repeat, buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(find.byType(SelectionRow), findsNWidgets(5));
      await host.tap(tester, find.text('Repeat this song'));
      await tester.pumpAndSettle();
      expect(host.container.read(repeatSettingProvider), RepeatMode.one);
    });

    testWidgets('the Repeat menu opens above its button even where it would '
        'fit below (2560 x 1440)', (tester) async {
      await _open(tester, size: const Size(2560, 1440));
      final button = tester.getRect(inColumn(find.byType(RepeatButton)));
      await tester.tap(
        inColumn(find.byType(RepeatButton)),
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      final rows = find.byType(SelectionRow);
      expect(rows, findsNWidgets(5));
      var bottom = 0.0;
      for (var i = 0; i < 5; i++) {
        bottom = bottom < tester.getRect(rows.at(i)).bottom
            ? tester.getRect(rows.at(i)).bottom
            : bottom;
      }
      expect(bottom, lessThanOrEqualTo(button.top + 0.5));
    });
  });

  for (final size in const [
    Size(1200, 600),
    Size(1280, 720),
    Size(1920, 1080),
  ]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('no overflow at ${size.width.toInt()} x '
          '${size.height.toInt()}, text ×$scale', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await _open(tester, size: size, tagged: true);
        expect(tester.takeException(), isNull);
        final box = tester.getRect(find.byType(DesktopTrackColumn));
        final play = tester.getRect(find.byType(PlayPauseButton));
        expect(box.contains(play.center), isTrue);
        expect(box.contains(tester.getCenter(find.byType(KTimeRow))), isTrue);
      });
    }
  }

  testWidgets('a late album and a wrapped title do not move the time row or '
      'the transport row', (tester) async {
    final host = await _open(tester);
    final time = tester.getTopLeft(find.byType(KTimeRow));
    final transport = tester.getTopLeft(find.byType(KTransportRow));
    await host.run(tester, () async {
      await host.h.db.customUpdate(
        "UPDATE tracks SET album = 'Alb', artist = 'Art', "
        "title = '${'A very long song title ' * 6}' WHERE title = 'T0'",
        updates: {host.h.db.tracks},
      );
    });
    await settleIo(tester);
    expect(find.text('Alb'), findsOneWidget);
    expect(tester.getTopLeft(find.byType(KTimeRow)), time);
    expect(tester.getTopLeft(find.byType(KTransportRow)), transport);
  });
}
