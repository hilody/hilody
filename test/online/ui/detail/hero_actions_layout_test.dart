import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/online/ui/detail/detail_hero_actions.dart';
import 'package:hilody_ui/hilody_ui.dart';

/// The hero row is one row at every width and text size: the filled button
/// drops its word when there is no room, never wraps.
Future<void> _pump(
  WidgetTester tester, {
  required double width,
  required double scale,
  required bool artist,
  String language = 'vi',
}) async {
  tester.view.physicalSize = Size(width, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildHilodyTheme(brightness: Brightness.light),
      locale: Locale(language),
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: DetailHeroActions(
            artist: artist,
            canPlay: true,
            onPlay: () {},
            onShuffle: () {},
            onMenu: (_, {required viaKeyboard}) {},
          ),
        ),
      ),
    ),
  );
}

/// A button by its tooltip text (a button with an action draws no tooltip
/// widget, only its label).
Finder _button(String label) => find.byWidgetPredicate(
  (w) =>
      (w is KIconButton && w.tooltip == label) ||
      (w is IconButton && w.tooltip == label),
);

void main() {
  for (final (width, scale) in [(360.0, 2.0), (412.0, 1.0), (1280.0, 1.0)]) {
    testWidgets('one row without overflow at $width dp, $scale x text', (
      tester,
    ) async {
      await _pump(tester, width: width, scale: scale, artist: false);
      expect(tester.takeException(), isNull);
      final tops = {
        // ▶ is a filled button with its word, or a round one without room.
        tester.getRect(find.byIcon(KIcons.play)).center.dy,
        tester.getRect(_button('Phát ngẫu nhiên')).center.dy,
        tester.getRect(find.byIcon(KIcons.moreVert)).center.dy,
      };
      expect(tops, hasLength(1));
      expect(
        tester.getRect(find.byIcon(KIcons.moreVert)).right,
        lessThanOrEqualTo(width),
      );
    });
  }

  testWidgets('the filled button keeps its word while there is room', (
    tester,
  ) async {
    await _pump(tester, width: 360, scale: 1, artist: false);
    expect(find.text('Phát'), findsOneWidget);
  });

  testWidgets('the worded button keeps 8 dp to the next one when there is '
      'room', (tester) async {
    await _pump(tester, width: 412, scale: 1, artist: false);
    final play = tester.getRect(find.byType(FilledButton));
    final shuffle = tester.getRect(_button('Phát ngẫu nhiên'));
    expect(shuffle.left - play.right, 8);
  });

  for (final language in ['vi', 'en']) {
    for (final artist in [false, true]) {
      testWidgets('no room: the word goes, one row ($language, '
          'artist $artist)', (tester) async {
        // The desktop column and a 360 dp phone are wider than this.
        await _pump(
          tester,
          width: 200,
          scale: 2,
          artist: artist,
          language: language,
        );
        expect(tester.takeException(), isNull);
        expect(find.byType(FilledButton), findsNothing);
        expect(find.byType(IconButton), findsWidgets);
      });
    }
  }

  testWidgets('an artist row has a worded shuffle and no play', (tester) async {
    await _pump(tester, width: 360, scale: 1, artist: true);
    expect(find.byTooltip('Phát'), findsNothing);
    expect(find.text('Ngẫu nhiên'), findsOneWidget);
    expect(find.byTooltip('Phát ngẫu nhiên'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
