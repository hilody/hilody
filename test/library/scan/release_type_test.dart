import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/scan/release_type.dart';

void main() {
  test('normalizeReleaseType table cases', () {
    const cases = <(List<String>, String?)>[
      // Empty and separator-only inputs.
      ([], null),
      ([''], null),
      (['  ', ' / ; , '], null),
      // Primary types (case-insensitive).
      (['album'], 'album'),
      (['Album'], 'album'),
      (['SINGLE'], 'single'),
      (['ep'], 'ep'),
      (['EP'], 'ep'),
      (['Broadcast'], 'broadcast'),
      (['other'], 'other'),
      // Secondary types alone.
      (['compilation'], 'compilation'),
      (['Live'], 'live'),
      (['SOUNDTRACK'], 'soundtrack'),
      (['remix'], 'remix'),
      // Secondary overrides primary when primary is album.
      (['album/compilation'], 'compilation'),
      (['album', 'live'], 'live'),
      (['Album; Soundtrack'], 'soundtrack'),
      (['ALBUM, REMIX'], 'remix'),
      (['compilation', 'album'], 'compilation'),
      // Secondary does NOT override non-album primary.
      (['single', 'remix'], 'single'),
      (['single/live'], 'single'),
      (['ep; compilation'], 'ep'),
      (['ep, soundtrack'], 'ep'),
      (['broadcast', 'live'], 'broadcast'),
      (['other', 'remix'], 'other'),
      // Unrecognized values map to other when no known type is present.
      (['demo'], 'other'),
      (['mixtape/street'], 'other'),
      // Unrecognized secondary does not clobber a known primary or secondary.
      (['album', 'spokenword'], 'album'),
      (['single', 'demo'], 'single'),
      (['live', 'bootleg'], 'live'),
    ];

    for (final (input, expected) in cases) {
      expect(normalizeReleaseType(input), expected, reason: 'input=$input');
    }
  });
}
