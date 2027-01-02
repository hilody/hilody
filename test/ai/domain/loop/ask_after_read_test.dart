import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/loop/loop_driver.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/domain/permission.dart';
import 'package:hilody/src/ai/domain/settings/tool_groups.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool.dart';
import 'package:hilody/src/ai/domain/tools/item_caps.dart';

import 'loop_fixtures.dart';

FakeTool _reader(String name, AiToolGroup group, String script) => FakeTool(
  name,
  group: group,
  outside: true,
  onRun: (args, env) async {
    final sent = ToolSent(
      state: SentState.finished,
      installId: 'src',
      source: 'Service',
      runs: [
        SentRun(
          script: script,
          fields: const [SentField(label: 'query', value: 'q')],
        ),
      ],
    );
    await env.recordSent(sent);
    return ToolOutcome.ok('{}', sent: sent);
  },
);

FakeTool _web() => _reader('find_web', AiToolGroup.webSearch, webSearchScript);

FakeTool _source() =>
    _reader('find_songs', AiToolGroup.onlineSources, 'music.search');

FakeTool _remove() => FakeTool(
  'remove_x',
  risk: ToolRisk.write,
  group: AiToolGroup.playlistEdit,
  destructive: true,
);

Future<ConfirmPart> _confirmOfRemove(Rig rig) async =>
    (await rig.cards()).last.parts.whereType<ConfirmPart>().single;

void main() {
  late Rig rig;
  tearDown(() => rig.dispose());

  test('a removal after a web search asks and names the web', () async {
    rig = await Rig.create(
      permission: AiPermission.auto,
      tools: [_web(), _remove()],
      script: [
        replies('', calls: [toolCall('find_web')]),
        replies('', calls: [toolCall('remove_x')]),
      ],
    );

    await rig.send('go');

    expect(rig.driver.turnState, TurnState.awaitingConfirm);
    expect(rig.tool('remove_x').runs, isEmpty);
    expect(
      (await _confirmOfRemove(rig)).askReason,
      ConfirmAskReason.autoAfterWeb,
    );
  });

  test('a web search and a source read in the round of the removal: the web '
      'is named', () async {
    rig = await Rig.create(
      permission: AiPermission.auto,
      tools: [_web(), _source(), _remove()],
      script: [
        replies(
          '',
          calls: [
            toolCall('find_web'),
            toolCall('find_songs'),
            toolCall('remove_x'),
          ],
        ),
      ],
    );

    await rig.send('go');

    expect(rig.driver.turnState, TurnState.awaitingConfirm);
    expect(
      (await _confirmOfRemove(rig)).askReason,
      ConfirmAskReason.autoAfterWeb,
    );
  });
}
