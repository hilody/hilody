import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/async/cancel_token.dart';
import 'package:kanaru/src/library/data/cloud/enrich_runner.dart';
import 'package:kanaru/src/library/data/cloud/listing_runner.dart';
import 'package:kanaru/src/library/domain/scan/tag_read.dart';
import 'package:kanaru/src/storage/domain/cloud/remote_entry.dart';
import 'package:kanaru/src/storage/domain/cloud/scan_probe.dart';

import 'fixture.dart';

void main() {
  test(
    'large WebDAV listing and pending pass',
    () async {
      final f = Fixture();
      addTearDown(f.db.close);
      final uid = await f.add();
      await f.repo.addLibraryFolder(uid, '');
      f.probes[''] = const ScanProbe(caps: caps);
      f.files[''] = [
        for (var i = 0; i < 100000; i++)
          RemoteEntry(
            locator: 'album/song$i.mp3',
            name: 'song$i.mp3',
            fileId: '$i',
          ),
      ];
      final listing = ListingRunner(f.db, f);
      final timer = Stopwatch()..start();
      expect(await listing.run(uid, CancelToken()), 100000);
      final initial = timer.elapsedMilliseconds;
      timer.reset();
      expect(await listing.run(uid, CancelToken()), 0);
      final unchanged = timer.elapsedMilliseconds;
      await f.db.customStatement(
        'UPDATE tracks SET tags_version=100 WHERE id>10000',
      );
      timer.reset();
      final enrich = EnrichRunner(
        f.db,
        (t, _) async => TagRead(
          path: t.locator,
          fields: TagFields(title: 'Title ${t.id}'),
        ),
      );
      expect(await enrich.run(uid, CancelToken()), 10000);
      final pending = timer.elapsedMilliseconds;
      final count = await f.db
          .customSelect(
            "SELECT count(*) AS n FROM tracks WHERE title LIKE 'Title %'",
          )
          .getSingle();
      expect(count.read<int>('n'), 10000);
      stdout.writeln(
        '100k first ${initial}ms, unchanged ${unchanged}ms, 10k tags ${pending}ms',
      );
    },
    skip: Platform.environment['BENCH'] != '1',
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
