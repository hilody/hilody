import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/ui/picker/lyrics_picker.dart'
    show PickedLyrics;
import 'package:hilody/src/lyrics/ui/picker/picker_preview_page.dart';
import 'package:hilody/src/lyrics/ui/picker/picker_result_row.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/modal_size.dart';
import '../online/online_ui_overrides.dart';
import 'picker_harness.dart';

List<Override> _sources() =>
    onlineUiOverrides(sources: [lyricsSource('lrclib', name: 'LRCLIB')]);

SearchScript _script() => SearchScript()
  ..answers['*'] = {
    'lrclib': results([
      candidate('lrclib', 'a'),
      candidate('lrclib', 'b', body: plainBody, length: 256),
    ]),
  };

Finder _use() => find.widgetWithText(KModalButton, 'Use these lyrics');

Future<OpenedPicker> _open(
  WidgetTester tester, {
  SearchScript? script,
  Size size = const Size(400, 800),
  double textScale = 1,
}) async {
  final picker = await openPicker(
    tester,
    script: script ?? _script(),
    overrides: _sources(),
    size: size,
    textScale: textScale,
  );
  await settle(tester);
  return picker;
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

void main() {
  testModalSizes(
    'picker',
    desktop: const Size(780, 640),
    portraitHeight: 800,
    landscapeHeight: 392,
    open: (tester, size) async {
      await openPicker(
        tester,
        size: size,
        script: _script(),
        overrides: _sources(),
        withBack: false,
      );
      await settle(tester);
    },
  );

  testWidgets('the list has no footer and no chosen result', (tester) async {
    await _open(tester);
    expect(_use(), findsNothing);
    expect(find.text('Cancel'), findsNothing);
    expect(find.text('For this song only'), findsNothing);
    expect(find.byType(SelectionRow), findsNothing);
  });

  testWidgets('a tap opens the preview page: source line, whole lyrics with '
      'timestamps, footer', (tester) async {
    final handle = tester.ensureSemantics();
    await _open(tester);
    await tester.tap(find.textContaining('Song a'));
    await tester.pumpAndSettle();
    expect(find.byType(PickerPreviewPage), findsOneWidget);
    expect(find.text('Preview'), findsOneWidget);
    expect(find.textContaining('LRCLIB · Synced · 4:12 '), findsOneWidget);
    expect(find.textContaining(' · Singer'), findsWidgets);
    expect(find.text('First line'), findsOneWidget);
    expect(find.text('Second line'), findsOneWidget);
    expect(find.text('0:12'), findsOneWidget);
    expect(find.text('♪'), findsOneWidget);
    expect(find.text('Plain lyrics, no timestamps'), findsNothing);
    expect(find.text('For this song only'), findsOneWidget);
    expect(tester.getSemantics(_use()), isSemantics(isEnabled: true));
    handle.dispose();
  });

  testWidgets('plain lyrics: a note instead of timestamps, the difference '
      'shows on the source line', (tester) async {
    await _open(tester);
    await tester.tap(find.textContaining('Song b'));
    await tester.pumpAndSettle();
    expect(find.text('Plain lyrics, no timestamps'), findsOneWidget);
    expect(find.text('Plain one'), findsOneWidget);
    expect(find.text('0:12'), findsNothing);
    expect(find.textContaining('LRCLIB · Plain · 4:16 '), findsOneWidget);
    expect(find.text('+4 s'), findsWidgets);
  });

  testWidgets('Back: preview, then list, then back to the source modal', (
    tester,
  ) async {
    final picker = await _open(tester);
    await tester.tap(find.textContaining('Song a'));
    await tester.pumpAndSettle();
    await _back(tester);
    expect(find.byType(PickerPreviewPage), findsNothing);
    expect(find.text('Choose lyrics'), findsOneWidget);
    await _back(tester);
    expect(find.text('Choose lyrics'), findsNothing);
    expect(picker.log, ['back']);
    expect(picker.online.calls, isEmpty);
  });

  testWidgets('← of the preview goes back to the list', (tester) async {
    await _open(tester);
    await tester.tap(find.textContaining('Song a'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is KIconButton && w.tooltip == 'Back to the list',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(PickerPreviewPage), findsNothing);
    expect(find.text('Choose lyrics'), findsOneWidget);
  });

  testWidgets('without a way back, Back just closes the picker', (
    tester,
  ) async {
    final picker = await openPicker(
      tester,
      script: _script(),
      overrides: _sources(),
      withBack: false,
    );
    await settle(tester);
    await _back(tester);
    expect(find.text('Choose lyrics'), findsNothing);
    expect(picker.log, isEmpty);
  });

  testWidgets('← of the list closes and goes back', (tester) async {
    final picker = await _open(tester);
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is KIconButton && w.tooltip == 'Back to Lyrics for this song',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Choose lyrics'), findsNothing);
    expect(picker.log, ['back']);
  });

  testWidgets('Use these lyrics in the preview closes both pages and keeps '
      'the result', (tester) async {
    final picker = await _open(tester);
    await tester.tap(find.textContaining('Song b'));
    await tester.pumpAndSettle();
    await tester.tap(_use());
    await tester.pumpAndSettle();
    expect(find.byType(PickerPreviewPage), findsNothing);
    expect(find.text('Choose lyrics'), findsNothing);
    expect(picker.online.calls, ['keep:1:lrclib:b:LRCLIB']);
    expect(picker.log, isEmpty);
  });

  testWidgets('a result without lyrics loads them on the page; Use waits', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final script = SearchScript()
      ..answers['*'] = {
        'lrclib': results([candidate('lrclib', 'two', body: null)]),
      }
      ..bodies['two'] = syncedBody
      ..fetchGates['two'] = Completer<void>();
    await _open(tester, script: script);
    expect(script.fetched, isEmpty);
    await tester.tap(find.textContaining('Song two'));
    // Not pumpAndSettle: the loading spinner never settles.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(script.fetched, ['two']);
    expect(find.text('Loading lyrics…'), findsOneWidget);
    expect(tester.getSemantics(_use()), isSemantics(isEnabled: false));
    script.fetchGates['two']!.complete();
    await settle(tester);
    expect(find.text('First line'), findsOneWidget);
    expect(tester.getSemantics(_use()), isSemantics(isEnabled: true));
    handle.dispose();
  });

  testWidgets('a failed lyrics fetch says so on the page and keeps Use off', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final script = SearchScript()
      ..answers['*'] = {
        'lrclib': results([candidate('lrclib', 'two', body: null)]),
      };
    await _open(tester, script: script);
    await tester.tap(find.textContaining('Song two'));
    await tester.pumpAndSettle();
    expect(
      find.text('Could not load the lyrics of this result'),
      findsOneWidget,
    );
    expect(tester.getSemantics(_use()), isSemantics(isEnabled: false));
    handle.dispose();
  });

  testWidgets(
    'Use after a track change in preview keeps the original pick once',
    (tester) async {
      final picker = await _open(tester);
      final route = ModalRoute.of(tester.element(find.text('Choose lyrics')))!;
      final below = ModalRoute.of(
        tester.element(find.text('open', skipOffstage: false)),
      )!;
      final results = <Object?>[];
      route.popped.then(results.add);
      await tester.tap(find.textContaining('Song b'));
      await tester.pumpAndSettle();
      picker.play(2);
      await tester.pumpAndSettle();
      await tester.tap(_use());
      await tester.pumpAndSettle();
      expect(picker.online.calls, ['keep:1:lrclib:b:LRCLIB']);
      expect(results, [isA<PickedLyrics>()]);
      expect(route.isActive, isFalse);
      expect(below.isCurrent, isTrue);
      expect(find.byType(PickerPreviewPage), findsNothing);
      expect(find.text('Choose lyrics'), findsNothing);
      expect(find.text('open'), findsOneWidget);
      expect(picker.log, isEmpty);
    },
  );

  for (final action in ['Back', 'Use']) {
    testWidgets('A → B → A in preview then $action closes the picker', (
      tester,
    ) async {
      final picker = await _open(tester);
      await tester.tap(find.textContaining('Song b'));
      await tester.pumpAndSettle();
      picker.play(2);
      await tester.pumpAndSettle();
      picker.play(1);
      await tester.pumpAndSettle();
      expect(find.byType(PickerPreviewPage), findsOneWidget);
      expect(picker.online.calls, isEmpty);
      if (action == 'Back') {
        await _back(tester);
        expect(picker.online.calls, isEmpty);
      } else {
        await tester.tap(_use());
        await tester.pumpAndSettle();
        expect(picker.online.calls, ['keep:1:lrclib:b:LRCLIB']);
      }
      expect(find.byType(PickerPreviewPage), findsNothing);
      expect(find.text('Choose lyrics'), findsNothing);
      expect(find.text('open'), findsOneWidget);
      expect(picker.log, isEmpty);
    });
  }

  testWidgets('an initial playback mismatch waits for a track change', (
    tester,
  ) async {
    final picker = await _open(tester);
    picker.play(2);
    await tester.pumpAndSettle();
    // Reopen for track 1 while track 2 is already playing.
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Choose lyrics'), findsOneWidget);
    picker.play(3);
    await tester.pumpAndSettle();
    expect(find.text('Choose lyrics'), findsNothing);
    expect(picker.online.calls, isEmpty);
    expect(picker.log, isEmpty);
  });

  testWidgets('following the playing song closes the picker over the open '
      'preview too', (tester) async {
    final picker = await _open(tester);
    await tester.tap(find.textContaining('Song a'));
    await tester.pumpAndSettle();
    picker.play(2);
    await tester.pumpAndSettle();
    // The preview is still the current route; closing it lets the picker go.
    await _back(tester);
    expect(find.text('Choose lyrics'), findsNothing);
    expect(find.text('open'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('long names at 200 % text and a narrow phone: no overflow', (
    tester,
  ) async {
    const long =
        'Một bài hát có cái tên dài dằng dặc đến mức không thể nào vừa trong '
        'một dòng của trang xem trước';
    final script = SearchScript()
      ..answers['*'] = {
        'lrclib': results([
          candidate(
            'lrclib',
            'v',
            title: long,
            artist: 'Nghệ sĩ có tên cũng rất là dài và nhiều chữ',
          ),
        ]),
      };
    await _open(
      tester,
      script: script,
      size: const Size(360, 640),
      textScale: 2,
    );
    // The row is taller than the list at this size: tap its top edge.
    await tester.tapAt(
      tester.getTopLeft(find.byType(PickerResultRow)) + const Offset(60, 12),
    );
    await tester.pumpAndSettle();
    expect(find.byType(PickerPreviewPage), findsOneWidget);
    expect(find.text('First line'), findsOneWidget);
    expect(
      find.widgetWithText(KModalButton, 'Use these lyrics'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  // The phone in landscape with its keyboard up: about 70 dp of the sheet are
  // left to scroll.
  testWidgets('landscape with the keyboard: a drag from the search field or '
      'the rows reaches every result', (tester) async {
    final script = SearchScript()
      ..answers['*'] = {
        'lrclib': results([
          for (var i = 0; i < 20; i++) candidate('lrclib', 'r$i'),
        ]),
      };
    await openPicker(
      tester,
      script: script,
      overrides: _sources(),
      size: const Size(873, 393),
    );
    await settle(tester);
    tester.view.padding = const FakeViewPadding(top: 30);
    tester.view.viewPadding = const FakeViewPadding(top: 30);
    await tester.showKeyboard(find.byType(TextField));
    tester.view.viewInsets = const FakeViewPadding(bottom: 230);
    await tester.pumpAndSettle();
    final keyboardTop = 393.0 - 230;
    final view = find.byType(CustomScrollView);
    final window = tester.getRect(view);
    printOnFailure(
      'viewport $window, field ${tester.getRect(find.byType(TextField))}',
    );
    expect(window.bottom, lessThanOrEqualTo(keyboardTop));

    await tester.dragFrom(
      tester.getCenter(find.byType(TextField)),
      const Offset(0, -120),
    );
    await tester.pumpAndSettle();
    final position = tester
        .state<ScrollableState>(
          find.descendant(of: view, matching: find.byType(Scrollable)).first,
        )
        .position;
    expect(position.pixels, greaterThan(0), reason: 'drag from the field');

    for (var i = 0; i < 60; i++) {
      if (find.textContaining('Song r19').hitTestable().evaluate().isNotEmpty) {
        break;
      }
      await tester.dragFrom(
        Offset(window.center.dx, window.bottom - 4),
        Offset(0, -(window.height - 8)),
      );
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('Song r19').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
