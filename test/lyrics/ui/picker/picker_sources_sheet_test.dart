import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/online/online_search_state.dart';
import 'package:hilody/src/lyrics/ui/picker/picker_result_row.dart';
import 'package:hilody/src/lyrics/ui/picker/search_sources_sheet.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../online/online_ui_overrides.dart';
import 'picker_harness.dart';

List<Override> _sources() => onlineUiOverrides(
  sources: [
    lyricsSource('lrclib', name: 'LRCLIB'),
    lyricsSource('musix', name: 'Musixmatch'),
    lyricsSource('netease', name: 'NetEase'),
  ],
);

SearchScript _script() => SearchScript()
  ..enabled = ['lrclib', 'musix', 'netease']
  ..answers['*'] = {
    'lrclib': results([candidate('lrclib', 'a'), candidate('lrclib', 'b')]),
    'netease': results([candidate('netease', 'c')]),
    // Musixmatch answered with nothing.
  };

Finder _sourceRow(String name) => find
    .ancestor(of: find.text(name), matching: find.byType(SelectionRow))
    .first;

Future<OpenedPicker> _open(
  WidgetTester tester,
  Size size, {
  SearchScript? script,
}) async {
  final picker = await openPicker(
    tester,
    script: script ?? _script(),
    overrides: _sources(),
    size: size,
  );
  await settle(tester);
  await tester.tap(find.widgetWithText(KChip, 'All sources'));
  if (script == null) {
    await tester.pumpAndSettle();
  } else {
    await settle(tester);
  }
  return picker;
}

void main() {
  for (final (name, size) in [
    ('mobile', const Size(400, 800)),
    ('desktop', desktopSize),
  ]) {
    group(name, () {
      testWidgets('the chip opens "Search sources" with every source and its '
          'count', (tester) async {
        final handle = tester.ensureSemantics();
        await _open(tester, size);
        expect(find.byType(SearchSourcesSheet), findsOneWidget);
        expect(find.text('Search sources'), findsOneWidget);
        // "All sources" counts every result, LRCLIB its own two.
        expect(find.text('3 results'), findsOneWidget);
        expect(find.text('2 results'), findsOneWidget);
        expect(find.text('1 result'), findsOneWidget);
        expect(find.text('No results'), findsOneWidget);
        expect(
          tester.getSemantics(_sourceRow('All sources')),
          isSemantics(isSelected: true),
        );
        // Musixmatch has nothing to show: its row is not a choice.
        expect(
          tester.getSemantics(_sourceRow('Musixmatch')),
          isSemantics(isEnabled: false),
        );
        handle.dispose();
      });

      testWidgets('choosing a source lists only it and names it on the '
          'chip', (tester) async {
        await _open(tester, size);
        await tester.tap(find.text('LRCLIB').last);
        await tester.pumpAndSettle();
        expect(find.byType(SearchSourcesSheet), findsNothing);
        expect(find.widgetWithText(KChip, 'LRCLIB'), findsOneWidget);
        expect(find.byType(PickerResultRow), findsNWidgets(2));
        // Back to everything.
        await tester.tap(find.widgetWithText(KChip, 'LRCLIB'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('All sources').last);
        await tester.pumpAndSettle();
        expect(find.widgetWithText(KChip, 'All sources'), findsOneWidget);
      });

      testWidgets('a source without results says why, as the card does', (
        tester,
      ) async {
        final until = DateTime(2030, 1, 1, 21, 5);
        await _open(
          tester,
          size,
          script: _script()
            ..sourceGates['netease'] = Completer<void>()
            ..answers['*'] = {
              'lrclib': const SourceSearch(
                SourceSearchPhase.failed,
                failure: SourceSearchFailure.server,
              ),
              'musix': SourceSearch(SourceSearchPhase.paused, until: until),
            },
        );
        Finder under(String name, String line) =>
            find.descendant(of: _sourceRow(name), matching: find.text(line));
        expect(under('LRCLIB', 'No answer'), findsOneWidget);
        expect(
          under('Musixmatch', 'Busy · try again at 21:05'),
          findsOneWidget,
        );
        expect(under('NetEase', 'Searching…'), findsOneWidget);
      });

      testWidgets(
        'desktop close or mobile Back closes the sheet and keeps the filter',
        (tester) async {
          await _open(tester, size);
          final close = find.descendant(
            of: find.byType(SearchSourcesSheet),
            matching: find.byIcon(KIcons.close),
          );
          if (name == 'desktop') {
            await tester.tap(close);
          } else {
            expect(close, findsNothing);
            await tester.binding.handlePopRoute();
          }
          await tester.pumpAndSettle();
          expect(find.byType(SearchSourcesSheet), findsNothing);
          expect(find.widgetWithText(KChip, 'All sources'), findsOneWidget);
        },
      );
    });
  }
}
