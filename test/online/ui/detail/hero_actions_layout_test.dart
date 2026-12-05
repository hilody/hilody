import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/online/ui/detail/detail_hero_actions.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

/// The hero row has room for five icon buttons on 320 dp at 200 % text: it
/// is one row, never a wrap.
Future<void> _pump(
  WidgetTester tester, {
  required double width,
  required double scale,
  required bool artist,
}) async {
  tester.view.physicalSize = Size(width, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildKanaruTheme(brightness: Brightness.light),
      locale: const Locale('vi'),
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
            trailing: [
              for (var i = 0; i < 3; i++)
                KIconButton(
                  tooltip: 'more $i',
                  icon: KIcons.installLink,
                  onPressed: () {},
                ),
            ],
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
  for (final (width, scale) in [(320.0, 2.0), (412.0, 1.0), (1280.0, 1.0)]) {
    testWidgets('one row without overflow at $width dp, $scale x text', (
      tester,
    ) async {
      await _pump(tester, width: width, scale: scale, artist: false);
      expect(tester.takeException(), isNull);
      final tops = {
        for (final t in ['Phát', 'Phát ngẫu nhiên', 'more 0', 'more 2'])
          tester.getRect(_button(t)).center.dy,
      };
      expect(tops, hasLength(1));
      expect(tester.getRect(_button('more 2')).right, lessThanOrEqualTo(width));
    });
  }

  testWidgets('an artist row has shuffle first and no play', (tester) async {
    await _pump(tester, width: 320, scale: 2, artist: true);
    expect(find.byTooltip('Phát'), findsNothing);
    expect(find.byTooltip('Phát ngẫu nhiên'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
