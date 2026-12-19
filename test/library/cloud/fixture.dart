import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/library/data/cloud/cloud_account_repository.dart';
import 'package:hilody/src/storage/domain/cloud/connection_result.dart';
import 'package:hilody/src/storage/domain/cloud/scan_capabilities.dart';
import 'package:hilody/src/storage/domain/cloud/scan_probe.dart';
import 'package:hilody/src/storage/domain/cloud/source_error.dart';

import '../../support/fake_scan_provider.dart';

const caps = ScanCapabilities(
  listingMode: ListingMode.propfindDepth1,
  changeSignal: ChangeSignal.treeEtag,
  moveKey: MoveKey.fileId,
  childCounts: false,
  gzip: true,
  rangeReads: true,
);

class Fixture extends FakeScanProvider implements AccountEvents, AccountSync {
  Fixture() : super(files: {}, probes: {});
  // Close Drift query streams synchronously so widget tests inside FakeAsync
  // never deadlock in db.close() waiting on a zero-delay stream-cache timer
  // that was scheduled inside FakeAsync before an assertion failed.
  final db = AppDatabase(
    DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ),
  );
  late final repo = CloudAccountRepository(
    db,
    (kind, address, user, {password, storedAuth}) {
      if ((password == null) == (storedAuth == null)) throw ArgumentError();
      restored = storedAuth;
      auth =
          storedAuth ??
          (kind == 'subsonic'
              ? {
                  'mode': 'token',
                  't': password == 'fresh' ? 'new-token' : 'token-value',
                  's': 'salt',
                }
              : {'password': password});
      return this;
    },
    this,
    this,
  );
  late Map<String, Object?> auth;
  Map<String, Object?>? restored;
  SourceError? probeError;
  int connects = 0, stops = 0, scans = 0, checks = 0;
  String? selected, touched;
  Set<String>? remaining;
  @override
  Future<Result<ConnectionResult, SourceError>> connect({
    required CancelToken cancel,
  }) async {
    connects++;
    return Ok(ConnectionResult(auth: auth));
  }

  @override
  Future<Result<ScanProbe, SourceError>> probe(
    String folderKey, {
    required CancelToken cancel,
  }) {
    checks++;
    if (probeError case final error?) return Future.value(Err(error));
    return super.probe(folderKey, cancel: cancel);
  }

  @override
  Future<T> exclusive<T>(String uid, Future<T> Function() change) {
    stops++;
    return change();
  }

  @override
  void clearAuthFailed(String uid) {}
  @override
  void requestFull(String uid, {Set<String>? keys}) {
    scans++;
  }

  @override
  Future<void> select(String kind, String uid) async {
    selected = uid;
  }

  @override
  Future<void> touch(String uid) async {
    touched = uid;
  }

  @override
  Future<void> prune(Set<String> live) async {
    remaining = live;
  }

  Future<String> add([
    String kind = 'webdav',
    String address = 'https://host/dav',
  ]) async =>
      (await repo.add(kind, address, 'u', 'secret', 'Cloud') as Added).uid;
}
