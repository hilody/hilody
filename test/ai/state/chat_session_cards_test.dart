import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/permission.dart';
import 'package:hilody/src/ai/state/chat_attachments.dart';

import 'chat_harness.dart';

void main() {
  late ChatHarness t;

  setUp(() async => t = await ChatHarness.create());
  tearDown(() async => t.dispose());

  int openId() => t.session.state.conversationId!;

  test('switching to read-only asks the engine to apply it', () async {
    await t.session.newConversation();
    await t.session.setPermission(AiPermission.auto);
    expect(t.standIn.log, isNot(contains('applyPermission ${openId()}')));

    await t.session.setPermission(AiPermission.readOnly);

    expect(t.standIn.log, contains('applyPermission ${openId()}'));
  });

  test('switching the chat or the model stops no turn', () async {
    // A Stop would deny the cards that wait; a switch must leave them.
    final first = await t.session.newConversation();
    await t.sendAndWait('go');

    await t.session.switchModel('other-model');
    expect(await t.session.newConversation(), isNot(first));
    expect(await t.session.open(first), isTrue);

    expect(t.standIn.log, isNot(contains(startsWith('stop '))));
  });

  group('chips of a send', () {
    const a = ChipPart(kind: ChipKind.genre, ref: 'pop', label: 'Pop');
    const b = ChipPart(kind: ChipKind.genre, ref: 'rock', label: 'Rock');

    test('only the chips that were sent are cleared', () {
      final notifier = t.container.read(chatAttachmentsProvider.notifier)
        ..attach(a)
        ..attach(b);

      // `a` was attached when the send started; `b` came in while it was
      // being prepared.
      notifier.clearAttached([a]);

      expect(t.container.read(chatAttachmentsProvider).attached, [b]);
    });

    test('without an argument every chip is cleared', () {
      final notifier = t.container.read(chatAttachmentsProvider.notifier)
        ..attach(a)
        ..attach(b);

      notifier.clearAttached();

      expect(t.container.read(chatAttachmentsProvider).attached, isEmpty);
    });
  });
}
