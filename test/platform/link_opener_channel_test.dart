import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/data/link_opener_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final link = Uri.parse('https://audius.co/ed-sheeran/shape-of-you');
  const channel = MethodChannel('hilody/links');
  late List<MethodCall> calls;
  late ChannelLinkOpener opener;

  void answer(Future<Object?> Function(MethodCall call) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) {
          calls.add(call);
          return handler(call);
        });
  }

  setUp(() {
    calls = [];
    opener = ChannelLinkOpener();
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('sends open with the link and returns the answer', () async {
    answer((_) async => true);
    expect(await opener.open(link), isTrue);
    expect(calls.single.method, 'open');
    expect(calls.single.arguments, {'url': link.toString()});
    answer((_) async => false);
    expect(await opener.open(link), isFalse);
  });

  test('sends share with the link and returns the answer', () async {
    answer((_) async => true);
    expect(await opener.share(link), isTrue);
    expect(calls.single.method, 'share');
    expect(calls.single.arguments, {'url': link.toString()});
    answer((_) async => false);
    expect(await opener.share(link), isFalse);
    answer((_) async => throw PlatformException(code: 'x', message: '$link'));
    expect(await opener.share(link), isFalse);
  });

  test('a refused link never reaches the channel', () async {
    answer((_) async => true);
    for (final bad in [
      'http://audius.co/x',
      'tg://resolve?domain=example',
      'file:///etc/passwd',
      'intent://x#Intent;end',
      'https://user@audius.co/x',
      'https:///x',
    ]) {
      expect(await opener.open(Uri.parse(bad)), isFalse, reason: bad);
      expect(await opener.share(Uri.parse(bad)), isFalse, reason: bad);
    }
    expect(calls, isEmpty);
  });

  test('openExternal sends its own method, http and tg included', () async {
    answer((_) async => true);
    for (final ok in [
      'http://audius.co/x',
      'tg://resolve?domain=example',
      '$link',
    ]) {
      calls.clear();
      expect(await opener.openExternal(Uri.parse(ok)), isTrue, reason: ok);
      expect(calls.single.method, 'openExternal');
      expect(calls.single.arguments, {'url': ok});
    }
    answer((_) async => false);
    expect(await opener.openExternal(link), isFalse);
  });

  test('openExternal keeps a refused link off the channel', () async {
    answer((_) async => true);
    for (final bad in ['intent://x#Intent;end', 'http://user@audius.co/x']) {
      expect(await opener.openExternal(Uri.parse(bad)), isFalse, reason: bad);
    }
    expect(calls, isEmpty);
  });

  test('a null answer, an error or a missing plugin give false', () async {
    answer((_) async => null);
    expect(await opener.open(link), isFalse);
    answer((_) async => throw PlatformException(code: 'x', message: '$link'));
    expect(await opener.open(link), isFalse);
    answer((_) async => 'not a bool');
    expect(await opener.open(link), isFalse);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    expect(await opener.open(link), isFalse);
  });
}
