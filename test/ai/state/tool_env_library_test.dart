import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/ai/domain/tools/tool_env.dart';
import 'package:kanaru/src/ai/state/tool_env_provider.dart';
import 'package:kanaru/src/database/tables.dart';

import '../../lyrics/support/lyrics_harness.dart';

void main() {
  late LyricsHarness h;
  setUp(() => h = LyricsHarness());
  tearDown(() => h.dispose());

  final libraryPortProvider = Provider<LibraryPort>(
    (ref) => buildToolEnv(ref).library,
  );

  test('details reads track info with no listener on its provider', () async {
    final id = await h.addTrackRow('a.flac');
    await (h.db.update(h.db.tracks)..where((t) => t.id.equals(id.value))).write(
      const TracksCompanion(title: Value('Song'), artist: Value('Artist')),
    );
    final port = h.container.read(libraryPortProvider);
    final r = await port.details([id.value]);
    expect(r.absent, isEmpty);
    expect(r.found.single.row.id, id.value);
  });

  test('details reports an id that does not exist as absent', () async {
    final port = h.container.read(libraryPortProvider);
    final r = await port.details([987654]);
    expect(r.found, isEmpty);
    expect(r.absent, [987654]);
  });
}
