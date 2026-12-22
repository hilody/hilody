import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/fonts/domain/app_font.dart';
import 'package:hilody/src/fonts/data/custom_font_store.dart';
import 'package:hilody/src/fonts/data/font_registrar.dart';
import 'package:hilody/src/fonts/data/font_storage.dart';
import 'package:hilody/src/fonts/domain/custom_font.dart';
import 'package:hilody/src/fonts/state/custom_fonts.dart';
import 'package:hilody/src/fonts/state/font_providers.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';
import 'package:hilody/src/platform/state/document_picker_provider.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/ui/appearance/fonts/font_choice_row.dart';
import 'package:material_ui/material_ui.dart';

import '../../../fonts/support/font_bytes.dart';
import '../../../support/async_settle.dart';
import '../../../support/fake_document_picker.dart';
import '../../../support/icon_button_finders.dart';
import '../support/settings_host.dart';
import '../../../support/test_app_paths.dart';

final _notFont = find.text('This file is not a .ttf or .otf font.');

PickedDocument _doc(String name) =>
    PickedDocument(name: name, handle: '/x/$name', localPath: '/x/$name');

/// A delete that ends when the test says so.
class _HeldStore extends CustomFontStore {
  _HeldStore(super.storage, this.gate);

  final Completer<void> gate;

  @override
  Future<void> delete(String id) => gate.future;
}

void main() {
  late Directory tmp;
  late FontStorage storage;
  late FakeDocumentPicker picker;
  // What the picker returns; each test sets what it needs.
  PickedDocument? doc;
  Result<Uint8List, DocumentError> content = const Err(
    DocumentError.unreadable,
  );
  Object? failure;
  late List<String> registered;
  late Map<String, Completer<void>> gates;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('custom_fonts_block');
    storage = FontStorage(TestAppPaths.single(tmp));
    doc = null;
    content = const Err(DocumentError.unreadable);
    failure = null;
    picker = FakeDocumentPicker()
      ..onOpen = (_) async {
        final f = failure;
        if (f != null) throw f;
        return doc;
      }
      ..onRead = (_, _) async => content;
    registered = [];
    gates = {};
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  /// Real file IO needs real time. With [until], waits for that outcome (the
  /// real event loop runs, no fake time moves); without it, runs a fixed
  /// budget, for outcomes that show nothing (a cancel, a refused delete).
  Future<void> settle(
    WidgetTester tester, {
    bool Function()? until,
    String what = 'the outcome',
  }) async {
    if (until != null) {
      await pumpUntil(tester, until, what: what);
      await tester.pumpAndSettle();
      return;
    }
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        // reuse-ok: test-real-sleep: negative-wait: nothing is shown on this path, so a fixed budget of real time lets any wrong change land before the check
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pumpAndSettle();
    }
  }

  Future<List<CustomFont>> seed(WidgetTester tester, List<String> names) async {
    final fonts = <CustomFont>[];
    await tester.runAsync(() async {
      final store = CustomFontStore(storage);
      for (final n in names) {
        fonts.add(
          await store.importBytes(
            '$n.ttf',
            ttf([(platform: 3, id: 1, text: n)]),
          ),
        );
      }
    });
    return fonts;
  }

  Future<SettingsHarness> pump(
    WidgetTester tester, {
    Size size = const Size(400, 900),
    Map<String, Object?> settings = const {},
    CustomFontStore? store,
  }) async {
    final registrar = FontRegistrar(
      registrar: (family, _) async {
        registered.add(family);
        await gates[family]?.future;
      },
    );
    return pumpSettings(
      tester,
      location: SettingsPaths.fonts,
      size: size,
      scaffold: true,
      overrides: [
        fontStorageProvider.overrideWithValue(storage),
        if (store != null) customFontStoreProvider.overrideWithValue(store),
        fontLoaderProvider.overrideWithValue(registrar),
        documentPickerProvider.overrideWithValue(picker),
      ],
    );
  }

  /// Imports through the consent dialog. [outcome] is what the import shows
  /// when it ends (a note); it must be absent before the tap, and the wait
  /// ends when it is on screen. Without it the wait is a fixed budget.
  Future<void> importThroughDialog(
    WidgetTester tester, {
    Finder? outcome,
  }) async {
    await tester.tap(find.text('Import font'));
    await tester.pumpAndSettle();
    if (outcome != null) expect(outcome, findsNothing);
    await tester.tap(find.text('Choose file…'));
    await settle(
      tester,
      until: outcome == null ? null : () => outcome.evaluate().isNotEmpty,
      what: 'the import outcome',
    );
  }

  Finder row(String name) =>
      find.ancestor(of: find.text(name), matching: find.byType(FontChoiceRow));

  testWidgets('shows the block with its hint and the import row', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Custom'), findsOneWidget);
    expect(find.text('Import font'), findsOneWidget);
    expect(find.byType(FontChoiceRow), findsNWidgets(3 + 7));
  });

  testWidgets('desktop import row opens a dialog and says so', (tester) async {
    await pump(tester, size: const Size(1400, 900));
    expect(find.text('Import font…'), findsOneWidget);
  });

  testWidgets('cancelling the consent dialog never opens the picker', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Import font'));
    await tester.pumpAndSettle();
    expect(find.text('Import font'), findsNWidgets(2)); // row + dialog title
    expect(
      find.textContaining('Only import fonts you have the right to use'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(picker.opens, 0);
  });

  testWidgets('cancelling the file dialog changes nothing', (tester) async {
    await pump(tester);
    await importThroughDialog(tester);
    expect(picker.opens, 1);
    expect(find.byType(SnackBar), findsNothing);
    expect(storage.customDir.existsSync(), isFalse);
  });

  testWidgets('a good file is listed, announced and not applied', (
    tester,
  ) async {
    final h = await pump(tester);
    doc = _doc('Whatever.ttf');
    content = Ok(nunitoBytes());
    await importThroughDialog(
      tester,
      outcome: find.text('Imported “Nunito” · tap to use'),
    );
    expect(find.text('Imported “Nunito” · tap to use'), findsOneWidget);
    expect(row('Nunito'), findsOneWidget);
    expect(h.container.read(customFontsProvider), hasLength(1));
    expect(h.store.read('app.font'), isNull);
  });

  testWidgets('the same file twice is listed once', (tester) async {
    await pump(tester);
    doc = _doc('a.ttf');
    content = Ok(nunitoBytes());
    await importThroughDialog(
      tester,
      outcome: find.text('Imported “Nunito” · tap to use'),
    );
    // Let the first announcement time out, so the second one is a new event.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await importThroughDialog(
      tester,
      outcome: find.text('Imported “Nunito” · tap to use'),
    );
    expect(find.text('Imported “Nunito” · tap to use'), findsOneWidget);
    expect(find.byType(FontChoiceRow), findsNWidgets(3 + 1 + 7));
  });

  testWidgets('a file over the limit says so and keeps nothing', (
    tester,
  ) async {
    await pump(tester);
    doc = _doc('big.ttf');
    content = const Err(DocumentError.tooLarge);
    await importThroughDialog(
      tester,
      outcome: find.text('The font file is too large (20 MB at most).'),
    );
    expect(
      find.text('The font file is too large (20 MB at most).'),
      findsOneWidget,
    );
    expect(storage.customDir.existsSync(), isFalse);
  });

  testWidgets('a file that is not a font says so and keeps nothing', (
    tester,
  ) async {
    await pump(tester);
    doc = _doc('fake.ttf');
    content = Ok(Uint8List.fromList(List.filled(100, 7)));
    await importThroughDialog(tester, outcome: _notFont);
    expect(find.text('This file is not a .ttf or .otf font.'), findsOneWidget);
    expect(storage.customDir.existsSync(), isFalse);
  });

  testWidgets('an unreadable file and a wrong extension give the same note', (
    tester,
  ) async {
    await pump(tester);
    doc = _doc('a.ttf');
    content = const Err(DocumentError.unreadable);
    await importThroughDialog(tester, outcome: _notFont);
    expect(find.text('This file is not a .ttf or .otf font.'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    doc = _doc('notes.txt');
    content = Ok(nunitoBytes());
    await importThroughDialog(tester, outcome: _notFont);
    expect(find.text('This file is not a .ttf or .otf font.'), findsOneWidget);
    expect(storage.customDir.existsSync(), isFalse);
  });

  testWidgets('a failing file dialog is reported, nothing is kept', (
    tester,
  ) async {
    await pump(tester);
    failure = const DocumentPickerException(DocumentPickerFailure.unavailable);
    await importThroughDialog(tester, outcome: _notFont);
    expect(find.text('This file is not a .ttf or .otf font.'), findsOneWidget);
  });

  testWidgets('deleting asks first; cancel keeps the font', (tester) async {
    await seed(tester, ['Alpha']);
    await pump(tester);
    await tester.tap(byIconButton('Delete Alpha'));
    await tester.pumpAndSettle();
    expect(find.text('Delete the font “Alpha”?'), findsOneWidget);
    expect(
      find.text(
        'The imported font file is deleted from Hilody. To use it again you have to import it again.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(row('Alpha'), findsOneWidget);
  });

  testWidgets('a delete that fails on disk shows no success note', (
    tester,
  ) async {
    final fonts = await seed(tester, ['Alpha']);
    final dir = '${storage.customDir.path}/${fonts.single.id}';
    await pump(tester);
    Process.runSync('chmod', ['555', dir]);
    addTearDown(() => Process.runSync('chmod', ['755', dir]));
    await tester.tap(byIconButton('Delete Alpha'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await settle(tester);
    expect(find.text('Font deleted'), findsNothing);
    expect(find.text("Couldn't delete the font Alpha"), findsOneWidget);
    expect(row('Alpha'), findsOneWidget);
  }, skip: Process.runSync('id', ['-u']).stdout.toString().trim() == '0');

  /// Takes the whole app away, then lets the work still in flight end.
  Future<void> closeApp(WidgetTester tester, {void Function()? then}) async {
    await tester.pumpWidget(const SizedBox());
    then?.call();
    await settle(tester);
    expect(tester.takeException(), isNull);
  }

  for (final fails in [false, true]) {
    testWidgets(
      'closing the app during a delete that ${fails ? 'fails' : 'works'} '
      'throws nothing',
      (tester) async {
        final fonts = await seed(tester, ['Alpha']);
        final held = Completer<void>();
        await pump(tester, store: _HeldStore(storage, held));
        await tester.tap(byIconButton('Delete Alpha'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        await closeApp(
          tester,
          then: () => fails
              ? held.completeError(FontDeleteException(fonts.single.id, 'x'))
              : held.complete(),
        );
      },
    );
  }

  testWidgets('closing the app during an import throws nothing', (
    tester,
  ) async {
    final read = Completer<Result<Uint8List, DocumentError>>();
    picker.onRead = (_, _) => read.future;
    doc = _doc('big.ttf');
    await pump(tester);
    await importThroughDialog(tester);
    await closeApp(
      tester,
      then: () => read.complete(const Err(DocumentError.tooLarge)),
    );
  });

  testWidgets('confirming deletes the font and its folder', (tester) async {
    final fonts = await seed(tester, ['Alpha', 'Beta']);
    await pump(tester);
    await tester.tap(byIconButton('Delete Alpha'));
    await tester.pumpAndSettle();
    expect(find.text('Font deleted'), findsNothing);
    await tester.tap(find.text('Delete'));
    await settle(
      tester,
      until: () => find.text('Font deleted').evaluate().isNotEmpty,
      what: 'the delete note',
    );
    expect(find.text('Font deleted'), findsOneWidget);
    expect(row('Alpha'), findsNothing);
    expect(row('Beta'), findsOneWidget);
    expect(
      Directory('${storage.customDir.path}/${fonts.first.id}').existsSync(),
      isFalse,
    );
  });

  testWidgets('the font in use shows a tick and has no delete button', (
    tester,
  ) async {
    await seed(tester, ['Alpha', 'Beta']);
    final h = await pump(tester);
    expect(byIconButton('Delete Alpha'), findsOneWidget);
    expect(find.text('Font changed'), findsNothing);
    await tester.tap(row('Alpha'));
    await settle(
      tester,
      until: () => find.text('Font changed').evaluate().isNotEmpty,
      what: 'the font-changed note',
    );
    expect(find.text('Font changed'), findsOneWidget);
    expect(byIconButton('Delete Alpha'), findsNothing);
    expect(byIconButton('Delete Beta'), findsOneWidget);
    final fonts = h.container.read(customFontsProvider);
    expect(h.container.read(activeFontIdProvider), fonts.first.id);
    expect(
      () =>
          h.container.read(customFontsProvider.notifier).delete(fonts.first.id),
      throwsStateError,
    );
  });

  testWidgets('rows are sorted by name, ignoring case', (tester) async {
    await seed(tester, ['beta', 'Alpha', 'Charlie']);
    await pump(tester);
    final titles = [
      for (final r in tester.widgetList<FontChoiceRow>(
        find.byType(FontChoiceRow),
      ))
        r.title,
    ];
    final custom = titles.where(
      (t) => ['Alpha', 'beta', 'Charlie'].contains(t),
    );
    expect(custom, ['Alpha', 'beta', 'Charlie']);
  });

  testWidgets('every imported font loads at once and draws in its face', (
    tester,
  ) async {
    final fonts = await seed(tester, ['Alpha', 'Beta']);
    gates = {for (final f in fonts) f.id: Completer<void>()};
    expect(registered, isEmpty);
    await pump(tester);
    await settle(
      tester,
      until: () => registered.length >= fonts.length,
      what: 'both font loads started',
    );
    // Both loads started before either finished.
    expect(registered, unorderedEquals(fonts.map((f) => f.id)));
    FontChoiceRow rowOf(String n) => tester.widget<FontChoiceRow>(row(n));
    expect(rowOf('Alpha').family, isNull);
    gates[fonts.first.id]!.complete();
    await tester.pumpAndSettle();
    expect(rowOf('Alpha').family, fonts.first.id);
    expect(rowOf('Beta').family, isNull);
  });

  testWidgets('a font that fails to load keeps the app font in its row', (
    tester,
  ) async {
    final fonts = await seed(tester, ['Alpha']);
    final failing = Completer<void>();
    failing.future.ignore();
    failing.completeError(StateError('x'));
    gates = {fonts.single.id: failing};
    expect(registered, isEmpty);
    await pump(tester);
    await settle(
      tester,
      until: () => registered.isNotEmpty,
      what: 'the font load started',
    );
    expect(tester.widget<FontChoiceRow>(row('Alpha')).family, isNull);
    expect(find.text('Alpha'), findsOneWidget);
  });
}
