import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/platform/domain/document_picker.dart';

import 'fake_document_picker.dart';
import 'fake_favorites.dart';
import 'fake_scan_commands.dart';
import 'test_app_paths.dart';

const _doc = PickedDocument(name: 'a.m3u8', handle: 'h1');
const _target = SaveTarget(name: 'out.m3u8', handle: 'h2');
const _filter = DocumentFilter(label: 'x', extensions: ['m3u8']);

void main() {
  group('TestAppPaths', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('test_app_paths'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('under creates data, cache and config', () {
      final paths = TestAppPaths.under(tmp);
      expect(paths.dataDir.path, '${tmp.path}/data');
      expect(paths.cacheDir.path, '${tmp.path}/cache');
      expect(paths.configDir.path, '${tmp.path}/config');
      expect(paths.dataDir.existsSync(), isTrue);
      expect(paths.cacheDir.existsSync(), isTrue);
      expect(paths.configDir.existsSync(), isTrue);
    });

    test('under with create: false touches nothing', () {
      final paths = TestAppPaths.under(
        Directory('${tmp.path}/x'),
        create: false,
      );
      expect(paths.dataDir.existsSync(), isFalse);
      expect(Directory('${tmp.path}/x').existsSync(), isFalse);
    });

    test('single is one folder three times, and creates nothing', () {
      final dir = Directory('${tmp.path}/one');
      final paths = TestAppPaths.single(dir);
      expect(paths.dataDir, dir);
      expect(paths.cacheDir, dir);
      expect(paths.configDir, dir);
      expect(dir.existsSync(), isFalse);
    });
  });

  group('FakeScanCommands', () {
    test('records the full flag of every request', () async {
      final scan = FakeScanCommands();
      await scan.rescan();
      await scan.rescan(full: true);
      expect(scan.requests, [false, true]);
      expect(scan.rescans, 2);
    });

    test('failure records the request, then throws', () async {
      final scan = FakeScanCommands()..failure = StateError('boom');
      await expectLater(scan.rescan(), throwsStateError);
      expect(scan.rescans, 1);
    });

    test('gate holds the call after it was recorded', () async {
      final gate = Completer<void>();
      final scan = FakeScanCommands()..gate = gate;
      var done = false;
      unawaited(scan.rescan().then((_) => done = true));
      await pumpEventQueue();
      expect(scan.rescans, 1);
      expect(done, isFalse);
      gate.complete();
      await pumpEventQueue();
      expect(done, isTrue);
    });
  });

  group('FakeFavorites', () {
    test('a member that was not enabled records itself and throws', () async {
      final favorites = FakeFavorites();
      await expectLater(
        favorites.setFavorite([const TrackId(1)], true),
        throwsStateError,
      );
      await expectLater(favorites.toggle(const TrackId(1)), throwsStateError);
      expect(favorites.unexpectedCalls, ['setFavorite', 'toggle']);
      expect(favorites.calls, isEmpty);
      expect(favorites.toggles, isEmpty);
      // The constructor's addTearDown(verifyNoUnexpectedCalls) is what runs
      // this check automatically; removing it is caught only by review (no
      // subprocess runner here), so the check is called by hand below.
      // The tear-down check would fail this test: clear it so it can end.
      expect(favorites.verifyNoUnexpectedCalls, throwsA(isA<TestFailure>()));
      favorites.unexpectedCalls.clear();
    });

    test('a strict call caught by the caller still fails the check', () async {
      final favorites = FakeFavorites(set: true);
      try {
        await favorites.toggle(const TrackId(1));
      } catch (_) {
        // The app turned the error into its failure UI.
      }
      expect(favorites.verifyNoUnexpectedCalls, throwsA(isA<TestFailure>()));
      favorites.unexpectedCalls.clear();
    });

    test('recording enables both and keeps what it was given', () async {
      final favorites = FakeFavorites.recording();
      await favorites.setFavorite([const TrackId(1), const TrackId(2)], true);
      await favorites.toggle(const TrackId(3));
      expect(favorites.calls.single.$1, [const TrackId(1), const TrackId(2)]);
      expect(favorites.calls.single.$2, isTrue);
      expect(favorites.toggles, [const TrackId(3)]);
      favorites.verifyNoUnexpectedCalls();
    });

    test('failure is thrown before anything is recorded', () async {
      final favorites = FakeFavorites.recording()..failure = StateError('x');
      await expectLater(
        favorites.setFavorite([const TrackId(1)], true),
        throwsStateError,
      );
      await expectLater(favorites.toggle(const TrackId(1)), throwsStateError);
      expect(favorites.calls, isEmpty);
      expect(favorites.toggles, isEmpty);
    });

    test('gate holds toggle after it was recorded', () async {
      final gate = Completer<void>();
      final favorites = FakeFavorites(toggle: true)..gate = gate;
      var done = false;
      unawaited(favorites.toggle(const TrackId(1)).then((_) => done = true));
      await pumpEventQueue();
      expect(favorites.toggles, [const TrackId(1)]);
      expect(done, isFalse);
      gate.complete();
      await pumpEventQueue();
      expect(done, isTrue);
    });
  });

  group('FakeDocumentPicker', () {
    test('every member is strict until it has a handler', () async {
      final picker = FakeDocumentPicker();
      await expectLater(picker.openDocument(_filter), throwsStateError);
      await expectLater(
        picker.createDocument(suggestedName: 'n'),
        throwsStateError,
      );
      await expectLater(picker.read(_doc, maxBytes: 1), throwsStateError);
      await expectLater(picker.write(_target, Uint8List(0)), throwsStateError);
      await expectLater(picker.discard(_target), throwsStateError);
      expect(picker.unexpectedCalls, [
        'openDocument',
        'createDocument',
        'read',
        'write',
        'discard',
      ]);
      expect(picker.verifyNoUnexpectedCalls, throwsA(isA<TestFailure>()));
      picker.unexpectedCalls.clear();
    });

    test('a strict call caught by the caller still fails the check', () async {
      final picker = FakeDocumentPicker()..onOpen = (_) async => null;
      try {
        await picker.discard(_target);
      } catch (_) {
        // The app turned the error into its failure UI.
      }
      expect(picker.verifyNoUnexpectedCalls, throwsA(isA<TestFailure>()));
      picker.unexpectedCalls.clear();
    });

    test('handlers are recorded before they run', () async {
      final picker = FakeDocumentPicker()
        ..onOpen = (_) async {
          return _doc;
        }
        ..onCreate = (_, _) async {
          return _target;
        };
      expect(await picker.openDocument(_filter), _doc);
      expect(
        await picker.createDocument(suggestedName: 'n.m3u8', filter: _filter),
        _target,
      );
      expect(picker.opens, 1);
      expect(picker.openFilter, _filter);
      expect(picker.suggestedName, 'n.m3u8');
      expect(picker.createFilter, _filter);
    });

    test('a plain onRead returns its result even above maxBytes', () async {
      final big = Uint8List(100);
      final picker = FakeDocumentPicker()..onRead = (_, _) async => Ok(big);
      final out = await picker.read(_doc, maxBytes: 10);
      expect((out as Ok<Uint8List, DocumentError>).value, same(big));
      expect(picker.reads, 1);
      expect(picker.lastMaxBytes, 10);
    });

    group('inMemory', () {
      test('read: missing is unreadable, over maxBytes is tooLarge', () async {
        final picker = FakeDocumentPicker.inMemory()..put('h1', 'abcdef');
        expect(
          await picker.read(
            const PickedDocument(name: 'n', handle: 'zz'),
            maxBytes: 10,
          ),
          isA<Err<Uint8List, DocumentError>>().having(
            (e) => e.error,
            'error',
            DocumentError.unreadable,
          ),
        );
        expect(
          await picker.read(_doc, maxBytes: 5),
          isA<Err<Uint8List, DocumentError>>().having(
            (e) => e.error,
            'error',
            DocumentError.tooLarge,
          ),
        );
        expect(
          await picker.read(_doc, maxBytes: 6),
          isA<Ok<Uint8List, DocumentError>>(),
        );
      });

      test('write records text; an Err result records nothing', () async {
        final picker = FakeDocumentPicker.inMemory();
        await picker.write(_target, Uint8List.fromList('hi'.codeUnits));
        expect(picker.lastText, 'hi');
        picker.writeResult = const Err(DocumentError.unwritable);
        await picker.write(_target, Uint8List.fromList('no'.codeUnits));
        expect(picker.writes, hasLength(1));
        picker.writeThrows = StateError('disk');
        await expectLater(
          picker.write(_target, Uint8List(0)),
          throwsStateError,
        );
      });

      test('discard is recorded; open and create stay strict', () async {
        final picker = FakeDocumentPicker.inMemory();
        await picker.discard(_target);
        expect(picker.discarded, [_target]);
        await expectLater(picker.openDocument(_filter), throwsStateError);
        await expectLater(
          picker.createDocument(suggestedName: 'n'),
          throwsStateError,
        );
        expect(picker.unexpectedCalls, ['openDocument', 'createDocument']);
        picker.unexpectedCalls.clear();
      });
    });
  });
}
