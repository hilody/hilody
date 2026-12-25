import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/ai/ui/history_page.dart';
import 'package:hilody/src/playback/ui/equalizer/equalizer_phone_header.dart';
import 'package:hilody/src/screens/plugins/page/swap_title.dart';
import 'package:material_ui/material_ui.dart';

Future<double> _height(
  WidgetTester t,
  double scale,
  Widget child,
  Finder title,
) async {
  await t.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, app) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: app!,
        ),
        home: Scaffold(body: Column(children: [child])),
      ),
    ),
  );
  await t.pumpAndSettle();
  return t.getSize(title).height;
}

void main() {
  for (final (name, header, title) in <(String, Widget, String)>[
    ('equalizer', const EqualizerPhoneHeader(title: 'Ab', actions: []), 'Ab'),
    ('chat history', const ChatHistoryHeader(style: null), 'Chat history'),
    (
      'plugin page',
      const SwapTitle(first: 'Ab', second: 'Cd', showSecond: false),
      'Ab',
    ),
  ]) {
    testWidgets('$name title stops growing at 150 %', (t) async {
      final finder = find.textContaining(title).first;
      final capped = await _height(t, 1.5, header, finder);
      expect(await _height(t, 2, header, finder), capped);
    });
  }
}
