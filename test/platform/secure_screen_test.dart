import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/data/secure_screen_channel.dart';
import 'package:hilody/src/platform/data/secure_screen_unsupported.dart';
import 'package:hilody/src/platform/state/secure_screen_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('hilody/secure_screen');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<Object?> sent;

  setUp(() {
    sent = [];
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'set');
      sent.add((call.arguments as Map)['secure']);
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('stays blocked until the last hold is released', () async {
    final screen = ChannelSecureScreen();
    final first = screen.hold();
    final second = screen.hold();

    first();
    first();
    await pumpEventQueue();
    expect(sent, [true, true]);

    second();
    second();
    await pumpEventQueue();
    expect(sent, [true, true, false]);
  });

  test('a channel that fails does not throw', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'x'),
    );
    ChannelSecureScreen().hold()();
    await pumpEventQueue();
  });

  // No Kotlin tests: a renamed channel or a lost call would fail silently.
  test('the activity attaches the same channel', () {
    const dir = 'android/app/src/main/kotlin/io/github/hilody/hilody';
    expect(
      File('$dir/MainActivity.kt').readAsStringSync(),
      contains('SecureScreenChannel.attach(flutterEngine, this)'),
    );
    final kotlin = File('$dir/SecureScreenChannel.kt').readAsStringSync();
    expect(kotlin, contains('"${channel.name}"'));
    expect(kotlin, contains('FLAG_SECURE'));
  });

  test('only Android has one', () {
    expect(secureScreenFor('android'), isA<ChannelSecureScreen>());
    for (final system in ['linux', 'ios']) {
      expect(secureScreenFor(system), isA<UnsupportedSecureScreen>());
    }
  });
}
