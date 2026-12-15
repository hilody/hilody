import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/async/cancel_token.dart';
import 'package:kanaru/src/storage/domain/cloud/remote_entry.dart';
import 'package:kanaru/src/storage/domain/cloud/scan_capabilities.dart';
import 'package:kanaru/src/storage/domain/cloud/scan_cursor.dart';
import 'package:kanaru/src/storage/domain/cloud/scan_probe.dart';
import 'package:kanaru/src/storage/domain/cloud/scan_scope.dart';
import 'package:kanaru/src/storage/domain/cloud/scan_state_reader.dart';
import 'package:kanaru/src/storage/domain/cloud/source_error.dart';

import '../../support/fake_scan_provider.dart';

class _State implements ScanStateReader {
  @override
  Future<ScanNode?> readNode(String key) async => null;
}

void main() {
  const caps = ScanCapabilities(
    listingMode: ListingMode.propfindDepth1,
    changeSignal: ChangeSignal.treeEtag,
    moveKey: MoveKey.sizeEtag,
    childCounts: false,
    gzip: true,
    rangeReads: false,
  );
  final checkpoint = FolderCursor(
    rootEtag: 'abc',
    gen: 9,
    fullAt: DateTime.utc(2026, 12, 15),
  );
  final cursor = ScanCursor(
    caps: caps,
    folders: {'': checkpoint, 'music': checkpoint},
  );
  Map<String, dynamic> encoded() =>
      jsonDecode(jsonEncode(cursor)) as Map<String, dynamic>;

  test(
    'version two preserves measured capabilities and opaque folder keys',
    () {
      final json = encoded();
      expect(json['v'], 2);
      expect(json['caps'], {
        'listingMode': 'propfindDepth1',
        'changeSignal': 'treeEtag',
        'moveKey': 'sizeEtag',
        'childCounts': false,
        'gzip': true,
        'rangeReads': false,
      });
      expect((json['folders'] as Map)['music'], {
        'rootEtag': 'abc',
        'gen': 9,
        'fullAt': '2026-12-15T00:00:00.000Z',
      });
      final read = ScanCursor.fromJson(
        json,
        scope: LibraryFolders(['', 'music']),
      );
      expect(read.toJson(), json);
    },
  );

  test('prune removed keys before parsing and leave new folders without a checkpoint', () {
    final json = encoded();
    (json['folders'] as Map)['obsolete'] = 42;
    final read = ScanCursor.fromJson(
      json,
      scope: LibraryFolders(['music', 'new']),
    );
    expect(read.folders.keys, ['music']);
    expect(read.folders['music']!.gen, 9);
  });

  test('missing and unsupported versions cannot supply scan state', () {
    for (final v in [null, 1, 3, '2']) {
      final json = encoded()..remove('v');
      if (v != null) json['v'] = v;
      expect(
        () => ScanCursor.fromJson(json, scope: LibraryFolders(['music'])),
        throwsFormatException,
      );
    }
  });

  test('only a reliable matching nonempty tree etag skips listing', () {
    const probe = ScanProbe(caps: caps, rootEtag: 'a');
    expect(probe.unchangedSince('a'), isTrue);
    expect(probe.unchangedSince('b'), isFalse);
    expect(const ScanProbe(caps: caps).unchangedSince(null), isFalse);
    expect(
      const ScanProbe(caps: caps, rootEtag: '').unchangedSince(''),
      isFalse,
    );
    final unreliable = ScanCapabilities.fromJson(
      caps.toJson()..['changeSignal'] = 'none',
    );
    expect(
      ScanProbe(caps: unreliable, rootEtag: 'a').unchangedSince('a'),
      isFalse,
    );
  });

  const song = RemoteEntry(locator: 'music/song', name: 'song');
  const added = RemoteEntry(locator: 'music/added', name: 'added');
  const other = RemoteEntry(locator: 'private/song', name: 'other');
  final provider = FakeScanProvider(
    files: const {
      '': [song, other],
      'music': [song],
      'private': [other],
      'new': [],
      'partial': [song],
    },
    changes: const {
      'music': [added],
      'new': [other],
    },
    incomplete: const {'partial'},
  );
  final state = _State();
  test('full scans exclude unrequested roots and withhold completion for truncated listings', () async {
    final batches = await provider
        .listAll(
          LibraryFolders(['music', 'partial', 'absent']),
          state: state,
          cancel: CancelToken(),
        )
        .toList();
    expect(batches.map((b) => b.entries), [
      [song],
      [song],
    ]);
    expect(batches.first.completeScope!.keys, {'music'});
    expect(batches.last.completeScope, isNull);
    expect(
      await provider
          .listAll(LibraryFolders([]), state: state, cancel: CancelToken())
          .toList(),
      isEmpty,
    );
    final root = await provider
        .listAll(LibraryFolders(['']), state: state, cancel: CancelToken())
        .single;
    expect(root.completeScope!.keys, {''});
    expect(root.entries, [song, other]);
  });

  test(
    'changes never complete a delta and fully list only new requested roots',
    () async {
      final batches = await provider
          .listChanges(
            LibraryFolders(['music', 'new']),
            cursor,
            state: state,
            cancel: CancelToken(),
          )
          .toList();
      expect(batches.map((b) => b.entries), [
        [added],
        [],
      ]);
      expect(batches.first.completeScope, isNull);
      expect(batches.last.completeScope!.keys, {'new'});
    },
  );

  test('cancelled scans cannot emit a completion', () async {
    final stream = provider.listAll(
      LibraryFolders(['music']),
      state: state,
      cancel: CancelToken()..cancel(),
    );
    await expectLater(
      stream,
      emitsError(
        isA<SourceError>().having(
          (e) => e.kind,
          'kind',
          SourceErrorKind.cancelled,
        ),
      ),
    );
  });
}
