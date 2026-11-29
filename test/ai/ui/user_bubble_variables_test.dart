import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/ai/domain/conversation/ai_message.dart';
import 'package:kanaru/src/ai/domain/conversation/parts.dart';
import 'package:kanaru/src/ai/state/chat_view/message_view.dart';
import 'package:kanaru/src/ai/ui/message_bubble.dart';
import 'package:kanaru/src/ai/ui/message_time.dart';
import 'package:material_ui/material_ui.dart';

import 'support/chat_ui_support.dart';

Future<void> _pump(WidgetTester tester, List<AiPart> parts) =>
    tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: UserMessage(
            item: ChatUserItem(
              chatMessage(1, role: AiMessageRole.user, parts: parts),
            ),
          ),
        ),
      ),
    );

void main() {
  testWidgets('a filled variable shows its value with the name as tooltip', (
    tester,
  ) async {
    await _pump(tester, const [
      TextPart('Tell me about '),
      DataPart(
        source: DataSource.track,
        text: 'Shape of You',
        display: 'Shape of You',
        variable: 'title',
      ),
    ]);
    expect(find.text('Shape of You'), findsOneWidget);
    expect(
      tester.widget<Tooltip>(find.byType(Tooltip).first).message,
      '{{title}}',
    );
    expect(find.textContaining('Tell me about', findRichText: true), findsOne);
  });

  testWidgets('an old message without display shows as before', (tester) async {
    await _pump(tester, const [
      TextPart('Tell me about '),
      DataPart(source: DataSource.track, text: 'Shape of You'),
    ]);
    expect(find.text('Tell me about '), findsOneWidget);
    expect(find.text('Shape of You'), findsNothing);
  });

  testWidgets('a variable without display shows its marker, read in place', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, const [
      TextPart('Dịch '),
      DataPart(
        source: DataSource.lyrics,
        text: 'long lyrics body',
        variable: 'lyrics',
      ),
    ]);
    expect(find.text('{{lyrics}}'), findsOneWidget);
    expect(find.text('long lyrics body'), findsNothing);
    expect(
      tester
          .widget<Tooltip>(
            find.ancestor(
              of: find.text('{{lyrics}}'),
              matching: find.byType(Tooltip),
            ),
          )
          .message,
      '{{lyrics}}',
    );
    // The marker is read once, tooltip adds no second label.
    expect(find.bySemanticsLabel(RegExp('lyrics')), findsOneWidget);
    handle.dispose();
  });

  testWidgets('copy gives the text the bubble shows', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await _pump(tester, const [
      TextPart('Tell me about '),
      DataPart(
        source: DataSource.track,
        text: 'raw',
        display: 'Shape of You',
        variable: 'title',
      ),
      TextPart(' and '),
      DataPart(source: DataSource.lyrics, text: 'x', variable: 'lyrics'),
    ]);
    await tester.tap(find.byType(MessageCopyButton));
    await tester.pump();
    expect(copied, 'Tell me about Shape of You and {{lyrics}}');
  });
}
