/// Every main state at both sizes, at 200 % text and with the keyboard up: no
/// overflow. With `BOT_SHOTS` set to a folder, a picture of each is written.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_telegram/hilody_telegram.dart';
import 'package:hilody_telegram_ui/hilody_telegram_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'shot_support.dart';
import 'support.dart';

const channel = (kind: TgChatKind.channel, id: 7);

typedef _State = Future<Widget> Function(FakeApp app);
typedef _Drive = Future<void> Function(WidgetTester tester, FakeApp app);

Widget _add(BotAddFlow flow) =>
    AddBotPage(flow: flow, onAddChannel: (_) {}, onDone: (_) {});

Widget _channelPage(ChannelFlow flow) => AddChannelPage(
  flow: flow,
  accountName: 'Nhạc của An',
  onAdded: (_) {},
  onOpenFolder: (_) {},
  onSendToBot: () {},
);

Future<Widget> _group(FakeApp app) async {
  app.telegram.join(
    channel,
    'Nhóm mẫu Chia sẻ nhạc',
    forum: true,
    supergroup: true,
  );
  var message = 1;
  for (final (topic, name, songs) in [
    (2, 'Acoustic', 5),
    (3, 'Nhạc thập niên 80', 3),
    (4, 'Chủ đề có tên rất dài, người lập nhóm viết cả một câu', 1),
  ]) {
    app.telegram.topics[(channel, topic)] = name;
    for (var i = 0; i < songs; i++) {
      app.telegram.post(
        TgFile(
          chat: channel,
          message: ++message,
          documentId: message,
          size: 1,
          mimeType: 'audio/mpeg',
          name: 'a.mp3',
          topic: topic,
        ),
        [1],
      );
    }
  }
  return _channelPage(ChannelFlow(app, await app.signedIn())..openLinkStep());
}

Future<void> _pasteGroup(WidgetTester tester, FakeApp app) async {
  clipboard(tester, 'https://t.me/c/7/7');
  await tap(tester, 'Dán link');
}

Future<Widget> _again(FakeApp app) async => SignInAgainPage(
  flow: CodeFlow(
    app,
    again: (
      bot: (
        uid: await app.signedIn(),
        name: 'Nhạc của An',
        username: 'fake_bot',
      ),
      account: '$botId',
    ),
  ),
  onDone: () {},
);

final _states = <String, (_State, _Drive?)>{
  'make': ((app) async => _add(BotAddFlow(app)), null),
  'keyring': (
    (app) async {
      app.keyring = false;
      return _add(BotAddFlow(app));
    },
    null,
  ),
  'code': ((app) async => _add(BotAddFlow(app)..open(BotStep.code)), null),
  'code-wrong': (
    (app) async => _add(BotAddFlow(app)..open(BotStep.code)),
    (tester, app) async {
      clipboard(tester, '1:short');
      await tap(tester, 'Dán mã');
    },
  ),
  'code-flood': (
    (app) async {
      app.telegram.failures['signInBot'] = [
        const TelegramFailure(TelegramFailureKind.rateLimited, seconds: 892),
      ];
      return _add(BotAddFlow(app, now: app.now)..open(BotStep.code));
    },
    (tester, app) async {
      clipboard(tester, token);
      await tap(tester, 'Dán mã');
    },
  ),
  'connected': (
    (app) async => _add(BotAddFlow(app)..open(BotStep.code)),
    (tester, app) async {
      clipboard(tester, token);
      await tap(tester, 'Dán mã');
    },
  ),
  're-other': (
    (app) async {
      final uid = await app.signedIn();
      app.telegram.bots['1:${'x' * 32}'] = 1;
      return SignInAgainPage(
        flow: CodeFlow(
          app,
          again: (
            bot: (uid: uid, name: 'Nhạc của An', username: 'fake_bot'),
            account: '$botId',
          ),
        ),
        onDone: () {},
      );
    },
    (tester, app) async {
      clipboard(tester, '1:${'x' * 32}');
      await tap(tester, 'Dán mã');
    },
  ),
  'chat-wait': (
    (app) async => BotChatPage(
      flow: ChatFlow(app, await app.signedIn()),
      handle: '@fake_bot',
      onDone: () {},
    ),
    (tester, app) async => tap(tester, 'Mở bot'),
  ),
  'chat-done': (
    (app) async => BotChatPage(
      flow: ChatFlow(app, await app.signedIn())..state = ChatState.done,
      handle: '@fake_bot',
      onDone: () {},
    ),
    null,
  ),
  'add-put': (
    (app) async => _channelPage(ChannelFlow(app, await app.signedIn())),
    null,
  ),
  'link-notin': (
    (app) async =>
        _channelPage(ChannelFlow(app, await app.signedIn())..openLinkStep()),
    (tester, app) async {
      clipboard(tester, 'https://t.me/c/8/5');
      await tap(tester, 'Dán link');
    },
  ),
  'topics': (_group, _pasteGroup),
  'topics-reading': (
    (app) async {
      app.telegram.holds['topicTitles'] = Completer<void>().future;
      return _group(app);
    },
    _pasteGroup,
  ),
  'topics-unread': (
    (app) async {
      app.telegram.failures['topicTitles'] = [
        const TelegramFailure(TelegramFailureKind.network),
      ];
      return _group(app);
    },
    _pasteGroup,
  ),
  're': ((app) async => _again(app), null),
  're-keyring': (
    (app) async {
      final page = await _again(app);
      app.keyring = false;
      return page;
    },
    null,
  ),
};

void main() {
  setUpAll(loadFonts);

  for (final MapEntry(key: name, value: (build, drive)) in _states.entries) {
    for (final (suffix, size, text, keyboard, brightness) in [
      ('m', phone, 1.0, 0.0, Brightness.light),
      ('m-dark', phone, 1.0, 0.0, Brightness.dark),
      ('m-200', smallPhone, 2.0, 0.0, Brightness.light),
      ('d', desktop, 1.0, 0.0, Brightness.light),
      ('d-200', desktop, 2.0, 0.0, Brightness.light),
      if (name.startsWith('code') || name.startsWith('link'))
        ('m360-kb', smallPhone, 1.0, 320.0, Brightness.light),
    ]) {
      testWidgets('$name $suffix', (tester) async {
        final app = FakeApp();
        final page = await build(app);
        await show(
          tester,
          RepaintBoundary(key: shotKey, child: page),
          size: size,
          text: text,
          keyboard: keyboard,
          brightness: brightness,
        );
        await drive?.call(tester, app);
        expect(tester.takeException(), isNull);
        await shot(tester, '$name-$suffix');
        await finish(tester, app);
      });
    }
  }
}
