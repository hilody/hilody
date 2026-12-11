import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/browse/list_sections.dart';
import 'package:kanaru/src/library/domain/browse/list_sort.dart';
import 'package:kanaru/src/library/domain/browse/sort_order.dart';
import 'package:kanaru/src/library/domain/playlists/playlist_models.dart';
import 'package:kanaru/src/library/state/browse/section_providers.dart';
import 'package:kanaru/src/library/ui/playlists/page/playlist_type_ahead.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/media/domain/track_info.dart';

PlaylistEntryView _entry(int n, String title, {String? artist}) =>
    PlaylistEntryView(
      id: 0,
      uid: 'e$n',
      info: TrackInfo(
        id: TrackId(n),
        title: title,
        artist: artist,
        status: TrackAvailability.present,
        relPath: '$n.flac',
      ),
    );

void main() {
  final sort = SortOrder.by(SortCriterion.title);

  test('a diacritic title is keyed under its base letter, as sectioned', () {
    final entry = _entry(1, 'Đà Lạt');
    final key = playlistTypeAheadKey(entry, SortCriterion.title);
    expect(key.startsWith('da'), isTrue, reason: key);
    final sections = sectionsOfPlaylistEntries([entry], sort);
    expect(sections.runs.single.key, SectionKey.letter('D'));
  });

  test('a null artist keys to empty and sits in the missing group', () {
    final rows = [
      _entry(1, 'Blinding Lights', artist: 'The Weeknd'),
      _entry(2, 'Shape of You'),
    ];
    expect(playlistTypeAheadKey(rows[1], SortCriterion.artist), '');
    final sections = sectionsOfPlaylistEntries(
      rows,
      SortOrder.by(SortCriterion.artist),
    );
    expect(sections.runs.last.key, SectionKey.missing);
  });
}
