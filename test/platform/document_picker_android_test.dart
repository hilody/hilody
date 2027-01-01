import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/app_logger.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/platform/data/document_picker_android.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';
import 'package:logging/logging.dart';

const _ext = 'com.android.externalstorage.documents';
const _dl = 'com.android.providers.downloads.documents';
const _root = '/storage/emulated/0';
const _filter = DocumentFilter(label: 'M3U', extensions: ['m3u', 'm3u8']);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('documentPathOf', () {
    final cases = <(String, String, String?)>[
      (_ext, 'primary:Music/x.m3u8', '$_root/Music/x.m3u8'),
      (_ext, 'primary:', _root),
      (_ext, 'primary:/Music/x.m3u', '$_root/Music/x.m3u'),
      (_ext, 'ABCD-1234:x.m3u', '/storage/ABCD-1234/x.m3u'),
      (_ext, 'primary:Music/a:b.m3u', '$_root/Music/a:b.m3u'),
      (_ext, 'home:Doc/x.m3u', null),
      (_ext, 'primary:../etc/x', null),
      (_dl, 'raw:/storage/emulated/0/Download/x.m3u', '$_root/Download/x.m3u'),
      (_dl, 'msf:1234', null),
      (_dl, 'raw:relative/x', null),
      ('com.android.providers.media.documents', 'audio:55', null),
      ('com.example.cloud', 'primary:x', null),
      (_ext, 'nocolon', null),
    ];
    for (final (authority, id, expected) in cases) {
      test('$authority $id', () {
        expect(documentPathOf(authority, id, _root), expected);
      });
    }
  });

  group('channel', () {
    late MethodChannel channel;
    late AndroidDocumentPicker picker;
    late Future<Object?> Function(MethodCall) handler;

    setUp(() {
      channel = const MethodChannel('hilody/documents');
      picker = AndroidDocumentPicker(
        channel: channel,
        primaryRoot: () async => _root,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (c) => handler(c));
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('readFile sends the target path and names its failures', () async {
      const doc = PickedDocument(name: 'b.zip', handle: 'content://d');
      MethodCall? sent;
      handler = (call) async {
        sent = call;
        return null;
      };
      expect(
        await picker.readFile(doc, File('/cache/c.zip'), maxBytes: 9),
        isA<Ok<void, DocumentError>>(),
      );
      expect(sent!.method, 'readFile');
      expect(sent!.arguments, {
        'uri': 'content://d',
        'path': '/cache/c.zip',
        'max': 9,
      });
      for (final (code, error) in const [
        ('too_large', DocumentError.tooLarge),
        ('no_space', DocumentError.noSpace),
        ('io', DocumentError.unreadable),
      ]) {
        handler = (_) async => throw PlatformException(code: code);
        expect(
          await picker.readFile(doc, File('/cache/c.zip'), maxBytes: 9),
          isA<Err<void, DocumentError>>().having(
            (e) => e.error,
            'error',
            error,
          ),
        );
      }
    });

    test('cancel returns null', () async {
      handler = (_) async => null;
      expect(await picker.openDocument(_filter), isNull);
      expect(await picker.createDocument(suggestedName: 'a.m3u8'), isNull);
    });

    test('open maps name and path', () async {
      handler = (c) async => {
        'uri': 'content://x/1',
        'name': 'Mix.M3U8',
        'authority': _ext,
        'documentId': 'primary:Music/Mix.M3U8',
      };
      final doc = await picker.openDocument(_filter);
      expect(doc!.name, 'Mix.M3U8');
      expect(doc.handle, 'content://x/1');
      expect(doc.localPath, '$_root/Music/Mix.M3U8');
    });

    test('unknown provider gives no path', () async {
      handler = (c) async => {
        'uri': 'content://x/1',
        'name': 'a.m3u',
        'authority': _dl,
        'documentId': 'msf:9',
      };
      expect((await picker.openDocument(_filter))!.localPath, isNull);
    });

    test('open does not enforce the filter, the caller does', () async {
      handler = (c) async => {
        'uri': 'content://x/2',
        'name': 'notes.txt',
        'authority': _ext,
        'documentId': 'primary:notes.txt',
      };
      final doc = await picker.openDocument(_filter);
      expect(doc!.name, 'notes.txt');
      expect(_filter.matchesName(doc.name), isFalse);
    });

    group('MIME types sent to the dialog', () {
      late List<String> sent;
      setUp(() {
        handler = (c) async {
          sent = List<String>.from((c.arguments as Map)['mimeTypes'] as List);
          return null;
        };
      });

      test('a playlist filter also gets playlist and text types', () async {
        await picker.openDocument(_filter);
        expect(sent, containsAll(['audio/x-mpegurl', 'text/plain']));
        expect(sent, contains('application/octet-stream'));
      });

      test(
        'another filter gets only its own types and the generic one',
        () async {
          await picker.openDocument(
            const DocumentFilter(
              label: 'Font',
              extensions: ['ttf', 'otf'],
              mimeTypes: ['font/ttf'],
            ),
          );
          expect(sent, ['font/ttf', 'application/octet-stream']);
          expect(sent, isNot(contains('text/plain')));
          expect(sent, isNot(contains('audio/x-mpegurl')));
        },
      );
    });

    test('create returns the provider name', () async {
      handler = (c) async => {
        'uri': 'content://x/3',
        'displayName': 'Mix (1).m3u8',
        'authority': _ext,
        'documentId': 'primary:Mix (1).m3u8',
      };
      final target = await picker.createDocument(suggestedName: 'Mix.m3u8');
      expect(target!.name, 'Mix (1).m3u8');
      expect(target.exists, isFalse);
    });

    test('malformed platform maps become DocumentPickerException instead of TypeError', () async {
      for (final badMap in [
        <String, Object?>{},
        <String, Object?>{'uri': 123},
        <String, Object?>{'uri': ''},
      ]) {
        handler = (_) async => badMap;
        await expectLater(
          picker.openDocument(_filter),
          throwsA(
            isA<DocumentPickerException>().having(
              (e) => e.failure,
              'failure',
              DocumentPickerFailure.failed,
            ),
          ),
        );
        await expectLater(
          picker.createDocument(suggestedName: 'a.zip'),
          throwsA(
            isA<DocumentPickerException>().having(
              (e) => e.failure,
              'failure',
              DocumentPickerFailure.failed,
            ),
          ),
        );
      }

      // Non-string optional fields fall back safely without throwing.
      handler = (_) async => {
        'uri': 'content://x/9',
        'name': 42,
        'displayName': 99,
        'authority': true,
        'documentId': 123,
      };
      final opened = await picker.openDocument(_filter);
      expect(opened!.handle, 'content://x/9');
      expect(opened.name, 'content://x/9');
      expect(opened.localPath, isNull);

      final created = await picker.createDocument(suggestedName: 'a.zip');
      expect(created!.handle, 'content://x/9');
      expect(created.name, 'a.zip');
      expect(created.localPath, isNull);
    });

    test('dialog failures become DocumentPickerException', () async {
      Future<void> expectFailure(
        Object error,
        DocumentPickerFailure failure,
      ) async {
        handler = (_) async => throw error;
        await expectLater(
          picker.openDocument(_filter),
          throwsA(
            isA<DocumentPickerException>().having(
              (e) => e.failure,
              'failure',
              failure,
            ),
          ),
        );
        await expectLater(
          picker.createDocument(suggestedName: 'a.m3u8'),
          throwsA(isA<DocumentPickerException>()),
        );
      }

      await expectFailure(
        PlatformException(code: 'busy'),
        DocumentPickerFailure.busy,
      );
      await expectFailure(
        PlatformException(code: 'unavailable'),
        DocumentPickerFailure.unavailable,
      );
      await expectFailure(
        PlatformException(code: 'io'),
        DocumentPickerFailure.failed,
      );
      await expectFailure(
        MissingPluginException(),
        DocumentPickerFailure.unavailable,
      );
      // A later call works once the native side answers again.
      handler = (_) async => null;
      expect(await picker.openDocument(_filter), isNull);
    });

    test('read returns bytes, tooLarge and error mapping', () async {
      const doc = PickedDocument(name: 'a.m3u', handle: 'content://x/4');
      handler = (_) async => Uint8List.fromList([1, 2, 3]);
      expect(((await picker.read(doc, maxBytes: 3)) as Ok).value, hasLength(3));
      expect(
        ((await picker.read(doc, maxBytes: 2)) as Err).error,
        DocumentError.tooLarge,
      );
      handler = (_) async => throw PlatformException(code: 'too_large');
      expect(
        ((await picker.read(doc, maxBytes: 2)) as Err).error,
        DocumentError.tooLarge,
      );
      handler = (_) async => throw PlatformException(code: 'permission');
      expect(
        ((await picker.read(doc, maxBytes: 2)) as Err).error,
        DocumentError.unreadable,
      );
    });

    test('write maps platform errors, discard swallows them', () async {
      const target = SaveTarget(name: 'a.m3u8', handle: 'content://x/5');
      final calls = <String>[];
      handler = (c) async {
        calls.add(c.method);
        return null;
      };
      expect(await picker.write(target, Uint8List(1)), isA<Ok>());
      handler = (_) async => throw PlatformException(code: 'io');
      expect(
        ((await picker.write(target, Uint8List(1))) as Err).error,
        DocumentError.unwritable,
      );
      await picker.discard(target);
      expect(calls, ['write']);
    });

    const target = SaveTarget(name: 'a.zip', handle: 'content://x/2');

    test('writeFile sends the path, never the content', () async {
      final calls = <MethodCall>[];
      handler = (c) async {
        calls.add(c);
        return null;
      };
      expect(
        await picker.writeFile(target, File('/cache/backup/a.zip')),
        isA<Ok<void, DocumentError>>(),
      );
      expect(calls.single.method, 'writeFile');
      expect(calls.single.arguments, {
        'uri': 'content://x/2',
        'path': '/cache/backup/a.zip',
      });
    });

    for (final (code, error) in [
      ('no_space', DocumentError.noSpace),
      ('not_opened', DocumentError.notOpened),
      ('busy', DocumentError.notOpened),
      ('io', DocumentError.unwritable),
    ]) {
      test('a writeFile error "$code" is $error', () async {
        handler = (_) async => throw PlatformException(code: code);
        final result = await picker.writeFile(target, File('a'));
        expect((result as Err<void, DocumentError>).error, error);
      });
    }

    test('a failed writeFile logs its code, not its message', () async {
      final lines = <String>[];
      final sub = Logger.root.onRecord.listen(
        (r) => lines.add(formatLogLine(r, release: true)),
      );
      addTearDown(sub.cancel);
      handler = (_) async => throw PlatformException(
        code: 'mismatch',
        message: 'content://x/secret',
      );
      final result = await picker.writeFile(target, File('a'));
      expect(
        (result as Err<void, DocumentError>).error,
        DocumentError.unwritable,
      );
      expect(lines.single, contains('writeFile failed: mismatch'));
      expect(lines.single, isNot(contains('secret')));
    });

    test('a new document is empty only when the provider says so', () async {
      for (final (answer, hadContent) in [
        (false, false),
        (true, true),
        (null, true),
      ]) {
        handler = (_) async => {'uri': 'content://x/6', 'hadContent': ?answer};
        final created = await picker.createDocument(suggestedName: 'a.zip');
        expect(created!.hadContent, hadContent, reason: '$answer');
      }
    });

    test('discard never deletes a document that held something', () async {
      final calls = <String>[];
      handler = (c) async {
        calls.add(c.method);
        return true;
      };
      const old = SaveTarget(
        name: 'a.zip',
        handle: 'content://x/2',
        hadContent: true,
      );
      expect(await picker.discard(old), isTrue);
      expect(calls, isEmpty);
    });

    test('discard says whether the document is gone', () async {
      handler = (_) async => true;
      expect(await picker.discard(target), isTrue);
      handler = (_) async => false;
      expect(await picker.discard(target), isFalse);
      handler = (_) async => throw PlatformException(code: 'io');
      expect(await picker.discard(target), isFalse);
    });
  });
}
