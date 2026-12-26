import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/online/online_search_state.dart';
import 'package:hilody/src/lyrics/ui/picker/picker_result_row.dart';
import 'package:hilody/src/lyrics/ui/picker/picker_results.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../online/online_ui_overrides.dart';
import '../lyrics_spinner_finders.dart';
import 'picker_harness.dart';

import 'package:hilody/src/lyrics/domain/online/lyrics_candidate.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_output_reader.dart';

SearchScript _script() => SearchScript()
  ..enabled = ['lrclib', 'netease']
  ..answers['*'] = {
    'lrclib': results([candidate('lrclib', 'a'), candidate('lrclib', 'b')]),
    'netease': results([candidate('netease', 'c', title: 'NetEase song')]),
  };

List<Override> _sources({bool lrclibOn = true, bool neteaseOn = true}) =>
    onlineUiOverrides(
      sources: [
        lyricsSource('lrclib', name: 'LRCLIB', enabled: lrclibOn),
        lyricsSource('netease', name: 'NetEase', enabled: neteaseOn),
      ],
    );

Color? _colorOf(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text)).style?.color;

const _shells = [('mobile', Size(400, 800)), ('desktop', desktopSize)];

void main() {
  for (final (name, size) in _shells) {
    group(name, () {
      testWidgets('searches "title artist" and groups results by source', (
        tester,
      ) async {
        final picker = await openPicker(
          tester,
          script: _script(),
          overrides: _sources(),
          size: size,
        );
        await settle(tester);
        expect(picker.script.searches, ['Song Singer']);
        expect(find.text('Choose lyrics'), findsOneWidget);
        expect(find.text('LRCLIB · 2'), findsOneWidget);
        expect(find.text('NetEase · 1'), findsOneWidget);
        expect(find.text('Song a'), findsOneWidget);
        expect(find.text('NetEase song'), findsOneWidget);
        expect(find.text('Synced'), findsNWidgets(3));
        expect(find.byType(PickerResultRow), findsNWidgets(3));
        expect(tester.takeException(), isNull);
      });

      testWidgets('a song without words is not called "Plain"', (tester) async {
        await openPicker(
          tester,
          script: SearchScript()
            ..answers['*'] = {
              'lrclib': results([
                candidate(
                  'lrclib',
                  'i',
                  body: const LyricsBody(instrumental: true),
                ),
              ]),
            },
          overrides: _sources(),
          size: size,
        );
        await settle(tester);
        expect(
          find.descendant(
            of: find.byType(PickerResultRow),
            matching: find.text('Instrumental'),
          ),
          findsOneWidget,
        );
        expect(find.text('Plain'), findsNothing);
        if (name == 'mobile') {
          // The preview page names it the same way.
          await tester.tap(find.byType(PickerResultRow));
          await settle(tester);
          expect(find.textContaining('· Instrumental ·'), findsOneWidget);
          expect(find.textContaining('Plain'), findsNothing);
        }
      });

      testWidgets('the field starts with the song and a plain kind shows '
          '"Plain"', (tester) async {
        final script = SearchScript()
          ..answers['*'] = {
            'lrclib': results([candidate('lrclib', 'p', body: plainBody)]),
          };
        await openPicker(
          tester,
          script: script,
          overrides: _sources(),
          size: size,
        );
        await settle(tester);
        expect(find.widgetWithText(TextField, 'Song Singer'), findsOneWidget);
        expect(find.text('Plain'), findsOneWidget);
        expect(find.text('Synced'), findsNothing);
      });

      testWidgets('word times make a result "Karaoke", broken ones do not', (
        tester,
      ) async {
        const broken =
            '[00:05.00]<00:09.00>a <00:01.00>b<00:10.00>\n'
            '[00:11.00]<00:15.00>c <00:12.00>d<00:16.00>';
        await openPicker(
          tester,
          script: SearchScript()
            ..answers['*'] = {
              'lrclib': results([
                candidate(
                  'lrclib',
                  'w',
                  body: lyricsBodyOf(
                    '[00:01.00]<00:01.00>hel <00:01.50>lo<00:02.00>',
                    'lrc',
                  ),
                ),
                candidate('lrclib', 'b', body: lyricsBodyOf(broken, 'lrc')),
              ]),
            },
          overrides: _sources(),
          size: size,
        );
        await settle(tester);
        expect(find.text('Karaoke'), findsOneWidget);
        expect(find.text('Synced'), findsOneWidget);
        if (name == 'mobile') {
          await tester.tap(find.text('Song w'));
          await settle(tester);
          expect(find.textContaining('· Karaoke ·'), findsOneWidget);
        }
      });

      testWidgets('loading: every source says it is being searched', (
        tester,
      ) async {
        final script = _script();
        script.gates['Song Singer'] = Completer<void>();
        await openPicker(
          tester,
          script: script,
          overrides: _sources(),
          size: size,
        );
        expect(find.text('Searching LRCLIB…'), findsOneWidget);
        expect(find.text('Searching NetEase…'), findsOneWidget);
        expect(find.byType(PickerResultRow), findsNothing);
        script.gates['Song Singer']!.complete();
        await settle(tester);
        expect(find.text('Searching LRCLIB…'), findsNothing);
        expect(find.byType(PickerResultRow), findsNWidgets(3));
      });

      testWidgets('waits for the plugin list without searching or showing '
          '"nothing found"', (tester) async {
        final script = _script();
        await openPicker(
          tester,
          script: script,
          overrides: onlineUiOverrides(
            sources: [lyricsSource('lrclib')],
            loaded: false,
          ),
          size: size,
        );
        await settle(tester);
        expect(find.text('Searching for lyrics…'), findsOneWidget);
        expect(find.textContaining('Nothing found'), findsNothing);
        expect(find.textContaining('No source is on'), findsNothing);
      });

      testWidgets('one result per source and twenty in one', (tester) async {
        final script = SearchScript()
          ..enabled = ['lrclib', 'netease']
          ..answers['*'] = {
            'lrclib': results([
              for (var i = 0; i < 20; i++) candidate('lrclib', 'r$i'),
            ]),
            'netease': results([candidate('netease', 'n')]),
          };
        await openPicker(
          tester,
          script: script,
          overrides: _sources(),
          size: size,
        );
        await settle(tester);
        expect(find.text('LRCLIB · 20'), findsOneWidget);
        if (name == 'mobile') {
          // Results build lazily and the layout stays pinned (no CustomScrollView).
          expect(find.byType(PickerResultRow).evaluate().length, lessThan(21));
          expect(find.byType(CustomScrollView), findsNothing);
        }
        final headerTopBefore = tester
            .getTopLeft(find.text('Choose lyrics'))
            .dy;
        final fieldTopBefore = tester.getTopLeft(find.byType(TextField)).dy;
        await tester.scrollUntilVisible(
          find.text('Song n'),
          200,
          scrollable: name == 'mobile'
              ? find
                    .descendant(
                      of: find.byType(KSheetPinnedLayout),
                      matching: find.byType(Scrollable),
                    )
                    .last
              : find.descendant(
                  of: find.byType(PickerResults),
                  matching: find.byType(Scrollable),
                ),
        );
        expect(find.text('NetEase · 1'), findsOneWidget);
        // Header and search field stay pinned while scrolling results.
        expect(
          tester.getTopLeft(find.text('Choose lyrics')).dy,
          equals(headerTopBefore),
        );
        expect(
          tester.getTopLeft(find.byType(TextField)).dy,
          equals(fieldTopBefore),
        );
        // The 21st row is hit-testable and responds to taps.
        expect(find.text('Song n').hitTestable(), findsOneWidget);
        await tester.tap(find.text('Song n'));
        await settle(tester);
        if (name == 'mobile') {
          expect(find.text('Use these lyrics'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      });

      testWidgets('nothing found says how many sources were asked', (
        tester,
      ) async {
        final script = SearchScript();
        await openPicker(
          tester,
          script: script,
          overrides: onlineUiOverrides(sources: [lyricsSource('lrclib')]),
          size: size,
        );
        await settle(tester);
        expect(
          find.text('Nothing found in the source that is on'),
          findsOneWidget,
        );
        expect(find.textContaining('Search'), findsNothing);
      });

      testWidgets('every source off: asking them is a tap, and they are '
          'marked as off', (tester) async {
        final script = SearchScript()
          ..enabled = []
          ..disabledAnswers['lrclib'] = results([candidate('lrclib', 'a')])
          ..disabledAnswers['netease'] = results([candidate('netease', 'c')]);
        await openPicker(
          tester,
          script: script,
          overrides: _sources(lrclibOn: false, neteaseOn: false),
          size: size,
        );
        await settle(tester);
        expect(find.text('No source is on'), findsOneWidget);
        expect(
          find.text(
            '2 sources are off (LRCLIB, NetEase). Searched only when '
            'you tap.',
          ),
          findsOneWidget,
        );
        expect(script.askedOff, isEmpty);
        await tester.tap(find.text('Search 2 sources that are off'));
        await tester.pump();
        expect(script.askedOff, [
          {'lrclib', 'netease'},
        ]);
        expect(find.text('LRCLIB · off · 1'), findsOneWidget);
        expect(find.text('Source is off'), findsNWidgets(2));
      });

      testWidgets('a source that is off is asked only on request, from the '
          'card at the end', (tester) async {
        final script = SearchScript()
          ..answers['*'] = {
            'lrclib': results([candidate('lrclib', 'a')]),
          }
          ..disabledAnswers['netease'] = results([
            candidate('netease', 'c', title: 'Off song'),
          ]);
        await openPicker(
          tester,
          script: script,
          overrides: _sources(neteaseOn: false),
          size: size,
        );
        await settle(tester);
        expect(find.text('Not the lyrics you wanted?'), findsOneWidget);
        expect(
          find.text(
            'One source is off: NetEase. Searched only when you tap, '
            'settings stay as they are.',
          ),
          findsOneWidget,
        );
        expect(find.text('Source is off'), findsNothing);
        expect(script.askedOff, isEmpty);
        await tester.tap(find.widgetWithText(KModalButton, 'Search'));
        await tester.pump();
        expect(script.askedOff, [
          {'netease'},
        ]);
        expect(find.text('Off song'), findsOneWidget);
        expect(find.text('Source is off'), findsOneWidget);
        expect(find.text('Not the lyrics you wanted?'), findsNothing);
        expect(
          find.text(
            'Sources that are off were searched too for this song. '
            'Source settings are unchanged.',
          ),
          findsOneWidget,
        );
      });

      testWidgets('one source failed: its line shows, the others still list', (
        tester,
      ) async {
        final script = _script()
          ..answers['*'] = {
            'lrclib': const SourceSearch(
              SourceSearchPhase.failed,
              failure: SourceSearchFailure.network,
            ),
            'netease': results([candidate('netease', 'c')]),
          };
        await openPicker(
          tester,
          script: script,
          overrides: _sources(),
          size: size,
        );
        await settle(tester);
        expect(find.text('LRCLIB: network error or timed out'), findsOneWidget);
        expect(find.text('NetEase · 1'), findsOneWidget);
      });

      for (final (failure, text) in [
        (SourceSearchFailure.server, 'LRCLIB: the server returned an error'),
        (
          SourceSearchFailure.rateLimited,
          'LRCLIB: the server says too many requests',
        ),
        (SourceSearchFailure.invalid, 'LRCLIB: the answer could not be read'),
      ]) {
        testWidgets('failure ${failure.name} has its own words', (
          tester,
        ) async {
          final script = SearchScript()
            ..answers['*'] = {
              'lrclib': SourceSearch(
                SourceSearchPhase.failed,
                failure: failure,
              ),
            };
          await openPicker(
            tester,
            script: script,
            overrides: _sources(),
            size: size,
          );
          await settle(tester);
          expect(find.text(text), findsOneWidget);
        });
      }

      testWidgets('needs setup: the line opens the plugin page and closes the '
          'picker', (tester) async {
        final script = SearchScript()
          ..answers['*'] = {
            'lrclib': const SourceSearch(SourceSearchPhase.needsConfig),
          };
        final picker = await openPicker(
          tester,
          script: script,
          overrides: _sources(),
          size: size,
        );
        await settle(tester);
        expect(find.text('LRCLIB · Needs setup'), findsOneWidget);
        await tester.tap(find.text('Open plugin page'));
        await tester.pumpAndSettle();
        expect(
          picker.locationWithQuery,
          '/settings/plugins/p/lrclib?section=config',
        );
        expect(find.text('Choose lyrics'), findsNothing);
      });

      testWidgets('paused (429): says until when', (tester) async {
        final script = SearchScript()
          ..answers['*'] = {
            'lrclib': SourceSearch(
              SourceSearchPhase.paused,
              until: DateTime(2030, 1, 1, 21, 5),
            ),
          };
        await openPicker(
          tester,
          script: script,
          overrides: _sources(),
          size: size,
        );
        await settle(tester);
        expect(find.text('LRCLIB is paused until 21:05'), findsOneWidget);
      });

      testWidgets('a newer search wins whatever order the answers come in', (
        tester,
      ) async {
        final script = SearchScript()
          ..gates['first'] = Completer<void>()
          ..gates['second'] = Completer<void>()
          ..answers['first'] = {
            'lrclib': results([candidate('lrclib', 'old', title: 'Old hit')]),
          }
          ..answers['second'] = {
            'lrclib': results([candidate('lrclib', 'new', title: 'New hit')]),
          }
          ..answers['Song Singer'] = {};
        await openPicker(
          tester,
          script: script,
          overrides: _sources(),
          size: size,
        );
        await settle(tester);
        await searchFor(tester, 'first');
        await searchFor(tester, 'second');
        script.gates['second']!.complete();
        await settle(tester);
        script.gates['first']!.complete();
        await settle(tester);
        expect(script.searches, ['Song Singer', 'first', 'second']);
        expect(find.text('New hit'), findsOneWidget);
        expect(find.text('Old hit'), findsNothing);
      });

      testWidgets('a removed plugin takes its results with it', (tester) async {
        final script = _script();
        await openPicker(
          tester,
          script: script,
          overrides: onlineUiOverrides(
            sources: [lyricsSource('lrclib', name: 'LRCLIB')],
          ),
          size: size,
        );
        await settle(tester);
        expect(find.text('LRCLIB · 2'), findsOneWidget);
        expect(find.textContaining('NetEase'), findsNothing);
      });

      testWidgets('very long Vietnamese names at 200 % text do not overflow', (
        tester,
      ) async {
        const long =
            'Một bài hát có cái tên dài dằng dặc đến mức không thể nào vừa '
            'trong một dòng của danh sách kết quả';
        final script = SearchScript()
          ..answers['*'] = {
            'lrclib': results([
              candidate(
                'lrclib',
                'v',
                title: long,
                artist: 'Nghệ sĩ có tên cũng rất là dài và nhiều chữ',
                album: 'Tuyển tập những bản tình ca bất hủ của thập niên',
              ),
            ]),
          };
        await openPicker(
          tester,
          script: script,
          overrides: _sources(),
          size: size.width > 1000
              ? const Size(1200, 700)
              : const Size(360, 640),
          textScale: 2,
        );
        await settle(tester);
        expect(find.text(long), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('animations off: the spinner is a still arc', (tester) async {
        final script = _script();
        script.gates['Song Singer'] = Completer<void>();
        await openPicker(
          tester,
          script: script,
          overrides: _sources(),
          size: size,
          disableAnimations: true,
        );
        expect(find.text('Searching LRCLIB…'), findsOneWidget);
        // A running spinner would never let the frames settle.
        await expectStill(tester);
      });

      group('length difference', () {
        testWidgets('signed seconds always, error beyond 3 s, '
            'nothing without a length', (tester) async {
          final script = SearchScript()
            ..answers['*'] = {
              'lrclib': results([
                candidate('lrclib', 'm0', length: 252),
                candidate('lrclib', 'm3', length: 255),
                candidate('lrclib', 'p4', length: 256),
                candidate('lrclib', 'n5', length: 247),
                candidate('lrclib', 'none', length: null),
              ]),
            };
          await openPicker(
            tester,
            script: script,
            overrides: _sources(),
            size: size,
          );
          await settle(tester);
          final scheme = Theme.of(tester.element(find.text('Choose lyrics')))
              .colorScheme;
          expect(find.text('±0 s'), findsOneWidget);
          expect(_colorOf(tester, '±0 s'), scheme.onSurfaceVariant);
          expect(_colorOf(tester, '+3 s'), scheme.onSurfaceVariant);
          expect(_colorOf(tester, '+4 s'), scheme.error);
          expect(_colorOf(tester, '−5 s'), scheme.error);
          expect(
            tester.widget<Text>(find.text('+4 s')).style?.fontWeight,
            FontWeight.w700,
          );
          expect(
            tester.widget<Text>(find.text('+3 s')).style?.fontWeight,
            isNot(FontWeight.w700),
          );
          expect(find.byTooltip('Same length as the song'), findsOneWidget);
          expect(find.byTooltip('3 s longer than the song'), findsOneWidget);
          expect(
            find.byTooltip(
              '4 seconds longer than the song: may be another version '
              '(live, remix…)',
            ),
            findsOneWidget,
          );
          expect(
            find.byTooltip(
              '5 seconds shorter than the song: may be another version '
              '(live, remix…)',
            ),
            findsOneWidget,
          );
          // Without a length of its own the result shows no difference.
          expect(find.text('Singer · Album'), findsOneWidget);
        });
      });
    });
  }
}
