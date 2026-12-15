import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/library/domain/scan/read_rules.dart';
import 'package:kanaru/src/library/domain/scan/split_rules_file.dart';
import 'package:kanaru/src/platform/domain/document_picker.dart';
import 'package:kanaru/src/platform/state/document_picker_provider.dart';
import 'package:kanaru/src/screens/settings/settings_routes.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/icon_button_finders.dart';
import 'library_host.dart';

class _FakeDocumentPicker implements DocumentPicker {
  PickedDocument? nextOpen;
  Result<Uint8List, DocumentError> nextRead = const Err(
    DocumentError.unreadable,
  );
  SaveTarget? nextSave = const SaveTarget(
    name: splitRulesDefaultFileName,
    handle: '/tmp/hilody-split-rules.json',
  );
  Uint8List? writtenBytes;
  int? lastReadMaxBytes;

  @override
  DocumentExport? get exportDocument => null;

  @override
  Future<PickedDocument?> openDocument(DocumentFilter filter) async => nextOpen;

  @override
  Future<SaveTarget?> createDocument({
    required String suggestedName,
    DocumentFilter? filter,
  }) async => nextSave;

  @override
  Future<Result<Uint8List, DocumentError>> read(
    PickedDocument doc, {
    required int maxBytes,
  }) async {
    lastReadMaxBytes = maxBytes;
    return nextRead;
  }

  @override
  Future<Result<void, DocumentError>> write(
    SaveTarget target,
    Uint8List bytes,
  ) async {
    writtenBytes = bytes;
    return const Ok(null);
  }

  @override
  Future<void> discard(SaveTarget target) async {}
}

void main() {
  Future<(LibraryHarness, _FakeDocumentPicker)> open(
    WidgetTester tester, {
    String location = SettingsPaths.artistSplit,
  }) async {
    final picker = _FakeDocumentPicker();
    final h = await openLibrary(
      tester,
      location: location,
      size: const Size(400, 1200),
      overrides: [documentPickerProvider.overrideWithValue(picker)],
    );
    return (h, picker);
  }

  testWidgets('export writes current scope JSON and confirms in snackbar', (
    tester,
  ) async {
    final (_, picker) = await open(tester);
    await tester.tap(byIconButton('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export to file'));
    await tester.pumpAndSettle();

    expect(picker.writtenBytes, isNotNull);
    final decoded =
        jsonDecode(utf8.decode(picker.writtenBytes!)) as Map<String, Object?>;
    expect(decoded['app'], 'hilody');
    expect(decoded['kind'], 'split-rules');
    expect(decoded['version'], 1);
    expect(decoded['artistSeparators'], defaultArtistSeparators);
    expect(decoded['artistKeepWhole'], defaultArtistKeepWhole);
    expect(decoded.containsKey('genreSeparators'), isFalse);
    expect(find.text('Exported hilody-split-rules.json'), findsOneWidget);
  });

  testWidgets('import Merge updates settings and rescans exactly once', (
    tester,
  ) async {
    final (h, picker) = await open(tester);
    picker.nextOpen = const PickedDocument(
      name: 'rules.json',
      handle: '/tmp/rules.json',
    );
    picker.nextRead = Ok(
      encodeSplitRulesBytes(
        artistSeparators: const ['FEAT.', 'with', 'x'],
        artistKeepWhole: const ['AC/DC', 'Earth, Wind & Fire'],
      ),
    );

    await tester.tap(byIconButton('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import from file'));
    await tester.pumpAndSettle();

    expect(picker.lastReadMaxBytes, maxSplitRulesFileBytes);
    expect(find.text('Import artist split rules'), findsOneWidget);
    expect(find.text('+3 new · 2 existing · 0 skipped'), findsOneWidget);
    expect(
      find.textContaining('single-character separator (x)'),
      findsOneWidget,
    );

    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(h.settings.store.read('library.artist_separators'), [
      ...defaultArtistSeparators,
      'with',
      'x',
    ]);
    expect(h.settings.store.read('library.artist_keep_whole'), [
      'AC/DC',
      'Earth, Wind & Fire',
    ]);
    expect(h.scanner.plainRescans, 1);
  });

  testWidgets('import rejects files larger than 1 MiB', (tester) async {
    final (h, picker) = await open(tester);
    picker.nextOpen = const PickedDocument(
      name: 'huge.json',
      handle: '/tmp/huge.json',
    );
    picker.nextRead = const Err(DocumentError.tooLarge);

    await tester.tap(byIconButton('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import from file'));
    await tester.pumpAndSettle();

    expect(picker.lastReadMaxBytes, maxSplitRulesFileBytes);
    expect(find.text('File is too large (maximum 1 MB)'), findsOneWidget);
    expect(h.settings.store.read('library.artist_separators'), isNull);
    expect(h.scanner.plainRescans, 0);
  });

  testWidgets('restore deleted defaults keeps user entries and rescans once', (
    tester,
  ) async {
    final (h, _) = await open(tester);
    await h.settings.store.write('library.artist_separators', [';', 'custom']);
    await tester.pumpAndSettle();

    await tester.tap(byIconButton('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restore deleted defaults'));
    await tester.pumpAndSettle();

    expect(h.settings.store.read('library.artist_separators'), [
      ';',
      'custom',
      '/',
      'feat.',
      'feat',
      'ft.',
      'ft',
      'featuring',
    ]);
    expect(h.scanner.plainRescans, 1);
    expect(find.text('Restored 6 deleted defaults'), findsOneWidget);
  });

  testWidgets('clear all + Undo restores lists with 0 rescans', (tester) async {
    final (h, _) = await open(tester);
    await tester.tap(byIconButton('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear all'));
    await tester.pumpAndSettle();

    expect(find.text('Clear all artist split rules?'), findsOneWidget);
    await tester.tap(find.text('Clear all'));
    await tester.pumpAndSettle();

    expect(h.settings.store.read('library.artist_separators'), isEmpty);
    expect(h.settings.store.read('library.artist_keep_whole'), isEmpty);
    expect(h.scanner.plainRescans, 0);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    // Wait past snackbar duration to be sure no delayed rescan fires.
    await tester.pumpAndSettle(const Duration(seconds: 5));

    expect(
      h.settings.store.read('library.artist_separators'),
      defaultArtistSeparators,
    );
    expect(
      h.settings.store.read('library.artist_keep_whole'),
      defaultArtistKeepWhole,
    );
    expect(h.scanner.plainRescans, 0);
  });

  testWidgets('clear all without Undo rescans once after snackbar closes', (
    tester,
  ) async {
    final (h, _) = await open(tester, location: SettingsPaths.genreSplit);
    await tester.tap(byIconButton('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear all'));
    await tester.pumpAndSettle();

    expect(find.text('Clear all genre split rules?'), findsOneWidget);
    await tester.tap(find.text('Clear all'));
    await tester.pumpAndSettle();

    expect(h.settings.store.read('library.genre_separators'), isEmpty);
    expect(h.settings.store.read('library.genre_keep_whole'), isEmpty);
    expect(h.scanner.plainRescans, 0);

    // Let the 4-second snackbar expire and finish its dismiss animation.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    expect(h.scanner.plainRescans, 1);
  });
}
