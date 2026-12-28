import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_telegram/hilody_telegram.dart';
import 'package:hilody_telegram_ui/hilody_telegram_ui.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'package:hilody_telegram_ui/src/code_boxes.dart';

import 'account_support.dart';
import 'support.dart';

void main() {
  late FakeAccountApp app;
  final logged = <String>[];
  late void Function(String?, {int? wrapWidth}) printed;

  setUp(() {
    app = FakeAccountApp();
    logged.clear();
    printed = debugPrint;
    debugPrint = (message, {wrapWidth}) => logged.add('$message');
  });

  AccountFlow flowOf({bool again = false}) =>
      AccountFlow(app, again: again ? againBot : null, now: app.now);

  /// The test framework wants its own printer back before a test ends.
  Future<void> done(WidgetTester tester) async {
    debugPrint = printed;
    await close(tester);
  }

  TextField field(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField));

  void learnsNothing(WidgetTester tester) {
    final input = field(tester);
    expect(input.autocorrect, isFalse);
    expect(input.enableSuggestions, isFalse);
    expect(input.enableIMEPersonalizedLearning, isFalse);
    expect(input.autofillHints, isNull);
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await settle(tester);
  }

  group('by number', () {
    testWidgets('number, code, password: signed in, nothing typed stays', (
      tester,
    ) async {
      app.telegram.password = secret;
      final flow = flowOf();
      SavedTelegramAccount? closed;
      await showSignIn(tester, flow, onDone: (a) => closed = a);
      expect(app.secured, isEmpty, reason: 'the number is no secret');
      expect(find.textContaining('mở được cả tài khoản'), findsOneWidget);

      await toCode(tester);
      expect(flow.step, AccountStep.code);
      expect(app.secured, [true]);
      learnsNothing(tester);
      await typeCode(tester);

      expect(flow.step, AccountStep.password);
      expect(flow.code.text, isEmpty);
      expect(find.textContaining('Fake hint'), findsOneWidget);
      learnsNothing(tester);
      expect(field(tester).obscureText, isTrue);
      await tester.enterText(find.byType(TextField), secret);
      await tester.pump();
      await tap(tester, 'Đăng nhập');

      expect(closed, (uid: 'uid1', name: 'Fake user', existing: false));
      expect(app.added, hasLength(1));
      expect(app.said, ['Đã đăng nhập Telegram']);
      expect(flow.password.text, isEmpty);
      expect(
        '$logged${app.said}$flow',
        allOf(
          isNot(contains(secret)),
          isNot(contains(loginCode)),
          isNot(contains(number)),
        ),
      );
      await done(tester);
      expect(flow.phone.text, isEmpty);
      expect(app.secured.last, isFalse);
    });

    testWidgets('a button pressed twice sends once', (tester) async {
      final hold = Completer<void>();
      app.telegram.holds['sendCode'] = hold.future;
      await showSignIn(tester, flowOf());
      await tester.enterText(find.byType(TextField), number);
      await tester.pump();

      await tester.tap(find.text('Gửi mã'));
      await tester.tap(find.text('Gửi mã'), warnIfMissed: false);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      hold.complete();
      await settle(tester);

      expect(app.telegram.count('sendCode'), 1);
      await done(tester);
    });

    testWidgets('another app and back: still at the code', (tester) async {
      final flow = flowOf();
      await showSignIn(tester, flow);
      await toCode(tester);
      await tester.enterText(find.byType(TextField), '22');

      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await settle(tester);

      expect(flow.step, AccountStep.code);
      expect(flow.code.text, '22');
      expect(app.telegram.count('cancelSignIn'), 0);
      await done(tester);
    });

    testWidgets('left while Telegram answers: gives up, keeps nothing', (
      tester,
    ) async {
      app.telegram.cancelLeavesSession = true;
      final flow = flowOf();
      await showSignIn(tester, flow);
      await toCode(tester);
      final hold = Completer<void>();
      app.telegram.holds['submitCode'] = hold.future;
      await tester.enterText(find.byType(TextField), loginCode);
      await tester.pump();

      await tester.pumpWidget(const SizedBox());
      expect(flow.code.text, isEmpty);
      expect(flow.phone.text, isEmpty);
      hold.complete();
      await settle(tester);

      expect(app.added, isEmpty);
      expect(app.telegram.count('cancelSignIn'), 1);
      expect(app.said, [contains('còn một phiên')]);
      expect(flow.step, AccountStep.phone);
      expect(flow.busy, isFalse);
      expect(tester.takeException(), isNull);
      await done(tester);
    });

    testWidgets('left while the app keeps the session: it is kept', (
      tester,
    ) async {
      final hold = Completer<void>();
      app.adding = hold.future;
      final flow = flowOf();
      var closed = 0;
      await showSignIn(tester, flow, onDone: (_) => closed++);
      await toCode(tester);
      await typeCode(tester);

      await tester.pumpWidget(const SizedBox());
      hold.complete();
      await settle(tester);

      expect(app.added, hasLength(1));
      expect(closed, 0);
      expect(tester.takeException(), isNull);
      await done(tester);
    });

    testWidgets('back and change number keep the number and drop the code', (
      tester,
    ) async {
      final flow = flowOf();
      await showSignIn(tester, flow);
      await toCode(tester);
      await tester.enterText(find.byType(TextField), '22');

      await back(tester);

      expect(flow.step, AccountStep.phone);
      expect(flow.phone.text, number);
      expect(flow.code.text, isEmpty);
      expect(app.telegram.count('cancelSignIn'), 1);
      expect(app.secured.last, isFalse);
      await done(tester);
    });

    testWidgets('the QR code and back: the code step is as it was', (
      tester,
    ) async {
      final flow = flowOf();
      await showSignIn(tester, flow);
      await toCode(tester);
      await tester.enterText(find.byType(TextField), '22');
      await tap(tester, 'Dùng mã QR');
      expect(flow.link, isNotNull);

      await back(tester);

      expect(flow.step, AccountStep.code);
      expect(flow.code.text, '22');
      expect(flow.link, isNull);
      await typeCode(tester);
      expect(app.added, hasLength(1));
      await done(tester);
    });

    testWidgets('a wrong number says so under the field', (tester) async {
      await showSignIn(tester, flowOf());
      await tester.enterText(find.byType(TextField), '+1 23');
      await tester.pump();
      await tap(tester, 'Gửi mã');

      expect(find.textContaining('Số này không đúng'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '+1 234');
      await settle(tester);
      expect(find.textContaining('Số này không đúng'), findsNothing);
      await done(tester);
    });

    testWidgets('with no digit there is nothing to send', (tester) async {
      await showSignIn(tester, flowOf());
      bool enabled() =>
          tester
              .widget<FilledButton>(find.widgetWithText(FilledButton, 'Gửi mã'))
              .onPressed !=
          null;
      for (final text in ['()-', ' + ', 'abc']) {
        await tester.enterText(find.byType(TextField), text);
        await settle(tester);
        expect(enabled(), isFalse, reason: text);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await settle(tester);
      }
      expect(app.telegram.count('sendCode'), 0);

      await tester.enterText(find.byType(TextField), '+84 (90) 1-2');
      await settle(tester);
      expect(enabled(), isTrue);
      await done(tester);
    });

    testWidgets('a banned number cannot be sent again', (tester) async {
      app.telegram.failures['sendCode'] = [
        const TelegramFailure(TelegramFailureKind.phoneBanned),
      ];
      await showSignIn(tester, flowOf());
      await toCode(tester);

      expect(find.textContaining('đã cấm số này'), findsOneWidget);
      await tap(tester, 'Gửi mã');
      expect(app.telegram.count('sendCode'), 1);
      await done(tester);
    });

    testWidgets('a rate limit counts down the seconds, then lets through', (
      tester,
    ) async {
      app.telegram.failures['sendCode'] = [
        const TelegramFailure(TelegramFailureKind.rateLimited, seconds: 892),
      ];
      await showSignIn(tester, flowOf());
      await toCode(tester);

      expect(find.textContaining('Thử lại sau 14:5'), findsOneWidget);
      await tap(tester, 'Gửi mã');
      expect(app.telegram.count('sendCode'), 1);

      await tester.pump(const Duration(seconds: 900));
      await settle(tester);
      expect(find.textContaining('tạm giới hạn'), findsNothing);
      await tap(tester, 'Gửi mã');
      expect(app.telegram.count('sendCode'), 2);
      await done(tester);
    });

    testWidgets('a rate limit outlives the QR step and the page', (
      tester,
    ) async {
      app.telegram.failures['sendCode'] = [
        const TelegramFailure(TelegramFailureKind.rateLimited, seconds: 892),
      ];
      final flow = flowOf();
      await showSignIn(tester, flow);
      await toCode(tester);

      await tap(tester, 'Dùng mã QR');
      expect(flow.link, isNotNull, reason: 'the other way is not limited');
      await tap(tester, 'Dùng số điện thoại');
      expect(find.textContaining('Thử lại sau 14:'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await showSignIn(tester, flow);
      expect(find.textContaining('Thử lại sau 14:'), findsOneWidget);
      await toCode(tester);
      expect(app.telegram.count('sendCode'), 1);

      await tester.pump(const Duration(seconds: 900));
      await settle(tester);
      expect(find.textContaining('tạm giới hạn'), findsNothing);
      await tap(tester, 'Gửi mã');
      expect(app.telegram.count('sendCode'), 2);
      await done(tester);
    });

    testWidgets('the number has the keyboard of a phone', (tester) async {
      await showSignIn(tester, flowOf());
      expect(field(tester).keyboardType, TextInputType.phone);
      await done(tester);
    });

    testWidgets('a page that slides out leaves the next one alone', (
      tester,
    ) async {
      final flow = flowOf();
      Widget pages({required bool old}) => Stack(
        children: [
          if (old)
            TelegramSignInPage(
              key: const ValueKey('old'),
              flow: flow,
              onDone: (_) {},
            ),
          TelegramSignInPage(
            key: const ValueKey('new'),
            flow: flow,
            onDone: (_) {},
          ),
        ],
      );
      await show(tester, pages(old: true));
      await show(tester, pages(old: false));

      await toCode(tester);
      expect(flow.step, AccountStep.code);
      await done(tester);
    });

    for (final (kind, title) in [
      (TelegramFailureKind.network, 'Không kết nối được Telegram'),
      (TelegramFailureKind.appOutdated, 'Cần bản Hilody mới hơn'),
      (TelegramFailureKind.frozen, 'đóng băng tài khoản'),
      (TelegramFailureKind.protocol, 'Telegram không nhận yêu cầu này'),
    ]) {
      testWidgets('sending the number: ${kind.name}', (tester) async {
        app.telegram.failures['sendCode'] = [TelegramFailure(kind)];
        final flow = flowOf();
        await showSignIn(tester, flow);
        await toCode(tester);

        expect(find.textContaining(title), findsOneWidget);
        expect(flow.step, AccountStep.phone);
        await done(tester);
      });
    }

    for (final (kind, title) in [
      (TelegramFailureKind.paymentRequired, 'đòi trả phí'),
      (TelegramFailureKind.emailRequired, 'cần một email'),
    ]) {
      testWidgets('done in the Telegram app: ${kind.name}', (tester) async {
        app.telegram.failures['sendCode'] = [TelegramFailure(kind)];
        final flow = flowOf();
        await showSignIn(tester, flow);
        await toCode(tester);

        expect(find.textContaining(title), findsOneWidget);
        await tap(tester, 'Mở Telegram');
        expect(app.opened.single.host, 't.me');
        await back(tester);
        expect(flow.step, AccountStep.phone);
        await done(tester);
      });
    }
  });

  group('the code', () {
    Future<AccountFlow> atCode(WidgetTester tester, {SignInCode? sent}) async {
      if (sent != null) app.telegram.codeStep = sent;
      final flow = flowOf();
      await showSignIn(tester, flow);
      await toCode(tester);
      return flow;
    }

    for (final (sent, line) in const [
      (
        SignInCode(via: CodeVia.sms, kind: CodeKind.digits, length: 6),
        'gửi SMS tới $number',
      ),
      (
        SignInCode(via: CodeVia.call, kind: CodeKind.digits, length: 5),
        'sẽ gọi tới $number',
      ),
      (
        SignInCode(
          via: CodeVia.email,
          kind: CodeKind.digits,
          length: 6,
          target: 'a***n@example.com',
        ),
        'tới a***n@example.com',
      ),
      (SignInCode(via: CodeVia.sms, kind: CodeKind.word), 'SMS có một từ'),
      (SignInCode(via: CodeVia.sms, kind: CodeKind.phrase), 'SMS có một câu'),
      (
        SignInCode(via: CodeVia.app, kind: CodeKind.unknown),
        'trên máy đang đăng nhập',
      ),
    ]) {
      testWidgets('${sent.via.name} ${sent.kind.name}', (tester) async {
        await atCode(tester, sent: sent);

        expect(find.textContaining(line), findsOneWidget);
        expect(
          find.textContaining('Không nhận được mã?'),
          sent.via == CodeVia.app ? findsNothing : findsOneWidget,
        );
        expect(
          find.byType(CodeBoxes),
          sent.kind == CodeKind.digits ? findsOneWidget : findsNothing,
        );
        learnsNothing(tester);
        await done(tester);
      });
    }

    testWidgets('Fragment opens its link', (tester) async {
      await atCode(
        tester,
        sent: const SignInCode(
          via: CodeVia.fragment,
          kind: CodeKind.digits,
          length: 5,
          target: 'https://fragment.example/number',
        ),
      );
      await tap(tester, 'Mở Fragment');
      expect(app.opened.map((u) => '$u'), ['https://fragment.example/number']);
      await done(tester);
    });

    testWidgets('the field over the boxes draws no outline', (tester) async {
      await atCode(tester);
      final drawn = tester
          .widget<InputDecorator>(find.byType(InputDecorator))
          .decoration;
      for (final border in [
        drawn.enabledBorder,
        drawn.focusedBorder,
        drawn.disabledBorder,
      ]) {
        expect(border, InputBorder.none);
      }
      expect(drawn.filled, isFalse);
      await done(tester);
    });

    testWidgets('the button waits for every digit', (tester) async {
      await atCode(tester);
      await tester.enterText(find.byType(TextField), '2222');
      await tester.pump();
      await tap(tester, 'Xác nhận');
      expect(app.telegram.count('submitCode'), 0);
      await done(tester);
    });

    testWidgets('a wrong code is typed anew, never sent twice', (tester) async {
      final flow = await atCode(tester);
      await typeCode(tester, '11111');

      expect(find.textContaining('Mã không đúng'), findsOneWidget);
      expect(flow.code.text, isEmpty);
      await tap(tester, 'Xác nhận');
      expect(app.telegram.count('submitCode'), 1);
      await typeCode(tester);
      expect(app.added, hasLength(1));
      await done(tester);
    });

    testWidgets('a wrong word stays to be corrected', (tester) async {
      final flow = await atCode(
        tester,
        sent: const SignInCode(via: CodeVia.sms, kind: CodeKind.word),
      );
      await tester.enterText(find.byType(TextField), 'wrong');
      await tester.pump();
      await tap(tester, 'Xác nhận');

      expect(find.textContaining('Mã không đúng'), findsOneWidget);
      expect(flow.code.text, 'wrong');
      await done(tester);
    });

    testWidgets('a tap on the boxes goes on after the last digit', (
      tester,
    ) async {
      final flow = await atCode(tester);
      await tester.enterText(find.byType(TextField), '2222');
      await tester.pump();
      await tester.tapAt(
        tester.getTopLeft(find.byType(TextField)) + const Offset(2, 8),
      );
      await tester.pump(const Duration(milliseconds: 400));

      expect(flow.code.selection, const TextSelection.collapsed(offset: 4));
      await done(tester);
    });

    testWidgets('a screen reader hears what the boxes are', (tester) async {
      final semantics = tester.ensureSemantics();
      await atCode(tester);
      expect(find.bySemanticsLabel(RegExp('Mã 5 số')), findsOneWidget);
      semantics.dispose();
      await done(tester);
    });

    testWidgets('limited while asking for another code: no dead button', (
      tester,
    ) async {
      await atCode(
        tester,
        sent: const SignInCode(
          via: CodeVia.sms,
          kind: CodeKind.digits,
          length: 5,
          canResend: true,
        ),
      );
      app.telegram.failures['resendCode'] = [
        const TelegramFailure(TelegramFailureKind.rateLimited, seconds: 60),
      ];
      await tap(tester, 'Gửi lại mã');

      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Gửi lại mã'))
            .onPressed,
        isNull,
      );
      await tester.pump(const Duration(seconds: 61));
      await settle(tester);
      await tap(tester, 'Gửi lại mã');
      expect(app.telegram.count('resendCode'), 2);
      await done(tester);
    });

    testWidgets('sending again counts down', (tester) async {
      await atCode(
        tester,
        sent: const SignInCode(
          via: CodeVia.sms,
          kind: CodeKind.digits,
          length: 5,
          wait: 42,
          canResend: true,
        ),
      );
      expect(find.textContaining('Gửi lại mã sau 0:4'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
      expect(find.textContaining('Gửi lại mã sau 0:3'), findsOneWidget);
      await tester.pump(const Duration(seconds: 40));

      await tap(tester, 'Gửi lại mã');
      expect(app.telegram.count('resendCode'), 1);
      await done(tester);
    });

    testWidgets('an expired code can be sent again at once', (tester) async {
      await atCode(
        tester,
        sent: const SignInCode(
          via: CodeVia.sms,
          kind: CodeKind.digits,
          length: 5,
          wait: 600,
          canResend: true,
        ),
      );
      app.telegram.codeExpired = true;
      await typeCode(tester);

      expect(find.textContaining('Gửi lại để lấy mã mới'), findsOneWidget);
      await tap(tester, 'Gửi lại mã');
      expect(app.telegram.count('resendCode'), 1);
      await done(tester);
    });

    testWidgets('no other way to send: no button, start over', (tester) async {
      await atCode(tester);
      app.telegram.codeExpired = true;
      await typeCode(tester);

      expect(find.textContaining('Chọn Đổi số'), findsOneWidget);
      expect(find.textContaining('Gửi lại mã'), findsNothing);
      await done(tester);
    });

    for (final (kind, title) in [
      (TelegramFailureKind.noAccount, 'chưa có tài khoản'),
      (TelegramFailureKind.frozen, 'đóng băng tài khoản'),
      (TelegramFailureKind.appOutdated, 'Cần bản Hilody mới hơn'),
    ]) {
      testWidgets('the end of this attempt: ${kind.name}', (tester) async {
        final flow = await atCode(tester);
        app.telegram.failures['submitCode'] = [TelegramFailure(kind)];
        await typeCode(tester);

        expect(find.textContaining(title), findsOneWidget);
        expect(flow.stuck, isTrue);
        expect(
          tester
              .widget<ExcludeFocus>(
                find
                    .ancestor(
                      of: find.byType(CodeBoxes),
                      matching: find.byType(ExcludeFocus),
                    )
                    .first,
              )
              .excluding,
          isTrue,
        );
        await tap(tester, 'Xác nhận');
        expect(app.telegram.count('submitCode'), 1);
        await done(tester);
      });
    }

    testWidgets('offline keeps the code and the button sends it again', (
      tester,
    ) async {
      final flow = await atCode(tester);
      app.telegram.failures['submitCode'] = [
        const TelegramFailure(TelegramFailureKind.network),
      ];
      await typeCode(tester);

      expect(find.textContaining('Không kết nối được'), findsOneWidget);
      expect(flow.code.text, loginCode);
      await tap(tester, 'Xác nhận');
      expect(app.added, hasLength(1));
      await done(tester);
    });
  });

  group('the password', () {
    Future<AccountFlow> atPassword(WidgetTester tester) async {
      app.telegram.password = secret;
      final flow = flowOf();
      await showSignIn(tester, flow);
      await toCode(tester);
      await typeCode(tester);
      return flow;
    }

    Future<void> submit(WidgetTester tester, String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.pump();
      await tap(tester, 'Đăng nhập');
    }

    testWidgets('wrong, then too many', (tester) async {
      final flow = await atPassword(tester);
      await submit(tester, 'wrong');
      expect(find.text('Mật khẩu không đúng.'), findsOneWidget);

      app.telegram.failures['submitPassword'] = [
        const TelegramFailure(TelegramFailureKind.tooManyAttempts),
      ];
      await submit(tester, 'wrong again');

      expect(find.textContaining('quá nhiều lần'), findsOneWidget);
      expect(field(tester).enabled, isFalse);
      expect(flow.step, AccountStep.password);
      await done(tester);
    });

    testWidgets('not checked: typed again', (tester) async {
      final flow = await atPassword(tester);
      app.telegram.failures['submitPassword'] = [
        const TelegramFailure(TelegramFailureKind.tryAgain),
      ];
      await submit(tester, secret);

      expect(find.text('Nhập lại mật khẩu.'), findsOneWidget);
      expect(flow.password.text, isEmpty);
      await done(tester);
    });

    testWidgets('forgot it: the way is in the Telegram app', (tester) async {
      await atPassword(tester);
      await tap(tester, 'Quên mật khẩu?');
      expect(find.textContaining('Xác minh hai bước'), findsOneWidget);
      await tap(tester, 'Mở Telegram');
      expect(app.opened.single.host, 't.me');
      await done(tester);
    });
  });

  group('the QR code', () {
    testWidgets('a desktop opens on it, a scan signs in', (tester) async {
      final flow = flowOf();
      var closed = 0;
      await showSignIn(tester, flow, size: desktop, onDone: (_) => closed++);
      final link = flow.link!;

      expect(app.secured, [true]);
      expect(find.byType(SignInQrBox), findsOneWidget);
      expect(
        tester.widget<SignInQrBox>(find.byType(SignInQrBox)).label,
        isNot(contains(link)),
      );
      await scan(tester, app);

      expect(closed, 1);
      expect(flow.link, isNull);
      expect('$logged${app.said}$flow', isNot(contains(link)));
      await done(tester);
    });

    testWidgets('changes by itself when it expires', (tester) async {
      final flow = flowOf();
      await showSignIn(tester, flow, size: desktop);
      final first = flow.link!;

      await tester.pump(const Duration(seconds: 31));
      await tester.pump();

      expect(flow.link, isNot(first));
      expect(
        tester.widget<SignInQrBox>(find.byType(SignInQrBox)).link,
        flow.link,
      );
      await done(tester);
    });

    testWidgets('is dark on white in the dark theme', (tester) async {
      await show(
        tester,
        TelegramSignInPage(flow: flowOf(), onDone: (_) {}),
        size: desktop,
        brightness: Brightness.dark,
      );
      final box = tester.widget<Container>(
        find
            .descendant(
              of: find.byType(SignInQrBox),
              matching: find.byType(Container),
            )
            .first,
      );
      expect((box.decoration! as BoxDecoration).color, Colors.white);
      expect(
        find.descendant(
          of: find.byType(SignInQrBox),
          matching: find.byWidgetPredicate(
            (w) => w is CustomPaint && w.painter is QrPainter,
          ),
        ),
        findsOneWidget,
      );
      await done(tester);
    });

    testWidgets('a two-step account goes on to the password', (tester) async {
      app.telegram.password = secret;
      final flow = flowOf();
      await showSignIn(tester, flow, size: desktop);
      await scan(tester, app);

      expect(flow.step, AccountStep.password);
      expect(flow.linkSeconds, isNull);
      await tester.enterText(find.byType(TextField), secret);
      await tester.pump();
      await tap(tester, 'Đăng nhập');
      expect(app.added, hasLength(1));
      await done(tester);
    });

    testWidgets('offline says so and can be asked again', (tester) async {
      app.telegram.failures['qr'] = [
        const TelegramFailure(TelegramFailureKind.network),
      ];
      final flow = flowOf();
      await showSignIn(tester, flow, size: desktop);

      expect(find.text('Không lấy được mã.'), findsOneWidget);
      expect(find.textContaining('Không kết nối được'), findsOneWidget);
      await tap(tester, 'Thử lại');
      expect(flow.link, isNotNull);
      await done(tester);
    });

    testWidgets('limited: no code and no button under it', (tester) async {
      app.telegram.failures['qr'] = [
        const TelegramFailure(TelegramFailureKind.rateLimited, seconds: 60),
      ];
      final flow = flowOf();
      await showSignIn(tester, flow, size: desktop);

      expect(find.text('Chưa có mã.'), findsOneWidget);
      expect(find.textContaining('Thử lại sau'), findsOneWidget);
      await tester.pump(const Duration(seconds: 61));
      await settle(tester);
      await tap(tester, 'Thử lại');
      expect(flow.link, isNotNull);
      await done(tester);
    });

    group('counts the seconds', () {
      late AccountFlow flow;

      /// How far the clock ran while no timer did.
      var slept = Duration.zero;

      Future<void> send(WidgetTester tester, Duration? left) async {
        (app.scripted! as ScriptedQr).events.add(
          SignInQr('tg://login?token=same', left: left),
        );
        await tester.pump();
        await tester.pump();
      }

      Future<void> open(WidgetTester tester, Duration? left) async {
        app.scripts = true;
        slept = Duration.zero;
        flow = AccountFlow(app, now: () => app.now().add(slept));
        await showSignIn(tester, flow, size: desktop);
        await send(tester, left);
      }

      Future<void> wait(WidgetTester tester, int seconds) async {
        await tester.pump(Duration(seconds: seconds));
        await tester.pump();
      }

      final covered = find.descendant(
        of: find.byType(SignInQrBox),
        matching: find.byType(Opacity),
      );

      testWidgets('down, covers the dead code, starts again', (tester) async {
        await open(tester, const Duration(seconds: 5));
        expect(find.text('Mã tự đổi sau 5 giây'), findsOneWidget);
        await wait(tester, 1);
        expect(find.text('Mã tự đổi sau 4 giây'), findsOneWidget);
        expect(covered, findsNothing);

        await wait(tester, 4);

        expect(find.text('Đang đổi mã…'), findsOneWidget);
        expect(tester.widget<Opacity>(covered).opacity, 0.12);
        expect(find.byType(KSpinner), findsOneWidget);

        // The same link again is a new code all the same.
        await send(tester, const Duration(seconds: 5));
        expect(find.text('Mã tự đổi sau 5 giây'), findsOneWidget);
        expect(covered, findsNothing);
        await done(tester);
      });

      testWidgets('with a ring that shows on white in the dark theme', (
        tester,
      ) async {
        app.scripts = true;
        slept = Duration.zero;
        flow = AccountFlow(app, now: app.now);
        await show(
          tester,
          TelegramSignInPage(flow: flow, onDone: (_) {}),
          size: desktop,
          brightness: Brightness.dark,
        );
        void visible(String when) {
          final ring = find.descendant(
            of: find.byType(SignInQrBox),
            matching: find.byType(CircularProgressIndicator),
          );
          final color = Color.alphaBlend(
            tester.widget<CircularProgressIndicator>(ring).color ??
                Theme.of(tester.element(ring)).colorScheme.primary,
            Colors.white,
          );
          final contrast = 1.05 / (color.computeLuminance() + 0.05);
          expect(contrast, greaterThan(3), reason: when);
          expect(tester.getSize(ring).width, KIconSize.lg, reason: when);
        }

        visible('getting a code');
        await send(tester, const Duration(seconds: 1));
        await wait(tester, 1);
        visible('changing the code');
        await done(tester);
      });

      testWidgets('not at all when Telegram told no time', (tester) async {
        await open(tester, null);
        await wait(tester, 60);
        expect(find.text('Mã tự đổi khi hết hạn'), findsOneWidget);
        expect(covered, findsNothing);
        await done(tester);
      });

      testWidgets('by the clock after the app was hidden', (tester) async {
        await open(tester, const Duration(seconds: 30));
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        slept = const Duration(seconds: 20);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await wait(tester, 1);
        expect(find.text('Mã tự đổi sau 9 giây'), findsOneWidget);
        await done(tester);
      });

      testWidgets('but not to a screen reader', (tester) async {
        final semantics = tester.ensureSemantics();
        await open(tester, const Duration(seconds: 30));
        String spoken() =>
            tester.getSemantics(find.textContaining('Mã tự đổi sau')).label;
        expect(spoken(), 'Mã tự đổi khi hết hạn');
        await wait(tester, 1);
        expect(spoken(), 'Mã tự đổi khi hết hạn');
        semantics.dispose();
        await done(tester);
      });

      testWidgets('no longer once the page is left', (tester) async {
        await open(tester, const Duration(seconds: 30));
        await tester.pumpWidget(const SizedBox());
        var told = 0;
        flow.addListener(() => told++);
        await wait(tester, 5);
        expect(told, 0);
        expect(flow.linkSeconds, isNull);
        await done(tester);
      });
    });

    testWidgets('left: the sign-in is given up', (tester) async {
      final flow = flowOf();
      await showSignIn(tester, flow, size: desktop);

      await tester.pumpWidget(const SizedBox());
      await settle(tester);

      expect(flow.link, isNull);
      expect(app.telegram.count('cancelSignIn'), 1);
      expect(app.secured.last, isFalse);
      expect(tester.takeException(), isNull);
      await done(tester);
    });

    testWidgets('back from the number is the QR code on a desktop', (
      tester,
    ) async {
      final flow = flowOf();
      await showSignIn(tester, flow, size: desktop);
      await tap(tester, 'Dùng số điện thoại');
      expect(flow.step, AccountStep.phone);

      await back(tester);

      expect(flow.step, AccountStep.qr);
      expect(flow.link, isNotNull);
      await done(tester);
    });
  });

  group('two ways at once', () {
    testWidgets('back to the QR code gives the number on its way up', (
      tester,
    ) async {
      final flow = flowOf();
      await showSignIn(tester, flow, size: desktop);
      await tap(tester, 'Dùng số điện thoại');
      final hold = Completer<void>();
      app.telegram.holds['sendCode'] = hold.future;
      await toCode(tester);
      expect(flow.busy, isTrue);
      final given = app.telegram.count('cancelSignIn');

      await back(tester);
      hold.complete();
      await settle(tester);

      expect(flow.step, AccountStep.qr);
      expect(flow.busy, isFalse);
      expect(flow.link, isNotNull);
      expect(app.telegram.count('cancelSignIn'), given + 1);
      await done(tester);
    });

    testWidgets('opened again while a session is kept: no second QR code', (
      tester,
    ) async {
      final hold = Completer<void>();
      app.adding = hold.future;
      final flow = flowOf();
      await showSignIn(tester, flow, size: desktop);
      await scan(tester, app);
      expect(flow.saving, isTrue);

      await tester.pumpWidget(const SizedBox());
      var closed = 0;
      await showSignIn(tester, flow, size: desktop, onDone: (_) => closed++);
      expect(app.telegram.count('qr'), 1);
      hold.complete();
      await settle(tester);

      expect(app.added, hasLength(1));
      expect(closed, 1);
      await done(tester);
    });
  });

  group('kept or not', () {
    testWidgets('not kept after the app dropped the flow: still told', (
      tester,
    ) async {
      final hold = Completer<void>();
      app
        ..adding = hold.future
        ..addError = const SourceError(SourceErrorKind.unreachable);
      final flow = flowOf();
      await showSignIn(tester, flow);
      await toCode(tester);
      await typeCode(tester);

      await tester.pumpWidget(const SizedBox());
      flow.dispose();
      hold.complete();
      await settle(tester);

      expect(app.said, ['Chưa lưu được đăng nhập']);
      expect(tester.takeException(), isNull);
      await done(tester);
    });

    testWidgets('a shut keyring: nothing can be typed', (tester) async {
      app.keyring = false;
      final flow = flowOf();
      await showSignIn(tester, flow);

      expect(find.textContaining('Không mở được kho khoá'), findsOneWidget);
      await tester.tap(find.byType(TextField), warnIfMissed: false);
      expect(tester.testTextInput.isVisible, isFalse);
      app.keyring = true;
      await tap(tester, 'Thử lại');
      await toCode(tester);
      expect(flow.step, AccountStep.code);
      await done(tester);
    });

    testWidgets(
      'what to do about the keyring follows the system, not the width',
      (tester) async {
        final linux = defaultTargetPlatform == TargetPlatform.linux;
        for (final wide in [false, true]) {
          for (final words in [
            BotStrings(vietnamese: true, desktop: wide).keyringBody,
            TelegramStrings(vietnamese: true, desktop: wide).keyringBody,
          ]) {
            expect(
              words,
              contains(linux ? 'GNOME Keyring' : 'Khởi động lại máy'),
            );
          }
        }
        await done(tester);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.linux,
        TargetPlatform.android,
      }),
    );

    testWidgets('a shut keyring: no QR code is asked for', (tester) async {
      app.keyring = false;
      await showSignIn(tester, flowOf(), size: desktop);
      expect(app.telegram.count('qr'), 0);
      await done(tester);
    });

    for (final (error, title) in [
      (
        const SourceError(SourceErrorKind.unreachable),
        'Chưa lưu được đăng nhập',
      ),
      (
        const SourceError(
          SourceErrorKind.unreachable,
          loginStoreUnavailable: true,
        ),
        'Không mở được kho khoá',
      ),
    ]) {
      testWidgets('signed in but not kept: $title', (tester) async {
        app.addError = error;
        final flow = flowOf();
        await showSignIn(tester, flow);
        await toCode(tester);
        await typeCode(tester);

        expect(find.textContaining(title), findsOneWidget);
        expect(find.textContaining('mã mới'), findsOneWidget);
        expect(flow.step, AccountStep.phone);
        expect(flow.saved, isNull);
        expect(flow.busy, isFalse);
        app.addError = null;
        await tap(tester, 'Gửi mã');
        await typeCode(tester);
        expect(app.added, hasLength(1));
        await done(tester);
      });
    }

    for (final (error, title) in [
      (const SourceError(SourceErrorKind.unreachable), 'Chưa lưu được'),
      (
        const SourceError(
          SourceErrorKind.unreachable,
          loginStoreUnavailable: true,
        ),
        'Không mở được kho khoá',
      ),
    ]) {
      testWidgets('not kept, sign out not sure: $title', (tester) async {
        app
          ..addError = error
          ..leaves = true;
        final flow = flowOf();
        await showSignIn(tester, flow);
        await toCode(tester);
        await typeCode(tester);

        expect(find.textContaining(title), findsOneWidget);
        expect(find.textContaining('còn một phiên'), findsOneWidget);
        expect(find.textContaining('đăng xuất'), findsNothing);
        await done(tester);
      });
    }

    testWidgets('the account is there, sign out not sure', (tester) async {
      app
        ..existing = true
        ..leaves = true;
      final flow = flowOf();
      await showSignIn(tester, flow);
      await toCode(tester);
      await typeCode(tester);

      expect(app.said.single, contains('còn một phiên'));
      await done(tester);
    });

    testWidgets('neither kept nor ended: says where to end it', (tester) async {
      final flow = flowOf();
      await showSignIn(tester, flow);
      await toCode(tester);
      app.telegram.failures['close'] = List.filled(20, Exception('stuck'));
      await typeCode(tester);

      expect(find.textContaining('còn một phiên'), findsOneWidget);
      expect(flow.step, AccountStep.phone);
      await done(tester);
    });
  });

  group('sign in again', () {
    testWidgets('the same account: kept and closed', (tester) async {
      final flow = flowOf(again: true);
      var closed = 0;
      await showSignIn(tester, flow, onDone: (_) => closed++);
      expect(find.text('Telegram · An'), findsOneWidget);
      expect(find.textContaining('Phiên cũ'), findsOneWidget);

      await toCode(tester);
      await typeCode(tester);

      expect(app.again, ['uid1']);
      expect(app.added, isEmpty);
      expect(app.said, ['Đã đăng nhập lại “An”']);
      expect(closed, 1);
      await done(tester);
    });

    for (final leaves in [false, true]) {
      testWidgets('the app refuses the session, left: $leaves', (tester) async {
        app
          ..same = false
          ..leaves = leaves;
        final flow = flowOf(again: true);
        await showSignIn(tester, flow);
        await toCode(tester);
        await typeCode(tester);

        expect(find.textContaining('tài khoản Telegram khác'), findsOneWidget);
        expect(
          find.textContaining('đã đăng xuất'),
          leaves ? findsNothing : findsOneWidget,
        );
        expect(
          find.textContaining('còn một phiên'),
          leaves ? findsOneWidget : findsNothing,
        );
        await done(tester);
      });
    }

    testWidgets('another account is refused', (tester) async {
      app.telegram.user = const TgUser(id: 2, name: 'Somebody');
      final flow = flowOf(again: true);
      await showSignIn(tester, flow);
      await toCode(tester);
      await typeCode(tester);

      expect(find.textContaining('tài khoản Telegram khác'), findsOneWidget);
      expect(app.again, isEmpty);
      expect(flow.stuck, isTrue);
      // The one in the strip: the form under it is out of reach.
      await tester.tap(find.text('Đổi số').first);
      await settle(tester);
      expect(flow.step, AccountStep.phone);
      await done(tester);
    });

    for (final size in [phone, desktop]) {
      testWidgets('another account, its sign out fails: $size', (tester) async {
        app.telegram
          ..user = const TgUser(id: 2, name: 'Somebody')
          ..failures['logOut'] = [
            const TelegramFailure(TelegramFailureKind.network),
          ];
        final flow = flowOf(again: true);
        await showSignIn(tester, flow, size: size);
        if (size == desktop) {
          await scan(tester, app);
        } else {
          await toCode(tester);
          await typeCode(tester);
        }

        expect(find.textContaining('tài khoản Telegram khác'), findsOneWidget);
        expect(find.textContaining('còn một phiên'), findsOneWidget);
        expect(find.textContaining('đã đăng xuất'), findsNothing);
        await done(tester);
      });
    }

    testWidgets('another account scans: a new code for the right one', (
      tester,
    ) async {
      app.telegram.user = const TgUser(id: 2, name: 'Somebody');
      final flow = flowOf(again: true);
      await showSignIn(tester, flow, size: desktop);
      final first = flow.link;
      await scan(tester, app);

      expect(find.textContaining('tài khoản Telegram khác'), findsOneWidget);
      expect(flow.link, allOf(isNotNull, isNot(first)));
      await done(tester);
    });
  });

  group('for the account page', () {
    // These show no sign-in page: nothing to watch in the log.
    setUp(() => debugPrint = printed);

    testWidgets('the notices lead where they say', (tester) async {
      final done = <String>[];
      await show(
        tester,
        Material(
          child: Column(
            children: [
              TelegramSignInNotice(onSignIn: () => done.add('auth')),
              TelegramKeyringNotice(
                onRetry: () => done.add('retry'),
                onSignIn: () => done.add('broken'),
              ),
            ],
          ),
        ),
      );
      await tester.tap(find.text('Đăng nhập lại').first);
      await tester.tap(find.text('Thử lại'));
      await tester.tap(find.text('Đăng nhập lại').last);
      expect(done, ['auth', 'retry', 'broken']);
    });

    for (final browsable in [true, false]) {
      testWidgets('removing a channel, browsable: $browsable', (tester) async {
        bool? answer;
        await show(
          tester,
          Builder(
            builder: (context) => Material(
              child: TextButton(
                onPressed: () async =>
                    answer = await confirmRemoveTelegramFolder(
                      context,
                      'Pop',
                      browsable: browsable,
                    ),
                child: const Text('open'),
              ),
            ),
          ),
        );
        await tap(tester, 'open');
        expect(
          find.textContaining('nghe được ở Trực tuyến'),
          browsable ? findsOneWidget : findsNothing,
        );
        await tap(tester, 'Bỏ khỏi thư viện');
        expect(answer, isTrue);
      });
    }
  });
}
