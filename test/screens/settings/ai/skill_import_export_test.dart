import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/state/ai_skill_providers.dart';
import 'package:hilody/src/ai/state/skill_ops.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';
import 'package:hilody/src/platform/state/document_picker_provider.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/fake_document_picker.dart';
import '../../../support/memory_settings_store.dart';
import '../support/settings_host.dart';
import 'ai_settings_host.dart';
import 'ai_skills_host.dart';

const _importRow = 'Import from a file (.md)…';

/// A picker whose open dialog gives [bytes] as the file [name].
FakeDocumentPicker _file(List<int> bytes, {String name = 'a.md'}) {
  final picker = FakeDocumentPicker.inMemory();
  picker.files['h'] = Uint8List.fromList(bytes);
  picker.onOpen = (_) async => PickedDocument(name: name, handle: 'h');
  return picker;
}

FakeDocumentPicker _skill(String text) => _file(utf8.encode(text));

String _md({
  String front = 'name: "mix"\ndescription: "d"',
  String body = 'Do it.',
}) => '---\n$front\n---\n\n$body\n';

Future<SettingsHarness> _open(
  WidgetTester tester,
  SkillDb db,
  DocumentPicker picker, {
  String location = SettingsPaths.aiSkills,
  Size size = const Size(400, 4000),
  double textScale = 1,
  bool supported = true,
  List<Override> overrides = const [],
}) => openAiSettings(
  tester,
  location: location,
  size: size,
  textScale: textScale,
  overrides: [
    ...db.overrides,
    documentPickerProvider.overrideWithValue(picker),
    documentPickerSupportedProvider.overrideWithValue(supported),
    ...overrides,
  ],
);

Future<void> _tapImport(WidgetTester tester) async {
  await tester.tap(find.text(_importRow));
  await tester.pumpAndSettle();
}

Future<void> _confirm(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(FilledButton, 'Import'));
  await tester.pumpAndSettle();
}

/// The import of [picker] ends in a message holding [message], and stores
/// nothing.
Future<void> _refused(
  WidgetTester tester,
  FakeDocumentPicker picker,
  String message,
) async {
  final db = SkillDb();
  final h = await _open(tester, db, picker);
  await _tapImport(tester);
  expect(find.text('Could not import the skill'), findsOneWidget);
  expect(find.textContaining(message), findsOneWidget);
  await tester.tap(find.text('Close'));
  await tester.pumpAndSettle();
  expect(await db.stored(h), isEmpty);
}

/// An import that waits for [gate].
class _SlowImport implements SkillOps {
  _SlowImport(this.real, this.gate);

  final SkillOps real;
  final Completer<void> gate;

  @override
  Future<SkillDraft> importDraft(parsed) => real.importDraft(parsed);

  @override
  Future<SkillWrite> importSkill(SkillDraft draft) async {
    await gate.future;
    return real.importSkill(draft);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('a file is shown whole, then stored as shown', (tester) async {
    final db = SkillDb();
    final body = 'Sort {{queue}} and {{title}}.\n${'line\n' * 100}end';
    final picker = _file([
      0xEF, 0xBB, 0xBF, // BOM
      ...utf8.encode(
        _md(
          front:
              'name: "mix"\ndescription: "Words"\n'
              'allowed-tools: "get_queue list_sources web_search"',
          body: body,
        ),
      ),
    ]);
    final h = await _open(tester, db, picker);
    await _tapImport(tester);

    expect(find.text('Import the skill “Mix”?'), findsOneWidget);
    expect(find.textContaining('a.md · '), findsOneWidget);
    expect(find.text('Words'), findsOneWidget);
    expect(find.text(body), findsOneWidget);
    // A long text scrolls in its own box, so the rest stays in reach.
    final box = find.ancestor(
      of: find.text(body),
      matching: find.byType(SingleChildScrollView),
    );
    expect(tester.getSize(box.first).height, lessThanOrEqualTo(200));
    expect(find.text('{{queue}} · Queue'), findsOneWidget);
    expect(find.text('{{title}} · Now playing'), findsOneWidget);
    expect(find.textContaining('1 / 3 tools'), findsOneWidget);
    expect(find.text('web_search · not in Hilody'), findsOneWidget);
    expect(find.textContaining('cannot use any tool'), findsNothing);
    expect(find.textContaining('Hidden characters'), findsNothing);
    expect(picker.lastMaxBytes, 64 * 1024);
    expect(picker.openFilter!.extensions, ['md']);
    expect(await db.stored(h), isEmpty);

    await _confirm(tester);
    final skill = (await db.stored(h)).single;
    expect(skill.name, 'Mix');
    expect(skill.description, 'Words');
    expect(skill.instructions, body);
    expect(skill.tools, ['get_queue', 'list_sources', 'web_search']);
    expect(find.text('Imported “Mix”'), findsOneWidget);
    await tester.tap(find.widgetWithText(SnackBarAction, 'Edit'));
    await tester.pumpAndSettle();
    expect(
      h.router.routerDelegate.currentConfiguration.last.matchedLocation,
      SettingsPaths.aiSkill(skill.id),
    );
  });

  testWidgets('Cancel stores nothing', (tester) async {
    final db = SkillDb();
    final h = await _open(tester, db, _skill(_md()));
    await _tapImport(tester);
    expect(
      find.text('Every tool that is on', findRichText: true),
      findsNothing,
    );
    expect(find.textContaining('no allowed-tools line'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await db.stored(h), isEmpty);
  });

  testWidgets('no Hilody tool: no tool at all, and the dialog says so', (
    tester,
  ) async {
    final db = SkillDb();
    final h = await _open(
      tester,
      db,
      _skill(
        _md(front: 'name: "mix"\ndescription: "d"\nallowed-tools: Read Bash'),
      ),
    );
    await _tapImport(tester);
    expect(find.text('Read, Bash · not in Hilody'), findsOneWidget);
    expect(find.textContaining('cannot use any tool'), findsOneWidget);
    await _confirm(tester);
    expect((await db.stored(h)).single.tools, ['Read', 'Bash']);
  });

  testWidgets('hidden characters are removed, and the dialog says so', (
    tester,
  ) async {
    final db = SkillDb();
    final h = await _open(
      tester,
      db,
      _skill(_md(body: 'Do\u{E0041}\u202E it.')),
    );
    await _tapImport(tester);
    expect(find.text('Do it.'), findsOneWidget);
    expect(find.textContaining('Hidden characters'), findsOneWidget);
    await _confirm(tester);
    expect((await db.stored(h)).single.instructions, 'Do it.');
  });

  testWidgets('a taken 40-character name gets (2) inside the limit', (
    tester,
  ) async {
    final db = SkillDb();
    final name = 'N' * 40;
    await db.add(name.toLowerCase());
    final h = await _open(
      tester,
      db,
      _skill(_md(front: 'name: "$name"\ndescription: "d"')),
    );
    await _tapImport(tester);
    final stored = '${'N' * 36} (2)';
    expect(find.text('Import the skill “$stored”?'), findsOneWidget);
    expect(find.textContaining('already exists'), findsOneWidget);
    await _confirm(tester);
    expect([for (final s in await db.stored(h)) s.name], contains(stored));
  });

  testWidgets('a long description is cut, broken variables are imported', (
    tester,
  ) async {
    final db = SkillDb();
    final h = await _open(
      tester,
      db,
      _skill(
        _md(
          front: 'name: "mix"\ndescription: "${'d' * 1100}"',
          body: '{{weather}} {{input}}',
        ),
      ),
    );
    await _tapImport(tester);
    expect(find.textContaining('so it was cut'), findsOneWidget);
    expect(find.textContaining('{{weather}} · not in Hilody'), findsOneWidget);
    expect(find.textContaining('{{input}} · works in prompt'), findsOneWidget);
    await _confirm(tester);
    final skill = (await db.stored(h)).single;
    expect(skill.description.length, 1024);
    expect(find.textContaining('Variable {{'), findsOneWidget);
  });

  testWidgets('a variable of a tool that is off says so', (tester) async {
    final db = SkillDb();
    await openAiSettings(
      tester,
      location: SettingsPaths.aiSkills,
      store: MemorySettingsStore()..write('ai.tools.queue', false),
      overrides: [
        ...db.overrides,
        documentPickerProvider.overrideWithValue(
          _skill(_md(body: '{{queue}}')),
        ),
      ],
    );
    await _tapImport(tester);
    expect(find.text('{{queue}} · Queue (tool is off)'), findsOneWidget);
  });

  testWidgets('not UTF-8', (tester) async {
    await _refused(tester, _file([0x2D, 0xFF, 0xFE]), 'not UTF-8');
  });

  testWidgets('a NUL byte', (tester) async {
    await _refused(tester, _skill(_md(body: 'a\u0000b')), 'not UTF-8');
  });

  testWidgets('too large', (tester) async {
    await _refused(tester, _file(List.filled(70000, 65)), 'larger than 64 KB');
  });

  testWidgets('not an .md name', (tester) async {
    final picker = _file(utf8.encode(_md()), name: 'a.txt');
    await _refused(tester, picker, 'not an .md file');
    expect(picker.reads, 0);
  });

  testWidgets('no header', (tester) async {
    await _refused(tester, _skill('Do it.'), 'does not have the header');
  });

  testWidgets('a broken header names its line', (tester) async {
    await _refused(tester, _skill(_md(front: 'name "x"')), '(line 2)');
  });

  testWidgets('no description', (tester) async {
    await _refused(
      tester,
      _skill(_md(front: 'name: "mix"')),
      'no name or description',
    );
  });

  testWidgets('no name', (tester) async {
    await _refused(
      tester,
      _skill(_md(front: 'description: "d"')),
      'no name or description',
    );
  });

  testWidgets('no instructions', (tester) async {
    await _refused(tester, _skill(_md(body: '  ')), 'has no instructions');
  });

  testWidgets('8 001 characters are refused with the count', (tester) async {
    await _refused(tester, _skill(_md(body: 'a' * 8001)), '8,001 characters');
  });

  testWidgets('an unreadable file', (tester) async {
    final picker = _skill(_md())
      ..onRead = (_, _) async => const Err(DocumentError.unreadable);
    await _refused(tester, picker, 'Could not read');
  });

  testWidgets('the dialog of the system fails', (tester) async {
    final picker = FakeDocumentPicker.inMemory()
      ..onOpen = (_) async =>
          throw const DocumentPickerException(DocumentPickerFailure.failed);
    await _refused(tester, picker, 'Could not open the file dialog');
  });

  testWidgets('an unexpected failure ends in a message', (tester) async {
    final picker = _skill(_md())
      ..onRead = (_, _) async => throw StateError('disk');
    await _refused(tester, picker, 'The skill was not imported');
  });

  testWidgets('a failed insert never says imported', (tester) async {
    final db = SkillDb();
    final gate = Completer<void>();
    await _open(
      tester,
      db,
      _skill(_md()),
      overrides: [
        skillOpsProvider.overrideWith(
          (ref) => _SlowImport(SkillOps(ref.watch(aiSkillStoreProvider)), gate),
        ),
      ],
    );
    await _tapImport(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Import'));
    gate.completeError(StateError('disk'));
    await tester.pumpAndSettle();
    expect(find.text('Could not import the skill'), findsOneWidget);
    expect(find.textContaining('Imported'), findsNothing);
  });

  testWidgets('two taps on the row or on Import import once', (tester) async {
    final db = SkillDb();
    final picked = Completer<PickedDocument?>();
    final picker = _skill(_md())..onOpen = (_) => picked.future;
    final h = await _open(tester, db, picker);
    await _tapImport(tester);
    await _tapImport(tester);
    expect(picker.opens, 1);
    picked.complete(const PickedDocument(name: 'a.md', handle: 'h'));
    await tester.pumpAndSettle();
    final button = find.widgetWithText(FilledButton, 'Import');
    final press = tester.widget<FilledButton>(button).onPressed!;
    press();
    press();
    await tester.pumpAndSettle();
    expect(await db.stored(h), hasLength(1));
    expect(find.text(_importRow), findsOneWidget);
    // The gate is open again.
    await _tapImport(tester);
    expect(picker.opens, 2);
  });

  testWidgets('leaving while the import runs: stored whole, nothing said', (
    tester,
  ) async {
    final db = SkillDb();
    final gate = Completer<void>();
    final h = await _open(
      tester,
      db,
      _skill(_md()),
      overrides: [
        skillOpsProvider.overrideWith(
          (ref) => _SlowImport(SkillOps(ref.watch(aiSkillStoreProvider)), gate),
        ),
      ],
    );
    await _tapImport(tester);
    await _confirm(tester);
    h.router.go(SettingsPaths.ai);
    await tester.pumpAndSettle();
    gate.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(await db.stored(h), hasLength(1));
    expect(find.textContaining('Imported'), findsNothing);
  });

  testWidgets('leaving while the system dialog is open asks nothing', (
    tester,
  ) async {
    final db = SkillDb();
    final picked = Completer<PickedDocument?>();
    final picker = _skill(_md())..onOpen = (_) => picked.future;
    final h = await _open(tester, db, picker);
    await _tapImport(tester);
    h.router.go(SettingsPaths.ai);
    await tester.pumpAndSettle();
    picked.complete(const PickedDocument(name: 'a.md', handle: 'h'));
    await tester.pumpAndSettle();
    expect(picker.reads, 0);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('MIME types are asked on Android only', (tester) async {
    for (final platform in [TargetPlatform.android, TargetPlatform.linux]) {
      debugDefaultTargetPlatformOverride = platform;
      final picker = FakeDocumentPicker.inMemory()..onOpen = (_) async => null;
      await _open(tester, SkillDb(), picker);
      await _tapImport(tester);
      expect(
        picker.openFilter!.mimeTypes,
        platform == TargetPlatform.android
            ? ['text/markdown', 'text/x-markdown', 'text/plain']
            : isEmpty,
      );
      await tester.pumpWidget(const SizedBox());
    }
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('no file dialog on this device: no import row', (tester) async {
    await _open(tester, SkillDb(), FakeDocumentPicker(), supported: false);
    expect(find.text(_importRow), findsNothing);
  });

  testWidgets('320 wide at 200 % text: long texts, buttons on screen', (
    tester,
  ) async {
    await loadAppFont();
    await _open(
      tester,
      SkillDb(),
      _file(
        utf8.encode(
          _md(
            front:
                'name: "${'W' * 40}"\ndescription: "${'W' * 1024}"\n'
                'allowed-tools: ${'W' * 64}',
            body: 'W' * 8000,
          ),
        ),
        name: '${'W' * 200}.md',
      ),
      size: const Size(320, 640),
      textScale: 2,
    );
    await tester.ensureVisible(find.text(_importRow));
    await tester.pumpAndSettle();
    await _tapImport(tester);
    expect(tester.takeException(), isNull);
    final button = find.widgetWithText(FilledButton, 'Import');
    expect(tester.getRect(button).bottom, lessThanOrEqualTo(640));
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
