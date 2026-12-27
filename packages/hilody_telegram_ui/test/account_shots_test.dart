/// Every main state of the sign-in of an account at both sizes, at 200 % text
/// and with the keyboard up: no overflow. With `BOT_SHOTS` set to a folder, a
/// picture of each is written.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_telegram/hilody_telegram.dart';
import 'package:hilody_telegram_ui/hilody_telegram_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'account_support.dart';
import 'shot_support.dart';
import 'support.dart';

typedef _Drive = Future<void> Function(WidgetTester tester, FakeAccountApp app);

/// The number step; a desktop opens on the QR code.
Future<void> _number(WidgetTester tester) async {
  if (find.text('Dùng số điện thoại').evaluate().isNotEmpty) {
    await tap(tester, 'Dùng số điện thoại');
  }
}

Future<void> _qr(WidgetTester tester) async {
  if (find.text('Dùng mã QR').evaluate().isNotEmpty) {
    await tap(tester, 'Dùng mã QR');
  }
}

Future<void> _sent(WidgetTester tester) async {
  await _number(tester);
  await toCode(tester);
}

Future<void> _atPassword(WidgetTester tester, FakeAccountApp app) async {
  app.telegram.password = secret;
  await _sent(tester);
  await typeCode(tester);
}

_Drive _code(SignInCode sent) => (tester, app) async {
  app.telegram.codeStep = sent;
  await _sent(tester);
};

_Drive _fails(String method, TelegramFailureKind kind, {int seconds = 0}) =>
    (tester, app) async {
      app.telegram.failures[method] = [TelegramFailure(kind, seconds: seconds)];
      await _sent(tester);
    };

final _states = <String, (_Drive, {bool again, bool keyboard})>{
  'phone': ((t, a) => _number(t), again: false, keyboard: true),
  'phone-banned': (
    _fails('sendCode', TelegramFailureKind.phoneBanned),
    again: false,
    keyboard: false,
  ),
  'phone-flood': (
    _fails('sendCode', TelegramFailureKind.rateLimited, seconds: 892),
    again: false,
    keyboard: true,
  ),
  'phone-offline': (
    _fails('sendCode', TelegramFailureKind.network),
    again: false,
    keyboard: true,
  ),
  'phone-keyring': (
    (tester, app) async {
      await _number(tester);
      app.keyring = false;
      // The keyring shut after the page opened.
      final page = tester.widget<TelegramSignInPage>(
        find.byType(TelegramSignInPage),
      );
      await page.flow.checkKeyring();
      await settle(tester);
    },
    again: false,
    keyboard: false,
  ),
  'qr': ((t, a) => _qr(t), again: false, keyboard: false),
  'qr-offline': (
    (tester, app) async {
      app.telegram.failures['qr'] = [
        const TelegramFailure(TelegramFailureKind.network),
      ];
      await _number(tester);
      await _qr(tester);
    },
    again: false,
    keyboard: false,
  ),
  'code-app': ((t, a) => _sent(t), again: false, keyboard: true),
  'code-sms': (
    _code(
      const SignInCode(
        via: CodeVia.sms,
        kind: CodeKind.digits,
        length: 6,
        wait: 42,
        canResend: true,
      ),
    ),
    again: false,
    keyboard: true,
  ),
  'code-fragment': (
    _code(
      const SignInCode(
        via: CodeVia.fragment,
        kind: CodeKind.digits,
        length: 5,
        target: 'https://fragment.example/number',
      ),
    ),
    again: false,
    keyboard: false,
  ),
  'code-phrase': (
    _code(
      const SignInCode(
        via: CodeVia.sms,
        kind: CodeKind.phrase,
        canResend: true,
      ),
    ),
    again: false,
    keyboard: true,
  ),
  'code-wrong': (
    (tester, app) async {
      await _sent(tester);
      await typeCode(tester, '11111');
    },
    again: false,
    keyboard: true,
  ),
  'code-frozen': (
    (tester, app) async {
      app.telegram.failures['submitCode'] = [
        const TelegramFailure(TelegramFailureKind.frozen),
      ];
      await _sent(tester);
      await typeCode(tester);
    },
    again: false,
    keyboard: false,
  ),
  'password': (_atPassword, again: false, keyboard: true),
  'password-wrong': (
    (tester, app) async {
      await _atPassword(tester, app);
      await tester.enterText(find.byType(TextField), 'wrong');
      await tester.pump();
      await tap(tester, 'Đăng nhập');
    },
    again: false,
    keyboard: true,
  ),
  'pay': (
    _fails('sendCode', TelegramFailureKind.paymentRequired),
    again: false,
    keyboard: false,
  ),
  'email': (
    _fails('sendCode', TelegramFailureKind.emailRequired),
    again: false,
    keyboard: false,
  ),
  'not-saved': (
    (tester, app) async {
      app.addError = const SourceError(SourceErrorKind.unreachable);
      await _sent(tester);
      await typeCode(tester);
    },
    again: false,
    keyboard: false,
  ),
  're': ((t, a) => _number(t), again: true, keyboard: false),
  're-other': (
    (tester, app) async {
      app.telegram.user = const TgUser(id: 2, name: 'Somebody');
      await _sent(tester);
      await typeCode(tester);
    },
    again: true,
    keyboard: false,
  ),
};

void main() {
  setUpAll(loadFonts);

  for (final MapEntry(key: name, value: state) in _states.entries) {
    for (final (suffix, size, text, keyboard, brightness) in [
      ('m', phone, 1.0, 0.0, Brightness.light),
      ('m-dark', phone, 1.0, 0.0, Brightness.dark),
      ('m-200', smallPhone, 2.0, 0.0, Brightness.light),
      ('d', desktop, 1.0, 0.0, Brightness.light),
      ('d-200', desktop, 2.0, 0.0, Brightness.light),
      if (state.keyboard) ('m360-kb', smallPhone, 1.0, 320.0, Brightness.light),
    ]) {
      testWidgets('account-$name $suffix', (tester) async {
        final app = FakeAccountApp();
        final flow = AccountFlow(
          app,
          again: state.again ? againBot : null,
          now: app.now,
        );
        await show(
          tester,
          RepaintBoundary(
            key: shotKey,
            // As in a shell of the app, which gives way to the keyboard.
            child: Scaffold(
              body: TelegramSignInPage(flow: flow, onDone: (_) {}),
            ),
          ),
          size: size,
          text: text,
          brightness: brightness,
        );
        await state.$1(tester, app);
        if (keyboard > 0) {
          await tester.showKeyboard(find.byType(TextField));
          tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
          await settle(tester);
          expect(
            tester.getRect(find.byType(FilledButton).last).bottom,
            lessThanOrEqualTo(size.height - keyboard),
          );
        }
        expect(tester.takeException(), isNull);
        await shot(tester, 'account-$name-$suffix');
        await close(tester);
      });
    }
  }

  for (final (suffix, size, text) in [
    ('m', phone, 1.0),
    ('m-200', smallPhone, 2.0),
    ('d', desktop, 1.0),
  ]) {
    testWidgets('account-rows $suffix', (tester) async {
      await show(
        tester,
        RepaintBoundary(
          key: shotKey,
          child: Material(
            child: ListView(
              children: [
                TelegramSignInNotice(onSignIn: () {}),
                const SizedBox(height: 12),
                TelegramKeyringNotice(onRetry: () {}, onSignIn: () {}),
              ],
            ),
          ),
        ),
        size: size,
        text: text,
      );
      expect(tester.takeException(), isNull);
      await shot(tester, 'account-rows-$suffix');
    });
  }
}
