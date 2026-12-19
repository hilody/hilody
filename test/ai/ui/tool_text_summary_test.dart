import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/l10n/gen/app_localizations_vi.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/ui/tool_text.dart';

void main() {
  final en = AppLocalizationsEn();
  final vi = AppLocalizationsVi();

  test('a complete list shows shown / total without the hint', () {
    expect(
      toolSummary(en, 'search_library', '{"total":2,"items":["1|a","2|b"]}'),
      '2 / 2 songs',
    );
    expect(
      toolSummary(vi, 'search_library', '{"total":2,"items":["1|a","2|b"]}'),
      '2 / 2 bài',
    );
  });

  test('a list with more rows than returned says the AI can look further', () {
    expect(
      toolSummary(vi, 'search_library', '{"total":1284,"items":["1|a","2|b"]}'),
      '2 / 1.284 bài · AI có thể xem tiếp',
    );
  });

  test('a list without a total shows the count; other text its first line', () {
    expect(toolSummary(vi, 'search_library', '{"items":["1|a"]}'), '1 bài');
    expect(toolSummary(vi, 'search_library', 'Đã xong\nchi tiết'), 'Đã xong');
    expect(toolSummary(vi, 'search_library', ''), '');
  });

  test('a list of something else than songs does not say songs', () {
    const playlists = '{"total":5,"items":["0|Favorites|3","1|Gym|9"]}';
    expect(
      toolSummary(en, 'list_playlists', playlists),
      '2 / 5 items · the AI can look further',
    );
    expect(
      toolSummary(
        vi,
        'list_playlists',
        '{"total":2,"items":["0|A|3","1|B|9"]}',
      ),
      '2 / 2 mục',
    );
    expect(toolSummary(vi, 'list_playlists', '{"items":["0|A|3"]}'), '1 mục');
    expect(toolSummary(en, 'list_playlists', '{"items":["0|A|3"]}'), '1 item');
  });

  test('audit 09-15: get_track_info counts songs instead of generic items', () {
    const info =
        '{"total":5,"items":["1|Shape of You|Ed Sheeran|Divide|2017|Pop|en|233",'
        '"2|Perfect|Ed Sheeran|Divide|2017|Pop|en|263"]}';
    expect(
      toolSummary(vi, 'get_track_info', info),
      '2 / 5 bài · AI có thể xem tiếp',
    );
    expect(
      toolSummary(en, 'get_track_info', info),
      '2 / 5 songs · the AI can look further',
    );
    expect(
      toolSummary(
        vi,
        'get_track_info',
        '{"total":2,"items":["1|A|B","2|C|D"]}',
      ),
      '2 / 2 bài',
    );
    expect(toolSummary(en, 'get_track_info', '{"items":["1|A|B"]}'), '1 song');
  });

  test('the library overview reads as counts, never raw JSON', () {
    const overview =
        '{"songs":895,"albums":120,"artists":80,"playlists":4,"totalDurationSec":99}';
    expect(
      toolSummary(vi, 'get_library_overview', overview),
      '895 bài · 120 album · 80 nghệ sĩ',
    );
    expect(
      toolSummary(en, 'get_library_overview', overview),
      '895 songs · 120 albums · 80 artists',
    );
  });

  test('any other JSON object gets a plain done line, not its text', () {
    expect(
      toolSummary(vi, 'get_now_playing', '{"title":"x","a":1}'),
      'Đã xong',
    );
    expect(toolSummary(en, 'get_now_playing', '{"title":"x","a":1}'), 'Done');
    // An object missing the overview fields falls back too.
    expect(toolSummary(en, 'get_library_overview', '{"songs":1}'), 'Done');
  });

  group('source tool summaries and names', () {
    test('search_source counts songs and collections separately', () {
      final songs = [for (var i = 1; i <= 20; i++) '"$i|Song $i|Artist $i"'];
      final colls = [
        '"a1.0|album|Divide|Ed Sheeran"',
        '"a1.1|album|Divide (Deluxe)|Ed Sheeran"',
        '"a1.2|album|Shape of You (Remixes)|Ed Sheeran"',
      ];
      final json =
          '{"source":"YouTube","items":[${songs.join(',')}],"collections":[${colls.join(',')}]}';
      expect(toolSummary(vi, 'search_source', json), '20 bài · 3 album');
      expect(toolSummary(en, 'search_source', json), '20 songs · 3 albums');

      final nextCall = ToolCallPart.parsed(
        id: 'c2',
        name: 'search_source',
        args: const {'query': 'shape of you', 'next': 'n1'},
      );
      expect(
        toolSummary(
          vi,
          'search_source',
          '{"source":"YouTube","items":[${songs.join(',')}]}',
          call: nextCall,
        ),
        '20 bài · trang sau',
      );
    });

    test('browse_source genres and home never say songs (RA-7)', () {
      final genres = [for (var i = 0; i < 12; i++) '"g1.$i|Genre $i"'];
      final genresCall = ToolCallPart.parsed(
        id: 'c1',
        name: 'browse_source',
        args: const {'page': 'genres'},
      );
      expect(
        toolSummary(
          vi,
          'browse_source',
          '{"source":"NhacCuaTui","items":[],"genres":[${genres.join(',')}]}',
          call: genresCall,
        ),
        '12 thể loại',
      );
      expect(
        toolSummary(
          vi,
          'browse_source',
          '{"source":"NhacCuaTui","items":[],"genres":[]}',
          call: genresCall,
        ),
        '0 thể loại',
      );

      final homeCall = ToolCallPart.parsed(
        id: 'c2',
        name: 'browse_source',
        args: const {'page': 'home'},
      );
      final homeSongs = [for (var i = 1; i <= 12; i++) '"$i|S$i|A$i"'];
      expect(
        toolSummary(
          vi,
          'browse_source',
          '{"source":"YouTube","items":[${homeSongs.join(',')}],'
              '"tabs":["t1.0|For you","t1.1|Trending","t1.2|New"],'
              '"collections":["a1.0|playlist|Pop Hits|YouTube","a1.1|playlist|Chill|YouTube"]}',
          call: homeCall,
        ),
        '3 mục · 12 bài · 2 playlist',
      );
      expect(
        toolSummary(
          vi,
          'browse_source',
          '{"source":"YouTube","items":[],"tabs":[]}',
          call: homeCall,
        ),
        '0 mục',
      );
    });

    test('album, artist, tab, and list_sources summaries match mockup', () {
      final songs16 = [for (var i = 1; i <= 16; i++) '"$i|S$i|Ed Sheeran"'];
      expect(
        toolSummary(
          vi,
          'browse_source',
          '{"source":"YouTube","info":{"title":"Divide","artist":"Ed Sheeran","year":2017,"trackCount":16},'
              '"items":[${songs16.join(',')}]}',
          call: ToolCallPart.parsed(
            id: 'c1',
            name: 'browse_source',
            args: const {'page': 'album', 'ref': 'a1.0'},
          ),
        ),
        'Divide · 16 bài',
      );

      final tabSent = SentPart(
        callId: 'c2',
        state: SentState.finished,
        source: 'YouTube',
        runs: const [
          SentRun(
            script: 'page',
            fields: [
              SentField(label: 'page', value: 'raw'),
              SentField(label: 'title', value: 'Thịnh hành'),
            ],
          ),
        ],
      );
      expect(
        toolSummary(
          vi,
          'browse_source',
          '{"source":"YouTube","items":["1|Shape of You|Ed Sheeran"]}',
          call: ToolCallPart.parsed(
            id: 'c2',
            name: 'browse_source',
            args: const {'page': 'tab', 'ref': 't1.1'},
          ),
          sent: tabSent,
        ),
        'Thịnh hành · 1 bài',
      );

      expect(
        toolSummary(
          vi,
          'list_sources',
          '{"current":"yt","items":["yt|YouTube|ready|search,home","nct|NhacCuaTui|ready|search"]}',
        ),
        '2 nguồn · đang dùng YouTube',
      );
      expect(
        toolSummary(
          en,
          'list_sources',
          '{"current":"yt","items":["yt|YouTube|ready|search,home","nct|NhacCuaTui|ready|search"]}',
        ),
        '2 sources · using YouTube',
      );
    });

    test('source card titles cover every page with and without source', () {
      expect(
        sourceToolCardTitle(vi, tool: 'list_sources'),
        'Nguồn nhạc online',
      );
      expect(
        sourceToolCardTitle(vi, tool: 'search_source', source: 'YouTube'),
        'Tìm trên YouTube',
      );
      expect(
        sourceToolCardTitle(vi, tool: 'search_source'),
        'Tìm trên nguồn online',
      );
      expect(
        sourceToolCardTitle(
          vi,
          tool: 'browse_source',
          page: 'album',
          source: 'YouTube',
        ),
        'Album trên YouTube',
      );
      expect(
        sourceToolCardTitle(
          vi,
          tool: 'browse_source',
          page: 'artist',
          source: 'YouTube',
        ),
        'Nghệ sĩ trên YouTube',
      );
      expect(
        sourceToolCardTitle(
          vi,
          tool: 'browse_source',
          page: 'playlist',
          source: 'NhacCuaTui',
        ),
        'Playlist trên NhacCuaTui',
      );
      expect(
        sourceToolCardTitle(
          vi,
          tool: 'browse_source',
          page: 'home',
          source: 'YouTube',
        ),
        'Trang chủ YouTube',
      );
      expect(
        sourceToolCardTitle(
          vi,
          tool: 'browse_source',
          page: 'genres',
          source: 'NhacCuaTui',
        ),
        'Thể loại trên NhacCuaTui',
      );
      expect(
        sourceToolCardTitle(
          vi,
          tool: 'browse_source',
          page: 'genre',
          genreTitle: 'Pop',
          source: 'NhacCuaTui',
        ),
        'Thể loại Pop trên NhacCuaTui',
      );
      expect(
        sourceToolCardTitle(
          vi,
          tool: 'browse_source',
          page: 'tab',
          source: 'YouTube',
        ),
        'Mục trên YouTube',
      );
    });
  });
}
