import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/library/domain/scan/read_rules.dart';
import 'package:kanaru/src/library/domain/scan/split_rules_file.dart';

void main() {
  group('encode / decode', () {
    test('round-trips artist and genre lists; omitted keys stay null', () {
      final json = encodeSplitRulesFile(
        artistSeparators: const [';', 'feat.'],
        artistKeepWhole: const ['AC/DC'],
      );
      final res = decodeSplitRulesFile(json);
      expect(res, isA<Ok<SplitRulesFile, SplitRulesFileError>>());
      final file = (res as Ok<SplitRulesFile, SplitRulesFileError>).value;
      expect(file.artistSeparators?.entries, [';', 'feat.']);
      expect(file.artistKeepWhole?.entries, ['AC/DC']);
      expect(file.genreSeparators, isNull);
      expect(file.genreKeepWhole, isNull);
      expect(file.hasScope(SplitRulesScope.artist), isTrue);
      expect(file.hasScope(SplitRulesScope.genre), isFalse);
    });

    test('rejects broken JSON, wrong kind, wrong version, bad field type', () {
      Matcher errIs(SplitRulesFileError expected) =>
          isA<Err<SplitRulesFile, SplitRulesFileError>>().having(
            (e) => e.error,
            'error',
            expected,
          );

      expect(
        decodeSplitRulesFile('{not json'),
        errIs(SplitRulesFileError.invalidJson),
      );
      expect(
        decodeSplitRulesFile(
          jsonEncode({'app': 'hilody', 'kind': 'other', 'version': 1}),
        ),
        errIs(SplitRulesFileError.wrongKind),
      );
      expect(
        decodeSplitRulesFile(
          jsonEncode({'app': 'hilody', 'kind': 'split-rules', 'version': 2}),
        ),
        errIs(SplitRulesFileError.unsupportedVersion),
      );
      expect(
        decodeSplitRulesFile(
          jsonEncode({
            'app': 'hilody',
            'kind': 'split-rules',
            'version': 1,
            'artistSeparators': 'not-a-list',
          }),
        ),
        errIs(SplitRulesFileError.invalidStructure),
      );
      // Invalid UTF-8 bytes
      expect(
        decodeSplitRulesBytes(Uint8List.fromList([0xFF, 0xFE])),
        errIs(SplitRulesFileError.invalidJson),
      );
    });

    test('strips control chars and drops empty or too-long entries without '
        'truncating', () {
      final tooLong = 'a' * (maxSplitEntryLength + 1);
      final json = jsonEncode({
        'app': 'hilody',
        'kind': 'split-rules',
        'version': 1,
        'artistSeparators': [
          '  with\x00  ',
          '   ',
          '\x07\x1F',
          tooLong,
          42,
          '&',
        ],
      });
      final file = (decodeSplitRulesFile(
        json,
      ) as Ok<SplitRulesFile, SplitRulesFileError>).value;
      expect(file.artistSeparators!.entries, ['with', '&']);
      expect(file.artistSeparators!.dropped, 4);
    });
  });

  group('mergeSplitRuleList', () {
    test('merge mode deduplicates case-insensitively and counts dropped', () {
      final tooLong = 'z' * (maxSplitEntryLength + 5);
      final res = mergeSplitRuleList(
        const [';', 'feat.'],
        ['FEAT.', 'with', 'a', tooLong, '&', 'with'],
        mode: SplitImportMode.merge,
        maxEntries: 4,
        preDropped: 1,
        checkSingleChar: true,
      );
      expect(res.result, [';', 'feat.', 'with', 'a']);
      expect(res.added, 2);
      expect(res.existing, 2); // FEAT. and second 'with'
      // 1 preDropped + 1 tooLong + 1 overflow ('&')
      expect(res.dropped, 3);
      expect(res.singleCharWarnings, ['a']);
    });

    test('replace mode replaces current list and enforces maxEntries', () {
      final res = mergeSplitRuleList(
        const [';', '/', 'feat.'],
        const ['with', 'WITH', '&', ','],
        mode: SplitImportMode.replace,
        maxEntries: 2,
      );
      expect(res.result, ['with', '&']);
      expect(res.added, 2);
      expect(res.existing, 1);
      expect(res.dropped, 1);
    });
  });

  group('restoreDeletedDefaults', () {
    test('re-adds missing defaults without removing user entries', () {
      final res = restoreDeletedDefaults(
        const [';', 'custom', 'FEAT.'],
        const [';', '/', 'feat.', 'ft.'],
        maxEntries: maxSplitSeparators,
      );
      expect(res.result, [';', 'custom', 'FEAT.', '/', 'ft.']);
      expect(res.restored, 2);
    });
  });
}
