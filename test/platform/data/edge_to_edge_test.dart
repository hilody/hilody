import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/platform/data/edge_to_edge.dart';

void main() {
  late List<SystemUiMode> modes;

  setUp(() => modes = []);

  Future<void> record(SystemUiMode mode) async => modes.add(mode);

  Future<bool> resolve({
    bool isAndroid = true,
    required Future<int> Function() sdkInt,
    Future<void> Function(SystemUiMode)? setMode,
  }) => resolveEdgeToEdge(
    isAndroid: isAndroid,
    sdkInt: sdkInt,
    setMode: setMode ?? record,
  );

  test('API 29 and later: on, and the mode is set', () async {
    expect(await resolve(sdkInt: () async => 29), isTrue);
    expect(await resolve(sdkInt: () async => 35), isTrue);
    expect(modes, [SystemUiMode.edgeToEdge, SystemUiMode.edgeToEdge]);
  });

  test('API 28: off, and the system bar is left alone', () async {
    expect(await resolve(sdkInt: () async => 28), isFalse);
    expect(await resolve(sdkInt: () async => 24), isFalse);
    expect(modes, isEmpty);
  });

  test('the SDK level cannot be read: off', () async {
    final on = await resolve(
      sdkInt: () async => throw StateError('no channel'),
    );
    expect(on, isFalse);
    expect(modes, isEmpty);
  });

  test('the mode cannot be set: off', () async {
    final on = await resolve(
      sdkInt: () async => 34,
      setMode: (_) async => throw PlatformException(code: 'x'),
    );
    expect(on, isFalse);
  });

  test('not Android: off, and the SDK level is not asked', () async {
    var asked = false;
    final on = await resolve(
      isAndroid: false,
      sdkInt: () async {
        asked = true;
        return 35;
      },
    );
    expect(on, isFalse);
    expect(asked, isFalse);
    expect(modes, isEmpty);
  });
}
