import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/browse/release_kind.dart';

void main() {
  test('kindOf classifies by isVa, isOwner, and releaseType', () {
    final cases = <(String?, bool, bool, ReleaseKind)>[
      // Own releases: only single / ep go to singleEp (D2); compilation stays
      // in album (R4).
      (null, false, true, ReleaseKind.album),
      ('', false, true, ReleaseKind.album),
      ('album', false, true, ReleaseKind.album),
      ('compilation', false, true, ReleaseKind.album),
      ('live', false, true, ReleaseKind.album),
      ('soundtrack', false, true, ReleaseKind.album),
      ('remix', false, true, ReleaseKind.album),
      ('broadcast', false, true, ReleaseKind.album),
      ('other', false, true, ReleaseKind.album),
      ('single', false, true, ReleaseKind.singleEp),
      ('ep', false, true, ReleaseKind.singleEp),
      (' Single ', false, true, ReleaseKind.singleEp),
      ('EP', false, true, ReleaseKind.singleEp),
      // Various Artists always goes to appearsOn (D11), even if tagged single.
      (null, true, true, ReleaseKind.appearsOn),
      ('single', true, true, ReleaseKind.appearsOn),
      ('ep', true, true, ReleaseKind.appearsOn),
      ('compilation', true, false, ReleaseKind.appearsOn),
      // Not owner always goes to appearsOn.
      (null, false, false, ReleaseKind.appearsOn),
      ('album', false, false, ReleaseKind.appearsOn),
      ('single', false, false, ReleaseKind.appearsOn),
      ('ep', false, false, ReleaseKind.appearsOn),
    ];

    for (final (rt, isVa, isOwner, expected) in cases) {
      expect(
        kindOf(rt, isVa: isVa, isOwner: isOwner),
        expected,
        reason: 'releaseType=$rt isVa=$isVa isOwner=$isOwner',
      );
    }
  });
}
