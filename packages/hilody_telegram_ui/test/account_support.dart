import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_telegram/hilody_telegram.dart';
import 'package:hilody_telegram/testing.dart';
import 'package:hilody_telegram_ui/hilody_telegram_ui.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// What [FakeTelegram] takes unless a test says otherwise.
const number = '9996621234';
const loginCode = '22222';
const secret = 'fake-two-step';

/// The app's side of an account over a fake Telegram.
class FakeAccountApp implements TelegramAccountApp {
  final telegram = FakeTelegram();

  /// The test sends the QR events itself, through [scripted].
  bool scripts = false;
  TelegramClient? scripted;

  @override
  late final source = TelegramSource(
    () =>
        scripted = scripts ? ScriptedQr(telegram.client()) : telegram.client(),
    savedFolderName: () => 'Tin nhắn đã lưu',
  );

  final added = <Map<String, Object?>>[];
  final again = <String>[];
  final said = <String>[];
  final opened = <Uri>[];
  final secured = <bool>[];
  bool keyring = true;
  SourceError? addError;

  /// What the app tells when its sign out of a session it did not keep failed.
  bool leaves = false;

  /// What [addAccount] and [signInAgain] answer.
  bool existing = false, same = true;

  /// Holds [addAccount], as a slow check of the session would.
  Future<void>? adding;

  /// The clock that [WidgetTester.pump] moves.
  DateTime now() => TestWidgetsFlutterBinding.instance.clock.now();

  @override
  Future<bool> keyringWorks() async => keyring;

  @override
  Future<SavedTelegramAccount> addAccount(
    Map<String, Object?> auth,
    String name,
  ) async {
    await adding;
    if (leaves) sessionMayRemain[auth] = true;
    if (addError case final error?) throw error;
    added.add(auth);
    return (uid: 'uid1', name: name, existing: existing);
  }

  @override
  Future<bool> signInAgain(String uid, Map<String, Object?> auth) async {
    if (leaves) sessionMayRemain[auth] = true;
    if (addError case final error?) throw error;
    if (same) again.add(uid);
    return same;
  }

  @override
  Future<void> openLink(Uri url) async => opened.add(url);

  @override
  Future<void> secureScreen(bool secure) async => secured.add(secure);

  @override
  void say(String Function(TelegramStrings strings) message) =>
      said.add(message(const TelegramStrings(vietnamese: true)));
}

/// A client whose QR events are the test's, over the fake for the rest.
class ScriptedQr implements TelegramClient {
  ScriptedQr(this._fake);
  final TelegramClient _fake;
  final events = StreamController<SignInStep>();

  @override
  Stream<SignInStep> qr() => events.stream;

  @override
  Future<void> open(TelegramLogin? login) => _fake.open(login);

  @override
  Stream<TelegramLogin> get loginChanges => _fake.loginChanges;

  @override
  Future<bool> cancelSignIn() {
    unawaited(events.close());
    return _fake.cancelSignIn();
  }

  @override
  Future<void> close() => _fake.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const againBot = (uid: 'uid1', name: 'An', account: '1111');

/// Every fake connection closes, so that no timer outlives the test.
Future<void> close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(minutes: 30));
}

/// Shows the sign-in page of [flow] on a screen of [size].
Future<void> showSignIn(
  WidgetTester tester,
  AccountFlow flow, {
  Size size = phone,
  void Function(SavedTelegramAccount account)? onDone,
}) => show(
  tester,
  TelegramSignInPage(flow: flow, onDone: onDone ?? (_) {}),
  size: size,
);

/// The field of the step, brought on screen: at large text it starts below it.
Future<Finder> shownField(WidgetTester tester) async {
  final field = find.byType(TextField, skipOffstage: false);
  await tester.ensureVisible(field);
  await tester.pump();
  return field;
}

/// The number is sent.
Future<void> toCode(WidgetTester tester) async {
  await tester.enterText(await shownField(tester), number);
  await tester.pump();
  await tap(tester, 'Gửi mã');
}

/// The code is typed; the last digit sends it.
Future<void> typeCode(WidgetTester tester, [String code = loginCode]) async {
  await tester.enterText(await shownField(tester), code);
  await settle(tester);
}

/// Another device scans the code. The QR stream ends in futures of the root
/// zone, which the test clock does not run.
Future<void> scan(WidgetTester tester, FakeAccountApp app) async {
  app.telegram.clients.last.scan();
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(pumpEventQueue);
    await settle(tester);
  }
}
