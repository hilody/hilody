import 'dart:async';

import 'package:flutter_riverpod/legacy.dart' show StateProvider;
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/data/online/playing_source_fetch.dart';
import 'package:hilody/src/lyrics/data/online/store_result.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/playing_run.dart';
import 'package:hilody/src/lyrics/domain/online/playing_source_info.dart';
import 'package:hilody/src/lyrics/state/online/playing_source_fetch_provider.dart';
import 'package:hilody/src/lyrics/state/online/playing_source_info_provider.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'modal_harness.dart';
import 'online_ui_overrides.dart';

/// The row's data, driven by the test; a fetch changes it as the real one does.
final _info = StateProvider<PlayingSourceInfo?>((ref) => null);

/// Answers the one-off fetch the test says, and records the calls.
class _FakeFetch implements PlayingSourceFetch {
  int calls = 0;
  Completer<PlayingFetchResult>? gate;
  PlayingFetchResult result = PlayingFetchResult.used;
  void Function()? onStart;

  @override
  Future<PlayingFetchResult> fetch(TrackId track) async {
    calls++;
    onStart?.call();
    final gate = this.gate;
    return gate == null ? result : gate.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

PlayingSourceInfo _row(
  PlayingRowState state, {
  String name = 'ZingMP3',
  bool selected = false,
  LyricsKind kind = LyricsKind.synced,
  bool instrumental = false,
  Duration? duration = const Duration(minutes: 3, seconds: 20),
  PlayingRunFailure? failure,
}) => PlayingSourceInfo(
  providerId: 'zing',
  name: name,
  state: state,
  selected: selected,
  kind: kind,
  instrumental: instrumental,
  duration: duration,
  failure: failure,
);

Finder _rowOf(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(SelectionRow));

SemanticsNode _node(WidgetTester tester, String title) =>
    tester.getSemantics(_rowOf(title).first);

bool _selected(WidgetTester tester, String title) =>
    isSemantics(isSelected: true).matches(_node(tester, title), {});

bool _enabled(WidgetTester tester, String title) =>
    isSemantics(isEnabled: true).matches(_node(tester, title), {});

Finder _retry() => find.ancestor(
  of: find.text('Try again'),
  matching: find.byType(TextButton),
);

void main() {
  for (final (shell, size) in [
    ('mobile', const Size(400, 800)),
    ('desktop', const Size(1400, 900)),
  ]) {
    group(shell, () {
      late _FakeFetch fetch;
      late OpenedModal modal;

      Future<void> open(
        WidgetTester tester,
        PlayingSourceInfo? info, {
        TrackLyrics lyrics = const LyricsNone(),
        double textScale = 1,
      }) async {
        fetch = _FakeFetch();
        modal = await openModal(
          tester,
          lyrics,
          size: size,
          textScale: textScale,
          overrides: [
            ...onlineUiOverrides(),
            playingSourceFetchProvider.overrideWithValue(fetch),
            playingSourceInfoProvider.overrideWith(
              (ref, id) => ref.watch(_info),
            ),
          ],
        );
        modal.container.read(_info.notifier).state = info;
        await tester.pump();
      }

      void set(WidgetTester tester, PlayingSourceInfo? info) {
        modal.container.read(_info.notifier).state = info;
      }

      group('states', () {
        testWidgets('running: spinner, dimmed, a tap does nothing', (
          tester,
        ) async {
          await open(tester, _row(PlayingRowState.running));
          expect(find.text('Getting lyrics from ZingMP3…'), findsOneWidget);
          expect(
            find.descendant(
              of: _rowOf('ZingMP3'),
              matching: find.byType(CircularProgressIndicator),
            ),
            findsOneWidget,
          );
          expect(_enabled(tester, 'ZingMP3'), isFalse);
          await tester.tap(find.text('ZingMP3'), warnIfMissed: false);
          await tester.pump();
          expect(fetch.calls, 0);
          expect(modal.online.calls, isEmpty);
          expect(find.text('Lyrics for this song'), findsOneWidget);
        });

        testWidgets('found, synced: kind and length, one tap chooses', (
          tester,
        ) async {
          await open(tester, _row(PlayingRowState.found));
          expect(find.text('Synced · 3:20'), findsOneWidget);
          expect(_selected(tester, 'ZingMP3'), isFalse);
          expect(_enabled(tester, 'ZingMP3'), isTrue);
          await tester.tap(find.text('ZingMP3'));
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          expect(modal.online.calls, ['keepPlaying:1']);
          expect(find.text('Lyrics for this song'), findsNothing);
          // The mockup draws no success toast here.
          expect(find.byType(SnackBar), findsNothing);
        });

        testWidgets('found, with word times', (tester) async {
          await open(
            tester,
            _row(PlayingRowState.found, kind: LyricsKind.karaoke),
          );
          expect(find.text('Karaoke · 3:20'), findsOneWidget);
          expect(find.textContaining('Synced'), findsNothing);
        });

        testWidgets('found, plain, no length known', (tester) async {
          await open(
            tester,
            _row(PlayingRowState.found, kind: LyricsKind.plain, duration: null),
          );
          expect(find.text('Plain'), findsOneWidget);
        });

        testWidgets('found, instrumental: the existing wording', (
          tester,
        ) async {
          await open(tester, _row(PlayingRowState.found, instrumental: true));
          expect(find.text('Instrumental · 3:20'), findsOneWidget);
        });

        testWidgets('found and chosen: selected, a tap only closes', (
          tester,
        ) async {
          await open(tester, _row(PlayingRowState.found, selected: true));
          expect(_selected(tester, 'ZingMP3'), isTrue);
          await tester.tap(find.text('ZingMP3'));
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          expect(modal.online.calls, isEmpty);
          expect(find.text('Lyrics for this song'), findsNothing);
        });

        testWidgets('a double tap on a found row writes once', (tester) async {
          await open(tester, _row(PlayingRowState.found));
          await tester.tap(find.text('ZingMP3'));
          await tester.tap(find.text('ZingMP3'), warnIfMissed: false);
          await tester.pump();
          expect(modal.online.calls, ['keepPlaying:1']);
        });

        testWidgets('a refused write says it could not save', (tester) async {
          await open(tester, _row(PlayingRowState.found));
          modal.online.keepPlayingResult = StoreResult.notStored;
          await tester.tap(find.text('ZingMP3'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          expect(find.text("Couldn't save the lyrics. Try again."), findsOne);
        });

        testWidgets('a write that throws says it too', (tester) async {
          await open(tester, _row(PlayingRowState.found));
          modal.online.error = StateError('disk');
          await tester.tap(find.text('ZingMP3'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          expect(find.text("Couldn't save the lyrics. Try again."), findsOne);
        });

        testWidgets('missed: dimmed, a tap does nothing', (tester) async {
          await open(tester, _row(PlayingRowState.missed));
          expect(find.text('No lyrics for this song'), findsOneWidget);
          expect(_enabled(tester, 'ZingMP3'), isFalse);
          await tester.tap(find.text('ZingMP3'), warnIfMissed: false);
          expect(fetch.calls, 0);
        });

        for (final (failure, words) in [
          (PlayingRunFailure.network, 'network error'),
          (PlayingRunFailure.needsConfig, 'needs setting up'),
          (
            PlayingRunFailure.rateLimited,
            'the server reports too many requests',
          ),
          (PlayingRunFailure.noAnswer, 'no answer'),
        ]) {
          testWidgets('failed, $failure: reason and Try again', (tester) async {
            await open(tester, _row(PlayingRowState.failed, failure: failure));
            expect(
              find.textContaining('Couldn’t get lyrics · ', findRichText: true),
              findsOneWidget,
            );
            expect(find.textContaining(words), findsOneWidget);
            expect(_retry(), findsOneWidget);
          });
        }

        testWidgets('failed: the row and the button each fetch', (
          tester,
        ) async {
          await open(
            tester,
            _row(PlayingRowState.failed, failure: PlayingRunFailure.network),
          );
          await tester.tap(find.text('Try again'));
          await tester.pump();
          expect(fetch.calls, 1);
          await tester.tap(find.text('ZingMP3'));
          await tester.pump();
          expect(fetch.calls, 2);
          // The modal stays open for the retry.
          expect(find.text('Lyrics for this song'), findsOneWidget);
        });

        for (final (state, words) in [
          (PlayingRowState.notAsked, 'Not fetched · tap to fetch'),
        ]) {
          testWidgets('$state: a tap fetches, the modal stays', (tester) async {
            await open(tester, _row(state));
            expect(find.text(words), findsOneWidget);
            await tester.tap(find.text('ZingMP3'));
            await tester.pump();
            expect(fetch.calls, 1);
            expect(find.text('Lyrics for this song'), findsOneWidget);
            // It becomes the chosen row when the lyrics arrive.
            set(tester, _row(PlayingRowState.found, selected: true));
            await tester.pump();
            expect(_selected(tester, 'ZingMP3'), isTrue);
          });
        }

        testWidgets('a double tap while the run starts fetches once', (
          tester,
        ) async {
          await open(tester, _row(PlayingRowState.notAsked));
          fetch.gate = Completer();
          fetch.onStart = () => set(tester, _row(PlayingRowState.running));
          await tester.tap(find.text('ZingMP3'));
          await tester.pump();
          await tester.tap(find.text('ZingMP3'), warnIfMissed: false);
          await tester.pump();
          expect(fetch.calls, 1);
          fetch.gate!.complete(PlayingFetchResult.ignored);
          await tester.pump();
        });
      });

      group('notice after a fetch', () {
        for (final (result, shown) in [
          (PlayingFetchResult.used, true),
          (PlayingFetchResult.cached, true),
          (PlayingFetchResult.missed, false),
          (PlayingFetchResult.failed, false),
          (PlayingFetchResult.ignored, false),
        ]) {
          testWidgets('$result', (tester) async {
            await open(tester, _row(PlayingRowState.notAsked));
            fetch.result = result;
            await tester.tap(find.text('ZingMP3'));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 100));
            expect(
              find.text('Got lyrics from ZingMP3'),
              shown ? findsOneWidget : findsNothing,
            );
            // Drawn over the modal, not on the page under it.
            await tester.pumpAndSettle();
            expect(
              find.text('Got lyrics from ZingMP3').hitTestable(),
              shown ? findsOneWidget : findsNothing,
            );
          });
        }

        testWidgets('the modal closes during the run: no error, notice comes', (
          tester,
        ) async {
          await open(tester, _row(PlayingRowState.notAsked));
          fetch.gate = Completer();
          await tester.tap(find.text('ZingMP3'));
          await tester.pump();
          await tester.tap(
            find.byWidgetPredicate(
              (w) => w is KIconButton && w.tooltip == 'Close',
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          expect(find.text('Lyrics for this song'), findsNothing);
          fetch.gate!.complete(PlayingFetchResult.used);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          expect(tester.takeException(), isNull);
          expect(find.text('Got lyrics from ZingMP3'), findsOneWidget);
        });
      });

      group('with the online copy', () {
        testWidgets('its copy is the source\'s: one chosen row, no second', (
          tester,
        ) async {
          await open(
            tester,
            _row(PlayingRowState.found, selected: true),
            lyrics: LyricsShown(onlineLyrics(id: 'zing', name: 'ZingMP3')),
          );
          expect(find.text('Online lyrics'), findsNothing);
          expect(
            find.byWidgetPredicate(
              (w) => w is SelectionRow && w.selected,
              description: 'a chosen row',
            ),
            findsOneWidget,
          );
          expect(_selected(tester, 'ZingMP3'), isTrue);
        });

        testWidgets('a copy of another plugin keeps its row', (tester) async {
          await open(
            tester,
            _row(PlayingRowState.found),
            lyrics: LyricsShown(onlineLyrics()),
          );
          expect(find.text('Online lyrics'), findsOneWidget);
          expect(_selected(tester, 'Online lyrics'), isTrue);
          expect(_selected(tester, 'ZingMP3'), isFalse);
        });

        testWidgets('its row offers keep / refuse for the source copy', (
          tester,
        ) async {
          await open(
            tester,
            _row(PlayingRowState.found, selected: true),
            lyrics: LyricsShown(onlineLyrics(id: 'zing', name: 'ZingMP3')),
          );
          final row = find.ancestor(
            of: find.text('ZingMP3'),
            matching: find.byType(SelectionRow),
          );
          for (final label in ['Wrong song', 'Keep this copy']) {
            expect(
              find.descendant(of: row, matching: find.text(label)),
              findsOneWidget,
            );
          }
          await tester.tap(find.text('Keep this copy'));
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          expect(modal.online.calls, ['keepAuto:1']);
        });
      });

      group('empty states', () {
        testWidgets('status line names the source that missed', (tester) async {
          await open(
            tester,
            _row(PlayingRowState.missed),
            lyrics: const LyricsNoSource(missedAt: 'ZingMP3'),
          );
          expect(
            find.text(
              'ZingMP3 has no lyrics for this song · no lyrics plugin installed',
            ),
            findsOneWidget,
          );
        });

        testWidgets('without a missed source the line is as before', (
          tester,
        ) async {
          await open(tester, null, lyrics: const LyricsNoSource());
          expect(
            find.text('No lyrics on this device · no online source yet'),
            findsOneWidget,
          );
        });
      });

      group('placement', () {
        testWidgets('no row for a local song or a source without lyrics', (
          tester,
        ) async {
          await open(tester, null);
          expect(find.text('ZingMP3'), findsNothing);
          expect(find.text('Lyrics in file'), findsOneWidget);
        });

        testWidgets('it is the first of the choice rows', (tester) async {
          await open(tester, _row(PlayingRowState.notAsked));
          expect(
            tester.getTopLeft(find.text('ZingMP3')).dy,
            lessThan(tester.getTopLeft(find.text('Lyrics in file')).dy),
          );
        });

        testWidgets('"Lyrics in file" stays, dimmed', (tester) async {
          await open(tester, _row(PlayingRowState.notAsked));
          expect(find.text('Lyrics in file'), findsOneWidget);
          expect(_enabled(tester, 'Lyrics in file'), isFalse);
        });

        testWidgets('long name at 200 % text does not overflow', (
          tester,
        ) async {
          await open(
            tester,
            _row(
              PlayingRowState.failed,
              name: 'Một nguồn nhạc có cái tên dài đến mức phải xuống dòng',
              failure: PlayingRunFailure.rateLimited,
            ),
            textScale: 2,
          );
          expect(tester.takeException(), isNull);
          expect(_retry(), findsOneWidget);
        });
      });
    });
  }
}
