import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/skills/ai_skill.dart';
import 'package:hilody/src/ai/state/chat_view/message_view.dart';
import 'package:hilody/src/ai/ui/message_bubble.dart';
import 'package:hilody/src/ai/ui/message_time.dart';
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

  const playing = ChipPart(kind: ChipKind.nowPlaying, label: 'Shape of You');
  const album = ChipPart(kind: ChipKind.album, ref: 'd', label: 'Divide');
  const albumData = DataPart(
    source: DataSource.album,
    text: 'hidden tracks',
    display: '@Divide',
  );
  const playingData = DataPart(
    source: DataSource.nowPlaying,
    text: 'hidden song',
    display: '@nowplaying',
  );

  testWidgets('named chips are drawn in the text, not under it', (
    tester,
  ) async {
    await _pump(tester, const [
      TextPart('So sánh '),
      album,
      albumData,
      TextPart(' với '),
      playing,
      playingData,
      TextPart(' và '),
      // Said again: no chip before it.
      DataPart(
        source: DataSource.nowPlaying,
        text: 'note',
        display: '@nowplaying',
      ),
    ]);

    expect(find.textContaining('@Divide', findRichText: true), findsOne);
    expect(find.textContaining('hidden', findRichText: true), findsNothing);
    expect(find.text('Album: Divide'), findsNothing);
    expect(find.textContaining('Shape of You'), findsNothing);
    // Each mention of the playing song says which one it was.
    final tips = tester
        .widgetList<Tooltip>(
          find.ancestor(
            of: find.text('@nowplaying'),
            matching: find.byType(Tooltip),
          ),
        )
        .map((t) => t.message);
    expect(tips, ['Now playing: Shape of You', 'Now playing: Shape of You']);
    // A name of an album wraps as text does: no widget of its own.
    expect(find.text('@Divide'), findsNothing);
  });

  testWidgets('a chip with no name in the text stays under it', (tester) async {
    await _pump(tester, const [
      album,
      DataPart(source: DataSource.album, text: 'tracks'),
      TextPart('hi'),
    ]);

    expect(find.text('Album: Divide'), findsOneWidget);
  });

  testWidgets('copy gives the names as typed', (tester) async {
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
      TextPart('So sánh '),
      album,
      albumData,
      TextPart(' với '),
      playing,
      playingData,
    ]);
    await tester.tap(find.byType(MessageCopyButton));
    await tester.pump();

    expect(copied, 'So sánh @Divide với @nowplaying');
  });

  testWidgets("the skill's name leads the words, styled as a mention, and copy "
      'leaves it out', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await _pump(tester, const [
      SkillPart(
        source: SkillSource.user,
        id: '1',
        name: 'Mood mix',
        tools: null,
        content: [],
      ),
      TextPart('rainy '),
      ChipPart(kind: ChipKind.album, ref: 'd', label: 'Divide'),
      DataPart(source: DataSource.track, text: 'x', display: '@Divide'),
    ]);
    final bubble = find.text('/Mood mix rainy @Divide', findRichText: true);
    expect(bubble, findsOneWidget);
    final spans = <TextSpan>[];
    tester.widget<RichText>(bubble).text.visitChildren((span) {
      if (span is TextSpan && span.text != null) spans.add(span);
      return true;
    });
    final name = spans.firstWhere((s) => s.text == '/Mood mix');
    expect(name.style?.fontWeight, FontWeight.w600);
    expect(name.style?.backgroundColor, isNotNull);
    // Neither a label under the bubble nor an icon of its own.
    expect(find.text('Mood mix'), findsNothing);

    await tester.tap(find.byType(MessageCopyButton));
    await tester.pump();
    expect(copied, 'rainy @Divide');
  });
}
