import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/state/chat_view/message_view.dart';
import 'package:hilody/src/ai/ui/message_bubble.dart';
import 'package:hilody/src/library/domain/scan/artist_split_rules.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_candidate.dart';
import 'package:hilody/src/lyrics/ui/picker/picker_result_detail.dart';
import 'package:hilody/src/lyrics/ui/picker/picker_result_row.dart';
import 'package:hilody/src/lyrics/ui/translation/modal/translate_page_parts.dart';
import 'package:hilody/src/screens/settings/ui/library/artist_split_example.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Text inside a `WidgetSpan` follows the text size once: at 200 % it is twice
/// as tall as at 100 %, not four times.
void main() {
  Future<double> heightAt(
    WidgetTester tester,
    Widget child,
    Finder text,
    double scale,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, app) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: app!,
        ),
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    );
    await tester.pumpAndSettle();
    // The rect includes the paragraph's scaling of its inline boxes.
    return tester.getRect(text).height;
  }

  final cases = <String, (Widget, String)>{
    'the length difference of a lyrics result': (
      const PickerResultDetail(
        candidate: LyricsCandidate(
          providerId: 'p',
          remoteId: 'r',
          title: 'Shape of You',
          artist: 'Ed Sheeran',
          duration: Duration(seconds: 232),
        ),
        songDuration: Duration(seconds: 233),
      ),
      '−1 s',
    ),
    'the kind label before a result title': (
      ProviderScope(
        child: PickerResultRow(
          candidate: const LyricsCandidate(
            providerId: 'p',
            remoteId: 'r',
            title: 'Shape of You',
            artist: 'Ed Sheeran',
            body: LyricsBody(plain: 'x'),
          ),
          sourceName: 'Source',
          songDuration: null,
          selected: false,
          onTap: () {},
        ),
      ),
      'Plain',
    ),
    'the badge after a translate caption': (
      const TranslateCaption('Caption', trailing: ProBadge()),
      'PRO',
    ),
    'a filled variable in a sent message': (
      UserMessage(
        item: ChatUserItem(
          AiMessage(
            id: 1,
            conversationId: 1,
            seq: 1,
            role: AiMessageRole.user,
            parts: const [
              DataPart(
                source: DataSource.nowPlaying,
                text: 'Shape of You',
                display: 'Shape of You',
                variable: 'song',
              ),
            ],
            state: AiMessageState.complete,
            createdAt: DateTime(2026),
          ),
        ),
      ),
      'Shape of You',
    ),
    'a separator of the artist split example': (
      SplitExampleCard(
        example: 'Alan Walker/Ava Max',
        rules: ArtistSplitRules.defaults,
        note: 'note',
      ),
      '/',
    ),
  };

  for (final MapEntry(key: name, value: (child, label)) in cases.entries) {
    testWidgets(name, (tester) async {
      final normal = await heightAt(
        tester,
        child,
        find.textContaining(label),
        1,
      );
      final large = await heightAt(
        tester,
        child,
        find.textContaining(label),
        2,
      );
      expect(large / normal, closeTo(2, 0.25));
    });
  }
}
