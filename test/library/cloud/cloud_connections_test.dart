import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/extension/domain/cloud_source_block.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/data/cloud/cloud_connections.dart';
import 'package:hilody/src/online/online_extension.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';
import 'package:logging/logging.dart';

class _Plain implements StorageProvider, ClosableProvider {
  int closed = 0;
  Object? closeError;

  @override
  Future<void> close() async {
    closed++;
    if (closeError case final error?) throw error;
  }

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Scanning extends _Plain implements RemoteScanProvider {}

class _Refreshing extends _Plain implements SongRefreshProvider {}

final class _Source implements CloudSource {
  _Source({
    this.scans = false,
    this.refreshes = false,
    _Plain Function()? build,
  }) : build = build ?? _Plain.new;
  final bool scans;
  final bool refreshes;
  final _Plain Function() build;
  final requests = <CloudOpenRequest>[];
  final opened = <_Plain>[];

  @override
  String get kind => 'k';

  @override
  CloudSourceTraits get traits => CloudSourceTraits(
    browseView: CloudBrowseView.library,
    savesCollections: false,
    scansIntoLibrary: scans,
    hasFileNames: false,
    refreshesSongs: refreshes,
    loginInKeyring: false,
    songsDirectlyInFolder: false,
  );

  @override
  StorageProvider open(CloudOpenRequest request) {
    requests.add(request);
    final provider = build();
    opened.add(provider);
    return provider;
  }

  @override
  Object? browse(StorageProvider provider, String accountUid) => accountUid;

  @override
  Result<String, SourceAddressError> normalizeRoot(String input) => Ok(input);
  @override
  bool sameServer(String rootA, String rootB) => rootA == rootB;
}

const _account = Source(
  id: 1,
  uid: 'uid',
  kind: 'k',
  name: 'n',
  root: '',
  configJson: '{"auth":{"token":"t"}}',
  addedAt: 0,
  updatedAt: 0,
);

void main() {
  late SourceHttpClient http;
  setUp(() => http = SourceHttpClient());
  tearDown(() => http.close());

  CloudConnections build(_Source source, {CloudSourceCheck? blockOf}) =>
      CloudConnections(
        http: http,
        sourceOf: (kind) => kind == source.kind ? source : null,
        blockOf: blockOf ?? (_) => null,
      );

  Matcher blocked(CloudSourceBlock reason) => throwsA(
    isA<CloudSourceBlocked>().having((e) => e.reason, 'reason', reason),
  );

  test('an unknown kind is refused, a locked one still plays', () {
    final source = _Source();
    final unknown = build(source);
    expect(
      () => unknown.source('other'),
      blocked(CloudSourceBlock.notRegistered),
    );
    final locked = build(source, blockOf: (_) => CloudSourceBlock.locked);
    expect(() => locked.usable('k'), blocked(CloudSourceBlock.locked));
    expect(locked.openAccount(_account), isA<_Plain>());
  });

  test('a provider that breaks the traits is closed and refused', () {
    for (final source in [
      _Source(scans: true),
      _Source(build: _Scanning.new),
      _Source(refreshes: true),
      _Source(build: _Refreshing.new),
    ]) {
      expect(
        () => build(source).openAccount(_account),
        throwsA(isA<CloudSourceMisconfigured>()),
      );
      expect(source.opened.single.closed, 1);
    }
  });

  test('every built-in source opens and matches its traits', () {
    final registry = ExtensionRegistry()..install(const [OnlineExtension()]);
    expect(registry.cloudSources, isNotEmpty);
    final connections = CloudConnections(
      http: http,
      sourceOf: (kind) => registry.cloudSource(kind)?.source,
      blockOf: (_) => null,
    );
    for (final entry in registry.cloudSources) {
      expect(
        connections.openCheck(
          entry.source.kind,
          root: 'https://host.test',
          user: 'u',
          password: 'p',
        ),
        isNotNull,
        reason: entry.source.kind,
      );
    }
  });

  test('a provider with nothing to close is given back in silence', () async {
    final registry = ExtensionRegistry()..install(const [OnlineExtension()]);
    final connections = CloudConnections(
      http: http,
      sourceOf: (kind) => registry.cloudSource(kind)?.source,
      blockOf: (_) => null,
    );
    final records = <LogRecord>[];
    final sub = Logger.root.onRecord.listen(records.add);
    addTearDown(sub.cancel);
    for (final entry in registry.cloudSources) {
      final provider = connections.openCheck(
        entry.source.kind,
        root: 'https://host.test',
        user: 'u',
        password: 'p',
      );
      final end = connections.borrow(provider);
      await connections.giveBack(provider);
      expect(() => connections.borrow(provider), throwsA(isA<SourceError>()));
      end();
    }
    await pumpEventQueue();
    expect(records, isEmpty);
  });

  test('a provider is closed once, and closeAll closes the rest', () async {
    final source = _Source();
    final connections = build(source);
    final first = connections.openAccount(_account);
    connections.openAccount(_account);
    source.opened.last.closeError = StateError('close failed');
    expect(connections.browse(first), 'uid');
    await connections.giveBack(first);
    await connections.giveBack(first);
    expect(source.opened.first.closed, 1);
    expect(connections.browse(first), 'uid', reason: 'asked for after it');
    await connections.closeAll();
    await connections.closeAll();
    expect([for (final p in source.opened) p.closed], [1, 1]);
  });

  test('only a stored account has a uid, and it may have no user', () {
    final source = _Source();
    final connections = build(source);
    final check = connections.openCheck('k', root: '');
    connections.openAccount(_account);
    expect([for (final r in source.requests) r.accountUid], [null, 'uid']);
    expect(source.requests.last.user, isNull);
    expect(connections.browse(check), isNull);
  });
}
