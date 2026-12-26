import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/skills/skill_validation.dart';
import 'package:hilody/src/ai/state/ai_skill_providers.dart';
import 'package:hilody/src/ai/state/skill_ops.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';
import 'package:hilody/src/platform/state/document_picker_provider.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../plugins/fixtures/zip_builders.dart';
import '../../../support/async_settle.dart';
import '../../../support/fake_document_picker.dart';
import '../../../support/memory_settings_store.dart';
import '../support/settings_host.dart';
import 'ai_settings_host.dart';
import 'ai_skills_host.dart';

const _importRow = 'Import from a file (.md, .zip)…';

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
  bool shell = false,
  List<Override> overrides = const [],
}) => openAiSettings(
  tester,
  location: location,
  size: size,
  textScale: textScale,
  shell: shell,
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

/// The zip is read in another isolate, which runs on real time.
Future<void> _tapImportZip(WidgetTester tester) async {
  await tester.tap(find.text(_importRow));
  await pumpUntil(
    tester,
    () => find.byType(AlertDialog).evaluate().isNotEmpty,
    what: 'the dialog',
  );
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

/// Answers every write with [answer].
class _Answer implements SkillOps {
  _Answer(this.real, this.answer);

  final SkillOps real;
  final SkillWrite answer;

  @override
  Future<SkillDraft> importDraft(parsed) => real.importDraft(parsed);

  @override
  Future<SkillWrite> importSkill(SkillDraft draft) async => answer;

  @override
  Future<SkillWrite> edit(
    String id,
    SkillDraft draft, {
    required int expectedUpdatedAt,
  }) async => answer;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Override _answer(SkillWrite answer) => skillOpsProvider.overrideWith(
  (ref) => _Answer(SkillOps(ref.watch(aiSkillStoreProvider)), answer),
);

/// The iOS picker, which saves a complete file through its own dialog.
class _IosPicker extends FakeDocumentPicker {
  _IosPicker(this.save) : super.inMemory();

  final DocumentExport save;

  @override
  DocumentExport get exportDocument => save;
}

const _exportRow = 'Export to a file…';

/// A save dialog that gives the suggested name; [exists] as on Linux.
FakeDocumentPicker _saver({bool exists = false}) =>
    FakeDocumentPicker.inMemory()
      ..onCreate = (name, _) async =>
          SaveTarget(name: name, handle: name, exists: exists);

/// Exports the only skill of the list from its menu.
Future<void> _export(WidgetTester tester) async {
  await tester.tap(find.byType(KMoreButton));
  await tester.pumpAndSettle();
  await tester.tap(find.text(_exportRow));
  await tester.pumpAndSettle();
}

/// The editor row, which is off when it has no tap.
bool _rowEnabled(WidgetTester tester) => tester
    .widget<SetupRowFrame>(find.widgetWithText(SetupRowFrame, _exportRow))
    .enabled;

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
    expect(picker.openFilter!.extensions, ['md', 'zip']);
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
    await _refused(tester, picker, 'not an .md or .zip file');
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

  testWidgets('long variable names and lists cannot push the tools away', (
    tester,
  ) async {
    final db = SkillDb();
    final long = 'a\n\nTools\n${'z' * 3000}';
    final many = [for (var i = 0; i < 200; i++) '{{v$i}}'].join(' ');
    final names = [for (var i = 0; i < 60; i++) 't_${i}_${'w' * 40}'];
    await _open(
      tester,
      db,
      _skill(
        _md(
          front:
              'name: "mix"\ndescription: "d"\n'
              'allowed-tools: ${names.join(' ')}',
          body: '{{$long}} $many',
        ),
      ),
    );
    await _tapImport(tester);
    final shown = '{{${shortVariableName(long)}}}';
    expect(shown, startsWith('{{a Tools z'));
    final line = find.textContaining('$shown · not in Hilody');
    expect(line, findsOneWidget);
    for (final text in [line, find.textContaining(names.last).last]) {
      final box = find.ancestor(of: text, matching: find.byType(Scrollbar));
      expect(tester.getSize(box.first).height, lessThanOrEqualTo(200));
    }
    expect(find.text('60 names not in Hilody'), findsOneWidget);
    // Said once: by the box, not by the text above it too.
    for (final label in [
      'Variables in the instructions',
      '60 names not in Hilody',
    ]) {
      expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
    }

    await _confirm(tester);
    final row = tester.widget<Text>(find.textContaining('Variable {{'));
    expect(row.data, contains('$shown '));
    expect(row.maxLines, 2);
    expect(row.overflow, TextOverflow.ellipsis);
    await tester.tap(find.text('Mix'));
    await tester.pumpAndSettle();
    final error = tester.widget<Text>(find.textContaining('{{a Tools z').first);
    expect(error.data, contains(shown));
    expect(error.data!.length, lessThan(600));
    expect(error.data, isNot(contains('\n')));
  });

  testWidgets('the instructions box takes Tab and scrolls by keys', (
    tester,
  ) async {
    final body = 'Start.\n${'\n' * 60}End.';
    await _open(tester, SkillDb(), _skill(_md(body: body)));
    await _tapImport(tester);
    final box = find
        .ancestor(of: find.text(body), matching: find.byType(Scrollbar))
        .first;
    expect(tester.widget<Scrollbar>(box).thumbVisibility, isTrue);
    expect(find.bySemanticsLabel('Skill instructions'), findsOneWidget);
    final position = tester.widget<Scrollbar>(box).controller!.position;
    KFocusRing ring() => tester.widget<KFocusRing>(
      find.ancestor(of: box, matching: find.byType(KFocusRing)).first,
    );
    expect(ring().focused, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(ring().focused, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    final paged = position.pixels;
    expect(paged, greaterThan(100));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    expect(position.pixels, paged + 40);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    expect(position.pixels, 0);
  });

  testWidgets('Tab takes the boxes in order, then the buttons', (tester) async {
    await _open(
      tester,
      SkillDb(),
      _skill(
        _md(
          front:
              'name: "mix"\ndescription: "${'d ' * 500}"\n'
              'allowed-tools: nope',
          body: 'Start {{x}}',
        ),
      ),
      size: const Size(600, 500),
    );
    await tester.ensureVisible(find.text(_importRow));
    await tester.pumpAndSettle();
    await _tapImport(tester);
    final stops = <String>[];
    for (var i = 0; i < 6; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final focus = find.byElementPredicate(
        (e) => e == FocusManager.instance.primaryFocus!.context,
      );
      stops.add(
        tester
            .widgetList<RichText>(
              find.descendant(of: focus, matching: find.byType(RichText)),
            )
            .map((t) => t.text.toPlainText())
            .followedBy(
              tester
                  .widgetList<SelectableText>(
                    find.descendant(
                      of: focus,
                      matching: find.byType(SelectableText),
                    ),
                  )
                  .map((t) => t.data!),
            )
            .first
            .split(' ')
            .first,
      );
    }
    expect(stops, ['Start', '{{x}}', 'nope', 'Cancel', 'Import', 'Start']);
  });

  testWidgets('Shift with the arrows selects text in the instructions', (
    tester,
  ) async {
    final body = List.filled(40, 'line of text').join('\n');
    await _open(tester, SkillDb(), _skill(_md(body: body)));
    await _tapImport(tester);
    await tester.tapAt(
      tester.getTopLeft(find.byType(SelectableText)) + const Offset(20, 5),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    final selection = tester
        .state<EditableTextState>(find.byType(EditableText).last)
        .textEditingValue
        .selection;
    expect(selection.end - selection.start, 'line of text\n'.length);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('one scroll bar a box, off its text, ring clear of it', (
    tester,
  ) async {
    final long = 'z' * 60;
    await _open(
      tester,
      SkillDb(),
      _skill(_md(body: '{{${long}1}} {{${long}2}}')),
    );
    await _tapImport(tester);
    // Two names cut to the same text are still two lines.
    final lines = find.textContaining('…}} · not in Hilody');
    expect(lines, findsNWidgets(2));
    final box = find
        .ancestor(of: lines, matching: find.byType(Scrollbar))
        .first;
    final ring = find
        .ancestor(of: box, matching: find.byType(KFocusRing))
        .first;
    expect(
      find.descendant(of: ring, matching: find.bySubtype<RawScrollbar>()),
      findsOneWidget,
    );
    expect(
      tester.getRect(lines.first).right,
      lessThanOrEqualTo(tester.getRect(box).right - 4),
    );
    expect(tester.widget<KFocusRing>(ring).inset, greaterThanOrEqualTo(2));
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('the dialog body scrolls by keys', (tester) async {
    await _open(
      tester,
      SkillDb(),
      _skill(_md(front: 'name: "mix"\ndescription: "${'d ' * 500}"')),
      size: const Size(600, 500),
    );
    await tester.ensureVisible(find.text(_importRow));
    await tester.pumpAndSettle();
    await _tapImport(tester);
    final position = Scrollable.of(tester.element(find.text('Description')))
        .position;
    expect(position.pixels, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    expect(position.pixels, greaterThan(0));
  });

  testWidgets('Edit on the message asks an unsaved editor first', (
    tester,
  ) async {
    await _open(tester, SkillDb(), _skill(_md()));
    await _tapImport(tester);
    await _confirm(tester);
    await tester.tap(find.text('New skill'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Typed');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SnackBarAction, 'Edit'));
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('Typed'), findsOneWidget);
  });

  testWidgets('a write the store refuses never says imported', (tester) async {
    for (final (answer, message) in [
      (const SkillNameTaken(), 'added meanwhile'),
      (const SkillInvalid([]), 'The skill was not imported'),
    ]) {
      await _open(
        tester,
        SkillDb(),
        _skill(_md()),
        overrides: [_answer(answer)],
      );
      await _tapImport(tester);
      await _confirm(tester);
      expect(find.textContaining(message), findsOneWidget);
      expect(find.textContaining('Imported'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the file name is shown without hidden characters', (
    tester,
  ) async {
    final picker = _file(utf8.encode(_md()), name: 'a\u202Eb.md');
    await _open(tester, SkillDb(), picker);
    await _tapImport(tester);
    expect(find.textContaining('ab.md · '), findsOneWidget);
  });

  testWidgets('a variable used often has one line', (tester) async {
    await _open(
      tester,
      SkillDb(),
      _skill(_md(body: '{{title}} {{title}} {{nope}} {{nope}}')),
    );
    await _tapImport(tester);
    expect(find.text('{{title}} · Now playing'), findsOneWidget);
    expect(find.textContaining('{{nope}} · not in Hilody'), findsOneWidget);
  });

  testWidgets('a system dialog already open is silent', (tester) async {
    Never busy() =>
        throw const DocumentPickerException(DocumentPickerFailure.busy);
    final db = SkillDb();
    await db.add('Mix');
    final picker = FakeDocumentPicker.inMemory()
      ..onOpen = ((_) async => busy())
      ..onCreate = (_, _) async => busy();
    await _open(tester, db, picker);
    await _tapImport(tester);
    expect(find.byType(AlertDialog), findsNothing);
    await _export(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(picker.opens, 1);
  });

  testWidgets('iOS: the export is done, cancelled or failed', (tester) async {
    for (final (save, said) in <(DocumentExport, String?)>[
      ((_, _) async => 'mix.md', 'Exported “Mix”'),
      ((_, _) async => null, null),
      (
        (_, _) async =>
            throw const DocumentPickerException(DocumentPickerFailure.failed),
        'did not open',
      ),
    ]) {
      final db = SkillDb();
      await db.add('Mix');
      await _open(tester, db, _IosPicker(save));
      await _export(tester);
      expect(
        find.byType(SnackBar),
        said == null ? findsNothing : findsOneWidget,
      );
      if (said != null) expect(find.textContaining(said), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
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
            ? [
                'text/markdown',
                'text/x-markdown',
                'text/plain',
                'application/zip',
                'application/x-zip-compressed',
              ]
            : isEmpty,
      );
      await tester.pumpWidget(const SizedBox());
    }
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('a zip is shown as its SKILL.md, then stored', (tester) async {
    final db = SkillDb();
    final picker = _file(
      buildZip({'mix/SKILL.md': _md(), 'mix/LICENSE.txt': 'x'}),
      name: 'Mix.ZIP',
    );
    final h = await _open(tester, db, picker);
    await _tapImportZip(tester);

    expect(picker.lastMaxBytes, 1024 * 1024);
    expect(find.text('Import the skill “Mix”?'), findsOneWidget);
    expect(find.textContaining('Mix.ZIP · '), findsOneWidget);
    expect(find.text('d'), findsOneWidget);
    expect(find.textContaining('holds 1 other file.'), findsOneWidget);
    await _confirm(tester);
    expect((await db.stored(h)).single.name, 'Mix');
  });

  testWidgets('a zip that is refused says why and stores nothing', (
    tester,
  ) async {
    for (final (bytes, said) in <(List<int>, String)>[
      (buildZip({'SKILL.md': _md(), 'run.py': 'x'}), 'holds code (run.py)'),
      (buildZip({'a.txt': 'x'}), 'has no SKILL.md'),
      (buildZip({'SKILL.md': Uint8List(64 * 1024 + 1)}), 'is too large'),
      (Uint8List(1024 * 1024 + 1), 'is too large'),
      (utf8.encode('not a zip'), 'Could not read the zip'),
    ]) {
      final db = SkillDb();
      final h = await _open(tester, db, _file(bytes, name: 'a.zip'));
      await _tapImportZip(tester);
      expect(find.textContaining(said), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(await db.stored(h), isEmpty);
      await tester.pumpWidget(const SizedBox());
    }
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

  testWidgets('an exported file imports back as the same skill', (
    tester,
  ) async {
    for (final tools in [
      null,
      <String>[],
      ['get_queue', 'web_search'],
    ]) {
      final db = SkillDb();
      await db.add(
        'Nhạc "tối": #1',
        description: 'Một dòng: [x]',
        instructions: '\n---\nDo {{queue}}.\n\n',
        tools: tools,
      );
      final picker = _saver();
      final h = await _open(tester, db, picker);
      await _export(tester);
      expect(picker.suggestedName, 'nhac-toi-1.md');
      expect(picker.createFilter!.extensions, ['md']);
      expect(find.text('Exported “Nhạc "tối": #1”'), findsOneWidget);
      final before = (await db.stored(h)).single;
      await tester.pumpWidget(const SizedBox());

      final copy = SkillDb();
      final h2 = await _open(tester, copy, _skill(picker.lastText!));
      await _tapImport(tester);
      await _confirm(tester);
      final after = (await copy.stored(h2)).single;
      expect(after.name, before.name);
      expect(after.description, before.description);
      expect(after.instructions, before.instructions);
      expect(after.tools, before.tools);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('an existing file is replaced only after the question', (
    tester,
  ) async {
    final db = SkillDb();
    await db.add('Mix');
    final picker = _saver(exists: true);
    await _open(tester, db, picker);
    await _export(tester);
    expect(find.text('Replace “mix.md”?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(picker.writes, isEmpty);
    expect(find.textContaining('Exported'), findsNothing);
    await _export(tester);
    await tester.tap(find.text('Replace'));
    await tester.pumpAndSettle();
    expect(picker.writes, hasLength(1));
    expect(picker.discarded, isEmpty);
    expect(find.text('Exported “Mix”'), findsOneWidget);
  });

  testWidgets('a failed write is said and the empty document dropped', (
    tester,
  ) async {
    final db = SkillDb();
    await db.add('Mix');
    final picker = _saver()..writeResult = const Err(DocumentError.unwritable);
    await _open(tester, db, picker);
    await _export(tester);
    expect(find.textContaining('cannot write to this folder'), findsOneWidget);
    expect(find.textContaining('Exported'), findsNothing);
    expect(picker.discarded, hasLength(1));
  });

  testWidgets('an unexpected write failure: a dialog, and dropped', (
    tester,
  ) async {
    final db = SkillDb();
    await db.add('Mix');
    final picker = _saver()..writeThrows = StateError('disk');
    await _open(tester, db, picker);
    await _export(tester);
    expect(find.text('Could not export the skill'), findsOneWidget);
    expect(picker.discarded, hasLength(1));
  });

  testWidgets('the save dialog fails', (tester) async {
    final db = SkillDb();
    await db.add('Mix');
    final picker = FakeDocumentPicker.inMemory()
      ..onCreate = (_, _) async =>
          throw const DocumentPickerException(DocumentPickerFailure.failed);
    await _open(tester, db, picker);
    await _export(tester);
    expect(find.textContaining('did not open'), findsOneWidget);
  });

  testWidgets('a cancelled save dialog: nothing', (tester) async {
    final db = SkillDb();
    await db.add('Mix');
    final picker = FakeDocumentPicker.inMemory()
      ..onCreate = (_, _) async => null;
    await _open(tester, db, picker);
    await _export(tester);
    expect(picker.writes, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('one export at a time', (tester) async {
    final db = SkillDb();
    await db.add('Mix');
    final picked = Completer<SaveTarget?>();
    var dialogs = 0;
    final picker = FakeDocumentPicker.inMemory()
      ..onCreate = (_, _) {
        dialogs++;
        return picked.future;
      };
    await _open(tester, db, picker);
    await _export(tester);
    await _export(tester);
    expect(dialogs, 1);
    picked.complete(null);
    await tester.pumpAndSettle();
  });

  testWidgets('leaving while the save dialog is open: no question, no write', (
    tester,
  ) async {
    final db = SkillDb();
    await db.add('Mix');
    final picked = Completer<SaveTarget?>();
    final picker = FakeDocumentPicker.inMemory()
      ..onCreate = (_, _) => picked.future;
    final h = await _open(tester, db, picker);
    await _export(tester);
    h.router.go(SettingsPaths.ai);
    await tester.pumpAndSettle();
    picked.complete(
      const SaveTarget(name: 'mix.md', handle: 'm', exists: true),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(AlertDialog), findsNothing);
    expect(picker.writes, isEmpty);
  });

  testWidgets('a menu left open after its page does nothing', (tester) async {
    final db = SkillDb();
    await db.add('Mix');
    final picker = FakeDocumentPicker.inMemory();
    final h = await _open(tester, db, picker, shell: true);
    await tester.tap(find.byType(KMoreButton));
    await tester.pumpAndSettle();
    h.router.go(SettingsPaths.ai);
    await tester.pumpAndSettle();
    await tester.tap(find.text(_exportRow));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(picker.writes, isEmpty);
  });

  testWidgets('the replace question left open after its page writes nothing', (
    tester,
  ) async {
    final db = SkillDb();
    await db.add('Mix');
    final picker = _saver(exists: true);
    final h = await _open(tester, db, picker, shell: true);
    await _export(tester);
    h.router.go(SettingsPaths.ai);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Replace'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(picker.writes, isEmpty);
  });

  testWidgets('no file dialog on this device: no export entry', (tester) async {
    final db = SkillDb();
    final id = await db.add('Mix');
    await _open(tester, db, FakeDocumentPicker(), supported: false);
    await tester.tap(find.byType(KMoreButton));
    await tester.pumpAndSettle();
    expect(find.text(_exportRow), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await _open(
      tester,
      db,
      FakeDocumentPicker(),
      supported: false,
      location: SettingsPaths.aiSkill(id),
    );
    expect(find.text('Duplicate'), findsOneWidget);
    expect(find.text(_exportRow), findsNothing);
  });

  testWidgets('the editor exports what is on screen and stays unsaved', (
    tester,
  ) async {
    final db = SkillDb();
    final id = await db.add('Mix');
    final picker = _saver();
    final h = await _open(
      tester,
      db,
      picker,
      location: SettingsPaths.aiSkill(id),
    );
    await tester.enterText(find.byType(TextField).first, '  Typed  ');
    await tester.pumpAndSettle();
    await tester.tap(find.text(_exportRow));
    await tester.pumpAndSettle();
    expect(picker.suggestedName, 'typed.md');
    expect(picker.lastText, contains('hilody-display-name: "Typed"'));
    expect(find.text('Exported “Typed”'), findsOneWidget);
    expect((await db.stored(h)).single.name, 'Mix');
    // The message covers the footer.
    await tester.pumpAndSettle(const Duration(seconds: 6));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
  });

  testWidgets('the editor row is off while Save would be', (tester) async {
    final db = SkillDb();
    final id = await db.add('Mix');
    await _open(
      tester,
      db,
      FakeDocumentPicker(),
      location: SettingsPaths.aiSkill(id),
    );
    expect(_rowEnabled(tester), isTrue);
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pumpAndSettle();
    expect(_rowEnabled(tester), isFalse);
  });

  testWidgets('the editor exports the tool scope and cleaned text', (
    tester,
  ) async {
    final db = SkillDb();
    final id = await db.add('Mix', tools: ['get_queue']);
    final picker = _saver();
    await _open(tester, db, picker, location: SettingsPaths.aiSkill(id));
    await tester.enterText(find.byType(TextField).at(1), ' De\u202Esc ');
    await tester.enterText(find.byType(TextField).at(2), 'Do\u202E it.');
    await tester.pumpAndSettle();
    await tester.tap(find.text(_exportRow));
    await tester.pumpAndSettle();
    expect(picker.lastText, contains('description: "Desc"\n'));
    expect(picker.lastText, contains('allowed-tools: "get_queue"\n'));
    expect(picker.lastText, contains('\n\nDo it.\n'));
  });

  testWidgets('no export while the editor writes', (tester) async {
    final db = SkillDb();
    final id = await db.add('Mix');
    final gate = Completer<void>();
    await _open(
      tester,
      db,
      FakeDocumentPicker(),
      location: SettingsPaths.aiSkill(id),
      overrides: [
        skillOpsProvider.overrideWith(
          (ref) => GatedOps(SkillOps(ref.watch(aiSkillStoreProvider)), gate),
        ),
      ],
    );
    await tester.enterText(find.byType(TextField).first, 'Typed');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(_rowEnabled(tester), isFalse);
    gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('no export while the editor reloads', (tester) async {
    final db = SkillDb();
    final id = await db.add('Mix');
    Completer<void>? reading;
    await _open(
      tester,
      db,
      FakeDocumentPicker(),
      location: SettingsPaths.aiSkill(id),
      overrides: [
        _answer(const SkillStale()),
        aiSkillsProvider.overrideWith((ref) async {
          await reading?.future;
          return ref.read(aiSkillStoreProvider).all();
        }),
      ],
    );
    await tester.enterText(find.byType(TextField).first, 'Typed');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    reading = Completer<void>();
    await tester.tap(find.widgetWithText(FilledButton, 'Reload'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(_rowEnabled(tester), isFalse);
    reading.complete();
    await tester.pumpAndSettle();
    expect(_rowEnabled(tester), isTrue);
  });

  testWidgets('a new skill has no export row', (tester) async {
    await _open(
      tester,
      SkillDb(),
      FakeDocumentPicker(),
      location: SettingsPaths.aiSkillNew,
    );
    expect(find.text(_exportRow), findsNothing);
  });
}
