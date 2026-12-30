import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_candidate.dart';
import 'package:hilody/src/lyrics/state/online/online_search_provider.dart';
import 'package:hilody/src/lyrics/ui/picker/picker_controller.dart';
import 'package:hilody/src/lyrics/ui/picker/picker_result_row.dart';
import 'package:hilody/src/lyrics/ui/picker/picker_results.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../online/online_ui_overrides.dart';
import 'picker_harness.dart';

const _shells = [('mobile', Size(400, 800)), ('desktop', desktopSize)];
const _karaokeBody = LyricsBody(
  syncedLrc: '[00:12.00]First line',
  wordTimed: true,
);
const _more = 'More results';

List<Override> _sources() => onlineUiOverrides(
  sources: [
    lyricsSource('lrclib', name: 'LRCLIB'),
    lyricsSource('netease', name: 'NetEase'),
    lyricsSource('kugou', name: 'Kugou'),
  ],
);

/// A result of the song itself, told apart by its album.
LyricsCandidate _song(
  String source,
  String album, {
  LyricsBody? body = syncedBody,
  int length = 252,
}) => candidate(
  source,
  album,
  title: 'Song',
  album: album,
  body: body,
  length: length,
);

/// "Old" answers at once; "New", which ranks above it, when its gate opens.
SearchScript _script() => SearchScript()
  ..enabled = ['lrclib', 'netease']
  ..sourceGates['netease'] = Completer<void>()
  ..answers['*'] = {
    'lrclib': results([_song('lrclib', 'Old', body: plainBody)]),
    'netease': results([_song('netease', 'New')]),
  };

double _top(WidgetTester tester, String album) =>
    tester.getTopLeft(find.text(album)).dy;

Future<void> _arrive(
  WidgetTester tester,
  SearchScript script, [
  String source = 'netease',
]) async {
  script.sourceGates[source]!.complete();
  await settle(tester);
}

Finder _use() => find.widgetWithText(KModalButton, 'Use these lyrics');

void main() {
  for (final (name, size) in _shells) {
    group(name, () {
      Future<OpenedPicker> open(
        WidgetTester tester,
        SearchScript script,
      ) async {
        final picker = await openPicker(
          tester,
          script: script,
          overrides: _sources(),
          size: size,
        );
        await settle(tester);
        return picker;
      }

      testWidgets('a better source within five seconds goes to the top', (
        tester,
      ) async {
        final script = _script();
        await open(tester, script);
        await _arrive(tester, script);
        expect(_top(tester, 'New'), lessThan(_top(tester, 'Old')));
        expect(find.text(_more), findsNothing);
      });

      testWidgets('after five seconds what is shown stays and the rest goes '
          'under "More results"', (tester) async {
        final script = _script();
        await open(tester, script);
        await tester.pump(pickerSettleAfter);
        final before = _top(tester, 'Old');
        await _arrive(tester, script);
        expect(_top(tester, 'Old'), before);
        expect(_top(tester, _more), greaterThan(before));
        expect(_top(tester, 'New'), greaterThan(_top(tester, _more)));
      });

      testWidgets('once a row was touched, what is shown stays', (
        tester,
      ) async {
        final script = _script();
        await open(tester, script);
        final touch = await tester.startGesture(
          tester.getCenter(find.text('Old')),
        );
        await touch.cancel();
        final before = _top(tester, 'Old');
        await _arrive(tester, script);
        expect(_top(tester, 'Old'), before);
        expect(_top(tester, 'New'), greaterThan(_top(tester, _more)));
      });

      testWidgets('once the list was scrolled, what is shown stays', (
        tester,
      ) async {
        final script = _script()
          ..answers['*'] = {
            'lrclib': results([
              for (var i = 0; i < 20; i++)
                _song('lrclib', 'Old $i', body: plainBody),
            ]),
            'netease': results([_song('netease', 'New')]),
          };
        await open(tester, script);
        await tester.drag(find.text('Old 2'), const Offset(0, -100));
        await settle(tester);
        final before = _top(tester, 'Old 3');
        await _arrive(tester, script);
        expect(_top(tester, 'Old 3'), before);
      });

      testWidgets('the first answer is not "more", however slow', (
        tester,
      ) async {
        final script = _script()..sourceGates['lrclib'] = Completer<void>();
        await open(tester, script);
        await tester.pump(pickerSettleAfter);
        await _arrive(tester, script, 'lrclib');
        expect(find.text(_more), findsNothing);
        await _arrive(tester, script);
        expect(_top(tester, _more), greaterThan(_top(tester, 'Old')));
      });

      testWidgets('lyrics fetched later move nothing', (tester) async {
        final script = SearchScript()
          ..enabled = ['lrclib', 'netease', 'kugou']
          ..sourceGates['kugou'] = Completer<void>()
          ..bodies['B'] = _karaokeBody
          ..answers['*'] = {
            'lrclib': results([_song('lrclib', 'A', length: 254)]),
            'netease': results([_song('netease', 'B', body: null)]),
            'kugou': results([_song('kugou', 'C', body: plainBody)]),
          };
        final picker = await open(tester, script);
        await picker.container
            .read(onlineSearchProvider(const TrackId(1)).notifier)
            .fetchLyrics(_song('netease', 'B', body: null));
        await settle(tester);
        expect(find.text('Karaoke'), findsOneWidget);
        expect(_top(tester, 'A'), lessThan(_top(tester, 'B')));
        await _arrive(tester, script, 'kugou');
        expect(_top(tester, 'A'), lessThan(_top(tester, 'C')));
        expect(_top(tester, 'C'), lessThan(_top(tester, 'B')));
      });

      testWidgets('a new search starts a new list; a blank one keeps it', (
        tester,
      ) async {
        final script = _script();
        await open(tester, script);
        await tester.pump(pickerSettleAfter);
        await _arrive(tester, script);
        expect(find.text(_more), findsOneWidget);
        await searchFor(tester, 'Song Singer');
        await settle(tester);
        expect(find.text(_more), findsNothing);
        expect(_top(tester, 'New'), lessThan(_top(tester, 'Old')));
        await searchFor(tester, ' ');
        await settle(tester);
        expect(find.byType(PickerResultRow), findsNWidgets(2));
      });

      testWidgets('one source alone has no "More results"; all of them again '
          'are as before', (tester) async {
        final script = _script();
        final picker = await open(tester, script);
        await tester.pump(pickerSettleAfter);
        await _arrive(tester, script);
        final controller = picker.container.read(
          pickerControllerProvider(const TrackId(1)).notifier,
        );
        controller.setFilter('netease');
        await settle(tester);
        expect(find.text('Old'), findsNothing);
        expect(find.text('New'), findsOneWidget);
        expect(find.text(_more), findsNothing);
        controller.setFilter(null);
        await settle(tester);
        expect(_top(tester, 'New'), greaterThan(_top(tester, _more)));
        expect(_top(tester, 'Old'), lessThan(_top(tester, _more)));
      });
    });
  }

  group('desktop choice', () {
    Future<OpenedPicker> open(WidgetTester tester, SearchScript script) async {
      final picker = await openPicker(
        tester,
        script: script,
        overrides: _sources(),
        size: desktopSize,
      );
      await settle(tester);
      return picker;
    }

    testWidgets('a clicked row stays chosen and is the one used', (
      tester,
    ) async {
      final script = _script();
      final picker = await open(tester, script);
      await tester.tap(find.text('Old'));
      await tester.pump();
      await _arrive(tester, script);
      expect(find.text('Preview · LRCLIB'), findsOneWidget);
      await tester.tap(_use());
      await tester.pumpAndSettle();
      expect(picker.online.calls, ['keep:1:lrclib:Old:LRCLIB']);
    });

    testWidgets('a touch beside the rows keeps what is shown', (tester) async {
      final script = _script();
      await open(tester, script);
      final list = tester.getRect(find.byType(PickerResults));
      await tester.tapAt(list.bottomCenter - const Offset(0, 8));
      final before = _top(tester, 'Old');
      await _arrive(tester, script);
      expect(_top(tester, 'Old'), before);
    });

    testWidgets('the focus on "Use these lyrics" keeps the chosen result: '
        'Enter uses the one shown', (tester) async {
      final script = _script();
      final picker = await open(tester, script);
      final label = find.descendant(
        of: _use(),
        matching: find.text('Use these lyrics'),
      );
      Focus.of(tester.element(label)).requestFocus();
      await tester.pump();
      await _arrive(tester, script);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(picker.online.calls, ['keep:1:lrclib:Old:LRCLIB']);
    });

    for (final (where, target) in [
      ('footer', 'For this song only'),
      ('preview', 'Preview · LRCLIB'),
    ]) {
      testWidgets('the pointer over the $where keeps what is shown', (
        tester,
      ) async {
        final script = _script();
        await open(tester, script);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);
        await mouse.moveTo(tester.getCenter(find.text(target)));
        await tester.pump();
        await _arrive(tester, script);
        expect(find.text('Preview · LRCLIB'), findsOneWidget);
        expect(_top(tester, 'New'), greaterThan(_top(tester, 'Old')));
      });
    }

    testWidgets('untouched, the preview follows the first row', (tester) async {
      final script = _script();
      await open(tester, script);
      expect(find.text('Preview · LRCLIB'), findsOneWidget);
      await _arrive(tester, script);
      expect(find.text('Preview · NetEase'), findsOneWidget);
    });
  });
}
