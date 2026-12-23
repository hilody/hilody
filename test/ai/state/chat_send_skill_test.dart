import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/settings/tool_groups.dart';
import 'package:hilody/src/ai/domain/skills/ai_skill.dart';
import 'package:hilody/src/ai/domain/tools/tool_env.dart';
import 'package:hilody/src/ai/domain/variables/chip_resolver.dart';
import 'package:hilody/src/ai/domain/variables/variable_filler.dart';
import 'package:hilody/src/ai/state/chat_send.dart';

import '../domain/tools/fake_tool_env.dart';

class _NoScopes implements ChipScopePort {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

FakePlayback _playing() => FakePlayback(
  now: const NowPlayingSnapshot(
    trackId: 1,
    playing: true,
    index: 0,
    length: 1,
    positionMs: 0,
    durationMs: null,
  ),
);

AiSkill _skill(String instructions) => AiSkill(
  id: '3',
  name: 'DJ',
  instructions: instructions,
  tools: const ['search_library'],
);

Future<PreparedMessage> _prepare(
  String text,
  AiSkill? skill, {
  FakeLibrary? library,
  bool groupsOn = true,
  bool varBypass = false,
  bool shortVersion = false,
  FakePlayback? playback,
}) => prepareMessage(
  text: text,
  chips: const [],
  env: fakeEnv(library: library, playback: playback),
  scopes: _NoScopes(),
  groupEnabled: (AiToolGroup g) => groupsOn,
  varBypass: varBypass,
  shortVersion: shortVersion,
  skill: skill,
);

void main() {
  test('the skill comes first and the title is the user text', () async {
    final prepared = await _prepare('play it', _skill('Be a DJ.'));
    expect(prepared.parts, const [
      SkillPart(
        source: SkillSource.user,
        id: '3',
        name: 'DJ',
        tools: ['search_library'],
        content: [TextPart('Be a DJ.')],
      ),
      TextPart('play it'),
    ]);
    expect(prepared.displayText, 'play it');
  });

  test(
    'a switched-off group blocks the skill even with the bypass on',
    () async {
      final prepared = await _prepare(
        '{{now_playing}}',
        _skill('Use {{now_playing}}.'),
        groupsOn: false,
        varBypass: true,
        playback: _playing(),
      );
      final issue =
          (prepared.failure! as SendMissingData).issues.single as VariableIssue;
      expect(issue.issue, isA<FillGroupOff>());
      expect(issue.skillName, 'DJ');
    },
  );

  test('a skill value that is missing blocks the send', () async {
    final prepared = await _prepare('hi', _skill('{{now_playing}}'));
    final issue =
        (prepared.failure! as SendMissingData).issues.single as VariableIssue;
    expect(issue.issue, isA<FillMissing>());
    expect(issue.skillName, 'DJ');
  });

  test('a long skill value asks for the short version', () async {
    FakeLibrary long() => FakeLibrary(titles: {1: 'a' * 30000});
    final offer = await _prepare(
      'hi',
      _skill('{{title}}'),
      library: long(),
      playback: _playing(),
    );
    expect((offer.failure! as SendOversize).skillName, 'DJ');

    final field = await _prepare(
      '{{title}}',
      _skill('plain'),
      library: long(),
      playback: _playing(),
    );
    expect((field.failure! as SendOversize).skillName, isNull);

    final short = await _prepare(
      'hi',
      _skill('{{title}}'),
      library: long(),
      playback: _playing(),
      shortVersion: true,
    );
    expect(short.parts.first, isA<SkillPart>());
  });
}
