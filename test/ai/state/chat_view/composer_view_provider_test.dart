import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/state/chat_attachments.dart';
import 'package:hilody/src/ai/state/chat_providers.dart';
import 'package:hilody/src/ai/state/chat_session.dart';
import 'package:hilody/src/ai/state/chat_view/composer_draft.dart';
import 'package:hilody/src/ai/state/chat_view/composer_inputs.dart';
import 'package:hilody/src/ai/state/chat_view/composer_view.dart';

class _IdleSession extends ChatSessionController {
  @override
  ChatSessionState build() => const ChatSessionState();
}

void main() {
  ProviderContainer container() {
    final c = ProviderContainer(
      overrides: [
        chatSessionProvider.overrideWith(_IdleSession.new),
        chatPluginsProvider.overrideWithValue(const AsyncData([])),
        composerSettingsProvider.overrideWithValue(
          ComposerSettings(enabledGroups: const {}, varBypass: false),
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  void write(ProviderContainer c, String text) =>
      c.read(composerDraftProvider.notifier).set(TextEditingValue(text: text));

  test('a chip counts once the text names it', () {
    final c = container();
    c.listen(composerViewProvider, (_, _) {});
    // Every tool group is off, so a now-playing chip is struck.
    c.read(chatAttachmentsProvider.notifier).setSuggestions(const [
      ChipPart(kind: ChipKind.nowPlaying),
    ]);
    c
        .read(chatAttachmentsProvider.notifier)
        .attach(const ChipPart(kind: ChipKind.nowPlaying));
    expect(c.read(composerViewProvider).notice, isNull);

    write(c, '@nowplaying');
    expect(c.read(composerViewProvider).notice, isA<NoticeStruckChip>());
  });

  test('a name inside the skill\'s own does not count', () {
    final c = container();
    c.read(composerDraftProvider.notifier).seatSkill('/About @nowplaying');
    write(c, '/About @nowplaying hello');
    expect(c.read(composerViewProvider).notice, isNull);
    write(c, '/About @nowplaying @nowplaying');
    expect(c.read(composerViewProvider).notice, isA<NoticeStruckChip>());
  });

  test('a key that changes no mention, a new page or a new song leave the view '
      'alone', () async {
    final c = container();
    write(c, '@nowplaying');
    var changes = 0;
    c.listen(composerViewProvider, (_, _) => changes++);
    await c.pump();
    changes = 0;
    for (var i = 1; i <= 20; i++) {
      write(c, '@nowplaying ${'a' * i}');
      await c.pump();
    }
    for (final label in ['Perfect', 'Happier']) {
      c.read(chatAttachmentsProvider.notifier).setSuggestions([
        ChipPart(kind: ChipKind.nowPlaying, label: label),
      ]);
      await c.pump();
    }
    expect(changes, 0);
  });
}
