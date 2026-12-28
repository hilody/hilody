import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/ai/ui/chat_host.dart';
import 'package:hilody/src/ai/ui/empty_states.dart';
import 'package:hilody_ui/hilody_ui.dart';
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
        theme: buildHilodyTheme(brightness: Brightness.light),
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

/// Vertical centre of the header block (icon top to body-text bottom).
double _headerCentre(WidgetTester tester, String title, String body) {
  final icon = tester.getRect(find.byIcon(KIcons.ai)).top;
  final bottom = tester.getRect(find.text(body)).bottom;
  return (icon + bottom) / 2;
}

void main() {
  for (final width in [420.0, 800.0]) {
    testWidgets('guide header is centred horizontally at $width', (
      tester,
    ) async {
      final l10n = await _pump(
        tester,
        const ChatNoPluginGuide(),
        size: Size(width, 800),
      );
      for (final r in [
        tester.getRect(find.byIcon(KIcons.ai)),
        tester.getRect(find.text(l10n.aiChatGuideTitle)),
        tester.getRect(find.text(l10n.aiChatGuideBody)),
      ]) {
        expect(r.center.dx, closeTo(width / 2, 0.5));
      }
    });

    testWidgets('greeting header is centred horizontally at $width', (
      tester,
    ) async {
      final l10n = await _pump(
        tester,
        const ChatEmptyGreeting(chips: SizedBox(key: _chipsKey, height: 120)),
        size: Size(width, 800),
      );
      for (final r in [
        tester.getRect(find.byIcon(KIcons.ai)),
        tester.getRect(find.text(l10n.aiChatEmptyTitle)),
        tester.getRect(find.text(l10n.aiChatEmptyBody)),
      ]) {
        expect(r.center.dx, closeTo(width / 2, 0.5));
      }
    });
  }

  testWidgets('guide group is pinned to the bottom, header clear of it', (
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
            of: find.text(l10n.aiChatGuideCloudActionShort),
            matching: find.byType(DecoratedBox),
          )
          .last,
    );

    // The card spans the body width (minus the 12 dp side padding).
    expect(card.width, 400 - 2 * KSpace.x3);
    // The foot is the last item: its text plus 4 padding, then 8 to the bottom.
    expect(800 - foot.bottom, closeTo(KSpace.x2 + KSpace.x1, 0.5));
    // Header stays at least the 16 gap above the card top.
    expect(card.top - body.bottom, greaterThanOrEqualTo(KSpace.x4));
    expect(cardTitle.top, greaterThan(card.top));
    expect(title.top, greaterThan(0));
    final action = tester.getRect(
      find.ancestor(
        of: find.text(l10n.aiChatGuideCloudActionShort),
        matching: find.byType(FilledButton),
      ),
    );
    expect(action.right, closeTo(card.right - 14, 1));
  });

  testWidgets('greeting chips are pinned to the bottom, header clear of them', (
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
    expect(chips.top - text.bottom, greaterThanOrEqualTo(KSpace.x4));
    expect(title.top, greaterThan(0));
  });

  for (final size in [const Size(390, 700), const Size(420, 900)]) {
    testWidgets(
      'header is centred in the body (${size.width}x${size.height})',
      (tester) async {
        // The guide block is tall: on a phone-height body it already pushes
        // the header up, so check it in a body with room for both.
        final tallBody = Size(size.width, 900);
        final l10n = await _pump(
          tester,
          const ChatNoPluginGuide(),
          size: tallBody,
        );
        expect(
          _headerCentre(tester, l10n.aiChatGuideTitle, l10n.aiChatGuideBody),
          closeTo(tallBody.height / 2, 1),
        );

        final g = await _pump(
          tester,
          const ChatEmptyGreeting(chips: SizedBox(key: _chipsKey, height: 120)),
          size: size,
        );
        expect(
          _headerCentre(tester, g.aiChatEmptyTitle, g.aiChatEmptyBody),
          closeTo(size.height / 2, 1),
        );
      },
    );

    testWidgets('tall bottom block pushes the header up without overlap '
        '(${size.width}x${size.height})', (tester) async {
      final tall = size.height * 0.6;
      final l10n = await _pump(
        tester,
        ChatEmptyGreeting(
          chips: SizedBox(key: _chipsKey, height: tall),
        ),
        size: size,
      );
      final chips = tester.getRect(find.byKey(_chipsKey));
      final bodyBottom = tester.getRect(find.text(l10n.aiChatEmptyBody)).bottom;
      expect(bodyBottom + 16, lessThanOrEqualTo(chips.top + 0.5));
      expect(
        _headerCentre(tester, l10n.aiChatEmptyTitle, l10n.aiChatEmptyBody),
        lessThan(size.height / 2),
      );
      expect(tester.takeException(), isNull);
    });
  }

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
