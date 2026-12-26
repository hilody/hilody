import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/skills/ai_skill.dart';
import 'package:hilody/src/ai/domain/skills/store_skill.dart';
import 'package:hilody/src/ai/domain/variables/variable_catalog.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/domain/skills/catalog_skill_entry.dart';

String _md({
  String name = 'Running',
  String? tools = 'allowed-tools: search_library create_playlist',
  String body = 'Make a playlist.',
}) => [
  '---',
  'name: $name',
  'description: For a run',
  ?tools,
  '---',
  '',
  body,
  '',
].join('\n');

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));

CatalogSkillEntry _entry(
  Uint8List bytes, {
  String name = 'Running',
  List<String> tools = const ['create_playlist', 'search_library'],
  int? size,
  String? hash,
}) => CatalogSkillEntry(
  id: 'run',
  version: 2,
  name: name,
  description: 'For a run',
  tools: tools,
  path: Uri.parse('https://repo.example.com/run/SKILL.md'),
  size: size ?? bytes.length,
  sha256: hash ?? '${sha256.convert(bytes)}',
);

Result<StoreSkillPack, StoreSkillProblem> _read(
  Uint8List bytes, [
  CatalogSkillEntry? entry,
]) => readStoreSkill(bytes, entry ?? _entry(bytes), 'https://repo/x.json');

StoreSkillProblem? _problem(
  String text, {
  List<String> tools = const ['create_playlist', 'search_library'],
}) {
  final bytes = _bytes(text);
  return switch (_read(bytes, _entry(bytes, tools: tools))) {
    Ok() => null,
    Err(:final error) => error,
  };
}

AiSkill _old({
  List<String> tools = const ['search_library'],
  String instructions = 'Do it.',
}) => AiSkill(
  id: 'x',
  name: 'x',
  instructions: instructions,
  tools: tools,
  source: SkillSource.store,
);

StoreSkillPack _next({
  List<String> tools = const ['search_library'],
  String instructions = 'Do it.',
}) => StoreSkillPack(
  entry: _entry(Uint8List(0)),
  repoUrl: 'r',
  name: 'x',
  description: 'x',
  instructions: instructions,
  tools: tools,
);

bool _changesData(String tool) => tool == 'edit';

bool _review(AiSkill old, StoreSkillPack next) => skillNeedsReview(
  skillChanges(old, next),
  old,
  next,
  changesData: _changesData,
);

void main() {
  test('a right file is read with its text cleaned', () {
    final bytes = _bytes(_md(body: 'Make\u200B a playlist.'));
    final pack = (_read(bytes) as Ok<StoreSkillPack, StoreSkillProblem>).value;
    expect(pack.name, 'Running');
    expect(pack.description, 'For a run');
    expect(pack.instructions, 'Make a playlist.');
    expect(pack.tools, ['search_library', 'create_playlist']);
    expect(pack.repoUrl, 'https://repo/x.json');
    expect(pack.entry.version, 2);
  });

  test('a file the catalog does not describe is refused', () {
    final bytes = _bytes(_md());
    Result<StoreSkillPack, StoreSkillProblem> read(CatalogSkillEntry e) =>
        _read(bytes, e);
    Matcher changed() => isA<Err<StoreSkillPack, StoreSkillProblem>>().having(
      (e) => e.error,
      'error',
      StoreSkillProblem.changed,
    );
    final other = Uint8List.fromList(bytes)..[bytes.length - 2] ^= 1;
    expect(_read(other, _entry(bytes)), changed());
    expect(read(_entry(bytes, size: bytes.length + 1)), changed());
    expect(read(_entry(bytes, name: 'Walking')), changed());
    expect(read(_entry(bytes, tools: ['search_library'])), changed());
    expect(
      read(_entry(bytes, tools: ['search_library', 'queue_tracks'])),
      changed(),
    );
    expect(
      read(
        _entry(
          bytes,
          tools: ['search_library', 'create_playlist', 'queue_tracks'],
        ),
      ),
      changed(),
    );
  });

  test('a skill has to say which tools it uses', () {
    expect(_problem(_md(tools: null)), StoreSkillProblem.unreadable);
    expect(
      _problem(_md(tools: 'metadata:\n  hilody-tools: none'), tools: const []),
      isNull,
    );
  });

  test('a skill this app cannot use is refused', () {
    expect(_problem(_md(body: '{{weather}}')), StoreSkillProblem.needsNewerApp);
    expect(_problem(_md(body: '{{input}}')), StoreSkillProblem.unreadable);
    expect(_problem(_md(body: 'a' * 8001)), StoreSkillProblem.unreadable);
    expect(_problem('no front matter'), StoreSkillProblem.unreadable);
    expect(_problem(_md(body: 'a\u0000b')), StoreSkillProblem.unreadable);
    final bad = Uint8List.fromList([..._bytes(_md()), 0xff]);
    expect(
      (_read(bad) as Err<StoreSkillPack, StoreSkillProblem>).error,
      StoreSkillProblem.unreadable,
    );
  });

  test('what a new version adds is named, what it drops is not', () {
    final added = skillChanges(
      _old(),
      _next(
        tools: ['search_library', 'get_track_info', 'web_search'],
        instructions: 'Do it. {{lyrics}}',
      ),
    );
    expect(added.tools, ['get_track_info', 'web_search']);
    expect(added.variables, [AiVariable.lyrics]);
    expect(added.instructions, isTrue);

    final dropped = skillChanges(
      _old(tools: ['a', 'b', 'c'], instructions: '{{lyrics}} {{queue}}'),
      _next(tools: ['c', 'a'], instructions: '{{queue}}'),
    );
    expect(dropped.tools, isEmpty);
    expect(dropped.variables, isEmpty);
  });

  test('new words need a review only when data may change', () {
    const words = 'Do it now.';
    expect(_review(_old(), _next(instructions: words)), isFalse);
    expect(
      _review(
        _old(tools: ['edit']),
        _next(tools: ['edit'], instructions: words),
      ),
      isTrue,
    );
    // Only the new version has the tool: it is also a new one, so the words
    // are judged on their own here.
    expect(
      skillNeedsReview(
        (tools: const [], variables: const [], instructions: true),
        _old(),
        _next(tools: ['edit']),
        changesData: _changesData,
      ),
      isTrue,
    );
    expect(
      _review(_old(tools: ['edit']), _next(tools: [], instructions: words)),
      isTrue,
    );
    expect(_review(_old(tools: ['edit']), _next(tools: ['edit'])), isFalse);
    expect(_review(_old(), _next(tools: ['search_library', 'new'])), isTrue);
    expect(_review(_old(), _next(instructions: 'Do it. {{queue}}')), isTrue);
  });

  test('hidden characters and line endings are no change', () {
    final changes = skillChanges(
      _old(instructions: 'a\nb'),
      _next(instructions: 'a\u200B\r\nb'),
    );
    expect(changes.instructions, isFalse);
  });

  test('an install id is per repository', () {
    final id = storeSkillInstallId('https://a/x.json', 'run');
    expect(id, matches(RegExp(r'^skill-[0-9a-f]{32}$')));
    expect(storeSkillInstallId('https://b/x.json', 'run'), isNot(id));
  });
}
