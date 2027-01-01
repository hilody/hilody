import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/conversation/track_ref_snapshot.dart';
import 'package:hilody/src/ai/domain/output/chat_readiness.dart';
import 'package:hilody/src/ai/domain/permission.dart';
import 'package:hilody/src/ai/state/chat_attachments.dart';
import 'package:hilody/src/ai/state/chat_conversation_providers.dart';
import 'package:hilody/src/ai/state/chat_messages_provider.dart';
import 'package:hilody/src/ai/state/chat_providers.dart';
import 'package:hilody/src/ai/state/chat_view/composer_draft.dart';
import 'package:hilody/src/ai/state/live_text_provider.dart';
import 'package:hilody/src/plugins/data/store/plugin_config_values.dart';
import 'package:hilody/src/plugins/domain/config/config_field.dart';
import 'package:hilody/src/plugins/domain/package/chat_spec.dart';

import '../../support/async_settle.dart';
import '../data/conversation_store_fixtures.dart';
import 'chat_harness.dart';

Future<T> settle<T>(T Function() read, bool Function(T) ready) async {
  late T v;
  await until(
    () {
      v = read();
      return ready(v);
    },
    timeout: const Duration(seconds: 2),
    what: 'the read value to be ready',
  );
  return v;
}

void main() {
  late ChatHarness t;
  var created = false;

  Future<void> start({bool ready = true}) async {
    t = await ChatHarness.create(ready: ready);
    created = true;
  }

  tearDown(() async {
    if (!created) return;
    created = false;
    await t.dispose();
  });

  group('readiness', () {
    test('is ready once the key and the model are set', () async {
      await start();
      final chat = await t.session.newConversation();
      t.container.listen(chatReadinessProvider(chat), (_, _) {});

      final r = await settle(
        () => t.container.read(chatReadinessProvider(chat)),
        (v) => v.hasValue,
      );

      expect(r.requireValue, isA<ChatReady>());
    });

    test('needs a key while the key field is empty', () async {
      await start(ready: false);
      final chat = await t.session.newConversation();
      t.container.listen(chatReadinessProvider(chat), (_, _) {});

      final r = await settle(
        () => t.container.read(chatReadinessProvider(chat)),
        (v) => v.hasValue,
      );

      expect(r.requireValue, isA<ChatNeedsKey>());
    });

    test('reads removed once the plugin is gone', () async {
      await start();
      final chat = await t.session.newConversation();
      t.container.listen(chatReadinessProvider(chat), (_, _) {});
      await settle(
        () => t.container.read(chatReadinessProvider(chat)),
        (v) => v.value is ChatReady,
      );

      await t.h.actions.remover.remove(t.installId);

      await settle(
        () => t.container.read(chatReadinessProvider(chat)),
        (v) => v.value is ChatPluginRemoved,
      );
    });
  });

  group('messages', () {
    test('load a page, then older pages, and follow new messages', () async {
      await start();
      final chat = await newChat(t.store);
      for (var i = 1; i <= 60; i++) {
        await addUser(t.store, chat.id, 'm$i');
      }
      final sub = t.container.listen(chatMessagesProvider(chat.id), (_, _) {});
      addTearDown(sub.close);

      var page = await settle(
        () => t.container.read(chatMessagesProvider(chat.id)),
        (v) => v.hasValue,
      );
      expect(page.requireValue.messages, hasLength(chatMessagePage));
      expect(page.requireValue.hasMore, isTrue);
      expect(
        (page.requireValue.messages.last.parts.single as TextPart).text,
        'm60',
      );

      await t.container
          .read(chatMessagesProvider(chat.id).notifier)
          .loadOlder();
      page = t.container.read(chatMessagesProvider(chat.id));
      expect(page.requireValue.messages, hasLength(60));
      expect(page.requireValue.hasMore, isFalse);

      await addUser(t.store, chat.id, 'm61');
      await settle(
        () => t.container.read(chatMessagesProvider(chat.id)).value,
        (v) => v?.messages.length == 61,
      );
    });
  });

  test('the live text provider follows the streamed text', () async {
    await start();
    final chat = await t.session.newConversation();
    final assistant = await addStreaming(t.store, chat);
    t.standIn.driverNow.emitLive(assistant, 'ab');
    await settle(() => t.session.liveTextOf(assistant), (v) => v == 'ab');

    final sub = t.container.listen(liveTextProvider(assistant), (_, _) {});
    addTearDown(sub.close);
    expect(t.container.read(liveTextProvider(assistant)), 'ab');
    t.standIn.driverNow.emitLive(assistant, 'abc');
    await settle(
      () => t.container.read(liveTextProvider(assistant)),
      (v) => v == 'abc',
    );
    expect(t.container.read(liveTextProvider(assistant + 1)), isNull);
  });

  group('model options', () {
    const spec = ChatSpec(
      models: [ChatModelSpec(id: 'a', title: 'A', tools: true, context: 4096)],
      custom: ChatCapabilities(context: 2048),
    );
    const field = SelectField(
      key: 'model',
      title: 'Model',
      custom: true,
      options: [
        ConfigOption(value: 'a', title: 'Model A'),
        ConfigOption(value: 'b', title: 'Model B'),
      ],
    );

    test('are the plugin options plus the user choices, with capabilities', () {
      final options = chatModelOptions(
        [field],
        spec,
        const PluginConfigData(
          choices: {
            'model': [CustomChoice('mine', 'my note')],
          },
        ),
      );

      expect([for (final o in options) o.id], ['a', 'b', 'mine']);
      expect([for (final o in options) o.isCustom], [false, false, true]);
      expect(options[0].capabilities.tools, isTrue);
      expect(options[0].capabilities.context, 4096);
      expect(options[1].capabilities.tools, isFalse);
      expect(options[2].capabilities.context, 2048);
      expect(options[2].subtitle, 'my note');
    });

    test('are empty when the plugin has no model select', () {
      expect(
        chatModelOptions(const [], spec, const PluginConfigData()),
        isEmpty,
      );
    });
  });

  group('attachments', () {
    const song = ChipPart(kind: ChipKind.genre, ref: 'pop', label: 'Pop');

    test('the same chip is attached once', () async {
      await start();
      final n = t.container.read(chatAttachmentsProvider.notifier);
      n.attach(song);
      n.attach(ChipPart(kind: song.kind, ref: song.ref, label: song.label));
      expect(t.container.read(chatAttachmentsProvider).attached, [song]);
    });

    ChipPart album(String key, String label) =>
        ChipPart(kind: ChipKind.album, ref: key, label: label);
    ChipPart songs(int id) => ChipPart(
      kind: ChipKind.songs,
      tracks: [TrackRefSnapshot(trackId: id, title: 's$id')],
    );
    ChatAttachments read() => t.container.read(chatAttachmentsProvider);
    void write(String text) => t.container
        .read(composerDraftProvider.notifier)
        .set(TextEditingValue(text: text));

    test('a second album of the same name gets a number and the first keeps '
        'its own', () async {
      await start();
      final n = t.container.read(chatAttachmentsProvider.notifier);
      final a = album('a', 'Shape of You');
      final b = album('b', 'Shape of You');

      expect(n.attach(a), '@Shape of You');
      // The name is in no draft, and is not given away all the same.
      expect(n.nameFor(b), '@Shape of You (2)');
      expect(read().attached, [a]);
      expect(n.attach(b), '@Shape of You (2)');
      expect(n.attach(a), '@Shape of You');

      expect(read().mentionsIn('@Shape of You (2) then @Shape of You'), {
        '@Shape of You (2)': b,
        '@Shape of You': a,
      });
    });

    test('a song named like a fixed mention gets a number', () async {
      await start();
      final n = t.container.read(chatAttachmentsProvider.notifier);
      for (final word in ['nowplaying', 'selected']) {
        final song = ChipPart(
          kind: ChipKind.song,
          label: word,
          tracks: [TrackRefSnapshot(trackId: word.length, title: word)],
        );
        final name = n.attach(song);
        expect(name, '@$word (2)');
        expect(read().mentionsIn('see $name'), {name: song});
      }
    });

    test('@selected is replaced once the draft no longer names it', () async {
      await start();
      final n = t.container.read(chatAttachmentsProvider.notifier);

      expect(n.attach(songs(1)), '@selected');
      write('play @selected');
      expect(n.attach(songs(2)), '@selected (2)');
      write('play them');
      expect(n.attach(songs(3)), '@selected');

      expect(read().named['@selected'], songs(3));
      n.forgetSelected('keep @selected (2)');
      expect(read().named, {'@selected (2)': songs(2)});
      expect(read().attached, [songs(2)]);
    });

    test(
      '@selected typed after another selection is not the old one',
      () async {
        await start();
        final n = t.container.read(chatAttachmentsProvider.notifier)
          ..setSuggestions([songs(1)])
          ..attach(songs(1));
        write('play @selected');
        n.setSuggestions([songs(2)]);
        expect(read().mentionsIn('@selected'), {'@selected': songs(1)});

        write('');
        n.setSuggestions([songs(2), album('a', 'A')]);
        expect(
          read().named,
          isNotEmpty,
          reason: 'the selection did not change',
        );
        n.setSuggestions([songs(3)]);
        expect(read().mentionsIn('@selected'), isEmpty);
      },
    );

    test(
      'a renamed playlist gets its new name, the old one still working',
      () async {
        await start();
        final n = t.container.read(chatAttachmentsProvider.notifier);
        ChipPart list(String name) =>
            ChipPart(kind: ChipKind.playlist, ref: '7', label: name);
        expect(n.attach(list('Gym')), '@Gym');
        // One playlist is not named twice in a message.
        write('play @Gym');
        expect(n.attach(list('Run')), '@Gym');
        write('');
        expect(n.attach(list('Run')), '@Run');
        expect(read().mentionsIn('@Gym'), {'@Gym': list('Gym')});
        expect(n.attach(list('Gym')), '@Gym');
      },
    );

    test('a selection never takes the name of an album', () async {
      await start();
      final n = t.container.read(chatAttachmentsProvider.notifier);
      const album = ChipPart(kind: ChipKind.album, ref: 'x', label: 'selected');
      expect(n.attach(album), '@selected (2)');
      n.attach(songs(1));
      write('play @selected');

      expect(n.attach(songs(2)), '@selected (3)');
      expect(read().named['@selected (2)'], album);
    });

    test('@nowplaying takes the newest song that is known', () async {
      await start();
      final n = t.container.read(chatAttachmentsProvider.notifier);
      const bare = ChipPart(kind: ChipKind.nowPlaying);
      const old = ChipPart(kind: ChipKind.nowPlaying, label: 'Old');
      const newer = ChipPart(kind: ChipKind.nowPlaying, label: 'Newer');
      const newest = ChipPart(kind: ChipKind.nowPlaying, label: 'Newest');
      Map<String, ChipPart> said() => read().mentionsIn('@nowplaying');

      expect(said(), {'@nowplaying': bare});
      n.attach(old);
      n.attach(newer);
      expect(said(), {'@nowplaying': newer});
      n.setSuggestions([newest]);
      expect(said(), {'@nowplaying': newest});
    });

    test('suggestions are kept apart from the attached chips', () async {
      await start();
      final n = t.container.read(chatAttachmentsProvider.notifier);
      n.setSuggestions([song]);
      n.clearAttached();
      expect(t.container.read(chatAttachmentsProvider).suggestions, [song]);
      expect(t.container.read(chatAttachmentsProvider).attached, isEmpty);
    });
  });

  test('new conversations take the default permission', () async {
    await start();
    final chat = await t.session.newConversation();
    expect((await t.store.conversation(chat))!.permission, AiPermission.ask);
  });
}
