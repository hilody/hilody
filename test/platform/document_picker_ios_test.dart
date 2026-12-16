import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/platform/data/document_picker_ios.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('hilody/documents');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final picker = IosDocumentPicker();
  const filter = DocumentFilter(label: 'Plugin', extensions: ['zip']);
  const doc = PickedDocument(name: 'a.zip', handle: 'key');
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  for (final path in [
    '/private/var/Documents/a.zip',
    '/var/Documents/a.zip',
    '/iCloud/a.zip',
  ]) {
    test('keeps $path and reads by handle', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'open') {
          expect(call.arguments, {
            'extensions': ['zip'],
          });
          return {'name': doc.name, 'uri': doc.handle, 'localPath': path};
        }
        expect(call.method, 'read');
        expect(call.arguments, {'uri': doc.handle, 'max': 2});
        return Uint8List.fromList([1, 2]);
      });
      final opened = (await picker.openDocument(filter))!;
      expect(opened.localPath, path);
      expect(opened.name, doc.name);
      expect(((await picker.read(opened, maxBytes: 2)) as Ok).value, [1, 2]);
    });
  }
  test('cancel and export with provider rename', () async {
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    expect(await picker.openDocument(filter), isNull);
    expect(await picker.exportDocument('x', Uint8List(1)), isNull);
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'export');
      expect(call.arguments, {
        'name': 'x',
        'bytes': [0],
      });
      return {'name': 'x 2'};
    });
    expect(await picker.exportDocument('x', Uint8List(1)), 'x 2');
  });
  for (final e in {
    'busy': DocumentPickerFailure.busy,
    'unavailable': DocumentPickerFailure.unavailable,
    'io': DocumentPickerFailure.failed,
  }.entries) {
    test('dialog error ${e.key}', () async {
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => throw PlatformException(code: e.key),
      );
      await expectLater(
        picker.openDocument(filter),
        throwsA(
          isA<DocumentPickerException>().having(
            (e) => e.failure,
            'failure',
            e.value,
          ),
        ),
      );
    });
  }
  for (final e in {
    'not_found': DocumentError.notAFile,
    'too_large': DocumentError.tooLarge,
    'io': DocumentError.unreadable,
  }.entries) {
    test('read error ${e.key}', () async {
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => throw PlatformException(code: e.key),
      );
      expect(((await picker.read(doc, maxBytes: 2)) as Err).error, e.value);
    });
  }
  test('two-step save is unavailable', () async {
    const target = SaveTarget(name: 'x', handle: 'x');
    await expectLater(
      picker.createDocument(suggestedName: 'x'),
      throwsA(isA<DocumentPickerException>()),
    );
    expect(
      ((await picker.write(target, Uint8List(0))) as Err).error,
      DocumentError.unsupported,
    );
    await picker.discard(target);
  });
}
