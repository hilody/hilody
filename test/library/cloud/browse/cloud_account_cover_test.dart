import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/cloud/cloud_account_prefs.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_browse_cover_providers.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_browse_services.dart';
import 'package:hilody/src/library/state/cloud/browse/viewed_cloud_account.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_prefs_provider.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart'
    show CloudAccountView;
import 'package:hilody/src/library/state/cloud/cloud_accounts_providers.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/testing.dart';

import '../../../support/cloud_account_search_support.dart';

class _Prefs extends CloudAccountPrefsNotifier {
  @override
  CloudAccountPrefs build() => const CloudAccountPrefs(view: {'subsonic': 'a'});
}

final _picture = Uint8List.fromList([0xFF, 0xD8, 0xAA]);

CloudBrowseCoverRequest _request(String uid, {String? coverRef = 'c'}) =>
    CloudBrowseCoverRequest(
      kind: 'subsonic',
      uid: uid,
      cardPx: 120,
      coverRef: coverRef,
    );

void main() {
  ProviderContainer containerOf(
    Object? Function(String uid) adapter, {
    Stream<List<CloudAccountView>>? stream,
  }) {
    final container = ProviderContainer(
      overrides: [
        cloudAccountPrefsProvider.overrideWith(_Prefs.new),
        localLibraryCoverLookupProvider.overrideWithValue(
          (request, {cancel}) async => null,
        ),
        ...cloudSearchOverrides(
          accounts: () =>
              stream ?? Stream.value([cloudAccount('a'), cloudAccount('b')]),
          adapter: adapter,
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(cloudAccountsProvider, (_, _) {});
    return container;
  }

  Future<Uint8List?> read(
    ProviderContainer container,
    FutureProvider<Uint8List?> provider,
  ) async {
    await pumpEventQueue();
    final sub = container.listen(provider, (_, _) {});
    await pumpEventQueue();
    final value = sub.read().value;
    sub.close();
    await pumpEventQueue();
    return value;
  }

  test('an account that is not viewed has its picture, asked of itself once '
      'for both pages', () async {
    final asked = <String>[];
    final container = containerOf(
      (uid) => FakeCloudBrowse(
        onCover: (ref, _, _) async {
          asked.add('$uid:$ref');
          return Ok(_picture);
        },
      ),
    );
    expect(
      await read(container, cloudBrowseCoverProvider(_request('b'))),
      null,
    );
    expect(
      await read(container, cloudAccountCoverProvider(_request('b'))),
      _picture,
    );
    expect(asked, ['b:c']);
    expect(container.read(viewedCloudAccountUidProvider('subsonic')), 'a');
    expect(
      await read(container, cloudAccountCoverProvider(_request('b'))),
      _picture,
    );
    expect(asked, ['b:c']);
  });

  test('without a remote ref nothing is asked', () async {
    var asks = 0;
    final container = containerOf(
      (_) => FakeCloudBrowse(
        onCover: (_, _, _) async {
          asks++;
          return Ok(_picture);
        },
      ),
    );
    expect(
      await read(
        container,
        cloudAccountCoverProvider(_request('b', coverRef: null)),
      ),
      null,
    );
    expect(asks, 0);
  });

  test('leaving the picture cancels its fetch', () async {
    CancelToken? token;
    final container = containerOf(
      (_) => FakeCloudBrowse(
        onCover: (_, _, cancel) {
          token = cancel;
          return Completer<Result<Uint8List?, SourceError>>().future;
        },
      ),
    );
    // A search of the account keeps its runner: the picture cancels itself.
    container.listen(cloudAccountRunnerProvider('b'), (_, _) {});
    await read(container, cloudAccountCoverProvider(_request('b')));
    expect(token!.isCancelled, isTrue);
  });

  test('an account moved to another server gets the new picture', () async {
    final accounts = StreamController<List<CloudAccountView>>();
    addTearDown(accounts.close);
    var picture = _picture;
    final container = containerOf(
      (_) => FakeCloudBrowse(onCover: (_, _, _) async => Ok(picture)),
      stream: accounts.stream,
    );
    accounts.add([cloudAccount('b')]);
    await pumpEventQueue();
    final sub = container.listen(
      cloudAccountCoverProvider(_request('b')),
      (_, _) {},
    );
    await pumpEventQueue();
    expect(sub.read().value, _picture);

    picture = Uint8List.fromList([0xFF, 0xD8, 0xBB]);
    accounts.add([
      (
        uid: 'b',
        kind: 'subsonic',
        name: 'b',
        account: 'user',
        root: 'https://other.test',
        addedAt: 1,
        lastScanAt: null,
      ),
    ]);
    await pumpEventQueue();
    expect(sub.read().value, picture);
  });

  test('a deleted account has no picture and is not asked', () async {
    var asks = 0;
    final container = containerOf(
      (_) => FakeCloudBrowse(
        onCover: (_, _, _) async {
          asks++;
          return Ok(_picture);
        },
      ),
      stream: Stream.value([cloudAccount('a')]),
    );
    expect(
      await read(container, cloudAccountCoverProvider(_request('b'))),
      null,
    );
    expect(asks, 0);
  });
}
