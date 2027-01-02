import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/conversation/parts_codec.dart';
import 'package:hilody/src/ai/domain/conversation/track_ref_snapshot.dart';
import 'package:hilody/src/ai/domain/permission.dart';
import 'package:hilody/src/ai/domain/skills/ai_skill.dart';
import 'package:hilody/src/database/tables/ai_tables.dart';

const _song = TrackRefSnapshot(
  trackId: 7,
  title: 'Đừng | quên',
  artist: 'Ai đó',
  album: 'Album',
);

final _allParts = <AiPart>[
  const TextPart('xin chào'),
  const DataPart(source: DataSource.nowPlaying, text: 'a <data b'),
  const ToolCallPart.parsed(
    id: 't1-r1-0',
    providerId: 'call_abc',
    name: 'search_library',
    args: {
      'query': 'đừng',
      'limit': 5,
      'nested': [1, 2, null],
    },
  ),
  const ToolCallPart.raw(id: 't1-r1-1', name: 'play_tracks', rawArgs: '{"a":'),
  const ToolResultPart(
    id: 't1-r1-0',
    providerId: 'call_abc',
    name: 'search_library',
    content: [
      TextPart('1|a|b|c|2020'),
      DataPart(source: DataSource.track, text: 'x'),
    ],
  ),
  const ToolResultPart(
    id: 't1-r1-1',
    name: 'play_tracks',
    content: [TextPart('lỗi')],
    isError: true,
  ),
  for (final s in ConfirmStatus.values)
    ConfirmPart(
      callId: 't1-r1-1',
      status: s,
      reason: s == ConfirmStatus.denied ? 'user' : null,
      approvalHash: s == ConfirmStatus.allowed ? 'abc123' : null,
      approvedTrackIds: s == ConfirmStatus.allowed ? const [1, 2] : null,
    ),
  const DonePart(callId: 't1-r1-1'),
  const DonePart(
    callId: 't1-r1-2',
    added: [_song],
    removed: [_song],
    absent: [9, 10],
    replacedQueue: ReplacedQueueSnapshot(
      tracks: [3, 2, 1],
      userOrder: [1, 2, 3],
      shuffled: true,
      previousIndex: 1,
    ),
  ),
  const SentPart(callId: 't1-r1-3', state: SentState.nothing),
  const SentPart(
    callId: 't1-r1-4',
    state: SentState.started,
    installId: 'src.yt',
    source: 'YouTube',
    runs: [
      SentRun(
        script: 'music.search',
        fields: [SentField(label: 'query', value: 'shape of you')],
      ),
    ],
  ),
  const SentPart(
    callId: 't1-r1-5',
    state: SentState.finished,
    installId: 'src.yt',
    source: 'YouTube',
    hosts: ['youtube.com', 'music.youtube.com'],
    runs: [
      SentRun(
        script: 'music.search',
        fields: [SentField(label: 'query', value: 'shape of you')],
      ),
      SentRun(script: 'music.home'),
    ],
    handles: {
      'a12.0': SentHandle(kind: 'album', value: 'MPREb_123', title: 'Divide'),
      'n12': SentHandle(kind: 'next', value: 'tok_xyz'),
    },
    rateLimited: true,
  ),
  const ErrorPart(code: 'server', kind: 'server'),
  ErrorPart(
    code: 'rate_limit',
    kind: 'rateLimited',
    retryAt: DateTime.fromMillisecondsSinceEpoch(1764000000000),
  ),
  const EventPart.pluginSwitch(fromName: 'Gemini', toName: 'OpenAI'),
  for (final k in ChipKind.values)
    ChipPart(
      kind: k,
      ref: k == ChipKind.playlist ? '4' : null,
      label: 'nhãn',
      tracks: k == ChipKind.song || k == ChipKind.songs ? [_song] : const [],
    ),
];

void main() {
  group('skill part', () {
    const skill = SkillPart(
      source: SkillSource.user,
      id: '12',
      name: 'DJ',
      tools: ['search_library'],
      content: [
        TextPart('be a DJ'),
        DataPart(source: DataSource.queue, text: 'q'),
      ],
    );
    Map<String, Object?> json([Map<String, Object?> over = const {}]) => {
      ...partToJson(skill),
      ...over,
    };
    SkillPart read(Map<String, Object?> j) => partFromJson(j) as SkillPart;

    test('round trips, with a list, no tool and every tool', () {
      for (final tools in [
        ['a', 'b'],
        <String>[],
        null,
      ]) {
        final part = SkillPart(
          source: SkillSource.store,
          id: '1',
          name: 'n',
          tools: tools,
          content: skill.content,
        );
        final back = decodeParts(encodeParts([part])).single;
        expect(back, part);
        expect(skillToolScope([back]), tools);
      }
    });

    test('skills with other tools or content are not equal', () {
      SkillPart part({List<String>? tools, String text = 'a'}) => SkillPart(
        source: SkillSource.user,
        id: '1',
        name: 'n',
        tools: tools,
        content: [TextPart(text)],
      );
      expect(part(), part());
      expect(part(), isNot(part(tools: const [])));
      expect(part(), isNot(part(text: 'b')));
    });

    test('damaged tools read as no tool, never every tool', () {
      for (final bad in <Object?>[
        'search_library',
        1,
        {'a': 1},
        ['a', 2],
      ]) {
        expect(read(json({'tools': bad})).tools, isEmpty, reason: '$bad');
      }
      expect(read(json()..remove('tools')).tools, isEmpty);
    });

    test('damaged content reads as no content', () {
      for (final bad in <Object?>[
        null,
        'text',
        [
          {'t': 'text', 'text': 'a'},
          {'t': 'text'},
        ],
        [json()],
        [
          {'t': 'chip', 'kind': 'nowPlaying'},
        ],
      ]) {
        expect(read(json({'content': bad})).content, isEmpty, reason: '$bad');
      }
    });

    test('an unreadable or doubled skill allows no tool', () {
      for (final bad in [
        {'t': 'skill'},
        json({'src': 'elsewhere'}),
        json({'id': 1}),
        json()..remove('name'),
      ]) {
        final part = partFromJson(bad);
        expect(part, isA<UnknownPart>(), reason: '$bad');
        expect(partToJson(part), bad);
        expect(skillToolScope([part]), isEmpty, reason: '$bad');
        expect(skillOf([part]), isNull);
      }
      for (final two in [
        [skill, skill],
        [
          skill,
          partFromJson({'t': 'skill'}),
        ],
      ]) {
        expect(skillToolScope(two), isEmpty);
        expect(skillOf(two), isNull);
      }
      expect(skillOf(const [TextPart('a'), skill]), skill);
      expect(skillToolScope(const [TextPart('a')]), isNull);
    });
  });

  group('parts codec', () {
    test('every part round-trips through JSON', () {
      final back = decodeParts(encodeParts(_allParts));
      expect(back, hasLength(_allParts.length));
      for (var i = 0; i < _allParts.length; i++) {
        expect(back[i], _allParts[i], reason: 'part $i');
        expect(back[i], isNot(isA<UnknownPart>()), reason: 'part $i');
      }
    });

    test(
      'a data part keeps display and variable; old JSON decodes as before',
      () {
        const filled = DataPart(
          source: DataSource.track,
          text: 'Shape of You',
          display: 'Shape of You',
          variable: 'title',
        );
        final json = partToJson(filled);
        expect(json['display'], 'Shape of You');
        expect(json['variable'], 'title');
        expect(partFromJson(json), filled);

        const plain = DataPart(source: DataSource.track, text: 'x');
        expect(partToJson(plain).containsKey('display'), isFalse);
        expect(partToJson(plain).containsKey('variable'), isFalse);

        const old =
            '{"v":1,"parts":[{"t":"data","source":"track","text":"x"}]}';
        expect(decodeParts(old), [plain]);
        expect(plain, isNot(filled));
      },
    );

    test('a confirm part round-trips approvedTrackIds and decodes old JSON as null', () {
      const withIds = ConfirmPart(
        callId: 'c1',
        status: ConfirmStatus.allowed,
        approvalHash: 'h1',
        approvedTrackIds: [1, 2],
      );
      final json = partToJson(withIds);
      expect(json['approvedTrackIds'], [1, 2]);
      expect(partFromJson(json), withIds);

      const emptyIds = ConfirmPart(
        callId: 'c1',
        status: ConfirmStatus.allowed,
        approvalHash: 'h1',
        approvedTrackIds: [],
      );
      expect(partToJson(emptyIds)['approvedTrackIds'], const <int>[]);
      expect(partFromJson(partToJson(emptyIds)), emptyIds);
      expect(emptyIds, isNot(withIds));

      const old =
          '{"v":1,"parts":[{"t":"confirm","callId":"c1","status":"allowed",'
          '"approvalHash":"h1"}]}';
      final decoded = decodeParts(old).single as ConfirmPart;
      expect(decoded.approvedTrackIds, isNull);
      expect(partToJson(decoded).containsKey('approvedTrackIds'), isFalse);

      // Damaged approvedTrackIds falls back to UnknownPart.
      const damaged =
          '{"v":1,"parts":[{"t":"confirm","callId":"c1","status":"allowed",'
          '"approvedTrackIds":["bad"]}]}';
      expect(decodeParts(damaged).single, isA<UnknownPart>());
    });

    test('F5: a confirm part round-trips askReason and decodes old JSON as null', () {
      const autoCard = ConfirmPart(
        callId: 'c1',
        status: ConfirmStatus.pending,
        askReason: ConfirmAskReason.autoAfterSource,
      );
      final json = partToJson(autoCard);
      expect(json['askReason'], 'auto_after_source');
      final back = decodeParts(encodeParts([autoCard])).single as ConfirmPart;
      expect(back, autoCard);
      expect(back.hashCode, autoCard.hashCode);

      const plainCard = ConfirmPart(
        callId: 'c1',
        status: ConfirmStatus.pending,
      );
      expect(partToJson(plainCard).containsKey('askReason'), isFalse);
      expect(plainCard, isNot(autoCard));

      const old =
          '{"v":1,"parts":[{"t":"confirm","callId":"c1","status":"pending"}]}';
      final decodedOld = decodeParts(old).single as ConfirmPart;
      expect(decodedOld.askReason, isNull);

      const damaged =
          '{"v":1,"parts":[{"t":"confirm","callId":"c1","status":"pending",'
          '"askReason":"future_reason"}]}';
      // The card stays a card, with no special reason.
      final future = decodeParts(damaged).single as ConfirmPart;
      expect(future.status, ConfirmStatus.pending);
      expect(future.askReason, isNull);
    });

    test('SentPart round-trips all states, handles, equality, and falls back to UnknownPart on bad wire', () {
      const a = SentPart(
        callId: 'c1',
        state: SentState.finished,
        installId: 'src.yt',
        source: 'YouTube',
        hosts: ['youtube.com'],
        runs: [
          SentRun(
            script: 'music.search',
            fields: [SentField(label: 'query', value: 'abc')],
          ),
        ],
        handles: {
          'a1.0': SentHandle(kind: 'album', value: 'id1', title: 'Album'),
          'n1': SentHandle(kind: 'next', value: 'tok'),
        },
        rateLimited: true,
      );
      final b = decodeParts(encodeParts([a])).single as SentPart;
      expect(b, a);
      expect(b.hashCode, a.hashCode);

      const diffHost = SentPart(
        callId: 'c1',
        state: SentState.finished,
        installId: 'src.yt',
        source: 'YouTube',
        hosts: ['other.example'],
        runs: [
          SentRun(
            script: 'music.search',
            fields: [SentField(label: 'query', value: 'abc')],
          ),
        ],
        handles: {
          'a1.0': SentHandle(kind: 'album', value: 'id1', title: 'Album'),
          'n1': SentHandle(kind: 'next', value: 'tok'),
        },
        rateLimited: true,
      );
      expect(diffHost, isNot(a));

      const diffHandle = SentPart(
        callId: 'c1',
        state: SentState.finished,
        installId: 'src.yt',
        source: 'YouTube',
        hosts: ['youtube.com'],
        runs: [
          SentRun(
            script: 'music.search',
            fields: [SentField(label: 'query', value: 'abc')],
          ),
        ],
        handles: {
          'a1.0': SentHandle(kind: 'album', value: 'id2', title: 'Album'),
          'n1': SentHandle(kind: 'next', value: 'tok'),
        },
        rateLimited: true,
      );
      expect(diffHandle, isNot(a));

      const damaged =
          '{"v":1,"parts":['
          '{"t":"sent","callId":"c1","state":"future"},'
          '{"t":"sent","callId":"c1","state":"finished","hosts":[1]},'
          '{"t":"sent","callId":"c1","state":"finished","runs":[{"script":5}]},'
          '{"t":"sent","callId":"c1","state":"finished","handles":{"a":{"kind":"album"}}},'
          '{"t":"sent","callId":"c1","state":"finished","rateLimited":"yes"},'
          '{"t":"sent","callId":"c1","state":"finished","hostsMore":"yes"}'
          ']}';
      final bad = decodeParts(damaged);
      expect(bad, hasLength(6));
      expect(bad, everyElement(isA<UnknownPart>()));

      // hostsMore round-trips when true, is omitted when false, and old rows
      // without the key decode as false.
      const withMore = SentPart(
        callId: 'c2',
        state: SentState.finished,
        installId: 'src.yt',
        hosts: ['a.example'],
        hostsMore: true,
      );
      final encodedMore = partToJson(withMore);
      expect(encodedMore['hostsMore'], isTrue);
      expect(decodeParts(encodeParts([withMore])).single, withMore);
      expect(partToJson(a).containsKey('hostsMore'), isFalse);

      const oldRow =
          '{"v":1,"parts":[{"t":"sent","callId":"c2","state":"finished",'
          '"installId":"src.yt","hosts":["a.example"]}]}';
      final decodedOld = decodeParts(oldRow).single as SentPart;
      expect(decodedOld.hostsMore, isFalse);
      expect(decodedOld, isNot(withMore));
    });

    test(
      'SourceUsagePart round-trips and malformed shapes become UnknownPart',
      () {
        const usage = SourceUsagePart(
          sourceRuns: 5,
          runsByInstall: {'src.yt': 3, 'src.nct': 1},
          rateLimitedInstalls: {'src.yt'},
        );
        const copy = SourceUsagePart(
          sourceRuns: 5,
          runsByInstall: {'src.yt': 3, 'src.nct': 1},
          rateLimitedInstalls: {'src.yt'},
        );
        expect(usage, copy);
        expect(usage.hashCode, copy.hashCode);
        expect(decodeParts(encodeParts(const [usage])), [usage]);

        const empty = SourceUsagePart();
        expect(decodeParts(encodeParts(const [empty])), [empty]);

        const damaged =
            '{"v":1,"parts":['
            '{"t":"source_usage","sourceRuns":-1},'
            '{"t":"source_usage","runsByInstall":{"src.yt":-2}},'
            '{"t":"source_usage","runsByInstall":"bad"},'
            '{"t":"source_usage","rateLimitedInstalls":[1]}'
            ']}';
        final bad = decodeParts(damaged);
        expect(bad, hasLength(4));
        expect(bad, everyElement(isA<UnknownPart>()));
      },
    );

    test('the text carries the format version', () {
      final json = jsonDecode(encodeParts(const [TextPart('a')]));
      expect(json, {
        'v': 1,
        'parts': [
          {'t': 'text', 'text': 'a'},
        ],
      });
    });

    test('unknown part type kept as unknown and written back unchanged', () {
      const stored =
          '{"v":1,"parts":[{"t":"text","text":"a"},'
          '{"t":"hologram","depth":3,"tags":["x"]}]}';
      final parts = decodeParts(stored);
      expect(parts[0], const TextPart('a'));
      final unknown = parts[1] as UnknownPart;
      expect(unknown.type, 'hologram');
      expect(unknown.json['depth'], 3);
      expect(jsonDecode(encodeParts(parts)), jsonDecode(stored));
    });

    test('a known type with a damaged shape is kept as unknown', () {
      const stored =
          '{"v":1,"parts":[{"t":"text","text":5},'
          '{"t":"data","source":"mystery","text":"x"},'
          '{"t":"tool_call","id":"a","name":"n"},'
          '{"t":"confirm","callId":"a","status":"maybe"},'
          '{"t":"done","callId":"a","added":[{"trackId":"x"}]},'
          '7]}';
      final parts = decodeParts(stored);
      expect(parts, hasLength(6));
      expect(parts, everyElement(isA<UnknownPart>()));
      expect(jsonDecode(encodeParts(parts.take(5).toList())), {
        'v': 1,
        'parts': [
          {'t': 'text', 'text': 5},
          {'t': 'data', 'source': 'mystery', 'text': 'x'},
          {'t': 'tool_call', 'id': 'a', 'name': 'n'},
          {'t': 'confirm', 'callId': 'a', 'status': 'maybe'},
          {
            't': 'done',
            'callId': 'a',
            'added': [
              {'trackId': 'x'},
            ],
          },
        ],
      });
    });

    test('v2 JSON refused with a typed error', () {
      expect(
        () => decodeParts('{"v":2,"parts":[]}'),
        throwsA(
          isA<UnsupportedPartsVersion>().having((e) => e.version, 'v', 2),
        ),
      );
      expect(
        () => decodeParts('{"parts":[]}'),
        throwsA(isA<UnsupportedPartsVersion>()),
      );
    });

    test('text that is not the parts shape is refused', () {
      for (final bad in ['not json', '[]', '{"v":1}', '{"v":1,"parts":{}}']) {
        expect(
          () => decodeParts(bad),
          throwsA(isA<MalformedParts>()),
          reason: bad,
        );
      }
    });

    test('a track snapshot with a wrong field type is refused', () {
      expect(
        () => TrackRefSnapshot.fromJson({'trackId': 1, 'title': 3}),
        throwsFormatException,
      );
      expect(() => TrackRefSnapshot.fromJson('x'), throwsFormatException);
    });
  });

  group('wire values match the stored value sets', () {
    test('permission, role and state', () {
      expect({
        for (final p in AiPermission.values) p.wire,
      }, AiPermissionValues.values);
      expect({
        for (final r in AiMessageRole.values) r.wire,
      }, AiMessageRoleValues.values);
      expect({
        for (final s in AiMessageState.values) s.wire,
      }, AiMessageStateValues.values);
    });

    test('unknown stored values are refused', () {
      expect(() => AiPermission.parse('god'), throwsFormatException);
      expect(() => AiMessageRole.parse(null), throwsFormatException);
      expect(() => AiMessageState.parse('weird'), throwsFormatException);
    });

    test('tool exec state maps to a stored message state and back', () {
      for (final s in ToolExecState.values) {
        expect(ToolExecState.fromMessageState(s.messageState), s);
      }
      expect(ToolExecState.failed.messageState, AiMessageState.error);
      expect(ToolExecState.fromMessageState(AiMessageState.complete), isNull);
    });
  });
}
