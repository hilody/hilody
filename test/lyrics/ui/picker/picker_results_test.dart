import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/format/time_of_day_text.dart';
import 'package:hilody/src/library/ui/source_status_card.dart';
import 'package:hilody/src/lyrics/ui/picker/picker_controller.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/library/ui/covers/song_source_cover.dart';
import 'package:hilody/src/library/ui/covers/source_mark.dart';
import 'package:hilody/src/lyrics/ui/picker/picker_result_detail.dart';
import 'package:hilody/src/media/domain/remote_covers.dart';
import 'package:hilody/src/media/state/remote_covers_provider.dart';
import 'package:hilody/src/lyrics/domain/online/online_search_state.dart';
import 'package:hilody/src/lyrics/ui/picker/picker_result_row.dart';
import 'package:hilody/src/lyrics/ui/picker/picker_results.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/fake_remote_covers.dart';
import '../online/online_ui_overrides.dart';
import '../lyrics_spinner_finders.dart';
import 'picker_harness.dart';

import 'package:hilody/src/lyrics/domain/online/lyrics_candidate.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_output_reader.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_source.dart';

SearchScript _script() => SearchScript()
  ..enabled = ['lrclib', 'netease']
  ..answers['*'] = {
    'lrclib': results([candidate('lrclib', 'a'), candidate('lrclib', 'b')]),
    'netease': results([candidate('netease', 'c', title: 'NetEase song')]),
  };

List<Override> _sources() => onlineUiOverrides(
  sources: [
    lyricsSource('lrclib', name: 'LRCLIB'),
    lyricsSource('netease', name: 'NetEase'),
  ],
);

const _failed = SourceSearch(
  SourceSearchPhase.failed,
  failure: SourceSearchFailure.network,
);

List<Override> _three() => onlineUiOverrides(
  sources: [
    lyricsSource('lrclib', name: 'LRCLIB'),
    lyricsSource('netease', name: 'NetEase'),
    lyricsSource('kugou', name: 'Kugou'),
  ],
);

Finder _button(String tooltip) =>
    find.byWidgetPredicate((w) => w is KIconButton && w.tooltip == tooltip);

Color? _colorOf(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text)).style?.color;

/// "Old" from LRCLIB; "New", which ranks above it, from NetEase once its gate
/// opens.
SearchScript _slowAndBetter() => SearchScript()
  ..enabled = ['lrclib', 'netease']
  ..sourceGates['netease'] = Completer<void>()
  ..answers['*'] = {
    'lrclib': results([
      candidate('lrclib', 'o', title: 'Song', album: 'Old', body: plainBody),
    ]),
    'netease': results([
      candidate('netease', 'n', title: 'Song', album: 'New'),
    ]),
  };

double _top(WidgetTester tester, String text) =>
    tester.getTopLeft(find.text(text)).dy;

class _Installed extends Notifier<List<LyricsSource>> {
  _Installed(this.first);

  final List<LyricsSource> first;

  @override
  List<LyricsSource> build() => first;

  void keep(String id) => state = [
    for (final s in state)
      if (s.id == id) s,
  ];
}

const _shells = [('mobile', Size(400, 800)), ('desktop', desktopSize)];

void main() {
  for (final (name, size) in _shells) {
    group(name, () {
      testWidgets(
        'searches "title artist" and lists every source in one list',
        (tester) async {
          final picker = await openPicker(
            tester,
            script: _script(),
            overrides: _sources(),
            size: size,
          );
          await settle(tester);
          expect(picker.script.searches, ['Song Singer']);
          expect(find.text('Choose lyrics'), findsOneWidget);
          // None of them is named like the song: one title, no source titles.
          expect(find.text('Other results'), findsOneWidget);
          expect(find.textContaining('LRCLIB ·'), findsNothing);
          expect(find.textContaining('Song a'), findsOneWidget);
          expect(find.textContaining('NetEase song'), findsOneWidget);
          expect(find.text('Synced'), findsNWidgets(3));
          expect(find.byType(PickerResultRow), findsNWidgets(3));
          expect(tester.takeException(), isNull);
        },
      );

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
          await tester.tap(find.textContaining('Song w'));
          await settle(tester);
          expect(find.textContaining('· Karaoke ·'), findsOneWidget);
        }
      });

      testWidgets('searching is one line per source, then one line for all', (
        tester,
      ) async {
        final script = _script()..enabled = ['lrclib', 'netease', 'kugou'];
        for (final id in script.enabled) {
          script.sourceGates[id] = Completer<void>();
        }
        await openPicker(
          tester,
          script: script,
          overrides: _three(),
          size: size,
        );
        expect(find.text('Searching'), findsNWidgets(3));
        expect(find.byType(PickerResultRow), findsNothing);
        script.sourceGates['lrclib']!.complete();
        await settle(tester);
        expect(find.text('Searching 2 more sources'), findsOneWidget);
        expect(find.text('NetEase, Kugou'), findsOneWidget);
        expect(find.text('Searching'), findsNothing);
        expect(
          _top(tester, 'Searching 2 more sources'),
          lessThan(tester.getTopLeft(find.textContaining('Song a')).dy),
        );
        script.sourceGates['netease']!.complete();
        script.sourceGates['kugou']!.complete();
        await settle(tester);
        expect(find.byType(SourceStatusCard), findsNothing);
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
        expect(find.textContaining('No lyrics source'), findsNothing);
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
        if (name == 'mobile') {
          // Results build lazily and the layout stays pinned: the unpinned one
          // has the rows as slivers, without this widget.
          expect(find.byType(PickerResultRow).evaluate().length, lessThan(21));
          expect(find.byType(PickerResults), findsOneWidget);
        }
        final headerTopBefore = tester
            .getTopLeft(find.text('Choose lyrics'))
            .dy;
        final fieldTopBefore = tester.getTopLeft(find.byType(TextField)).dy;
        await tester.scrollUntilVisible(
          find.textContaining('Song n'),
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
        expect(find.textContaining('Song n').hitTestable(), findsOneWidget);
        await tester.tap(find.textContaining('Song n'));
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
        expect(find.text('Nothing found in 1 source'), findsOneWidget);
        expect(find.textContaining('Search'), findsNothing);
      });

      testWidgets('a source that failed is a line above the results of the '
          'others', (tester) async {
        final handle = tester.ensureSemantics();
        final script = _script()
          ..answers['*'] = {
            'lrclib': _failed,
            'netease': results([candidate('netease', 'c')]),
          };
        final picker = await openPicker(
          tester,
          script: script,
          overrides: _sources(),
          size: size,
        );
        await settle(tester);
        expect(find.text('No answer'), findsOneWidget);
        expect(
          _top(tester, 'No answer'),
          lessThan(tester.getTopLeft(find.byType(PickerResultRow)).dy),
        );
        expect(
          _colorOf(tester, 'No answer'),
          Theme.of(tester.element(find.text('Choose lyrics')))
              .colorScheme
              .error,
        );
        expect(
          tester.getSemantics(find.text('No answer')),
          isSemantics(isLiveRegion: true),
        );
        // One source alone: the card speaks of it only.
        picker.container
            .read(pickerControllerProvider(const TrackId(1)).notifier)
            .setFilter('netease');
        await settle(tester);
        expect(find.byType(SourceStatusCard), findsNothing);
        handle.dispose();
      });

      for (final failure in SourceSearchFailure.values) {
        testWidgets('a ${failure.name} failure did not answer, and nothing '
            'says "Nothing found"', (tester) async {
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
          expect(find.text('No answer'), findsOneWidget);
          expect(_button('Retry LRCLIB'), findsOneWidget);
          expect(find.textContaining('Nothing found'), findsNothing);
        });
      }

      testWidgets('four failed sources: three lines and "Show 1 more source"', (
        tester,
      ) async {
        final ids = ['a', 'b', 'c', 'd'];
        final script = SearchScript()
          ..enabled = ids
          ..answers['*'] = {for (final id in ids) id: _failed};
        await openPicker(
          tester,
          script: script,
          overrides: onlineUiOverrides(
            sources: [for (final id in ids) lyricsSource(id)],
          ),
          size: size,
        );
        await settle(tester);
        expect(find.text('No answer'), findsNWidgets(3));
        await tester.tap(find.text('Show 1 more source'));
        await settle(tester);
        expect(find.text('No answer'), findsNWidgets(4));
      });

      testWidgets('Retry asks that source alone, its line keeps its place '
          'and goes when it answers', (tester) async {
        final script = _script()
          ..answers['*'] = {'lrclib': _failed, 'netease': _failed}
          ..gates['retry:lrclib'] = Completer<void>();
        await openPicker(
          tester,
          script: script,
          overrides: _sources(),
          size: size,
        );
        await settle(tester);
        final place = _top(tester, 'LRCLIB');
        await tester.tap(_button('Retry LRCLIB'));
        await tester.pump();
        expect(script.retries, ['lrclib']);
        expect(find.text('Retrying'), findsOneWidget);
        expect(find.text('No answer'), findsOneWidget);
        expect(_top(tester, 'LRCLIB'), place);
        script.gates['retry:lrclib']!.complete();
        await settle(tester);
        // Still no answer.
        expect(find.text('No answer'), findsNWidgets(2));
        script
          ..gates.remove('retry:lrclib')
          ..retryAnswers['lrclib'] = results([candidate('lrclib', 'a')]);
        await tester.tap(_button('Retry LRCLIB'));
        await settle(tester);
        expect(find.text('No answer'), findsOneWidget);
        expect(find.byType(PickerResultRow), findsOneWidget);
        expect(script.searches, ['Song Singer']);
      });

      testWidgets('needs setup: its button opens the plugin page and closes '
          'the picker', (tester) async {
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
        expect(find.text('Needs setup'), findsOneWidget);
        await tester.tap(_button('Open plugin page'));
        await tester.pumpAndSettle();
        expect(
          picker.locationWithQuery,
          '/settings/plugins/p/lrclib?section=config',
        );
        expect(find.text('Choose lyrics'), findsNothing);
      });

      testWidgets('busy: says until when, and has Retry only from then', (
        tester,
      ) async {
        final until = clock.now().add(const Duration(minutes: 5));
        final script = SearchScript()
          ..answers['*'] = {
            'lrclib': SourceSearch(SourceSearchPhase.paused, until: until),
          };
        await openPicker(
          tester,
          script: script,
          overrides: _sources(),
          size: size,
        );
        await settle(tester);
        expect(
          find.text('Busy · try again at ${timeOfDayText(until)}'),
          findsOneWidget,
        );
        expect(_button('Retry LRCLIB'), findsNothing);
        await tester.pump(const Duration(minutes: 5));
        expect(_button('Retry LRCLIB'), findsOneWidget);
      });

      testWidgets('lines that come and go leave the scrolled rows in place', (
        tester,
      ) async {
        final script = _script()
          ..enabled = ['lrclib', 'netease', 'kugou']
          ..sourceGates['netease'] = Completer<void>()
          ..sourceGates['kugou'] = Completer<void>()
          ..answers['*'] = {
            'lrclib': results([
              for (var i = 0; i < 20; i++) candidate('lrclib', 'r$i'),
            ]),
            'netease': _failed,
          };
        await openPicker(
          tester,
          script: script,
          overrides: _three(),
          size: size,
        );
        await settle(tester);
        tester
            .state<ScrollableState>(
              find.descendant(
                of: find.byType(PickerResults),
                matching: find.byType(Scrollable),
              ),
            )
            .position
            .jumpTo(200);
        await tester.pump();
        final row = find.textContaining('Song r4');
        final before = tester.getTopLeft(row);
        // A line is added, then one goes.
        script.sourceGates['netease']!.complete();
        await settle(tester);
        expect(tester.getTopLeft(row), before);
        script.sourceGates['kugou']!.complete();
        await settle(tester);
        expect(tester.getTopLeft(row), before);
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
        expect(find.textContaining('New hit'), findsOneWidget);
        expect(find.textContaining('Old hit'), findsNothing);
      });

      testWidgets('a touch or hover before any result leaves the first '
          'answers in order', (tester) async {
        final script = _slowAndBetter()..sourceGates['lrclib'] = Completer();
        await openPicker(
          tester,
          script: script,
          overrides: _sources(),
          size: size,
        );
        await settle(tester);
        if (name == 'mobile') {
          await tester.tap(find.text('NetEase'));
        } else {
          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          await mouse.addPointer(location: Offset.zero);
          addTearDown(mouse.removePointer);
          await mouse.moveTo(tester.getCenter(find.text('For this song only')));
        }
        await tester.pump();
        script.sourceGates['lrclib']!.complete();
        await settle(tester);
        script.sourceGates['netease']!.complete();
        await settle(tester);
        expect(_top(tester, 'New'), lessThan(_top(tester, 'Old')));
        expect(find.text('More results'), findsNothing);
      });

      testWidgets('a result is grouped by the text searched, not by what is '
          'typed', (tester) async {
        final script = _slowAndBetter();
        await openPicker(
          tester,
          script: script,
          overrides: _sources(),
          size: size,
        );
        await settle(tester);
        await tester.enterText(find.byType(TextField), 'Something else');
        script.sourceGates['netease']!.complete();
        await settle(tester);
        expect(find.byType(PickerResultRow), findsNWidgets(2));
        expect(find.text('Other results'), findsNothing);
      });

      testWidgets('once the list was scrolled, what is shown stays', (
        tester,
      ) async {
        final script = _slowAndBetter()
          ..answers['*'] = {
            'lrclib': results([
              for (var i = 0; i < 20; i++)
                candidate(
                  'lrclib',
                  'o$i',
                  title: 'Song',
                  album: 'Old $i',
                  body: plainBody,
                ),
            ]),
            'netease': results([
              candidate('netease', 'n', title: 'Song', album: 'New'),
            ]),
          };
        await openPicker(
          tester,
          script: script,
          overrides: _sources(),
          size: size,
        );
        await settle(tester);
        // No pointer: the scroll alone has to keep the list.
        tester
            .state<ScrollableState>(
              find.descendant(
                of: find.byType(PickerResults),
                matching: find.byType(Scrollable),
              ),
            )
            .position
            .jumpTo(100);
        await tester.pump();
        final before = _top(tester, 'Old 3');
        script.sourceGates['netease']!.complete();
        await settle(tester);
        expect(_top(tester, 'Old 3'), before);
      });

      if (name == 'desktop') {
        testWidgets('the wheel over a list too short to scroll keeps what is '
            'shown', (tester) async {
          final script = _slowAndBetter();
          await openPicker(
            tester,
            script: script,
            overrides: _sources(),
            size: size,
          );
          await settle(tester);
          final wheel = TestPointer(1, PointerDeviceKind.mouse);
          wheel.hover(tester.getCenter(find.text('Old')));
          await tester.sendEventToBinding(wheel.scroll(const Offset(0, 100)));
          await tester.pump();
          script.sourceGates['netease']!.complete();
          await settle(tester);
          expect(_top(tester, 'Old'), lessThan(_top(tester, 'New')));
        });
      }

      testWidgets('a plugin removed while the list is open takes its rows with '
          'it', (tester) async {
        final sources = [
          lyricsSource('lrclib', name: 'LRCLIB'),
          lyricsSource('netease', name: 'NetEase'),
        ];
        final installed = NotifierProvider<_Installed, List<LyricsSource>>(
          () => _Installed(sources),
        );
        final picker = await openPicker(
          tester,
          script: _script(),
          overrides: onlineUiOverrides(sources: sources, installed: installed),
          size: size,
        );
        await settle(tester);
        expect(find.byType(PickerResultRow), findsNWidgets(3));
        picker.container.read(installed.notifier).keep('lrclib');
        await settle(tester);
        expect(find.byType(PickerResultRow), findsNWidgets(2));
        expect(find.textContaining('NetEase'), findsNothing);
        expect(tester.takeException(), isNull);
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
        expect(find.byType(PickerResultRow), findsNWidgets(2));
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
        expect(find.textContaining(long), findsOneWidget);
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
        expect(find.text('Searching'), findsNWidgets(2));
        // A running spinner would never let the frames settle.
        await expectStill(tester);
      });

      group('result row', () {
        LyricsCandidate pictured(String remote, {String? url, String? album}) =>
            LyricsCandidate(
              providerId: 'lrclib',
              remoteId: remote,
              title: 'Song $remote',
              artist: 'Singer',
              album: album,
              duration: songLength,
              artworkUrl: url,
              body: syncedBody,
            );

        Future<FakeRemoteCovers> open(
          WidgetTester tester,
          List<LyricsCandidate> found, {
          double textScale = 1,
        }) async {
          final covers = FakeRemoteCovers();
          addTearDown(covers.close);
          await openPicker(
            tester,
            script: SearchScript()..answers['*'] = {'lrclib': results(found)},
            overrides: [
              ..._sources(),
              remoteCoversProvider.overrideWithValue(covers),
            ],
            size: size,
            textScale: textScale,
          );
          await settle(tester);
          return covers;
        }

        final rows = find.byType(PickerResultRow);
        Finder coverOf(Finder row) =>
            find.descendant(of: row, matching: find.byType(SongSourceCover));

        testWidgets('asks for the picture of its link, only when it has one', (
          tester,
        ) async {
          final covers = await open(tester, [
            pictured('a', url: 'https://x/a.jpg'),
            pictured('b'),
          ]);
          expect(covers.loads.map((l) => (l.ref.installId, l.ref.url)), [
            ('lrclib', 'https://x/a.jpg'),
          ]);
          expect(
            find.descendant(
              of: coverOf(rows.last),
              matching: find.byType(SourceMark),
            ),
            findsOneWidget,
          );
          expect(find.bySemanticsLabel(RegExp('LRCLIB')), findsWidgets);
        });

        testWidgets('a picture that comes late moves nothing', (tester) async {
          final covers = await open(tester, [
            pictured('a', url: 'https://x/a.jpg'),
          ]);
          final title = find.textContaining('Song a');
          final height = tester.getSize(rows).height;
          final place = tester.getTopLeft(title);
          covers.loads.single.complete(
            const RemoteCoverFiles(thumbPath: 'no/file', fullPath: 'no/file'),
          );
          await settle(tester);
          expect(tester.getSize(rows).height, height);
          expect(tester.getTopLeft(title), place);
        });

        testWidgets('the kind label comes before the title, the album has its '
            'own line', (tester) async {
          const long =
              'Song long with a name that goes on and on and on and on and '
              'on and on and on and on until it needs a second line for sure';
          await open(tester, [
            pictured('a'),
            candidate('lrclib', 'b', title: long, album: null),
            candidate('lrclib', 'c', album: 'The album'),
          ]);
          final label = find.descendant(
            of: rows.at(1),
            matching: find.byType(KChip),
          );
          final title = find.textContaining(long);
          expect(
            tester.getTopLeft(label).dx,
            closeTo(tester.getTopLeft(title).dx, 0.5),
          );
          expect(
            tester.getTopLeft(label).dy,
            lessThan(tester.getTopLeft(title).dy + 12),
          );
          expect(tester.getSize(title).height, greaterThan(30));
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(of: title, matching: find.byType(RichText)).first,
          );
          // The first letter of the title, after the label's inline box.
          final letter = paragraph
              .getBoxesForSelection(
                const TextSelection(baseOffset: 1, extentOffset: 2),
              )
              .single;
          expect(
            paragraph.localToGlobal(Offset(letter.left, 0)).dx -
                tester.getTopRight(label).dx,
            closeTo(8, 0.5),
          );
          // No album: the length line follows the title at once.
          final detail = find.descendant(
            of: rows.at(1),
            matching: find.byType(PickerResultDetail),
          );
          expect(
            tester.getTopLeft(detail).dy,
            closeTo(tester.getBottomLeft(title).dy, 0.5),
          );
          expect(find.text('The album'), findsOneWidget);
          expect(tester.getSize(rows.first).height, 72);
        });

        testWidgets('large text wraps the details and keeps the cover', (
          tester,
        ) async {
          const artist =
              'A singer with a very long name who sings with another singer '
              'with a long name';
          await open(tester, [
            candidate('lrclib', 'a', artist: artist),
          ], textScale: 2);
          final detail = tester.widget<PickerResultDetail>(
            find.byType(PickerResultDetail),
          );
          expect(detail.maxLines, isNull);
          expect(tester.getSize(coverOf(rows)), const Size.square(56));
          expect(tester.takeException(), isNull);
        });

        if (name == 'desktop') {
          testWidgets('the chosen row has a tick', (tester) async {
            await open(tester, [pictured('a'), pictured('b')]);
            KCheckMark mark(Finder row) => tester.widget<KCheckMark>(
              find.descendant(of: row, matching: find.byType(KCheckMark)),
            );
            expect(mark(rows.first).state, isNot(mark(rows.last).state));
          });
        }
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
          expect(find.text('Singer'), findsOneWidget);
        });
      });
    });
  }
}
