import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/data/browse/scope_sql.dart';
import 'package:kanaru/src/library/domain/browse/song_scope.dart';
import 'package:kanaru/src/library/ui/menus/menu_origin.dart';
import 'package:kanaru/src/media/domain/library_keys.dart';

import '../../database/support/test_db.dart';

void main() {
  test('scopeTables lists the child table each scope reads', () {
    final db = openTestDb();
    addTearDown(db.close);
    expect(scopeTables(db, SongScope.artist(ArtistKey('a'))), {
      db.trackArtists,
    });
    expect(scopeTables(db, const SongScope.genre('g')), {db.trackGenres});
    expect(scopeTables(db, SongScope.composer(ArtistKey('c'))), {
      db.trackComposers,
    });
    expect(scopeTables(db, const SongScope.all()), isEmpty);
    expect(scopeTables(db, SongScope.album(AlbumKey('a', 't'))), isEmpty);
    expect(scopeTables(db, const SongScope.language('vie')), isEmpty);
  });

  test('a composer scope opens menus as a plain list', () {
    expect(
      MenuOrigin.ofScope(SongScope.composer(ArtistKey('c'))),
      const ListOrigin(),
    );
  });
}
