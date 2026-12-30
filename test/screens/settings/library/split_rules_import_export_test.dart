import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/library/domain/scan/split_rules_file.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';
import 'package:hilody/src/platform/state/document_picker_provider.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/fake_document_picker.dart';
import '../../../support/icon_button_finders.dart';
import 'library_host.dart';

void main() {
  Future<(LibraryHarness, FakeDocumentPicker)> open(
    WidgetTester tester, {
    String location = SettingsPaths.artistSplit,
    Size size = const Size(400, 1200),
  }) async {
    final picker = FakeDocumentPicker.inMemory();
    final h = await openLibrary(
      tester,
      location: location,
      size: size,
      overrides: [documentPickerProvider.overrideWithValue(picker)],
    );
    return (h, picker);
  }

  testWidgets('export writes current scope JSON and confirms in snackbar', (
    tester,
  ) async {
    final (_, picker) = await open(tester);
    picker.onCreate = (_, _) async => const SaveTarget(
      name: splitRulesDefaultFileName,
      handle: '/tmp/hilody-split-rules.json',
    );
    await tester.tap(byIconButton('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export to file'));
    await tester.pumpAndSettle();

    expect(picker.lastText, isNotNull);
    final decoded = jsonDecode(picker.lastText!) as Map<String, Object?>;
    expect(decoded['app'], 'hilody');
    expect(decoded['kind'], 'split-rules');
    expect(decoded['version'], 1);
    expect(decoded['artistSeparators'], defaultArtistSeparators);
    expect(decoded['artistKeepWhole'], defaultArtistKeepWhole);
    expect(decoded.containsKey('genreSeparators'), isFalse);
    expect(find.text('Exported hilody-split-rules.json'), findsOneWidget);
  });

  testWidgets('the menu opened with a key focuses its first row', (
    tester,
  ) async {
    await open(tester);
    Focus.of(tester.element(find.byIcon(KIcons.moreVert))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<KMenuRowTile>(),
      isNotNull,
    );
  });

  testWidgets('import Merge updates settings and rescans exactly once', (
    tester,
  ) async {
    final (h, picker) = await open(tester);
    picker.onOpen = (_) async =>
        const PickedDocument(name: 'rules.json', handle: '/tmp/rules.json');
    picker.files['/tmp/rules.json'] = encodeSplitRulesBytes(
      artistSeparators: const ['FEAT.', 'with', 'x'],
      artistKeepWhole: const ['AC/DC', 'Earth, Wind & Fire'],
    );

    await tester.tap(byIconButton('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import from file'));
    await tester.pumpAndSettle();

    expect(picker.lastMaxBytes, maxSplitRulesFileBytes);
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

  testWidgets(
    'on desktop the dialog has a close button that leaves without changes',
    (tester) async {
      final (h, picker) = await open(tester, size: const Size(1280, 900));
      picker.onOpen = (_) async =>
          const PickedDocument(name: 'rules.json', handle: '/tmp/rules.json');
      picker.files['/tmp/rules.json'] = encodeSplitRulesBytes(
        artistSeparators: const ['with'],
        artistKeepWhole: const [],
      );

      await tester.tap(byIconButton('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Import from file'));
      await tester.pumpAndSettle();
      await tester.tap(byIconButton('Close'));
      await tester.pumpAndSettle();

      expect(find.text('Import artist split rules'), findsNothing);
      expect(h.settings.store.read('library.artist_separators'), isNull);
      expect(h.scanner.plainRescans, 0);
    },
  );

  testWidgets('import rejects files larger than 1 MiB', (tester) async {
    final (h, picker) = await open(tester);
    picker.onOpen = (_) async =>
        const PickedDocument(name: 'huge.json', handle: '/tmp/huge.json');
    picker.files['/tmp/huge.json'] = Uint8List(maxSplitRulesFileBytes + 1);

    await tester.tap(byIconButton('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import from file'));
    await tester.pumpAndSettle();

    expect(picker.lastMaxBytes, maxSplitRulesFileBytes);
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
