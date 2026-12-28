import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_telegram/hilody_telegram.dart';
import 'package:hilody_telegram_ui/hilody_telegram_ui.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

const channel = (kind: TgChatKind.channel, id: 7);

void main() {
  late FakeApp app;
  final logged = <String>[];

  setUp(() => app = FakeApp());

  AddBotPage addPage(BotAddFlow flow) =>
      AddBotPage(flow: flow, onAddChannel: (_) {}, onDone: (_) {});

  Future<BotAddFlow> atCode(WidgetTester tester, {Size size = phone}) async {
    final flow = BotAddFlow(app);
    await show(tester, addPage(flow), size: size);
    await tap(tester, 'Đã có mã bot');
    return flow;
  }

  Future<void> type(WidgetTester tester, String text) async {
    // One character more than before is typed, not pasted.
    await tester.enterText(find.byType(TextField), text);
    await tester.pump();
  }

  group('add a bot', () {
    testWidgets('copies a name, opens BotFather and goes to the code', (
      tester,
    ) async {
      final flow = BotAddFlow(app);
      await show(tester, addPage(flow));
      final hold = Completer<void>();
      app.copying = hold.future;
      await tester.tap(find.text('Chép tên và mở @BotFather'));
      await tester.tap(find.text('Chép tên và mở @BotFather'));
      hold.complete();
      await settle(tester);

      expect(app.copied, [flow.newName]);
      expect(app.opened.map((u) => '$u'), [
        'https://t.me/BotFather?text=/newbot',
      ]);
      expect(find.text('Dán mã'), findsWidgets);
      expect(app.secured, [true]);
      await finish(tester, app);
      expect(app.secured.last, isFalse);
    });

    testWidgets('both names stay after BotFather opens, each with a copy', (
      tester,
    ) async {
      final flow = BotAddFlow(app);
      await show(tester, addPage(flow), size: smallPhone);
      await tap(tester, 'Chép tên và mở @BotFather');

      expect(flow.step, BotStep.code);
      expect(find.text('Hỏi lần 1, tên hiển thị'), findsOneWidget);
      expect(find.text('Hỏi lần 2, username'), findsOneWidget);
      app.copied.clear();
      Future<void> press(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pump();
        await tester.tap(target);
        await settle(tester);
      }

      Finder copy(String tooltip) => find.byWidgetPredicate(
        (widget) => widget is KIconButton && widget.tooltip == tooltip,
      );
      await press(copy('Chép tên hiển thị'));
      await press(copy('Chép username'));
      expect(app.copied, ['Hilody', flow.newName]);

      final old = flow.newName;
      await press(find.text('Tên khác'));
      expect(flow.newName, isNot(old));
      expect(app.copied.last, flow.newName);
      expect(find.textContaining(old, findRichText: true), findsNothing);
      expect(
        find.textContaining(flow.newName, findRichText: true),
        findsOneWidget,
      );
      await press(copy('Chép username'));
      expect(app.copied.last, flow.newName);
      await finish(tester, app);
    });

    testWidgets('back goes from the code to the first step', (tester) async {
      final flow = await atCode(tester);
      flow.far = BotStep.code;

      await tester.binding.handlePopRoute();
      await settle(tester);

      expect(flow.step, BotStep.make);
      await finish(tester, app);
    });

    testWidgets('a pasted code connects and leaves no trace of itself', (
      tester,
    ) async {
      final debug = debugPrint;
      debugPrint = (message, {wrapWidth}) => logged.add('$message');
      clipboard(tester, ' $token\n');
      final flow = await atCode(tester);

      await tap(tester, 'Dán mã');
      debugPrint = debug;

      expect(app.names, {'uid1': 'Fake bot'});
      expect(flow.step, BotStep.chat);
      expect(flow.code.text.text, isEmpty);
      expect(app.said, ['Đã kết nối với bot']);
      expect(logged.join(), isNot(contains('FakeFake')));
      expect(
        '${app.said}${app.logins['uid1']!.value}',
        isNot(contains('Fake:')),
      );
      expect('${app.logins['uid1']!.value}', isNot(contains('FakeFake')));
      expect(app.secured.last, isFalse);
      await finish(tester, app);
    });

    testWidgets('a text that is no code is refused without a request', (
      tester,
    ) async {
      await atCode(tester);
      clipboard(tester, '12:short');

      await tap(tester, 'Dán mã');

      expect(
        find.text('Mã bot không đúng. Chép lại cả dòng từ @BotFather.'),
        findsOneWidget,
      );
      expect(app.telegram.clients, isEmpty);
      expect(find.text('Dán lại mã'), findsOneWidget);
      await finish(tester, app);
    });

    for (final (name, fail, shows) in [
      (
        'expired',
        const TelegramFailure(TelegramFailureKind.tokenExpired),
        'Mã bot này đã hết hạn. Lấy mã mới ở @BotFather.',
      ),
      (
        'offline',
        const TelegramFailure(TelegramFailureKind.network),
        'Không kết nối được Telegram',
      ),
      (
        'too old',
        const TelegramFailure(TelegramFailureKind.appOutdated),
        'Cần bản Hilody mới hơn',
      ),
      (
        'unknown',
        const TelegramFailure(TelegramFailureKind.protocol),
        'Telegram không nhận yêu cầu này',
      ),
    ]) {
      testWidgets('sign-in failure: $name', (tester) async {
        app.telegram.failures['signInBot'] = [fail];
        await atCode(tester);
        clipboard(tester, token);

        await tap(tester, 'Dán mã');

        expect(find.text(shows), findsOneWidget);
        expect(app.names, isEmpty);
        await finish(tester, app);
      });
    }

    testWidgets('a rate limit counts down, then lets through', (tester) async {
      app.telegram.failures['signInBot'] = [
        const TelegramFailure(TelegramFailureKind.rateLimited, seconds: 90),
      ];
      var now = DateTime(2026);
      final flow = BotAddFlow(app, now: () => now);
      await show(tester, addPage(flow));
      await tap(tester, 'Đã có mã bot');
      clipboard(tester, token);

      await tap(tester, 'Dán mã');
      expect(find.text('Thử lại sau 1:30'), findsOneWidget);
      await flow.code.submit();
      expect(app.telegram.count('signInBot'), 1);

      now = now.add(const Duration(seconds: 91));
      await tester.pump(const Duration(seconds: 91));
      await settle(tester);
      expect(find.text('Telegram tạm giới hạn đăng nhập'), findsNothing);
      await tap(tester, 'Kết nối');
      expect(app.names, isNotEmpty);
      await finish(tester, app);
    });

    testWidgets('the field and its button stay above the keyboard', (
      tester,
    ) async {
      await atCode(tester, size: smallPhone);
      await tester.tap(find.byType(TextField));
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      await settle(tester);

      final keyboardTop = smallPhone.height - 320;
      expect(
        tester.getRect(find.byType(TextField)).bottom,
        lessThanOrEqualTo(keyboardTop),
      );
      expect(
        tester.getRect(find.widgetWithText(FilledButton, 'Dán mã')).bottom,
        lessThanOrEqualTo(keyboardTop),
      );
      await finish(tester, app);
    });

    testWidgets('a locked keyring stops before the first step', (tester) async {
      app.keyring = false;
      final flow = BotAddFlow(app);
      // Tall, so that the button is on the screen and the tap would count.
      await show(tester, addPage(flow), size: const Size(412, 1600));

      expect(find.text('Không mở được kho khoá của máy'), findsOneWidget);
      final make = find.text('Chép tên và mở @BotFather');
      await tester.tap(make, warnIfMissed: false);
      await settle(tester);
      expect(app.opened, isEmpty);

      app.keyring = true;
      await tap(tester, 'Thử lại');
      expect(find.text('Không mở được kho khoá của máy'), findsNothing);
      await finish(tester, app);
    });

    testWidgets('a session that cannot be saved says why', (tester) async {
      app.addError = const SourceError(
        SourceErrorKind.unreachable,
        loginStoreUnavailable: true,
      );
      final flow = await atCode(tester);
      clipboard(tester, token);

      await tap(tester, 'Dán mã');

      expect(flow.code.problem, CodeProblem.keyring);
      expect(find.text('Không mở được kho khoá của máy'), findsOneWidget);
      expect(flow.connected, isFalse);
      await finish(tester, app);
    });

    for (final leaves in [false, true]) {
      testWidgets('not saved, session left: $leaves', (tester) async {
        app
          ..addError = const SourceError(SourceErrorKind.unreachable)
          ..leaves = leaves;
        final flow = await atCode(tester);
        clipboard(tester, token);

        await tap(tester, 'Dán mã');

        expect(flow.code.problem, CodeProblem.offline);
        expect(app.said, leaves ? [contains('còn một phiên')] : isEmpty);
        await finish(tester, app);
      });

      testWidgets('already added, session left: $leaves', (tester) async {
        await app.signedIn();
        app.leaves = leaves;
        await atCode(tester);
        clipboard(tester, token);

        await tap(tester, 'Dán mã');

        expect(app.said.single, startsWith('Bot này đã có'));
        expect(app.said.single.contains('còn một phiên'), leaves);
        await finish(tester, app);
      });
    }

    testWidgets('pressed twice signs in once', (tester) async {
      final hold = Completer<void>();
      app.telegram.holds['signInBot'] = hold.future;
      final flow = await atCode(tester);
      await type(tester, token);

      unawaited(flow.code.submit());
      unawaited(flow.code.submit());
      await settle(tester);
      hold.complete();
      await settle(tester);

      expect(app.telegram.count('signInBot'), 1);
      expect(app.adds, 1);
      await finish(tester, app);
    });

    testWidgets('leaving does not wait, and a late answer harms nothing', (
      tester,
    ) async {
      final hold = Completer<void>();
      app.telegram
        ..holds['signInBot'] = hold.future
        ..cancelLeavesSession = true;
      final flow = await atCode(tester);
      clipboard(tester, token);
      await tap(tester, 'Dán mã');

      await tester.pumpWidget(const SizedBox());
      await settle(tester);
      expect(flow.code.text.text, isEmpty);
      hold.complete();
      await settle(tester);

      expect(tester.takeException(), isNull);
      expect(app.names, isEmpty);
      expect(app.said, [
        'Có thể còn một phiên đăng nhập. Xem ở Telegram › Cài đặt › Thiết bị.',
      ]);
      // Opened again: the same step.
      await show(tester, addPage(flow));
      expect(flow.step, BotStep.code);
      expect(find.text('Dán mã'), findsWidgets);
      await finish(tester, app);
    });

    testWidgets('Start in Telegram links the chat and adds its folder', (
      tester,
    ) async {
      final flow = await atCode(tester);
      clipboard(tester, token);
      await tap(tester, 'Dán mã');

      await tester.ensureVisible(find.text('Mở bot'));
      await tester.tap(find.text('Mở bot'));
      await tester.tap(find.text('Mở bot'));
      await settle(tester);
      expect(app.opened, hasLength(1));
      expect(find.text('Đang chờ bạn bấm Start…'), findsOneWidget);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      app.telegram.start(
        9,
        '/start ${app.opened.single.queryParameters['start']}',
        3,
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 3));
      await settle(tester);

      expect(flow.chat!.state, ChatState.done);
      expect(flow.step, BotStep.channel);
      expect(app.folders.values, ['Bài gửi cho bot']);
      await finish(tester, app);
    });

    testWidgets('no Start for a minute says how', (tester) async {
      final uid = await app.signedIn();
      final flow = ChatFlow(app, uid);
      await show(
        tester,
        BotChatPage(flow: flow, handle: '@fake_bot', onDone: () {}),
      );
      await tap(tester, 'Mở bot');

      await tester.pump(const Duration(seconds: 61));

      expect(find.text('Chưa thấy bạn bấm Start'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      expect(flow.state, ChatState.idle);
      await finish(tester, app);
    });
  });

  group('add a channel', () {
    late ChannelFlow flow;
    final added = <String?>[];

    Future<void> open(WidgetTester tester, {Size size = phone}) async {
      added.clear();
      final uid = await app.signedIn();
      flow = ChannelFlow(app, uid, now: app.now);
      await show(
        tester,
        AddChannelPage(
          flow: flow,
          accountName: 'Fake bot',
          onAdded: added.add,
          onOpenFolder: (_) {},
          onSendToBot: () {},
        ),
        size: size,
      );
    }

    void post(int message, {int topic = 1}) => app.telegram.post(
      TgFile(
        chat: channel,
        message: message,
        documentId: message,
        size: 1,
        mimeType: 'audio/mpeg',
        name: 'a.mp3',
        topic: topic,
      ),
      [1],
    );

    Future<void> paste(WidgetTester tester, String link) async {
      clipboard(tester, link);
      final button = find.text('Dán link').evaluate().isNotEmpty
          ? 'Dán link'
          : 'Dán lại link';
      await tap(tester, button);
    }

    testWidgets('both buttons open their own list', (tester) async {
      await open(tester);
      await tap(tester, 'Thêm bot vào kênh');
      flow.openPutStep();
      await settle(tester);
      await tap(tester, 'Thêm bot vào nhóm');

      expect(app.opened.map((u) => '$u'), [
        'https://t.me/fake_bot?startchannel&admin=manage_chat',
        'https://t.me/fake_bot?startgroup&admin=manage_chat',
      ]);
      expect(flow.phase, ChannelPhase.link);
      await finish(tester, app);
    });

    testWidgets('a post link adds the channel once', (tester) async {
      app.telegram
        ..join(channel, 'Fake channel')
        ..usernames['fakechannel'] = channel;
      post(5);
      await open(tester);
      await tap(tester, 'Bot đã ở trong đó');

      await paste(tester, 'https://t.me/fakechannel/5');

      expect(app.folders.values, ['Fake channel']);
      expect(added, hasLength(1));
      expect(app.said.last, 'Đã thêm “Fake channel” vào Thư viện');

      await tap(tester, 'Bot đã ở trong đó');
      await paste(tester, 'https://t.me/fakechannel/5');
      expect(find.text('Kênh này đã có trong Hilody.'), findsOneWidget);
      expect(find.text('Mở kênh'), findsOneWidget);
      await finish(tester, app);
    });

    for (final (link, shows) in [
      (
        'https://t.me/+abcdef',
        'Đây là link mời. Hãy chép link của một bài trong kênh.',
      ),
      ('not a link', 'Link này không đúng. Chép link của một bài trong kênh.'),
      (
        'https://t.me/strange/5',
        'Không tìm thấy bài này. Chép link của bài mới nhất.',
      ),
      ('https://t.me/c/8/5', 'Thêm bot vào kênh này trước.'),
      (
        'https://t.me/smallgroup/5',
        'Nhóm nhỏ kiểu cũ chưa dùng được. Chuyển tiếp bài cho bot thay.',
      ),
      (
        'https://t.me/somebody/5',
        'Link này không đúng. Chép link của một bài trong kênh.',
      ),
      (
        'https://t.me/fakechannel/99',
        'Không tìm thấy bài này. Chép link của bài mới nhất.',
      ),
    ]) {
      testWidgets('refused link: $link', (tester) async {
        app.telegram
          ..join(channel, 'Fake channel')
          ..usernames['fakechannel'] = channel
          ..basicGroups.add('smallgroup')
          ..persons.add('somebody');
        post(5);
        await open(tester);
        await tap(tester, 'Bot đã ở trong đó');

        await paste(tester, link);

        expect(find.text(shows), findsOneWidget);
        expect(app.folders, isEmpty);
        await finish(tester, app);
      });
    }

    testWidgets('offline keeps the link and retries', (tester) async {
      app.telegram
        ..join(channel, 'Fake channel')
        ..usernames['fakechannel'] = channel;
      post(5);
      await open(tester);
      await tap(tester, 'Bot đã ở trong đó');
      app.telegram.failures['chatOf'] = [
        const TelegramFailure(TelegramFailureKind.network),
      ];

      await paste(tester, 'https://t.me/fakechannel/5');
      expect(find.text('Không kết nối được Telegram'), findsOneWidget);
      await tap(tester, 'Thử lại');

      expect(app.folders.values, ['Fake channel']);
      await finish(tester, app);
    });

    testWidgets('a rate limit disables the button', (tester) async {
      await open(tester);
      await tap(tester, 'Bot đã ở trong đó');
      app.telegram.failures['chatOf'] = [
        const TelegramFailure(TelegramFailureKind.rateLimited, seconds: 24),
      ];

      await paste(tester, 'https://t.me/c/7/5');

      expect(find.text('Telegram tạm giới hạn bot này'), findsOneWidget);
      expect(find.textContaining('Thử lại sau 0:'), findsOneWidget);
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Thêm kênh'),
      );
      expect(button.onPressed, isNull);
      await finish(tester, app);
    });

    testWidgets('topics: the linked one is picked, those there are locked', (
      tester,
    ) async {
      app.telegram
        ..join(channel, 'Fake group', forum: true, supergroup: true)
        ..topics[(channel, 2)] = 'Acoustic'
        ..topics[(channel, 3)] = 'Rock';
      post(5, topic: 2);
      post(6, topic: 3);
      await open(tester);
      await tap(tester, 'Bot đã ở trong đó');
      await paste(tester, 'https://t.me/c/7/3/6');

      expect(find.text('Chọn chủ đề'), findsWidgets);
      expect(find.text('Đã chọn 1'), findsOneWidget);
      await tap(tester, 'Chọn tất cả');
      expect(find.text('Đã chọn 2'), findsOneWidget);
      await tap(tester, 'Thêm 2 chủ đề');

      expect(
        app.folders.values,
        unorderedEquals(['Fake group – Acoustic', 'Fake group – Rock']),
      );
      expect(added, [null]);
      await finish(tester, app);
    });

    testWidgets('a group without music says so', (tester) async {
      app.telegram.join(channel, 'Fake group', forum: true, supergroup: true);
      app.telegram.say(channel, 5);
      await open(tester);
      await tap(tester, 'Bot đã ở trong đó');

      await paste(tester, 'https://t.me/c/7/5');

      expect(find.text('Nhóm này chưa có bài nào.'), findsOneWidget);
      await finish(tester, app);
    });
  });

  group('sign in again', () {
    testWidgets('the same page, and it closes when done', (tester) async {
      final uid = await app.signedIn();
      var done = 0;
      final flow = CodeFlow(
        app,
        again: (
          bot: (uid: uid, name: 'Fake bot', username: 'fake_bot'),
          account: '$botId',
        ),
      );
      app.telegram.bots['1:${'x' * 32}'] = 1;
      await show(tester, SignInAgainPage(flow: flow, onDone: () => done++));
      clipboard(tester, '1:${'x' * 32}');

      await tap(tester, 'Dán mã');
      expect(find.text('Đây là bot khác'), findsOneWidget);
      clipboard(tester, token);
      await tap(tester, 'Dán lại mã');

      expect(done, 1);
      expect(app.said.last, 'Đã đăng nhập lại “Fake bot”');
      await finish(tester, app);
    });
  });

  testWidgets('removing a folder asks, with the note of its kind', (
    tester,
  ) async {
    bool? answer;
    await show(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => Column(
            children: [
              BotRelinkNotice(folderName: 'Sent', onRelink: () {}),
              TextButton(
                onPressed: () async => answer = await confirmRemoveBotFolder(
                  context,
                  'Pop',
                  ownerChat: false,
                ),
                child: const Text('ask'),
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('Chưa nối chat với bot'), findsOneWidget);

    await tap(tester, 'ask');
    expect(find.textContaining('bot vẫn ở trong đó'), findsOneWidget);
    await tap(tester, 'Bỏ khỏi thư viện');

    expect(answer, isTrue);
  });
}
