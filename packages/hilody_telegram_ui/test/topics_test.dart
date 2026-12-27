/// A group with topics while it is read, read, and not read to its end; and
/// what else follows the mockup: the bot's name, signing in again, the foot of
/// the topics and the ✓ of a linked chat. Each on both shells.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_telegram/hilody_telegram.dart';
import 'package:hilody_telegram_ui/hilody_telegram_ui.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

const channel = (kind: TgChatKind.channel, id: 7);
const offline = TelegramFailure(TelegramFailureKind.network);

void main() {
  late FakeApp app;
  late ChannelFlow flow;
  setUp(() => app = FakeApp());

  /// A group whose name and topics hold the dash that joins them. Topic 2 has
  /// one song, topic 3 two.
  void aGroup() {
    app.telegram
      ..join(channel, 'Nhóm – mẫu', forum: true, supergroup: true)
      ..topics[(channel, 2)] = 'Acoustic'
      ..topics[(channel, 3)] = 'Rock – Metal';
    for (final (message, topic) in [(2, 2), (3, 3), (4, 3)]) {
      app.telegram.post(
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
    }
  }

  Widget page() => AddChannelPage(
    flow: flow,
    accountName: 'Fake bot',
    onAdded: (_) {},
    onOpenFolder: (_) {},
    onSendToBot: () {},
  );

  Future<void> paste(WidgetTester tester) async {
    clipboard(tester, 'https://t.me/c/7/2');
    await tap(tester, 'Dán link');
  }

  Future<void> atLink(WidgetTester tester, Size size) async {
    flow = ChannelFlow(app, await app.signedIn(), now: app.now)..openLinkStep();
    await show(tester, page(), size: size);
  }

  bool enabled(WidgetTester tester, Type type, String label) => tester
      .widget<ButtonStyleButton>(find.widgetWithText(type, label))
      .enabled;

  for (final (shell, size) in [('phone', phone), ('desktop', desktop)]) {
    group(shell, () {
      testWidgets('topics: the most songs first, each with its number', (
        tester,
      ) async {
        aGroup();
        await atLink(tester, size);
        await paste(tester);

        expect(find.text('Nhóm – mẫu'), findsOneWidget);
        expect(find.text('2 bài'), findsOneWidget);
        expect(find.text('1 bài · chủ đề của link bạn dán'), findsOneWidget);
        expect(
          tester.getTopLeft(find.text('Rock – Metal')).dy,
          lessThan(tester.getTopLeft(find.text('Acoustic')).dy),
        );
        await finish(tester, app);
      });

      testWidgets('topics: no number when only a part was read', (
        tester,
      ) async {
        aGroup();
        app.telegram.logTooLong.add(channel);
        await atLink(tester, size);
        await paste(tester);

        // The topics below the link only.
        expect(find.text('Acoustic'), findsOneWidget);
        expect(find.textContaining(' bài'), findsNothing);
        await finish(tester, app);
      });

      testWidgets('a group being read says how far, and nothing is picked', (
        tester,
      ) async {
        aGroup();
        final hold = Completer<void>();
        app.telegram.holds['topicTitles'] = hold.future;
        await atLink(tester, size);
        await paste(tester);

        expect(find.text('Nhóm – mẫu'), findsOneWidget);
        expect(
          find.textContaining(RegExp(r'^Đang đọc nhóm · \d+ tin, 3 bài$')),
          findsOneWidget,
        );
        expect(find.byType(SelectionRow), findsNothing);
        expect(find.text('Chưa chọn'), findsOneWidget);
        expect(enabled(tester, FilledButton, 'Thêm'), isFalse);

        hold.complete();
        await settle(tester);
        expect(find.textContaining('Đang đọc nhóm'), findsNothing);
        expect(find.byType(SelectionRow), findsWidgets);
        await finish(tester, app);
      });

      testWidgets('Esc gives up the read, and its end changes nothing', (
        tester,
      ) async {
        aGroup();
        final hold = Completer<void>();
        app.telegram.holds['topicTitles'] = hold.future;
        await atLink(tester, size);
        await paste(tester);

        expect(flow.back(), isTrue);
        await settle(tester);
        expect(flow.phase, ChannelPhase.link);
        expect(flow.checking, isFalse);
        hold.complete();
        await settle(tester);
        expect(flow.phase, ChannelPhase.link);
        expect(flow.found, isNull);
        await finish(tester, app);
      });

      testWidgets('a group not read to its end is read again from the start', (
        tester,
      ) async {
        aGroup();
        app.telegram.failures['topicTitles'] = [offline];
        await atLink(tester, size);
        await paste(tester);

        expect(find.text('Nhóm – mẫu'), findsOneWidget);
        expect(find.text('Chưa đọc xong nhóm này.'), findsOneWidget);
        expect(find.text('Kiểm tra mạng rồi thử lại.'), findsOneWidget);
        expect(find.textContaining('chỗ dừng'), findsNothing);
        final reads = app.telegram.count('changes');

        await tap(tester, 'Thử lại');
        expect(app.telegram.count('changes'), greaterThan(reads));
        expect(find.text('Rock – Metal'), findsOneWidget);
        await finish(tester, app);
      });

      testWidgets('a rate limit while reading counts down before a retry', (
        tester,
      ) async {
        aGroup();
        app.telegram.failures['topicTitles'] = [
          const TelegramFailure(TelegramFailureKind.rateLimited, seconds: 600),
        ];
        await atLink(tester, size);
        await paste(tester);

        expect(find.text('Telegram tạm giới hạn bot này'), findsOneWidget);
        expect(find.text('Kiểm tra mạng rồi thử lại.'), findsNothing);
        expect(enabled(tester, FilledButton, 'Thử lại'), isFalse);
        await tester.pump(const Duration(minutes: 11));
        expect(enabled(tester, FilledButton, 'Thử lại'), isTrue);
        await finish(tester, app);
      });

      testWidgets('the name of the bot is asked without a link, and the button '
          'shows it', (tester) async {
        final hold = Completer<void>();
        app.telegram.holds['me'] = hold.future;
        flow = ChannelFlow(app, await app.signedIn());
        await show(tester, page(), size: size);
        await tap(tester, 'Thêm bot vào kênh');

        expect(find.byType(KSpinner), findsOneWidget);
        expect(enabled(tester, FilledButton, 'Thêm bot vào nhóm'), isFalse);
        hold.complete();
        await settle(tester);
        expect(app.opened.single.path, '/fake_bot');
        expect(app.telegram.count('mark'), 0);
        expect(flow.phase, ChannelPhase.link);
        await finish(tester, app);
      });

      testWidgets(
        '[Huỷ] leaves the page, which starts over when opened again',
        (tester) async {
          aGroup();
          flow = ChannelFlow(app, await app.signedIn())..openLinkStep();
          await show(tester, const Scaffold(body: Text('account')), size: size);
          unawaited(
            tester
                .state<NavigatorState>(find.byType(Navigator))
                .push<void>(MaterialPageRoute(builder: (_) => page())),
          );
          await settle(tester);
          await paste(tester);

          await tap(tester, 'Huỷ');
          await settle(tester);
          expect(find.text('account'), findsOneWidget);
          expect(find.byType(AddChannelPage), findsNothing);
          expect(flow.phase, ChannelPhase.putBot);
          expect(flow.text.text, isEmpty);
          await finish(tester, app);
        },
      );

      testWidgets('the count of picked topics is at the start of the foot', (
        tester,
      ) async {
        aGroup();
        await atLink(tester, size);
        await paste(tester);

        expect(
          tester.getRect(find.text('Đã chọn 1')).left -
              tester.getRect(find.byType(PickerFooter)).left,
          lessThanOrEqualTo(KSpace.x6),
        );
        // The longer button is not held to half of the room.
        expect(
          tester
              .getSize(find.widgetWithText(FilledButton, 'Thêm 1 chủ đề'))
              .width,
          greaterThan(180),
        );
        await finish(tester, app);
      });

      testWidgets('signing in again tries the keyring first, and the field is '
          'in a card', (tester) async {
        final uid = await app.signedIn();
        app.keyring = false;
        final code = CodeFlow(
          app,
          again: (
            bot: (uid: uid, name: 'Fake bot', username: 'fake_bot'),
            account: '$botId',
          ),
        );
        await show(
          tester,
          SignInAgainPage(flow: code, onDone: () {}),
          size: size,
        );
        final signIns = app.telegram.count('signInBot');

        expect(find.text('Không mở được kho khoá của máy'), findsOneWidget);
        clipboard(tester, token);
        await tester.tap(find.text('Dán mã'), warnIfMissed: false);
        await settle(tester);
        expect(app.telegram.count('signInBot'), signIns);
        expect(
          find.ancestor(
            of: find.byType(TextField),
            matching: find.byType(SetupCard),
          ),
          findsOneWidget,
        );

        app.keyring = true;
        await tap(tester, 'Thử lại');
        expect(find.text('Không mở được kho khoá của máy'), findsNothing);
        await tap(tester, 'Dán mã');
        expect(app.telegram.count('signInBot'), signIns + 1);
        await finish(tester, app);
      });

      testWidgets('the ✓ of a linked chat is on a circle', (tester) async {
        final chat = ChatFlow(app, await app.signedIn())
          ..state = ChatState.done;
        await show(
          tester,
          BotChatPage(flow: chat, handle: '@fake_bot', onDone: () {}),
          size: size,
        );

        final circle = tester.widget<Container>(
          find
              .ancestor(
                of: find.byIcon(KIcons.check),
                matching: find.byType(Container),
              )
              .first,
        );
        expect((circle.decoration! as BoxDecoration).shape, BoxShape.circle);
        await finish(tester, app);
      });
    });
  }
}
