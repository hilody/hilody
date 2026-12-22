import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_size.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_status.dart';
import 'package:hilody/src/lyrics/state/translation/translation_settings.dart';
import 'package:hilody/src/lyrics/state/translation/translation_view.dart';
import 'package:hilody/src/lyrics/ui/now_playing_lyric_line.dart';
import 'package:hilody/src/lyrics/ui/translation/shown_translation.dart';
import 'package:hilody/src/lyrics/ui/translation/translation_placeholder.dart';
import 'package:material_ui/material_ui.dart';

import '../lyrics_ui_host.dart';
import 'translation_ui_host.dart';

final _long = ('And every time the radio is playing ' * 6).trim();

void main() {
  Future<LyricsUiHost> open(
    WidgetTester tester, {
    required TranslationView view,
    bool on = true,
    bool replace = false,
    String target = 'vi',
    TranslationSize size = TranslationSize.medium,
    double textScale = 1,
    String Function(int)? line,
  }) async {
    final host = LyricsUiHost(
      lyrics: LyricsShown(
        line == null ? syncedLyrics(10) : syncedLyrics(10, text: line),
      ),
      line: 3,
      extra: translationOverrides(target: target),
    );
    if (on) await turnTranslationOn(host.container, replace: replace);
    await host.container.read(translationSizeProvider.notifier).set(size);
    host.container.read(viewBox.notifier).set(view);
    await host.pump(
      tester,
      Center(child: NowPlayingLyricLine(onOpenLyrics: () {})),
      textScale: textScale,
    );
    return host;
  }

  double height(WidgetTester tester) =>
      tester.getSize(find.byType(NowPlayingLyricLine)).height;
  Text text(WidgetTester tester, String data) =>
      tester.widget<Text>(find.text(data));

  testWidgets('the translation stands under the line', (tester) async {
    await open(tester, view: readyView({'Line 3': 'Dòng 3'}));
    final scheme = Theme.of(tester.element(find.text('Dòng 3'))).colorScheme;
    expect(text(tester, 'Dòng 3').style!.fontSize, 13);
    expect(text(tester, 'Dòng 3').style!.color, scheme.onSurfaceVariant);
    expect(tester.getSize(find.text('Line 3')).height, 24);
    expect(tester.getSize(find.text('Dòng 3')).height, 20);
    expect(
      tester.getTopLeft(find.text('Dòng 3')).dy,
      tester.getBottomLeft(find.text('Line 3')).dy,
    );
  });

  for (final replace in [false, true]) {
    testWidgets('a long line and its long translation take two rows each, '
        'replace $replace', (tester) async {
      final translated = ('Mỗi khi chiếc đài cũ vang lên ' * 8).trim();
      final host = await open(
        tester,
        view: pendingView,
        replace: replace,
        line: (_) => _long,
      );
      // It keeps its rows while the translation is awaited.
      expect(tester.getSize(find.text(_long)).height, 48);
      host.container.read(viewBox.notifier).set(readyView({_long: translated}));
      await tester.pump();
      expect(tester.getSize(find.text(_long)).height, replace ? 32 : 48);
      expect(tester.getSize(find.text(translated)).height, replace ? 48 : 40);
      expect(height(tester), 88);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a line the translation does not cover stands alone', (
    tester,
  ) async {
    final host = await open(tester, view: readyView({'Line 3': 'Dòng 3'}));
    final before = height(tester);
    host.setLine(4);
    await tester.pump();
    expect(text(tester, 'Line 4').maxLines, 2);
    expect(find.byKey(translationPlaceholderKey), findsNothing);
    expect(height(tester), before);
  });

  testWidgets('waiting: a bar, and the line does not move when it comes', (
    tester,
  ) async {
    for (final scale in [1.0, 2.0]) {
      final host = await open(tester, view: pendingView, textScale: scale);
      expect(find.byKey(translationPlaceholderKey), findsOneWidget);
      final line = tester.getRect(find.text('Line 3'));
      host.container
          .read(viewBox.notifier)
          .set(readyView({'Line 3': 'Dòng 3'}));
      await tester.pump();
      expect(find.byKey(translationPlaceholderKey), findsNothing);
      expect(tester.getRect(find.text('Line 3')).top, line.top);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('replace: the original small above, the translation is the '
      'line', (tester) async {
    await open(tester, view: readyView({'Line 3': 'Dòng 3'}), replace: true);
    final scheme = Theme.of(tester.element(find.text('Dòng 3'))).colorScheme;
    expect(text(tester, 'Line 3').style!.fontSize, 12);
    expect(text(tester, 'Line 3').style!.color, scheme.onSurfaceVariant);
    expect(text(tester, 'Dòng 3').style!.fontSize, 18);
    expect(text(tester, 'Dòng 3').style!.color, scheme.primary);
    expect(
      tester.getTopLeft(find.text('Line 3')).dy,
      lessThan(tester.getTopLeft(find.text('Dòng 3')).dy),
    );
  });

  for (final (size, font, row) in [
    (TranslationSize.small, 10.0, 40 / 3),
    (TranslationSize.medium, 12.0, 16.0),
    (TranslationSize.large, 14.0, 56 / 3),
  ]) {
    testWidgets('replace, size ${size.name}: the original is $font and the '
        'block keeps its height', (tester) async {
      final translated = ('Mỗi khi chiếc đài cũ vang lên ' * 8).trim();
      await open(
        tester,
        view: readyView({_long: translated}),
        replace: true,
        size: size,
        line: (_) => _long,
      );
      expect(text(tester, _long).style!.fontSize, font);
      // Two rows of the small original, two of the translation.
      expect(tester.getSize(find.text(_long)).height, closeTo(2 * row, 1));
      expect(tester.getSize(find.text(translated)).height, 48);
      expect(height(tester), 88);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a right to left translation is laid out right to left, the '
      'line is not', (tester) async {
    await open(tester, view: readyView({'Line 3': 'שורה 3'}), target: 'he');
    expect(text(tester, 'שורה 3').textDirection, TextDirection.rtl);
    expect(text(tester, 'Line 3').textDirection, TextDirection.ltr);
  });

  testWidgets('lyrics already in the target language: the line alone', (
    tester,
  ) async {
    await open(
      tester,
      view: const TranslationView(
        status: TranslationStatus.same('vi'),
        map: {'Line 3': 'Dòng 3'},
      ),
    );
    expect(find.text('Dòng 3'), findsNothing);
    expect(text(tester, 'Line 3').maxLines, 2);
  });

  testWidgets('translation off: none is shown, asked for or published', (
    tester,
  ) async {
    final host = await open(
      tester,
      view: readyView({'Line 3': 'Dòng 3'}),
      on: false,
    );
    expect(find.text('Dòng 3'), findsNothing);
    expect(translationAsks, 0);
    expect(host.container.read(shownTranslationProvider), isEmpty);
  });

  testWidgets('translation on: one request, and the menus know what shows', (
    tester,
  ) async {
    final view = readyView({'Line 3': 'Dòng 3'});
    final host = await open(tester, view: view);
    host.setLine(4);
    await tester.pump();
    // One for the value set before the first frame, none per line.
    expect(translationAsks, 1);
    expect(host.container.read(shownTranslationProvider), {trackOne: view});
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  for (final (name, view, replace) in [
    ('under the line', readyView({_long: 'Dòng 3 ' * 40}), false),
    ('replacing it', readyView({_long: 'Dòng 3 ' * 40}), true),
    ('still coming', pendingView, false),
  ]) {
    testWidgets('a translation $name fits the block at every text size', (
      tester,
    ) async {
      for (final size in TranslationSize.values) {
        for (final scale in [0.85, 1.0, 1.3, 2.0]) {
          await open(
            tester,
            view: view,
            replace: replace,
            size: size,
            textScale: scale,
            line: (_) => _long,
          );
          expect(tester.takeException(), isNull);
          final translated = height(tester);
          expect(translated, closeTo(88 * scale, 0.01));
          await tester.pumpWidget(const SizedBox());
        }
      }
    });
  }

  for (final size in TranslationSize.values) {
    testWidgets('size ${size.name}: ${size.card} on a row of 20, the block '
        'stays 88', (tester) async {
      await open(tester, view: readyView({'Line 3': 'Dòng 3'}), size: size);
      expect(text(tester, 'Dòng 3').style!.fontSize, size.card);
      expect(tester.getSize(find.text('Dòng 3')).height, closeTo(20, 0.01));
      expect(height(tester), closeTo(88, 0.01));
    });
  }
}
