import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_facts.dart';
import 'package:hilody/src/lyrics/state/lyrics_facts_provider.dart';
import 'package:hilody/src/lyrics/state/online/online_search_provider.dart';
import 'package:hilody/src/lyrics/ui/picker/picker_controller.dart';
import 'package:hilody/src/lyrics/ui/picker/picker_preview_page.dart';
import 'package:hilody/src/lyrics/ui/picker/search_sources_sheet.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../online/online_ui_overrides.dart';
import 'picker_harness.dart';

List<Override> _sources() => onlineUiOverrides(
  sources: [
    lyricsSource('lrclib', name: 'LRCLIB'),
    lyricsSource('musix', name: 'Musixmatch'),
  ],
);

SearchScript _script() => SearchScript()
  ..enabled = ['lrclib', 'musix']
  ..answers['*'] = {
    'lrclib': results([
      candidate('lrclib', 'a'),
      candidate('lrclib', 'b', body: plainBody, length: 256),
    ]),
  };

List<ModalBarrier> _dimBarriers(WidgetTester tester) => tester
    .widgetList<ModalBarrier>(find.byType(ModalBarrier))
    .where((b) => (b.color?.a ?? 0) > 0.01)
    .toList();

void main() {
  testWidgets(
    '1e mobile: Chọn lời -> Xem trước stacks with 0.9 recede, 1 scrim, Back/swipe returns, Use closes both',
    (tester) async {
      final picker = await openPicker(
        tester,
        script: _script(),
        overrides: _sources(),
        size: const Size(400, 800),
        withBack: false,
      );
      await settle(tester);

      final sheets = find.byType(BottomSheet);
      expect(sheets, findsOneWidget);
      final pickerWidth = tester.getRect(sheets.first).width;

      // Tap result -> Xem trước opens stacked over Chọn lời.
      await tester.tap(find.textContaining('Song a'));
      await tester.pumpAndSettle();
      expect(find.byType(PickerPreviewPage), findsOneWidget);
      expect(sheets, findsNWidgets(2));
      expect(_dimBarriers(tester), hasLength(1));
      expect(
        tester.getRect(sheets.at(0)).width,
        closeTo(pickerWidth * KModal.sheetRecedeScale, 0.5),
      );

      // Swipe down closes only Xem trước.
      final topCenter = tester.getRect(sheets.last).topCenter;
      await tester.flingFrom(
        topCenter + const Offset(0, 12),
        const Offset(0, 350),
        1000,
      );
      await tester.pumpAndSettle();
      expect(find.byType(PickerPreviewPage), findsNothing);
      expect(sheets, findsOneWidget);
      expect(tester.getRect(sheets.at(0)).width, closeTo(pickerWidth, 0.5));

      // Reopen Xem trước, Back returns to list.
      await tester.tap(find.textContaining('Song a'));
      await tester.pumpAndSettle();
      expect(sheets, findsNWidgets(2));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(sheets, findsOneWidget);

      // Reopen Xem trước, tap "Use these lyrics" -> closes both and resolves once.
      await tester.tap(find.textContaining('Song a'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(KModalButton, 'Use these lyrics'));
      await tester.pumpAndSettle();
      expect(sheets, findsNothing);
      expect(picker.online.calls, ['keep:1:lrclib:a:LRCLIB']);
    },
  );

  testWidgets(
    '1e mobile: Chọn lời -> Nguồn tìm kiếm stacks with 0.9 recede, 1 scrim, Back returns',
    (tester) async {
      await openPicker(
        tester,
        script: _script(),
        overrides: _sources(),
        size: const Size(400, 800),
        withBack: false,
      );
      await settle(tester);

      final sheets = find.byType(BottomSheet);
      final pickerWidth = tester.getRect(sheets.first).width;

      await tester.tap(find.widgetWithText(KChip, 'All sources'));
      await tester.pumpAndSettle();
      expect(find.byType(SearchSourcesSheet), findsOneWidget);
      expect(sheets, findsNWidgets(2));
      expect(_dimBarriers(tester), hasLength(1));
      expect(
        tester.getRect(sheets.at(0)).width,
        closeTo(pickerWidth * KModal.sheetRecedeScale, 0.5),
      );

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(SearchSourcesSheet), findsNothing);
      expect(sheets, findsOneWidget);
      expect(tester.getRect(sheets.at(0)).width, closeTo(pickerWidth, 0.5));
    },
  );

  testWidgets(
    '1e desktop Type B: Chọn lời -> Nguồn tìm kiếm stacks with 0.95 recede, 1 dim scrim, Esc closes child',
    (tester) async {
      await openPicker(
        tester,
        script: _script(),
        overrides: _sources(),
        size: desktopSize,
      );
      await settle(tester);

      final scheme = Theme.of(
        tester.element(find.widgetWithText(KChip, 'All sources')),
      ).colorScheme;
      final pickerWidth = tester.getRect(find.byType(Dialog).first).width;

      await tester.tap(find.widgetWithText(KChip, 'All sources'));
      await tester.pumpAndSettle();
      expect(find.byType(SearchSourcesSheet), findsOneWidget);
      expect(find.byType(Dialog), findsNWidgets(2));
      expect(_dimBarriers(tester), hasLength(1));
      expect(
        tester.getRect(find.byType(Dialog).first).width,
        closeTo(pickerWidth * KModal.dialogRecedeScale, 0.5),
      );
      expect(
        tester.widget<Dialog>(find.byType(Dialog).first).backgroundColor,
        equals(KModal.dialogRecedeSurface(scheme)),
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(SearchSourcesSheet), findsNothing);
      expect(find.byType(Dialog), findsOneWidget);
    },
  );

  testWidgets('dragged closed: asks only after the query was edited', (
    tester,
  ) async {
    Future<void> flickDown() async {
      await tester.flingFrom(
        tester.getTopLeft(find.byType(BottomSheet)) + const Offset(200, 12),
        const Offset(0, 300),
        2000,
      );
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
    }

    await openPicker(tester, script: _script(), overrides: _sources());
    await settle(tester);
    await searchFor(tester, 'something else');
    await settle(tester);
    await flickDown();
    expect(find.text('Discard search results?'), findsOneWidget);
    await tester.tap(find.text('Stay'));
    await settle(tester);
    expect(find.text('something else'), findsOneWidget);
    await flickDown();
    await tester.tap(find.text('Discard'));
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('dragged closed with the first query: no question', (
    tester,
  ) async {
    await openPicker(tester, script: _script(), overrides: _sources());
    await settle(tester);
    await tester.flingFrom(
      tester.getTopLeft(find.byType(BottomSheet)) + const Offset(200, 12),
      const Offset(0, 300),
      2000,
    );
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(BottomSheet), findsNothing);
  });

  test(
    'text typed before the song facts load is kept and counts as edited',
    () async {
      final facts = StreamController<LyricsFacts>();
      addTearDown(facts.close);
      final container = ProviderContainer(
        overrides: [
          onlineSearchProvider.overrideWith2(
            (id) => FakeSearch(id, SearchScript()),
          ),
          lyricsFactsProvider.overrideWith((ref, id) => facts.stream),
        ],
      );
      addTearDown(container.dispose);
      final provider = pickerControllerProvider(const TrackId(1));
      container.listen(provider, (_, _) {});
      final boot = container.read(provider.notifier).boot();
      container.read(provider.notifier).setText('typed early');
      facts.add(songFacts());
      await boot;
      final state = container.read(provider);
      expect(state.text, 'typed early');
      expect(state.defaultText, isNotEmpty);
      expect(state.defaultText, isNot(state.text));
    },
  );
}
