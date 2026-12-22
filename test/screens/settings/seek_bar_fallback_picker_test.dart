import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_skin_fallback_picker.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_previews.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../support/icon_button_finders.dart';
import 'support/settings_host.dart';

const _row = 'While a track has no waveform';

/// The picture of a picker row: the still frame, 96 x 48.
Finder get _rowPreviews => find.descendant(
  of: find.byType(SelectionRow),
  matching: find.byType(SeekStylePreview),
);

void main() {
  for (final (name, size) in [
    ('mobile', const Size(400, 1400)),
    ('desktop', const Size(1400, 1400)),
  ]) {
    group(name, () {
      testWidgets('opens as a sheet with title, caption and two picture rows', (
        tester,
      ) async {
        await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: size,
          reduceMotion: true,
        );
        await tester.ensureVisible(find.text(_row));
        await tester.tap(find.text(_row));
        await tester.pumpAndSettle();
        expect(find.text('Fallback style ★'), findsOneWidget);
        expect(find.byType(SelectionRow), findsNWidgets(3));
        expect(_rowPreviews, findsNWidgets(3));
        for (final p in tester.widgetList<SeekStylePreview>(_rowPreviews)) {
          expect(p.animate, isFalse, reason: 'rows draw the still frame');
          expect(p.playing, isFalse);
        }
        expect(tester.getSize(_rowPreviews.first), const Size(96, 48));
        // A sheet: on desktop it docks to the trailing edge, 400 wide.
        if (size.width > 1200) {
          expect(
            tester.getRect(find.byType(SelectionRow).first).right,
            lessThanOrEqualTo(size.width),
          );
          expect(
            tester.getRect(find.byType(SelectionRow).first).left,
            greaterThanOrEqualTo(size.width - 400 - 0.5),
          );
        } else {
          expect(
            tester.getRect(find.byType(SelectionRow).first).width,
            size.width,
          );
        }
      });

      testWidgets('✕ and Esc close without writing', (tester) async {
        final h = await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: size,
          reduceMotion: true,
        );
        await tester.ensureVisible(find.text(_row));
        await tester.tap(find.text(_row));
        await tester.pumpAndSettle();
        if (size.width > 1200) {
          await tester.tap(byIconButton('Close'));
        } else {
          expect(byIconButton('Close'), findsNothing);
          await tester.binding.handlePopRoute();
        }
        await tester.pumpAndSettle();
        expect(find.text('Fallback style ★'), findsNothing);
        await tester.tap(find.text(_row));
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('Fallback style ★'), findsNothing);
        expect(h.store.read('playback.seek_bar_fallback'), isNull);
        expect(h.store.read('playback.seek_bar_style'), isNull);
      });
    });
  }

  testWidgets('choosing the already-stored ★ value writes nothing', (
    tester,
  ) async {
    final h = await pumpSettings(
      tester,
      location: SettingsPaths.seekBar,
      reduceMotion: true,
      size: const Size(400, 1400),
    );
    await tester.ensureVisible(find.text(_row));
    await tester.tap(find.text(_row));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(SelectionRow),
        matching: find.text('Flat bar'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Fallback style ★'), findsNothing);
    expect(h.store.read('playback.seek_bar_fallback'), isNull);
  });

  test('only styles that need no waveform can be the fallback', () {
    expect(
      [
        for (final s in SeekBarStyle.values)
          if (seekFallbackOf(s) != null) s,
      ],
      [SeekBarStyle.squiggle, SeekBarStyle.strands, SeekBarStyle.flat],
    );
  });
}
