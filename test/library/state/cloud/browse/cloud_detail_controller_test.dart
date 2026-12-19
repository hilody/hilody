import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/library/data/cloud/browse/account_browse_runner.dart';
import 'package:hilody/src/library/data/cloud/browse/browse_session_cache.dart';
import 'package:hilody/src/library/data/cloud/browse/library_browse_service.dart';
import 'package:hilody/src/library/domain/cloud/browse/browse_result.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_browse_lookup.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_detail_controller.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';
import 'package:hilody/src/storage/domain/cloud/source_error.dart';
import 'package:logging/logging.dart';

LibraryBrowseService _dummyService() {
  final runner = AccountBrowseRunner(
    networkCost: () => NetworkCostLevel.unmetered,
    isNeedsLogin: (_) => false,
    reportAuthFailed: (_) {},
  );
  runner.setViewedAccount('sub-1');
  return LibraryBrowseService(
    runner: runner,
    cache: BrowseSessionCache(),
    browseFor: (_, _) => null,
    touch: (_) {},
  );
}

void main() {
  test('refreshInBackground drops a late BrowseItems result when a newer refresh superseded it', () async {
    final bgGate = Completer<BrowseResult<String>>();
    var calls = 0;

    final provider =
        AsyncNotifierProvider.autoDispose<
          CloudDetailController<String>,
          BrowseResult<String>?
        >(
          () => CloudDetailController<String>(
            (kind: 'subsonic', id: 'pl-1'),
            (
              service,
              uid,
              id, {
              refresh = false,
              revalidate = false,
              required cancel,
            }) async {
              calls++;
              if (calls == 1) return const BrowseItems('cached');
              if (revalidate) {
                // Intentionally ignore cancel to exercise the controller's
                // generation guard directly.
                return bgGate.future;
              }
              return const BrowseItems('newer-pull');
            },
            (_, _, _) {},
            (_, _, _) => true,
            (_, _, _) => true,
          ),
        );

    final service = _dummyService();
    addTearDown(service.dispose);
    final container = ProviderContainer(
      overrides: [
        viewedCloudAccountUidProvider('subsonic').overrideWithValue('sub-1'),
        libraryBrowseServiceProvider('subsonic').overrideWithValue(service),
      ],
    );
    addTearDown(container.dispose);

    // Keep the autoDispose provider alive for the test.
    final sub = container.listen(provider, (_, _) {});
    addTearDown(sub.close);

    final initial = await container.read(provider.future);
    expect(initial, const BrowseItems('cached'));
    final controller = container.read(provider.notifier);
    final token = controller.backgroundRefreshToken;
    expect(token, isNotNull);

    // Start background refresh (held on bgGate).
    final bgFuture = controller.refreshInBackground(expectedToken: token);
    expect(calls, 2);

    // Pull-to-refresh supersedes it and settles with the newer payload.
    await controller.refresh();
    expect(container.read(provider).value, const BrowseItems('newer-pull'));

    // Now the stale background fetch finishes with older data.
    bgGate.complete(const BrowseItems('stale-bg'));
    await bgFuture;

    expect(container.read(provider).value, const BrowseItems('newer-pull'));
  });

  test('refreshInBackground logs warning on thrown exception, failure, and offline, but not cancelled', () async {
    final warnings = <LogRecord>[];
    final logSub = Logger('cloud.detail_controller').onRecord.listen((r) {
      if (r.level >= Level.WARNING) warnings.add(r);
    });
    addTearDown(logSub.cancel);

    late Future<BrowseResult<String>> Function() nextBg;
    final provider =
        AsyncNotifierProvider.autoDispose<
          CloudDetailController<String>,
          BrowseResult<String>?
        >(
          () => CloudDetailController<String>(
            (kind: 'subsonic', id: 'pl-log'),
            (
              service,
              uid,
              id, {
              refresh = false,
              revalidate = false,
              required cancel,
            }) async {
              if (!revalidate) return const BrowseItems('cached');
              return nextBg();
            },
            (_, _, _) {},
            (_, _, _) => true,
            (_, _, _) => true,
          ),
        );

    final service = _dummyService();
    addTearDown(service.dispose);
    final container = ProviderContainer(
      overrides: [
        viewedCloudAccountUidProvider('subsonic').overrideWithValue('sub-1'),
        libraryBrowseServiceProvider('subsonic').overrideWithValue(service),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(provider, (_, _) {});
    addTearDown(sub.close);

    await container.read(provider.future);
    final controller = container.read(provider.notifier);

    // 1. Thrown exception logs runtimeType and keeps cached state.
    nextBg = () async => throw StateError('unexpected failure');
    await controller.refreshInBackground();
    expect(container.read(provider).value, const BrowseItems('cached'));
    expect(warnings.any((r) => r.message.contains('StateError')), isTrue);

    // 2. BrowseFailure logs error kind.
    warnings.clear();
    nextBg = () async =>
        const BrowseFailure(SourceError(SourceErrorKind.unreachable));
    await controller.refreshInBackground();
    expect(container.read(provider).value, const BrowseItems('cached'));
    expect(warnings.any((r) => r.message.contains('unreachable')), isTrue);

    // 3. BrowseOffline logs offline.
    warnings.clear();
    nextBg = () async => const BrowseOffline();
    await controller.refreshInBackground();
    expect(container.read(provider).value, const BrowseItems('cached'));
    expect(warnings.any((r) => r.message.contains('offline')), isTrue);

    // 4. Cancelled does not emit a warning.
    warnings.clear();
    nextBg = () async =>
        const BrowseFailure(SourceError(SourceErrorKind.cancelled));
    await controller.refreshInBackground();
    expect(warnings, isEmpty);
  });

  test('refreshInBackground with a stale token does not cancel an active pull-to-refresh build', () async {
    final pullGate = Completer<BrowseResult<String>>();
    CancelToken? pullToken;
    var calls = 0;

    final provider =
        AsyncNotifierProvider.autoDispose<
          CloudDetailController<String>,
          BrowseResult<String>?
        >(
          () => CloudDetailController<String>(
            (kind: 'subsonic', id: 'pl-race-unit'),
            (
              service,
              uid,
              id, {
              refresh = false,
              revalidate = false,
              required cancel,
            }) async {
              calls++;
              if (calls == 1) return const BrowseItems('cached');
              if (!revalidate) {
                pullToken = cancel;
                return pullGate.future;
              }
              return const BrowseItems('spurious-bg');
            },
            (_, _, _) {},
            (_, _, _) => true,
            (_, _, _) => true,
          ),
        );

    final service = _dummyService();
    addTearDown(service.dispose);
    final container = ProviderContainer(
      overrides: [
        viewedCloudAccountUidProvider('subsonic').overrideWithValue('sub-1'),
        libraryBrowseServiceProvider('subsonic').overrideWithValue(service),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(provider, (_, _) {});
    addTearDown(sub.close);

    await container.read(provider.future);
    final controller = container.read(provider.notifier);
    final staleToken = controller.backgroundRefreshToken;
    expect(staleToken, isNotNull);

    final refreshFuture = controller.refresh();
    await Future<void>.delayed(Duration.zero);
    expect(calls, 2);
    expect(pullToken, isNotNull);

    // Delayed background refresh carrying the pre-pull token must be ignored.
    await controller.refreshInBackground(expectedToken: staleToken);
    expect(pullToken!.isCancelled, isFalse);
    expect(calls, 2);

    pullGate.complete(const BrowseItems('fresh-pull'));
    await refreshFuture;
    expect(container.read(provider).value, const BrowseItems('fresh-pull'));
  });
}
