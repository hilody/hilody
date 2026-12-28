import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';
import 'package:hilody_telegram/hilody_telegram.dart';
import 'package:hilody_telegram/testing.dart';
import 'package:hilody_telegram_ui/hilody_telegram_ui.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

const token = '4242:FakeFakeFakeFakeFakeFakeFakeFake';
const botId = 4242;

const phone = Size(412, 915);
const smallPhone = Size(360, 800);
const desktop = Size(1280, 800);

class _Login implements StoredLogin {
  _Login(this.value);
  Map<String, Object?>? value;

  @override
  Future<Map<String, Object?>?> read() async => value;

  @override
  Future<void> write(Map<String, Object?> auth) async => value = auth;
}

/// The app's side over a fake Telegram.
class FakeApp implements TelegramBotApp {
  FakeApp() {
    telegram.bots[token] = botId;
  }

  final telegram = FakeTelegram();
  final http = SourceHttpClient();

  @override
  late final source = TelegramBotSource(
    telegram.client,
    ownerFolderName: () => 'Bài gửi cho bot',
  );

  final logins = <String, _Login>{};
  final names = <String, String>{};
  final folders = <(String, String), String>{};
  final said = <String>[];
  final opened = <Uri>[];
  final copied = <String>[];
  final secured = <bool>[];
  final removed = <String>[];
  final _open = <String, StorageProvider>{};
  bool keyring = true;
  SourceError? addError;

  /// What the app tells when its sign out of a session it did not keep failed.
  bool leaves = false;
  int adds = 0;

  /// Cancelled by a test: the account is removed or signs in again.
  var dropped = CancelToken();

  /// The clock that [WidgetTester.pump] moves.
  DateTime now() => TestWidgetsFlutterBinding.instance.clock.now();

  /// Holds [copy], as a slow platform call would.
  Future<void>? copying;

  /// An account that is signed in, without going through the pages.
  Future<String> signedIn() async {
    final step = await source.signIn().submit(token) as SignInDone;
    return (await addAccount(step.login!.auth, 'Fake bot')).uid;
  }

  @override
  Future<bool> keyringWorks() async => keyring;

  @override
  Future<SavedBot> addAccount(Map<String, Object?> auth, String name) async {
    if (leaves) sessionMayRemain[auth] = true;
    if (addError case final error?) throw error;
    adds++;
    final existing = names.containsKey('uid1');
    if (existing) return (uid: 'uid1', name: names['uid1']!, existing: true);
    logins['uid1'] = _Login(auth);
    names['uid1'] = name;
    return (uid: 'uid1', name: name, existing: false);
  }

  @override
  Future<bool> signInAgain(String uid, Map<String, Object?> auth) async {
    if (addError case final error?) throw error;
    await _drop(uid);
    logins[uid] = _Login(auth);
    return true;
  }

  @override
  Future<void> removeAccount(String uid) async {
    removed.add(uid);
    names.remove(uid);
    await _drop(uid);
  }

  Future<void> _drop(String uid) async {
    if (_open.remove(uid) case final ClosableProvider provider) {
      await provider.close();
    }
  }

  Future<void> close() async {
    for (final uid in [..._open.keys]) {
      await _drop(uid);
    }
  }

  @override
  Future<Result<T, SourceError>> withAccount<T>(
    String uid,
    Future<Result<T, SourceError>> Function(
      StorageProvider provider,
      CancelToken cancel,
    )
    body,
  ) => body(
    _open[uid] ??= source.open(
      CloudOpenRequest(
        http: http,
        accountUid: uid,
        login: logins[uid],
        loginGeneration: 'g1',
      ),
    ),
    dropped,
  );

  @override
  Future<bool> hasFolder(String uid, String folderKey) async =>
      folders.containsKey((uid, folderKey));

  @override
  Future<void> addFolder(String uid, String folderKey, String name) async =>
      folders[(uid, folderKey)] = name;

  @override
  Future<void> openLink(Uri url) async => opened.add(url);

  @override
  Future<void> copy(String text) async {
    copied.add(text);
    await copying;
  }

  @override
  Future<void> secureScreen(bool secure) async => secured.add(secure);

  @override
  void say(String Function(BotStrings strings) message) =>
      said.add(message(const BotStrings(vietnamese: true)));
}

/// What the phone's clipboard holds.
void clipboard(WidgetTester tester, String text) {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async => call.method == 'Clipboard.getData' ? {'text': text} : null,
  );
}

/// Shows [page] on a screen of [size].
Future<void> show(
  WidgetTester tester,
  Widget page, {
  Size size = phone,
  double text = 1,
  double keyboard = 0,
  Brightness brightness = Brightness.light,
  String font = 'Nunito',
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1
    ..viewInsets = FakeViewPadding(bottom: keyboard);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildHilodyTheme(brightness: brightness, fontFamily: font),
      locale: const Locale('vi'),
      supportedLocales: const [Locale('vi'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(text)),
        child: child!,
      ),
      home: page,
    ),
  );
  await settle(tester);
}

/// A spinner never settles: pump a while instead.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> tap(WidgetTester tester, String label) async {
  final target = find.text(label).last;
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  await settle(tester);
}

/// Every fake connection closes, so that no timer outlives the test.
Future<void> finish(WidgetTester tester, FakeApp app) async {
  await tester.pumpWidget(const SizedBox());
  app.close();
  await tester.pump(const Duration(minutes: 30));
}
