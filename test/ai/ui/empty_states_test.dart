import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/ai/ui/chat_host.dart';
import 'package:kanaru/src/ai/ui/empty_states.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/chat_ui_support.dart';

const _chipsKey = Key('chips');

Future<AppLocalizations> _pump(
  WidgetTester tester,
  Widget body, {
  Size size = const Size(400, 800),
  double textScale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [chatHostProvider.overrideWithValue(RecordingChatHost())],
      child: MaterialApp(
        locale: const Locale('vi'),
        theme: buildKanaruTheme(brightness: Brightness.light),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(body: body),
      ),
    ),
  );
  await tester.pump();
  return AppLocalizations.of(tester.element(find.byType(Scaffold)));
}

void main() {
  testWidgets('guide group is pinned to the bottom, header 28 above it', (
    tester,
  ) async {
    final l10n = await _pump(tester, const ChatNoPluginGuide());
    final title = tester.getRect(find.text(l10n.aiChatGuideTitle));
    final body = tester.getRect(find.text(l10n.aiChatGuideBody));
    final foot = tester.getRect(find.text(l10n.aiChatGuideFoot));
    final cardTitle = tester.getRect(find.text(l10n.aiChatGuideCloudTitle));
    // The card is the nearest decorated ancestor of its button.
    final card = tester.getRect(
      find
          .ancestor(
            of: find.text(l10n.aiChatGuideCloudAction),
            matching: find.byType(DecoratedBox),
          )
          .last,
    );

    // The card spans the body width (minus the 12 dp side padding).
    expect(card.width, 400 - 2 * KSpace.x3);
    // The foot is the last item: its text plus 4 padding, then 8 to the bottom.
    expect(800 - foot.bottom, closeTo(KSpace.x2 + KSpace.x1, 0.5));
    // Header bottom is 28 above the card top.
    expect(card.top - body.bottom, closeTo(KSpace.x4 + KSpace.x3, 4));
    expect(cardTitle.top, greaterThan(card.top));
    // All free space is above the header, not between header and card.
    expect(title.top, greaterThan(200));
  });

  testWidgets('greeting chips are pinned to the bottom, header 28 above', (
    tester,
  ) async {
    final l10n = await _pump(
      tester,
      const ChatEmptyGreeting(chips: SizedBox(key: _chipsKey, height: 120)),
    );
    final chips = tester.getRect(find.byKey(_chipsKey));
    final title = tester.getRect(find.text(l10n.aiChatEmptyTitle));
    final text = tester.getRect(find.text(l10n.aiChatEmptyBody));

    expect(800 - chips.bottom, closeTo(KSpace.x2, 0.5));
    expect(chips.top - text.bottom, closeTo(KSpace.x4 + KSpace.x3, 4));
    expect(title.top, greaterThan(200));
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('short panel scrolls without overflow (text x$scale)', (
      tester,
    ) async {
      final l10n = await _pump(
        tester,
        const ChatNoPluginGuide(),
        size: const Size(400, 250),
        textScale: scale,
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(Scrollable), findsOneWidget);

      final before = tester.getRect(find.text(l10n.aiChatGuideTitle)).top;
      await tester.drag(find.byType(Scrollable), const Offset(0, -80));
      await tester.pump();
      final after = tester.getRect(find.text(l10n.aiChatGuideTitle)).top;
      expect(after, lessThan(before));

      await tester.scrollUntilVisible(
        find.text(l10n.aiChatGuideFoot),
        100,
        scrollable: find.byType(Scrollable),
      );
      expect(tester.takeException(), isNull);
    });
  }
}
