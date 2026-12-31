import 'package:hilody/src/library/domain/ask_ai_target.dart';
import 'package:hilody/src/library/ui/menus/ask_ai_entry.dart';
import 'package:hilody/src/library/state/track_search_provider.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/ui/menus/song_lyrics_entry.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/lyrics/ui/lyrics_source_button.dart';
import 'package:hilody/src/lyrics/ui/song_lyrics_entry_impl.dart';
import 'package:hilody/src/lyrics/ui/translation/translate_pill.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/state/sleep_timer_provider.dart';
import 'package:hilody/src/playback/ui/transport_buttons.dart';
import 'package:hilody/src/playback/ui/sound/sound_button.dart';
import 'package:hilody/src/playback/ui/sound/sound_body.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/state/playback_settings_providers.dart';
import 'package:hilody/src/screens/now_playing/ui/desktop/desktop_now_playing_header.dart';
import 'package:hilody/src/screens/now_playing/ui/favorite_button.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../playback/ui/sound/sound_test_host.dart'
    show watchDesktopSilence;
import '../../../support/blocks_all_ai_source_filter.dart';
import '../../../support/icon_button_finders.dart';
import '../support/song_menu_pump.dart';

import 'package:material_ui/material_ui.dart';

import '../../../lyrics/ui/lyrics_ui_host.dart' show syncedLyrics;
import '../../../playback/ui/sleep_timer/sleep_timer_modal_host.dart';
import '../../../shell/support/desktop_now_playing_host.dart';

class _NoAsk implements AskAiEntry {
  @override
  Future<void> ask(BuildContext context, AskAiTarget target) async {}
}

/// The playing song has file lyrics, so the source button is enabled.
List<Override> _lyricsOverrides() => [
  playingLyricsProvider.overrideWithValue(
    PlayingLyrics(
      entryId: 1,
      trackId: const TrackId(1),
      lyrics: LyricsShown(syncedLyrics(2)),
    ),
  ),
  trackLyricsProvider.overrideWith((ref, id) => LyricsShown(syncedLyrics(2))),
];

Future<DesktopHost> _open(
  WidgetTester tester, {
  Size size = const Size(1280, 800),
  int queueTracks = 7,
  bool withChat = false,
  List<Override> extra = const [],
}) async {
  final host = await pumpDesktopShell(
    tester,
    size: size,
    withChat: withChat,
    overrides: [
      sleepTimerProvider.overrideWith(FakeSleepTimer.new),
      ...sleepEstimates(queueTracks: queueTracks),
      ..._lyricsOverrides(),
      songLyricsEntryProvider.overrideWithValue(const LyricsSongEntry()),
      ...extra,
    ],
  );
  host.container.read(nowPlayingPanelProvider.notifier).open();
  await tester.pump();
  await settleSlide(tester);
  return host;
}

/// Taps ⋮ and lets the menu load and open (its data comes from the database).
Future<void> _openMore(WidgetTester tester) async {
  await tester.tap(
    find.ancestor(
      of: find.descendant(
        of: find.byType(DesktopNowPlayingHeader),
        matching: find.byIcon(KIcons.moreVert),
      ),
      matching: find.byType(KIconButton),
    ),
  );
  await menuLoads(tester);
}

double _headerOpacity(WidgetTester tester) => tester
    .widget<AnimatedOpacity>(
      find
          .ancestor(
            of: byIconButton('Minimise'),
            matching: find.byType(AnimatedOpacity),
          )
          .first,
    )
    .opacity;

double _x(WidgetTester tester, Finder f) => tester.getCenter(f.first).dx;

Finder _in(Finder inside, Finder f) => find.descendant(of: inside, matching: f);

void main() {
  final header = find.byType(DesktopNowPlayingHeader);

  final sound = find.byType(SoundButton);
  final speaker = _in(sound, find.byType(KIconButton));
  final slider = _in(sound, find.byType(KSlider));
  final panel = find.byType(SoundBody);

  Future<TestGesture> hover(WidgetTester tester) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(speaker));
    await tester.pump();
    return mouse;
  }

  testWidgets(
    'speaker stays still through reveal, 300 ms crossings and dismissal',
    (tester) async {
      final host = await _open(tester);
      await host.run(tester, () => host.h.c.setVolume(80));
      expect(tester.widget<KIconButton>(speaker).tooltip, 'Volume 80 %');
      expect(slider, findsNothing);
      final origin = tester.getRect(speaker);
      final mouse = await hover(tester);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        expect(tester.getRect(speaker), origin);
      }
      expect(tester.getSize(slider).width, 84);
      expect(tester.getTopLeft(slider).dx, origin.right);
      expect(
        tester
            .widget<TooltipVisibility>(
              _in(sound, find.byType(TooltipVisibility)),
            )
            .visible,
        isFalse,
      );
      final away = tester.getBottomRight(header) + const Offset(-8, 60);
      for (final target in [slider, speaker]) {
        await mouse.moveTo(away);
        await tester.pump(const Duration(milliseconds: 299));
        expect(slider, findsOneWidget);
        await mouse.moveTo(tester.getCenter(target));
        await tester.pump(const Duration(seconds: 4));
        expect(slider, findsOneWidget);
        expect(_headerOpacity(tester), 1);
      }
      await mouse.moveTo(away);
      await tester.pump(const Duration(milliseconds: 300));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        expect(tester.getRect(speaker), origin);
      }
      expect(slider, findsNothing);
      expect(
        tester
            .widget<TooltipVisibility>(
              _in(sound, find.byType(TooltipVisibility)),
            )
            .visible,
        isTrue,
      );
      await tester.pump(const Duration(seconds: 4));
      expect(_headerOpacity(tester), 0);
    },
  );

  for (final cancel in [true, false]) {
    testWidgets(
      'volume drag outside keeps header and track until ${cancel ? 'cancel' : 'release'} plus 300 ms',
      (tester) async {
        final host = await _open(tester);
        final mouse = await hover(tester);
        await tester.pump(KMotion.fast);
        await host.run(tester, () async {
          await mouse.down(tester.getCenter(slider));
          await mouse.moveTo(const Offset(500, 450));
        });
        await tester.pump(const Duration(seconds: 5));
        expect(slider, findsOneWidget);
        expect(_headerOpacity(tester), 1);
        expect(
          tester.widget<DesktopNowPlayingHeader>(header).chrome.isHeld,
          isTrue,
        );
        if (cancel) {
          await mouse.cancel();
        } else {
          await mouse.up();
        }
        await tester.pump(const Duration(milliseconds: 299));
        expect(slider, findsOneWidget);
        expect(
          tester.widget<DesktopNowPlayingHeader>(header).chrome.isHeld,
          isFalse,
        );
        await tester.pump(const Duration(milliseconds: 1));
        await tester.pump(KMotion.fast);
        expect(slider, findsNothing);
      },
    );
  }

  testWidgets(
    'right click mutes and pauses, wheel on either control steps from the prior level',
    (tester) async {
      final host = await _open(tester);
      await watchDesktopSilence(tester, host);
      await host.run(tester, () async {
        await host.h.c.setVolume(60);
        await host.h.c.playPause();
      });
      expect(host.h.c.intent, PlayIntent.playing);
      await host.run(
        tester,
        () => tester.tap(speaker, buttons: kSecondaryButton),
      );
      expect(host.h.c.intent, PlayIntent.paused);
      expect(host.container.read(volumeSettingProvider), 0);
      expect(tester.widget<KIconButton>(speaker).tooltip, 'Volume muted');
      expect(panel, findsNothing);
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      Future<void> wheel(Finder over, double dy) async {
        await host.run(tester, () async {
          await tester.sendEventToBinding(
            pointer.hover(tester.getCenter(over)),
          );
          await tester.sendEventToBinding(pointer.scroll(Offset(0, dy)));
        });
        await tester.pump(KMotion.fast);
      }

      await wheel(speaker, -40);
      expect(host.container.read(volumeSettingProvider), 65);
      await wheel(slider, 40);
      expect(host.container.read(volumeSettingProvider), 60);
    },
  );

  testWidgets(
    'click hides the track, pins Sound under the button, second click closes',
    (tester) async {
      await _open(tester);
      await hover(tester);
      await tester.pump(KMotion.fast);
      final anchor = tester.getRect(speaker);
      await tester.tap(speaker);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 4));
      expect(_headerOpacity(tester), 1);
      expect(slider, findsNothing);
      expect(tester.getTopLeft(panel), anchor.bottomLeft + const Offset(0, 4));
      expect(
        tester
            .widgetList<KFocusRing>(_in(panel, find.byType(KFocusRing)))
            .any((r) => r.visible),
        isFalse,
      );
      await tester.tapAt(anchor.center);
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
      expect(
        tester.widget<SoundButton>(sound).focusNode.hasPrimaryFocus,
        isTrue,
      );
    },
  );

  for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
    testWidgets(
      '${key.keyLabel} opens Sound on the volume slider, Esc returns to the button',
      (tester) async {
        final host = await _open(tester);
        final focus = tester.widget<SoundButton>(sound).focusNode;
        focus.requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        expect(
          tester.getSemantics(_in(panel, find.byType(KSlider)).first),
          isSemantics(isSlider: true, isFocused: true),
        );
        expect(host.h.c.intent, PlayIntent.paused);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(panel, findsNothing);
        expect(focus.hasPrimaryFocus, isTrue);
      },
    );
  }

  testWidgets(
    'speed pill anchors Sound, resetting speed leaves the panel still and returns to the speaker',
    (tester) async {
      final host = await _open(tester);
      final pill = _in(header, find.byType(KPill));
      expect(pill, findsNothing);
      await host.run(tester, () => host.h.c.setSpeed(1.25));
      expect(tester.widget<KPill>(pill).label, '1.25×');
      final anchor = tester.getRect(pill);
      expect(
        anchor.left,
        greaterThan(_x(tester, _in(header, find.byIcon(KIcons.sleepTimer)))),
      );
      expect(anchor.right, lessThanOrEqualTo(tester.getTopLeft(speaker).dx));
      tester.widget<KPill>(pill).focusNode!.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      final corner = tester.getTopLeft(panel);
      expect(corner, anchor.bottomLeft + const Offset(0, 4));
      await host.tap(tester, _in(panel, find.byType(KChip)).at(1));
      await tester.pumpAndSettle();
      expect(pill, findsNothing);
      expect(tester.getTopLeft(panel), corner);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(
        tester.widget<SoundButton>(sound).focusNode.hasPrimaryFocus,
        isTrue,
      );
    },
  );

  testWidgets(
    '1200 with chat, 200 percent text, speed pill and hover track fits',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final host = await _open(
        tester,
        size: const Size(1200, 800),
        withChat: true,
      );
      await host.run(tester, () => host.h.c.setSpeed(1.25));
      final mouse = await hover(tester);
      await tester.pump(KMotion.fast);
      expect(find.text('New conversation'), findsOneWidget);
      expect(_in(header, find.byType(KPill)), findsOneWidget);
      expect(tester.getSize(slider).width, inInclusiveRange(48, 84));
      expect(tester.takeException(), isNull);
      (host.container.read(sleepTimerProvider.notifier) as FakeSleepTimer).set(
        runningEndOf(SleepTimerMode.endOfQueue),
      );
      await tester.pump();
      await mouse.moveTo(tester.getCenter(speaker));
      await tester.pump(KMotion.fast);
      expect(_in(header, find.byType(KPill)), findsNWidgets(2));
      expect(tester.getSize(slider).width, inInclusiveRange(48, 84));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('left: close, view button | favourite, sleep timer, volume; '
      'right: playlist, lyrics source, translate, more', (tester) async {
    await _open(tester);
    final xs = [
      _x(tester, _in(header, find.byIcon(KIcons.collapse))),
      _x(tester, _in(header, find.byIcon(KIcons.sidebarCover))),
      _x(tester, _in(header, find.byType(FavoriteButton))),
      _x(tester, _in(header, find.byIcon(KIcons.sleepTimer))),
      _x(tester, _in(header, find.byType(SoundButton))),
      _x(tester, _in(header, find.byIcon(KIcons.playlistAdd))),
      _x(tester, _in(header, find.byType(LyricsSourceButton))),
      _x(tester, _in(header, find.text('Translate'))),
      _x(tester, _in(header, find.byIcon(KIcons.moreVert))),
    ];
    expect(xs, [...xs]..sort());
    // The two groups are apart: the volume ends well before the playlist.
    final volumeEnd = tester.getTopRight(_in(header, find.byType(SoundButton)));
    final playlist = tester.getTopLeft(
      _in(header, find.byIcon(KIcons.playlistAdd)),
    );
    expect(playlist.dx, greaterThan(volumeEnd.dx));
  });

  testWidgets('Tab walks the header in its screen order', (tester) async {
    await _open(tester);
    Focus.of(tester.element(_in(header, find.byIcon(KIcons.collapse))))
        .requestFocus();
    await tester.pump();
    final xs = <double>[];
    double focusedX() {
      final box =
          FocusManager.instance.primaryFocus!.context!.findRenderObject()!
              as RenderBox;
      return box.localToGlobal(box.size.center(Offset.zero)).dx;
    }

    final headerRight = tester.getRect(header).right;
    xs.add(focusedX());
    // Close, view button, heart, sleep, sound, playlist, lyrics
    // source, translate, more: nine stops (the hidden slider is skipped), all inside the header.
    for (var i = 0; i < 8; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      xs.add(focusedX());
    }
    expect(xs, [...xs]..sort());
    expect(xs.last, lessThan(headerRight));
    expect(
      xs.last,
      closeTo(_x(tester, _in(header, find.byIcon(KIcons.moreVert))), 1),
    );
  });

  testWidgets(
    'the lyrics source button sits after playlist, before Translate',
    (tester) async {
      await _open(tester);
      final xs = [
        _x(tester, _in(header, find.byIcon(KIcons.playlistAdd))),
        _x(tester, _in(header, find.byType(LyricsSourceButton))),
        _x(tester, _in(header, find.text('Translate'))),
      ];
      expect(xs, [...xs]..sort());
      final button = tester.widget<KIconButton>(
        find.descendant(
          of: find.byType(LyricsSourceButton),
          matching: find.byType(KIconButton),
        ),
      );
      expect(button.tooltip, startsWith('Lyrics in tag · Synced (L)'));
      expect(button.tooltip, contains('Right-click'));
    },
  );

  testWidgets('there is no Shuffle and no Repeat in the header', (
    tester,
  ) async {
    await _open(tester);
    expect(_in(header, find.byType(RepeatButton)), findsNothing);
    expect(_in(header, find.byType(ShuffleButton)), findsNothing);
    expect(_in(header, find.byIcon(KIcons.shuffle)), findsNothing);
  });

  testWidgets('the sleep timer and the translate pill are live entries', (
    tester,
  ) async {
    await _open(tester);
    final button = tester.widget<KIconButton>(byIconButton('Sleep timer'));
    expect(button.onPressed, isNotNull);
    // The song has lyrics: the pill is enabled, no "Coming soon" anywhere.
    expect(
      tester
          .widget<InkWell>(
            find.descendant(
              of: find.byType(TranslatePill),
              matching: find.byType(InkWell),
            ),
          )
          .onTap,
      isNotNull,
    );
    expect(find.textContaining('Coming soon'), findsNothing);
  });

  testWidgets('a running timer shows its pill in the header, not the icon', (
    tester,
  ) async {
    final host = await _open(tester);
    (host.container.read(sleepTimerProvider.notifier) as FakeSleepTimer).set(
      runningMinutes(),
    );
    await tester.pump();
    expect(_in(header, find.byIcon(KIcons.sleepTimer)), findsNothing);
    final pill = tester.widget<KPill>(_in(header, find.byType(KPill)));
    expect(pill.label, '23:41');
    expect(pill.placement, KPillPlacement.standard);
    // Between the heart and the volume.
    final x = _x(tester, _in(header, find.byType(KPill)));
    expect(
      x,
      greaterThan(_x(tester, _in(header, find.byType(FavoriteButton)))),
    );
    expect(x, lessThan(_x(tester, _in(header, find.byType(SoundButton)))));
  });

  testWidgets('the longest end-of-queue value fits the header at 1200 wide', (
    tester,
  ) async {
    final host = await _open(
      tester,
      size: const Size(1200, 800),
      queueTracks: 1234,
    );
    (host.container.read(sleepTimerProvider.notifier) as FakeSleepTimer).set(
      runningEndOf(SleepTimerMode.endOfQueue),
    );
    await tester.pump();
    expect(
      tester.widget<KPill>(_in(header, find.byType(KPill))).label,
      '1234 tracks',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Ask AI is off, with its reason, on a song kept from the AI', (
    tester,
  ) async {
    await _open(
      tester,
      extra: [
        askAiEntryProvider.overrideWithValue(_NoAsk()),
        aiSourceFilterProvider.overrideWithValue(
          const BlocksAllAiSourceFilter(),
        ),
      ],
    );
    final button = tester.widget<KIconButton>(
      _in(
        header,
        find.ancestor(
          of: find.byIcon(KIcons.ai),
          matching: find.byType(KIconButton),
        ),
      ),
    );
    expect(button.onPressed, isNull);
    expect(button.tooltip, contains('does not allow'));
    final semantics = tester.ensureSemantics();
    await tester.pump();
    expect(
      find.bySemanticsLabel(RegExp('Ask AI.*does not allow')),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('the header is 64 dp tall', (tester) async {
    await _open(tester);
    expect(tester.getSize(header).height, 64);
  });

  testWidgets('the ⋮ opens the song menu of the playing song as a dialog', (
    tester,
  ) async {
    await _open(tester);
    await _openMore(tester);
    final ys = [
      for (final l in [
        'Translate lyrics…',
        'Go to folder',
        'Copy',
        'Edit song info',
        'Remove from library',
        'Playlist',
      ])
        tester.getTopLeft(find.text(l)).dy,
    ];
    expect(ys, [...ys]..sort());
    expect(find.text('Select'), findsNothing);
    expect(find.text('Play next'), findsNothing);
    expect(find.text('Track info'), findsNothing);
    expect(find.text('Visual effects'), findsNothing);
    expect(find.byType(ProBadge), findsNothing);
    expect(find.text('Hide lyrics'), findsNothing);
    expect(find.text('Lyrics in Now Playing…'), findsNothing);
    expect(find.text('Advanced'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(Dialog),
        matching: byIconButton('Add to favorites'),
      ),
      findsOneWidget,
    );
    final xs = [
      for (final label in ['Playlist', 'Sleep', 'Lyrics'])
        tester
            .getCenter(
              find.descendant(
                of: find.byType(KMenuActionBar),
                matching: find.text(label),
              ),
            )
            .dx,
    ];
    expect(xs, [...xs]..sort());
    // The header is the playing song's.
    expect(find.text('T0'), findsWidgets);
    expect(find.byType(Dialog), findsOneWidget);
  });

  testWidgets('the sleep timer tile is live and ticks', (tester) async {
    final host = await _open(tester);
    await _openMore(tester);
    final timer =
        host.container.read(sleepTimerProvider.notifier) as FakeSleepTimer;
    timer.set(runningMinutes());
    await tester.pump();
    expect(byMenuAction('Sleep timer · 23:41 left'), findsOneWidget);
    timer.set(
      runningMinutes(remaining: const Duration(minutes: 23, seconds: 40)),
    );
    await tester.pump();
    expect(byMenuAction('Sleep timer · 23:40 left'), findsOneWidget);
  });

  testWidgets('the header stays shown while the menu is open and hides after '
      'it is dismissed without a choice', (tester) async {
    await _open(tester);
    await _openMore(tester);
    await tester.pump(const Duration(seconds: 6));
    expect(_headerOpacity(tester), 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Sleep'), findsNothing);
    // The pin is given back: the header hides after the usual stillness.
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 300));
    expect(_headerOpacity(tester), 0);
  });

  testWidgets('the More menu sleep item pins the header, retreats to the menu '
      'on Esc, and returns to ⋮ on the second Esc', (tester) async {
    await _open(tester);
    final more = find.ancestor(
      of: _in(header, find.byIcon(KIcons.moreVert)),
      matching: find.byType(KIconButton),
    );
    await _openMore(tester);
    await tester.tap(find.text('Sleep'));
    await tester.pumpAndSettle();
    expect(find.text('Tap an item to start right away.'), findsOneWidget);
    // Header fully shown long after the usual stillness: the modal pins it.
    await tester.pump(const Duration(seconds: 6));
    expect(_headerOpacity(tester), 1);
    // First Esc closes Sleep timer only: the menu stays open and keeps the
    // header pinned.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Tap an item to start right away.'), findsNothing);
    expect(find.text('Sleep'), findsOneWidget);
    expect(FocusScope.of(tester.element(find.text('Sleep'))).hasFocus, isTrue);
    expect(
      tester.widget<KIconButton>(more).focusNode!.hasPrimaryFocus,
      isFalse,
    );
    await tester.pump(const Duration(seconds: 6));
    expect(_headerOpacity(tester), 1);
    // Second Esc closes the menu: focus returns to ⋮ and the header unpins.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Sleep'), findsNothing);
    expect(tester.widget<KIconButton>(more).focusNode!.hasPrimaryFocus, isTrue);
    // Pin given back: the header hides after the usual stillness.
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 300));
    expect(_headerOpacity(tester), 0);
  });

  testWidgets('the view button shows the view on screen and names the next', (
    tester,
  ) async {
    await _open(tester);
    // The view button is the one whose tooltip names the next view.
    Finder icon(String next, IconData icon) =>
        find.descendant(of: byIconButton(next), matching: find.byIcon(icon));
    Future<void> press(String tooltip) async {
      await tester.tap(byIconButton(tooltip));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    // Split on screen: the split icon, the next view is lyrics only.
    expect(icon('Lyrics only (V)', KIcons.sidebarCover), findsOneWidget);
    await press('Lyrics only (V)');
    expect(icon('Cover only (V)', KIcons.lyrics), findsOneWidget);
    await press('Cover only (V)');
    expect(icon('Split view (V)', KIcons.image), findsOneWidget);
    await press('Split view (V)');
    expect(icon('Lyrics only (V)', KIcons.sidebarCover), findsOneWidget);
  });

  testWidgets('the heart is 16 dp after the view button', (tester) async {
    await _open(tester);
    final toggle = tester.getTopRight(
      _in(
        header,
        find.ancestor(
          of: find.byIcon(KIcons.sidebarCover),
          matching: find.byType(KIconButton),
        ),
      ),
    );
    final heart = tester.getTopLeft(_in(header, find.byType(FavoriteButton)));
    expect(heart.dx - toggle.dx, 16);
  });
}
