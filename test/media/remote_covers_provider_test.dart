import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/remote_covers.dart';
import 'package:kanaru/src/media/state/remote_covers_provider.dart';

import '../support/fake_remote_covers.dart';

const _ref = RemoteCoverRef(
  installId: 'inst',
  kind: RemoteCoverKind.track,
  itemId: 'a',
  url: 'https://cdn.example/a.jpg',
);
const _files = RemoteCoverFiles(thumbPath: '/c/t.jpg', fullPath: '/c/f.jpg');

void main() {
  late FakeRemoteCovers covers;
  late ProviderContainer container;

  ProviderContainer make() {
    final c = ProviderContainer(
      overrides: [remoteCoversProvider.overrideWithValue(covers)],
    );
    addTearDown(c.dispose);
    return c;
  }

  setUp(() => covers = FakeRemoteCovers());
  tearDown(() => covers.close());

  const request = (ref: _ref, urgent: false);

  test('the default port shows no cover', () async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final sub = c.listen(remoteCoverProvider(request), (_, _) {});
    expect(
      await c.read(remoteCoverProvider(request).future),
      isA<RemoteCoverNone>(),
    );
    sub.close();
  });

  test('passes the request on and answers with the files', () async {
    covers.answer = _files;
    container = make();
    final sub = container.listen(
      remoteCoverProvider((ref: _ref, urgent: true)),
      (_, _) {},
    );
    expect(
      await container.read(
        remoteCoverProvider((ref: _ref, urgent: true)).future,
      ),
      _files,
    );
    expect(covers.loads.single.urgent, isTrue);
    expect(covers.loads.single.ref, _ref);
    sub.close();
  });

  test('closing the last listener releases the load once', () async {
    container = make();
    final a = container.listen(remoteCoverProvider(request), (_, _) {});
    final b = container.listen(remoteCoverProvider(request), (_, _) {});
    expect(covers.loads, hasLength(1), reason: 'two listeners share a load');
    a.close();
    await pumpEventQueue();
    expect(covers.released, 0, reason: 'one listener is left');
    b.close();
    await pumpEventQueue();
    expect(covers.released, 1);
    expect(covers.loads.single.released, isTrue);
  });

  test('its own item stored while it shows nothing asks again', () async {
    covers.answer = const RemoteCoverNone();
    container = make();
    final sub = container.listen(remoteCoverProvider(request), (_, _) {});
    await container.read(remoteCoverProvider(request).future);
    covers.answer = _files;
    covers.emit(const CoverStored('another item'));
    await pumpEventQueue();
    expect(covers.loads, hasLength(1), reason: 'not its item');
    covers.emit(CoverStored(remoteCoverItemKey(_ref)));
    expect(await container.read(remoteCoverProvider(request).future), _files);
    expect(covers.loads, hasLength(2));
    sub.close();
  });

  test('showing files is not asked again when its item is stored', () async {
    covers.answer = _files;
    container = make();
    final sub = container.listen(remoteCoverProvider(request), (_, _) {});
    await container.read(remoteCoverProvider(request).future);
    covers.emit(CoverStored(remoteCoverItemKey(_ref)));
    await pumpEventQueue();
    expect(covers.loads, hasLength(1));
    sub.close();
  });

  test('a purge of its group rebuilds it to the placeholder', () async {
    covers.answer = _files;
    container = make();
    final sub = container.listen(remoteCoverProvider(request), (_, _) {});
    await container.read(remoteCoverProvider(request).future);
    covers.answer = const RemoteCoverNone();
    covers.emit(const CoverPurged('group-1'));
    expect(
      await container.read(remoteCoverProvider(request).future),
      isA<RemoteCoverNone>(),
    );
    expect(covers.loads, hasLength(2));
    sub.close();
  });

  test('a purge of another group leaves a provider showing nothing', () async {
    covers.answer = const RemoteCoverNone();
    container = make();
    final sub = container.listen(remoteCoverProvider(request), (_, _) {});
    await container.read(remoteCoverProvider(request).future);
    covers.emit(const CoverPurged('other-group'));
    await pumpEventQueue();
    expect(covers.loads, hasLength(1));
    sub.close();
  });

  test(
    'a purge reaches files shown while the group was still unknown',
    () async {
      covers.group = '';
      covers.answer = _files;
      container = make();
      final sub = container.listen(remoteCoverProvider(request), (_, _) {});
      await container.read(remoteCoverProvider(request).future);
      covers.answer = const RemoteCoverNone();
      covers.emit(const CoverPurged('any-group'));
      expect(
        await container.read(remoteCoverProvider(request).future),
        isA<RemoteCoverNone>(),
      );
      sub.close();
    },
  );

  test(
    'its own store before the load answered does not cancel the load',
    () async {
      container = make();
      final sub = container.listen(remoteCoverProvider(request), (_, _) {});
      covers.emit(CoverStored(remoteCoverItemKey(_ref)));
      await pumpEventQueue();
      expect(covers.loads, hasLength(1));
      expect(covers.released, 0);
      covers.loads.single.complete(_files);
      expect(await container.read(remoteCoverProvider(request).future), _files);
      sub.close();
    },
  );

  testWidgets('a temporary miss asks again at its time, once', (tester) async {
    covers.answer = RemoteCoverNone(
      retryAt: DateTime.now().add(const Duration(seconds: 1)),
    );
    container = make();
    final sub = container.listen(remoteCoverProvider(request), (_, _) {});
    await tester.pump();
    expect(covers.loads, hasLength(1));
    covers.answer = _files;
    await tester.pump(const Duration(seconds: 2));
    expect(covers.loads, hasLength(2));
    await tester.pump(const Duration(seconds: 30));
    expect(covers.loads, hasLength(2), reason: 'files need no retry');
    sub.close();
    container.dispose();
    await tester.pump();
  });

  testWidgets('a pending retry is cancelled with the provider', (tester) async {
    covers.answer = RemoteCoverNone(
      retryAt: DateTime.now().add(const Duration(seconds: 1)),
    );
    container = make();
    final sub = container.listen(remoteCoverProvider(request), (_, _) {});
    await tester.pump();
    sub.close();
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    expect(covers.loads, hasLength(1));
  });
}
