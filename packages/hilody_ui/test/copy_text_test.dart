import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

void main() {
  Object? failWith;
  final copied = <String>[];

  setUp(() {
    failWith = null;
    copied.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            if (failWith != null) throw failWith!;
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  Future<BuildContext> pump(WidgetTester tester) async {
    await tester.pumpWidget(host(const SizedBox()));
    return tester.element(find.byType(SizedBox).first);
  }

  testWidgets('a copy shows the done message', (tester) async {
    final context = await pump(tester);
    expect(
      await copyText(context, 'abc', done: 'Done', failed: 'Failed'),
      isTrue,
    );
    await tester.pump();
    expect(copied, ['abc']);
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('Failed'), findsNothing);
  });

  testWidgets('a refusal shows the failed message and reports no text', (
    tester,
  ) async {
    failWith = PlatformException(code: 'secret text');
    final context = await pump(tester);
    expect(
      await copyText(context, 'secret text', done: 'Done', failed: 'Failed'),
      isFalse,
    );
    await tester.pump();
    expect(find.text('Failed'), findsOneWidget);
    expect(find.text('Done'), findsNothing);
    expect(
      tester.takeException().toString(),
      'clipboard refused: PlatformException',
    );
  });

  testWidgets('any other error is a refusal too', (tester) async {
    // An answer the codec cannot read: not a PlatformException.
    tester.binding.defaultBinaryMessenger.setMockMessageHandler(
      SystemChannels.platform.name,
      (message) async {
        const codec = JSONMethodCodec();
        final call = codec.decodeMethodCall(message);
        return call.method == 'Clipboard.setData'
            ? ByteData(1)
            : codec.encodeSuccessEnvelope(null);
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMessageHandler(
        SystemChannels.platform.name,
        null,
      ),
    );
    final context = await pump(tester);
    expect(await copyText(context, 'abc', failed: 'Failed'), isFalse);
    await tester.pump();
    expect(find.text('Failed'), findsOneWidget);
    expect(tester.takeException(), isNotNull);
  });

  testWidgets('a closed screen is told nothing and nothing throws', (
    tester,
  ) async {
    final context = await pump(tester);
    await tester.pumpWidget(const SizedBox());
    expect(await copyText(context, 'abc', done: 'Done'), isTrue);
    expect(tester.takeException(), isNull);
  });
}
