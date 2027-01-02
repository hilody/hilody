import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/domain/match/play_candidate.dart';
import 'package:hilody/src/online/domain/match/play_result.dart';
import 'package:hilody/src/playback/domain/play_failure.dart';

import '../../match/match_fakes.dart';
import '../../match/other_source_support.dart';

const _once = 'Chỉ đổi lần nghe này, bài gốc giữ nguyên.';
const _original = 'Đang dùng · Audius';

void main() {
  late OtherSourceRig rig;

  setUp(() => rig = OtherSourceRig());

  testWidgets('the original stands first; its source is not asked', (
    tester,
  ) async {
    rig.matcher.library = [
      // A Library copy of the same source is not listed.
      _library('Hello (saved)'),
    ];
    // The other source never answers.
    await rig.open(tester);
    expect(find.text(_once), findsOneWidget);
    expect(find.textContaining(_original), findsOneWidget);
    expect([for (final a in rig.matcher.asked) a.$1], ['yt']);
    expect(find.text('Hello (saved)'), findsNothing);
    // Tapping what already plays is not closing without a pick.
    await tapText(tester, _original);
    expect(rig.originals, [(songRow, null)]);
  });

  testWidgets('a saved song of another source is one row', (tester) async {
    final found = version('yt', 'Hello');
    rig.matcher
      ..library = [saved(found)]
      ..answers['yt'] = (versions: [found], failure: null);
    await rig.open(tester);
    expect(find.textContaining('YouTube · 3:20'), findsOneWidget);
    expect(find.textContaining('Thư viện'), findsNothing);
  });

  for (final fromLibrary in [false, true]) {
    testWidgets('the remembered ${fromLibrary ? 'Library row' : 'version'} of '
        'an online song stands once', (tester) async {
      final found = version('yt', 'Hello');
      final row = saved(found);
      final info = (row.item as LibraryVersion).info;
      rig.store
        ..chosen = (
          track: info.id,
          targetInstall: fromLibrary ? null : 'yt',
          targetItemId: fromLibrary ? null : info.relPath,
        )
        ..chosenInfo = info;
      rig.matcher
        ..library = [row]
        ..answers['yt'] = (versions: [found], failure: null);
      await rig.open(tester);
      expect(find.textContaining('Đang dùng · YouTube'), findsOneWidget);
      expect(find.textContaining('YouTube · 3:20'), findsOneWidget);
      expect(find.textContaining('Thư viện'), findsNothing);
    });
  }

  testWidgets('closing plays nothing', (tester) async {
    rig.matcher.answers['yt'] = (versions: const [], failure: null);
    await rig.open(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(rig.originals, isEmpty);
    expect(rig.swaps, isEmpty);
  });

  testWidgets('nothing found and no network keep the original', (tester) async {
    rig.matcher.answers['yt'] = (versions: const [], failure: null);
    await rig.open(tester);
    expect(find.text('Không thấy ở nguồn khác.'), findsOneWidget);
    expect(find.text(_once), findsOneWidget);
    expect(find.textContaining(_original), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    rig.matcher.answers['yt'] = (
      versions: const [],
      failure: const OnlineFailure(OnlineFailureKind.network),
    );
    await rig.press(tester);
    expect(find.textContaining(_original), findsOneWidget);
  });

  for (final locked in [false, true]) {
    testWidgets('a ${locked ? 'locked' : 'removed'} source has no original '
        'and remembers nothing', (tester) async {
      rig
        ..removed = !locked
        ..locked = locked
        // Blocked too: still only this play.
        ..failure = PlayFailureKind.restricted
        ..matcher.answers['yt'] = (
          versions: [version('yt', 'Hello')],
          failure: null,
        );
      await rig.open(tester, entryId: 7);
      expect(find.textContaining(_original), findsNothing);
      expect(find.text(_once), findsOneWidget);
      await tapText(tester, 'YouTube · 3:20');
      expect(rig.matcher.chosen, isEmpty);
      expect(rig.swaps, [(const TrackId(50), 7)]);
    });
  }

  testWidgets('360 wide at 200% text fits', (tester) async {
    rig.matcher.answers['yt'] = (
      versions: [version('yt', 'Hello (Live at the Royal Albert Hall)')],
      failure: null,
    );
    await rig.open(tester, width: 360, textScale: 2);
    expect(tester.takeException(), isNull);
  });
}

PlayMatch<PlayVersion> _library(String title) {
  final match = version('yt', 'Hello');
  return PlayMatch<PlayVersion>(
    LibraryVersion(
      TrackInfo(
        id: const TrackId(3),
        title: title,
        status: TrackAvailability.remote,
        relPath: 'x',
        remote: const RemoteTrackInfo(
          sourceId: 1,
          installId: 'audius',
          locator: 'x',
        ),
      ),
    ),
    sure: true,
    sameSong: true,
    match: match.match,
  );
}
