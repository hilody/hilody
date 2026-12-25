import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations_vi.dart';
import 'package:hilody/src/database/tables.dart' show SourceKind;
import 'package:hilody/src/extension/domain/local_copies.dart';
import 'package:hilody/src/media/domain/cloud_account_states.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/playback/state/playback_data_providers.dart';
import 'package:hilody/src/playback/ui/track_block.dart';

import '../support/fake_local_copies.dart';

const _file = LocalCopyFile(fileName: '1.flac', format: 'flac');

CloudAccountState _account(CloudAvailability availability) => (
  uid: 'u',
  kind: SourceKind.subsonic,
  name: 'Nhà',
  availability: availability,
  block: null,
  refreshesSongs: false,
);

TrackInfo _song(int id) => TrackInfo(
  id: TrackId(id),
  title: 'Song $id',
  status: TrackAvailability.remote,
  relPath: 'x',
  cloudSourceUid: 'u',
  cloudSourceKind: SourceKind.subsonic,
);

/// One row per song; [builds] counts how often each is built.
Future<Map<int, TrackBlock?>> _rows(
  WidgetTester tester, {
  required FakeLocalCopies? copies,
  required CloudAvailability availability,
  required Map<int, int> builds,
}) async {
  final blocks = <int, TrackBlock?>{};
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        localCopiesProvider.overrideWithValue(copies),
        cloudAccountResolverProvider.overrideWithValue(
          (_, _) => _account(availability),
        ),
      ],
      child: Column(
        textDirection: TextDirection.ltr,
        children: [
          for (final id in [1, 2])
            Consumer(
              builder: (context, ref, _) {
                builds[id] = (builds[id] ?? 0) + 1;
                blocks[id] = watchTrackBlock(
                  ref,
                  AppLocalizationsVi(),
                  _song(id),
                  null,
                );
                return const SizedBox();
              },
            ),
        ],
      ),
    ),
  );
  return blocks;
}

void main() {
  test('a copy plays through the listed account states only', () {
    const lifted = {
      CloudAvailability.needsLogin,
      CloudAvailability.unreachable,
      CloudAvailability.offline,
      CloudAvailability.gone,
    };
    for (final state in CloudAvailability.values) {
      expect(
        shownWithCopy(_account(state), true),
        _account(lifted.contains(state) ? CloudAvailability.available : state),
        reason: state.name,
      );
      expect(shownWithCopy(_account(state), false), _account(state));
    }
  });

  testWidgets('a new copy lights its row and rebuilds no other', (
    tester,
  ) async {
    final copies = FakeLocalCopies();
    final builds = <int, int>{};
    final blocks = await _rows(
      tester,
      copies: copies,
      availability: CloudAvailability.offline,
      builds: builds,
    );
    expect(blocks[1], isNotNull);
    expect(blocks[2], isNotNull);
    final before = Map.of(builds);

    copies.ready = {1: _file};
    copies.changed();
    await tester.pumpAndSettle();
    expect(blocks[1], isNull);
    expect(blocks[2], isNotNull);
    expect(builds[1], before[1]! + 1);
    expect(builds[2], before[2]);

    copies.ready = {};
    copies.changed();
    await tester.pumpAndSettle();
    expect(blocks[1], isNotNull);
  });

  testWidgets('without a keeper the rows stay as their account says', (
    tester,
  ) async {
    final blocks = await _rows(
      tester,
      copies: null,
      availability: CloudAvailability.offline,
      builds: {},
    );
    expect(blocks[1], isNotNull);
  });
}
