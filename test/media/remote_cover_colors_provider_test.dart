import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/cover_colors.dart';
import 'package:kanaru/src/media/domain/remote_cover_colors.dart';
import 'package:kanaru/src/media/domain/remote_covers.dart';
import 'package:kanaru/src/media/state/remote_cover_colors_provider.dart';
import 'package:kanaru/src/media/state/remote_covers_provider.dart';

import '../support/async_settle.dart';
import '../support/fake_remote_covers.dart';

const _ref = RemoteCoverRef(
  installId: 'inst',
  kind: RemoteCoverKind.track,
  itemId: 'song',
  url: 'https://example.test/a.jpg',
);
const _request = (ref: _ref, urgent: true);
const _files = RemoteCoverFiles(
  thumbPath: '/t.jpg',
  fullPath: '/f.jpg',
  coverKey: 'key-a',
);
const _red = CoverColors(seed: 0xFFC62828, palette: [0xFFC62828]);

/// A colour source with one pending answer per call.
class _FakePort implements RemoteCoverColors {
  final calls = <RemoteCoverFiles>[];
  final answers = <Completer<CoverColors?>>[];

  @override
  Future<CoverColors?> colorsOf(RemoteCoverFiles files) {
    calls.add(files);
    final c = Completer<CoverColors?>();
    answers.add(c);
    return c.future;
  }
}

void main() {
  late FakeRemoteCovers covers;
  late _FakePort port;
  late ProviderContainer c;
  late List<AsyncValue<CoverColors?>> seen;

  void build() {
    covers = FakeRemoteCovers();
    port = _FakePort();
    c = ProviderContainer(
      overrides: [
        remoteCoversProvider.overrideWithValue(covers),
        remoteCoverColorsSourceProvider.overrideWithValue(port),
      ],
    );
    addTearDown(() async {
      c.dispose();
      await covers.close();
    });
    seen = [];
    c.listen(remoteCoverColorsProvider(_request), (_, v) => seen.add(v));
  }

  AsyncValue<CoverColors?> value() =>
      c.read(remoteCoverColorsProvider(_request));

  test('loading while the cover is loading', () async {
    build();
    await pumpEventQueue();
    expect(value(), isA<AsyncLoading<CoverColors?>>());
    expect(port.calls, isEmpty);
  });

  test('files with a key: loading until the port answers, then data', () async {
    build();
    covers.loads.single.complete(_files);
    await pumpEventQueue();
    expect(port.calls, [_files]);
    expect(value(), isA<AsyncLoading<CoverColors?>>());
    port.answers.single.complete(_red);
    await pumpEventQueue();
    expect(value().value, _red);
    expect(value().hasValue, isTrue);
  });

  test('no cover: data(null), the port is never called', () async {
    build();
    covers.loads.single.complete(const RemoteCoverNone());
    await pumpEventQueue();
    expect(value().hasValue, isTrue);
    expect(value().value, isNull);
    expect(port.calls, isEmpty);
  });

  test('a temporary miss keeps none until the retry brings colours, '
      'never loading in between', () async {
    build();
    covers.loads.single.complete(
      RemoteCoverNone(
        retryAt: DateTime.now().add(const Duration(milliseconds: 20)),
      ),
    );
    await pumpEventQueue();
    expect(value().value, isNull);
    expect(value().hasValue, isTrue);

    // The retry asks the port again for a second load.
    await until(() => covers.loads.length == 2, what: 'the retry load');
    expect(covers.loads, hasLength(2));
    covers.loads.last.complete(_files);
    await pumpEventQueue();
    port.answers.single.complete(_red);
    await pumpEventQueue();

    expect(seen.map((v) => v.isLoading ? 'loading' : v.value), [
      null,
      'loading',
      _red,
    ]);
  });

  test(
    'files without a content key: data(null), the port is not called',
    () async {
      build();
      covers.loads.single.complete(
        const RemoteCoverFiles(thumbPath: '/t', fullPath: '/f'),
      );
      await pumpEventQueue();
      expect(value().hasValue, isTrue);
      expect(value().value, isNull);
      expect(port.calls, isEmpty);
    },
  );

  test('the port answers null: data(null)', () async {
    build();
    covers.loads.single.complete(_files);
    await pumpEventQueue();
    port.answers.single.complete(null);
    await pumpEventQueue();
    expect(value().hasValue, isTrue);
    expect(value().value, isNull);
  });

  test('the last listener leaving releases the cover load', () async {
    covers = FakeRemoteCovers();
    port = _FakePort();
    c = ProviderContainer(
      overrides: [
        remoteCoversProvider.overrideWithValue(covers),
        remoteCoverColorsSourceProvider.overrideWithValue(port),
      ],
    );
    addTearDown(() async {
      c.dispose();
      await covers.close();
    });
    final sub = c.listen(remoteCoverColorsProvider(_request), (_, _) {});
    await pumpEventQueue();
    expect(covers.held, 1);
    sub.close();
    await pumpEventQueue();
    expect(covers.released, 1);
    expect(covers.held, 0);
  });

  test('a purged install with no cover left gives none', () async {
    build();
    covers.loads.single.complete(_files);
    await pumpEventQueue();
    port.answers.single.complete(_red);
    await pumpEventQueue();
    expect(value().value, _red);

    // The plugin is removed while its song plays: the cache answers none.
    covers.answer = const RemoteCoverNone();
    covers.emit(const CoverPurged('group-1'));
    await pumpEventQueue();
    expect(value().hasValue, isTrue);
    expect(value().value, isNull);
  });

  test(
    'a purge that gives the same files does not ask the port again',
    () async {
      build();
      covers.loads.single.complete(_files);
      await pumpEventQueue();
      port.answers.single.complete(_red);
      await pumpEventQueue();

      // A new, equal object: the reload must match by value.
      covers.answer = RemoteCoverFiles(
        thumbPath: '/t.jpg'.toString(),
        fullPath: '/f.jpg'.toString(),
        coverKey: 'key-a'.toString(),
      );
      covers.emit(const CoverPurged('group-1'));
      await pumpEventQueue();
      expect(port.calls, hasLength(1));
      expect(value().value, _red);
    },
  );

  test('a cover load that throws gives none, not loading', () async {
    final throwing = _ThrowingCovers();
    c = ProviderContainer(
      overrides: [
        remoteCoversProvider.overrideWithValue(throwing),
        remoteCoverColorsSourceProvider.overrideWithValue(_FakePort()),
      ],
    );
    addTearDown(c.dispose);
    c.listen(remoteCoverColorsProvider(_request), (_, _) {});
    await pumpEventQueue();
    expect(value().hasValue, isTrue);
    expect(value().value, isNull);
  });

  test('a colour lookup that fails gives none, not loading', () async {
    build();
    covers.loads.single.complete(_files);
    await pumpEventQueue();
    port.answers.single.completeError(StateError('boom'));
    await pumpEventQueue();
    expect(value().hasValue, isTrue);
    expect(value().value, isNull);
  });
}

class _ThrowingCovers extends FakeRemoteCovers {
  @override
  RemoteCoverLoad load(RemoteCoverRef ref, {bool urgent = false}) =>
      throw StateError('boom');
}
