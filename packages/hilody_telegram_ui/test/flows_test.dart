/// What happens around the pages: left early, opened again, an account that
/// goes away, a device that slept.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_telegram/hilody_telegram.dart';
import 'package:hilody_telegram_ui/hilody_telegram_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

const channel = (kind: TgChatKind.channel, id: 7);
final otherToken = '7:${'x' * (token.length - 2)}';
const flood = TelegramFailure(TelegramFailureKind.rateLimited, seconds: 600);

/// Every sign-in is a new account, or the one of [there].
class _ManyAccounts extends FakeApp {
  String? there;

  @override
  Future<SavedBot> addAccount(Map<String, Object?> auth, String name) async {
    if (there case final uid?) return (uid: uid, name: name, existing: true);
    return (uid: 'uid${++adds}', name: name, existing: false);
  }
}

void main() {
  late FakeApp app;
  setUp(() => app = FakeApp());

  Widget addPage(BotAddFlow flow) =>
      AddBotPage(flow: flow, onAddChannel: (_) {}, onDone: (_) {});

  Widget channelPage(ChannelFlow flow, {ValueChanged<String?>? onAdded}) =>
      AddChannelPage(
        flow: flow,
        accountName: 'Fake bot',
        onAdded: onAdded ?? (_) {},
        onOpenFolder: (_) {},
        onSendToBot: () {},
      );

  Widget chatPage(ChatFlow flow) =>
      BotChatPage(flow: flow, handle: '@fake_bot', onDone: () {});

  CodeFlow again(String uid) => CodeFlow(
    app,
    again: (
      bot: (uid: uid, name: 'Fake bot', username: 'fake_bot'),
      account: '$botId',
    ),
  );

  void aChannel() {
    app.telegram
      ..join(channel, 'Fake channel')
      ..usernames['fakechannel'] = channel;
    app.telegram.say(channel, 5);
  }

  Future<ChannelFlow> atLink(WidgetTester tester, {Size size = phone}) async {
    final flow = ChannelFlow(app, await app.signedIn(), now: app.now)
      ..openLinkStep();
    await show(tester, channelPage(flow), size: size);
    return flow;
  }

  FilledButton button(WidgetTester tester, String label) =>
      tester.widget(find.widgetWithText(FilledButton, label));

  group('the account goes away', () {
    testWidgets('waiting for Start ends, and a new link is made', (
      tester,
    ) async {
      final flow = ChatFlow(app, await app.signedIn());
      await show(tester, chatPage(flow));
      await tap(tester, 'Mở bot');

      app.dropped.cancel();
      await settle(tester);
      expect(find.text('Đang chờ bạn bấm Start…'), findsNothing);
      expect(flow.state, ChatState.failed);

      app.dropped = CancelToken();
      await tap(tester, 'Mở lại bot');
      expect(app.opened.toSet(), hasLength(2));
      expect(flow.state, ChatState.waiting);
      await finish(tester, app);
    });

    testWidgets('a link being checked is not dropped in silence', (
      tester,
    ) async {
      app.telegram.holds['chatOf'] = Completer<void>().future;
      clipboard(tester, 'https://t.me/fakechannel/5');
      await atLink(tester);
      await tap(tester, 'Dán link');

      app.dropped.cancel();
      await settle(tester);

      expect(find.text('Telegram không nhận yêu cầu này'), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);
      await finish(tester, app);
    });

    testWidgets('a login that ended asks for the code again', (tester) async {
      app.telegram.failures['chatOf'] = [
        const TelegramFailure(TelegramFailureKind.loginRequired),
      ];
      clipboard(tester, 'https://t.me/fakechannel/5');
      await atLink(tester);

      await tap(tester, 'Dán link');

      expect(find.text('Cần đăng nhập lại'), findsOneWidget);
      await finish(tester, app);
    });
  });

  testWidgets('opening the bot again keeps the chat linked', (tester) async {
    clipboard(tester, token);
    final flow = BotAddFlow(app)..open(BotStep.code);
    await show(tester, addPage(flow));
    await tap(tester, 'Dán mã');
    await tap(tester, 'Mở bot');
    app.telegram.start(
      9,
      '/start ${app.opened.single.queryParameters['start']}',
      3,
    );
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);

    await tap(tester, 'Gửi nhạc cho bot, nếu muốn');
    await tap(tester, 'Mở lại bot');

    expect(flow.chat!.state, ChatState.done);
    expect('${app.opened.last}', 'https://t.me/fake_bot');
    await finish(tester, app);
  });

  group('somebody writes without the code', () {
    const title = 'Đây có phải bạn không?';
    Finder card(String who) => find.textContaining('$who vừa nhắn cho bot');

    Future<ChatFlow> waiting(WidgetTester tester, {Size size = phone}) async {
      app.telegram.people[5] = const TgUser(
        id: 5,
        name: 'First',
        username: 'first_one',
      );
      app.telegram.people[9] = const TgUser(id: 9, name: 'Second');
      final flow = ChatFlow(app, await app.signedIn());
      await show(tester, chatPage(flow), size: size);
      await tap(tester, 'Mở bot');
      return flow;
    }

    Future<void> poll(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 3));
      await settle(tester);
    }

    Future<void> writes(WidgetTester tester, int user, [String? text]) async {
      app.telegram.start(user, text ?? '/start', user);
      await poll(tester);
    }

    testWidgets('the card keeps the first one and links nobody', (
      tester,
    ) async {
      final flow = await waiting(tester);
      await writes(tester, 5);
      await writes(tester, 9, 'hi');
      await tester.pump(const Duration(seconds: 61));

      expect(card('First (@first_one)'), findsOneWidget);
      expect(card('Second (không có username)'), findsNothing);
      expect(find.text('Chưa thấy bạn bấm Start'), findsNothing);
      expect(find.text('Đang chờ bạn bấm Start…'), findsNothing);
      expect(flow.state, isNot(ChatState.done));
      expect(app.folders, isEmpty);
      await finish(tester, app);
    });

    testWidgets('no asks about the next one, never the same again', (
      tester,
    ) async {
      await waiting(tester);
      await writes(tester, 5);
      await writes(tester, 9);

      await tap(tester, 'Không phải tôi');
      expect(card('Second (không có username)'), findsOneWidget);
      expect(card('First (@first_one)'), findsNothing);

      await tap(tester, 'Không phải tôi');
      await writes(tester, 5, 'hi again');
      expect(find.text(title), findsNothing);
      expect(app.folders, isEmpty);
      await finish(tester, app);
    });

    testWidgets('yes links the one on the card', (tester) async {
      final flow = await waiting(tester);
      await writes(tester, 5);
      await writes(tester, 9);
      await tap(tester, 'Không phải tôi');

      await tap(tester, 'Đúng là tôi');

      expect(flow.state, ChatState.done);
      expect(app.folders.keys.single.$2, 'u9');
      expect(find.text(title), findsNothing);
      await finish(tester, app);
    });

    testWidgets('the code links at once and takes the card away', (
      tester,
    ) async {
      final flow = await waiting(tester);
      await writes(tester, 5);
      expect(find.text(title), findsOneWidget);

      await writes(
        tester,
        9,
        '/start ${app.opened.single.queryParameters['start']}',
      );

      expect(flow.state, ChatState.done);
      expect(app.folders.keys.single.$2, 'u9');
      expect(find.text(title), findsNothing);
      await finish(tester, app);
    });

    testWidgets('leaving the page forgets who wrote', (tester) async {
      final flow = await waiting(tester);
      await writes(tester, 5);

      await tester.pumpWidget(const SizedBox());
      flow.confirm();
      await poll(tester);

      expect(flow.asked, isNull);
      expect(flow.state, ChatState.idle);
      expect(app.folders, isEmpty);
      await finish(tester, app);
    });

    testWidgets('a long name fits a small phone, as plain text', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final name = '**bold** [a](https://t.me) ${'W' * 37}';
      await waiting(tester, size: smallPhone);
      app.telegram.people[5] = TgUser(id: 5, name: name, username: 'w' * 32);
      await writes(tester, 5);

      expect(card('$name (@${'w' * 32})'), findsOneWidget);
      for (final label in ['Đúng là tôi', 'Không phải tôi']) {
        expect(
          tester.getSemantics(find.text(label)),
          isSemantics(label: label, isButton: true, hasTapAction: true),
        );
      }
      expect(tester.takeException(), isNull);
      semantics.dispose();
      await finish(tester, app);
    });

    testWidgets('no name shows the username, neither says so', (tester) async {
      app.telegram.people[3] = const TgUser(
        id: 3,
        name: '',
        username: 'only_handle',
      );
      app.telegram.people[4] = const TgUser(id: 4, name: '');
      await waiting(tester);
      await writes(tester, 3);
      await writes(tester, 4);
      expect(card('@only_handle'), findsOneWidget);

      await tap(tester, 'Không phải tôi');
      expect(card('Một người không có tên'), findsOneWidget);
      await finish(tester, app);
    });

    testWidgets('the third step of adding a bot asks too', (tester) async {
      clipboard(tester, token);
      final flow = BotAddFlow(app)..open(BotStep.code);
      await show(tester, addPage(flow));
      await tap(tester, 'Dán mã');
      await tap(tester, 'Mở bot');

      await writes(tester, 5);
      await tap(tester, 'Đúng là tôi');

      expect(flow.chat!.state, ChatState.done);
      await finish(tester, app);
    });
  });

  group('a rate limit', () {
    testWidgets('typing does not hide why the button is off', (tester) async {
      app.telegram.failures['chatOf'] = [flood];
      clipboard(tester, 'https://t.me/fakechannel/5');
      await atLink(tester);
      await tap(tester, 'Dán link');

      await tester.enterText(find.byType(TextField), 'https://t.me/fake');
      await settle(tester);

      expect(button(tester, 'Thêm kênh').onPressed, isNull);
      expect(find.text('Telegram tạm giới hạn bot này'), findsOneWidget);
      await finish(tester, app);
    });

    testWidgets('ends by the clock after the device slept', (tester) async {
      var now = DateTime(2026);
      app.telegram.failures['signInBot'] = [flood];
      clipboard(tester, token);
      final flow = BotAddFlow(app, now: () => now)..open(BotStep.code);
      await show(tester, addPage(flow));
      await tap(tester, 'Dán mã');
      expect(button(tester, 'Kết nối').onPressed, isNull);

      // Timers stood still.
      now = now.add(const Duration(minutes: 11));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();

      expect(find.text('Telegram tạm giới hạn đăng nhập'), findsNothing);
      expect(button(tester, 'Kết nối').onPressed, isNotNull);

      // Nothing of the old wait touches the next complaint.
      app.telegram.bots.clear();
      await tap(tester, 'Kết nối');
      await tester.pump(const Duration(minutes: 11));
      expect(flow.code.problem, CodeProblem.wrong);
      await finish(tester, app);
    });
  });

  group('the page is left', () {
    testWidgets('Telegram does not open by itself later', (tester) async {
      final hold = Completer<void>();
      final flow = ChannelFlow(app, await app.signedIn());
      app.telegram.holds['me'] = hold.future;
      await show(tester, channelPage(flow));
      await tap(tester, 'Thêm bot vào kênh');

      await tester.pumpWidget(const SizedBox());
      hold.complete();
      await settle(tester);

      expect(app.opened, isEmpty);
      await finish(tester, app);
    });

    testWidgets('a sign-in that ended after it does not close the next one', (
      tester,
    ) async {
      final uid = await app.signedIn();
      final flow = again(uid)..signedInAgain = true;
      var closed = 0;
      await show(tester, SignInAgainPage(flow: flow, onDone: () => closed++));

      await tester.enterText(find.byType(TextField), '4');
      await settle(tester);

      expect(closed, 0);
      await finish(tester, app);
    });

    testWidgets('a page that slides out keeps its hands off the new one', (
      tester,
    ) async {
      aChannel();
      clipboard(tester, 'https://t.me/fakechannel/5');
      final flow = ChannelFlow(app, await app.signedIn())..openLinkStep();
      final added = <String?>[];
      Widget both({required bool old}) => Stack(
        children: [
          if (old)
            KeyedSubtree(key: const ValueKey('old'), child: channelPage(flow)),
          KeyedSubtree(
            key: const ValueKey('new'),
            child: channelPage(flow, onAdded: added.add),
          ),
        ],
      );
      await show(tester, both(old: true));
      await show(tester, both(old: false));

      await tap(tester, 'Dán link');

      expect(added, hasLength(1));
      await finish(tester, app);
    });

    testWidgets('screenshots stay blocked while another code field shows', (
      tester,
    ) async {
      final uid = await app.signedIn();
      Widget both({required bool old}) => Stack(
        children: [
          if (old)
            SignInAgainPage(
              key: const ValueKey('old'),
              flow: again(uid),
              onDone: () {},
            ),
          SignInAgainPage(
            key: const ValueKey('new'),
            flow: again(uid),
            onDone: () {},
          ),
        ],
      );
      await show(tester, both(old: true));
      await show(tester, both(old: false));
      expect(app.secured.last, isTrue);

      await tester.pumpWidget(const SizedBox());
      expect(app.secured.last, isFalse);
      await finish(tester, app);
    });
  });

  group('another bot', () {
    late BotAddFlow flow;

    Future<void> connect(WidgetTester tester, String code) async {
      clipboard(tester, code);
      flow.open(BotStep.code);
      await settle(tester);
      await tap(tester, 'Dán mã');
    }

    Future<_ManyAccounts> start(WidgetTester tester) async {
      final many = app = _ManyAccounts();
      many.telegram.bots[otherToken] = 7;
      flow = BotAddFlow(many);
      await show(tester, addPage(flow));
      await connect(tester, token);
      return many;
    }

    testWidgets('replaces the one just added', (tester) async {
      final many = await start(tester);
      flow.open(BotStep.code);
      await settle(tester);
      expect(
        find.text('Đang dùng @fake_bot. Dán mã khác để đổi sang bot kia.'),
        findsOneWidget,
      );

      await connect(tester, otherToken);

      expect(many.removed, ['uid1']);
      expect(flow.bot!.uid, 'uid2');
      await finish(tester, many);
    });

    testWidgets('never removes one that was there before', (tester) async {
      final many = await start(tester);
      many.there = 'old';
      await connect(tester, otherToken);
      expect(many.said.last, 'Bot này đã có: Fake bot');
      expect(many.removed, ['uid1']);

      many.there = null;
      await connect(tester, token);

      expect(many.removed, ['uid1']);
      await finish(tester, many);
    });

    testWidgets('keeps the one the page was left with', (tester) async {
      final many = await start(tester);
      await tester.pumpWidget(const SizedBox());
      await show(tester, addPage(flow));

      await connect(tester, otherToken);

      expect(many.removed, isEmpty);
      await finish(tester, many);
    });
  });

  testWidgets('a session that may be left is told once', (tester) async {
    // A close that throws is asked once more.
    app.telegram.failures['close'] = [StateError('stuck'), StateError('stuck')];
    clipboard(tester, token);
    final flow = BotAddFlow(app)..open(BotStep.code);
    await show(tester, addPage(flow));

    await tap(tester, 'Dán mã');
    await tester.pump(const Duration(minutes: 1));

    expect(app.names, isEmpty);
    expect(app.said, hasLength(1));
    await finish(tester, app);
  });

  testWidgets('the keyboard does not learn the code', (tester) async {
    await show(tester, addPage(BotAddFlow(app)..open(BotStep.code)));

    final field = tester.widget<TextField>(find.byType(TextField));

    expect(field.obscureText, isTrue);
    expect(field.enableSuggestions, isFalse);
    expect(field.autocorrect, isFalse);
    expect(field.enableIMEPersonalizedLearning, isFalse);
    expect(field.autofillHints, isNull);
    await finish(tester, app);
  });

  testWidgets('a code pasted over a refused one of its length is checked', (
    tester,
  ) async {
    final flow = BotAddFlow(app)..open(BotStep.code);
    await show(tester, addPage(flow));
    clipboard(tester, otherToken);
    await tap(tester, 'Dán mã');
    expect(flow.code.problem, CodeProblem.wrong);

    await tester.enterText(find.byType(TextField), token);
    await settle(tester);

    expect(flow.connected, isTrue);
    await finish(tester, app);
  });

  testWidgets('a clipboard that refuses once can be tried again', (
    tester,
  ) async {
    final flow = BotAddFlow(app)..open(BotStep.code);
    await show(tester, addPage(flow));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method == 'Clipboard.getData'
          ? throw PlatformException(code: 'refused')
          : null,
    );
    await tap(tester, 'Dán mã');
    expect(tester.takeException(), isNull);

    clipboard(tester, token);
    await tap(tester, 'Dán mã');

    expect(flow.connected, isTrue);
    await finish(tester, app);
  });

  testWidgets('topics that are there already are locked', (tester) async {
    app.telegram
      ..join(channel, 'Fake group', forum: true, supergroup: true)
      ..topics[(channel, 2)] = 'Acoustic'
      ..topics[(channel, 3)] = 'Rock';
    for (final topic in [2, 3]) {
      app.telegram.post(
        TgFile(
          chat: channel,
          message: topic,
          documentId: topic,
          size: 1,
          mimeType: 'audio/mpeg',
          name: 'a.mp3',
          topic: topic,
        ),
        [1],
      );
    }
    clipboard(tester, 'https://t.me/c/7/3/3');
    final flow = await atLink(tester);
    await tap(tester, 'Dán link');
    await tap(tester, 'Thêm 1 chủ đề');
    expect(app.folders.values, ['Fake group – Rock']);

    flow.openLinkStep();
    await settle(tester);
    await tap(tester, 'Dán link');

    expect(find.text('Đã trong Thư viện'), findsOneWidget);
    expect(find.text('Chưa chọn'), findsOneWidget);
    await tap(tester, 'Rock');
    expect(find.text('Chưa chọn'), findsOneWidget);
    await finish(tester, app);
  });

  testWidgets('desktop: the link is copied, Enter checks', (tester) async {
    aChannel();
    final uid = await app.signedIn();
    await show(tester, chatPage(ChatFlow(app, uid)), size: desktop);
    await tap(tester, 'Chép link');
    expect(app.copied.single, startsWith('https://t.me/fake_bot?start='));
    expect(app.said.last, 'Đã chép link mở bot');

    await show(
      tester,
      channelPage(ChannelFlow(app, uid)..openLinkStep()),
      size: desktop,
    );
    const link = 'https://t.me/fakechannel/5';
    final field = find.byType(TextField);
    // Typed: one character at a time.
    for (var i = 1; i <= link.length; i++) {
      await tester.enterText(field, link.substring(0, i));
    }
    expect(app.folders, isEmpty);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);

    expect(app.folders.values, ['Fake channel']);
    await finish(tester, app);
  });
}
