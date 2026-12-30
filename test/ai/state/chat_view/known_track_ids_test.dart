import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/conversation/track_ref_snapshot.dart';
import 'package:hilody/src/ai/domain/skills/ai_skill.dart';
import 'package:hilody/src/ai/domain/tools/tool_rows.dart';
import 'package:hilody/src/ai/state/chat_view/message_view.dart';

AiMessage _user(int id, List<AiPart> parts) => AiMessage(
  id: id,
  conversationId: 1,
  seq: id,
  role: AiMessageRole.user,
  parts: parts,
  state: AiMessageState.complete,
  createdAt: DateTime(2026, 11, 29),
);

void main() {
  test('an id the app sent as the now playing variable is known', () {
    final ids = knownTrackIds([
      _user(1, const [
        TextPart('similar to '),
        DataPart(
          source: DataSource.nowPlaying,
          text:
              '234|Shape of You|Ed Sheeran|÷|2017\n'
              'state: playing; position_ms: 10',
        ),
      ]),
    ]);
    expect(ids, {234});
  });

  test('a song a skill variable sent is known', () {
    final ids = knownTrackIds([
      _user(1, const [
        SkillPart(
          source: SkillSource.user,
          id: '1',
          name: 'DJ',
          tools: null,
          content: [
            TextPart('88|only words of the skill'),
            DataPart(source: DataSource.nowPlaying, text: '77|Song|A|B|2017'),
          ],
        ),
      ]),
    ]);
    expect(ids, {77});
  });

  test('ids of a queue variable and a list chip are known', () {
    final ids = knownTrackIds([
      _user(1, const [
        DataPart(
          source: DataSource.queue,
          text:
              'rows: entryId|trackId|title|artist|album|year\n'
              'length: 2\n'
              '90|11|A|B||\n'
              '91|12|C|D||',
        ),
        DataPart(
          source: DataSource.playlist,
          text:
              'playlist: 3\nname: Mix\nrows: id|title|artist|album|year\n'
              'total: 1\n21|A|B||',
        ),
      ]),
    ]);
    expect(ids, {11, 12, 21});
  });

  test('a song chip counts through its snapshot', () {
    final ids = knownTrackIds([
      _user(1, const [
        ChipPart(
          kind: ChipKind.song,
          tracks: [
            TrackRefSnapshot(
              trackId: 77,
              title: 'Blinding Lights',
              artist: 'The Weeknd',
              album: null,
            ),
          ],
        ),
      ]),
    ]);
    expect(ids, {77});
  });

  test('a value that only looks like a row is not an id', () {
    final ids = knownTrackIds([
      _user(1, const [
        // A title variable holds free text: "999|x" is a title, not a row.
        DataPart(source: DataSource.track, text: '999|x', variable: 'title'),
        DataPart(source: DataSource.lyrics, text: '555|la la'),
        TextPart('888|typed by the user'),
      ]),
    ]);
    expect(ids, isEmpty);
  });

  test('the cache returns the same ids for unchanged parts', () {
    final cache = <int, KnownIdsEntry>{};
    final m = _user(1, const [
      DataPart(source: DataSource.nowPlaying, text: '5|a|b||'),
    ]);
    expect(knownTrackIds([m], cache: cache), {5});
    expect(knownTrackIds([m], cache: cache), {5});
    expect(cache[1]!.ids, {5});
  });

  group('tool results', () {
    AiMessage result(String tool, String json) => _user(1, [
      ToolResultPart(id: 'c', name: tool, content: [TextPart(json)]),
    ]);

    // Rank / entry id (900+) differs from the track id (7) on purpose.
    for (final (tool, row) in [
      ('search_library', joinRow([7, 'Title', 'Artist', '', 2020])),
      ('get_track_info', joinRow([7, 'Title', 'Artist', '', 2020, 'Pop'])),
      ('get_playlist_tracks', joinRow([900, 7, 'Title', 'Artist'])),
      ('get_queue', joinRow([900, 7, 'Title', 'Artist'])),
      ('get_listening_stats', joinRow([900, 7, 'Title', 'Artist', '', 1, 3])),
    ]) {
      test('$tool: the track id is known, the first column is not', () {
        final ids = knownTrackIds([
          result(tool, listResult(rows: [row], total: 1, offset: 0)),
        ]);
        expect(ids, {7});
      });
    }

    test('get_now_playing and get_lyrics give their track id', () {
      expect(
        knownTrackIds([
          result('get_now_playing', '{"track":"7|Title|Artist||","trackId":7}'),
        ]),
        {7},
      );
      expect(
        knownTrackIds([result('get_lyrics', '{"trackId":8,"text":"x"}')]),
        {8},
      );
    });

    test('ids of a queue variable and a get_queue result are known', () {
      final variable = _user(1, const [
        DataPart(
          source: DataSource.queue,
          text:
              'rows: entryId|trackId|title|artist|album|year\n'
              'length: 2\n'
              '900|1|A|B||\n'
              '901|2|C|D||',
        ),
      ]);
      expect(knownTrackIds([variable]), {1, 2});
      final rows = [
        joinRow([900, 1, 'A', 'B']),
        joinRow([901, 2, 'C', 'D']),
      ];
      expect(
        knownTrackIds([
          result('get_queue', listResult(rows: rows, total: 2, offset: 0)),
        ]),
        {1, 2},
      );
    });

    test('an escaped bar in a title does not move the id column', () {
      expect(trackIdOfRow(joinRow([5, r'a|b\c', 'x']), 0), 5);
      expect(trackIdOfRow(joinRow([r'a|b', 6, 'x']), 1), 6);
      expect(trackIdOfRow('1', 1), isNull);
    });

    test('a tool that is not a song tool gives nothing', () {
      expect(
        knownTrackIds([
          result(
            'list_playlists',
            listResult(rows: ['7|Mix|3'], total: 1, offset: 0),
          ),
        ]),
        isEmpty,
      );
    });
  });
}
