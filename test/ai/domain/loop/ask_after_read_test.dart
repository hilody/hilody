import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/loop/card_results.dart';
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

  Future<Rig> twoTurns(FakeTool first, {bool read = true}) async {
    final r = await Rig.create(
      permission: AiPermission.auto,
      tools: [first, _remove()],
      script: [
        if (read) ...[
          replies('', calls: [toolCall(first.name)]),
          replies('found'),
        ] else
          replies('hi'),
        replies('', calls: [toolCall('remove_x')]),
        replies('removed'),
      ],
    );
    await r.send('find');
    await r.send('ok, do it');
    return r;
  }

  for (final (name, first) in [('a source', _source), ('the web', _web)]) {
    test('a removal in a later turn asks after $name was read', () async {
      rig = await twoTurns(first());

      expect(rig.driver.turnState, TurnState.awaitingConfirm);
      expect(rig.tool('remove_x').runs, isEmpty);
      expect(
        (await _confirmOfRemove(rig)).askReason,
        ConfirmAskReason.autoAfterEarlierRead,
      );
    });
  }

  test('a chat that read nothing removes without asking', () async {
    rig = await twoTurns(FakeTool('read_x'), read: false);

    expect(rig.tool('remove_x').runs, hasLength(1));
  });

  test('the read still counts once the old turn is sent as text and the app '
      'starts again', () async {
    rig = await Rig.create(
      permission: AiPermission.auto,
      tools: [_source(), _remove()],
      script: [
        replies('', calls: [toolCall('find_songs')]),
        replies('found'),
        replies('', calls: [toolCall('remove_x')]),
      ],
    );
    await rig.send('find');
    final first = (await rig.rows()).first;
    expect(await rig.store.flattenTurn(first.id), isTrue);
    await rig.driver.dispose();
    rig.driver = rig.newDriver();

    await rig.send('ok, do it');

    expect(rig.driver.turnState, TurnState.awaitingConfirm);
    expect(rig.tool('remove_x').runs, isEmpty);
  });

  test('a waiting removal with no approval is not run after an earlier turn '
      'read', () async {
    rig = await Rig.create(
      permission: AiPermission.auto,
      tools: [_source(), _remove()],
      script: [
        replies('', calls: [toolCall('find_songs')]),
        replies('found'),
        replies('after'),
      ],
    );
    await rig.send('find');
    await rig.seedRound(['remove_x']);

    await ((await rig.driver.retry()) as DriverStarted).done;

    expect(
      resultText((await rig.cards()).last),
      notAllowedNowText(ExecRefusal.notApproved),
    );
    expect(rig.tool('remove_x').runs, isEmpty);
  });
}
