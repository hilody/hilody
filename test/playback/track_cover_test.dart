import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/cover_files.dart';
import 'package:hilody/src/media/domain/remote_covers.dart';
import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/media/state/remote_covers_provider.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/playback/state/cover_providers.dart';
import 'package:hilody/src/playback/ui/track_cover.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../support/async_settle.dart';
import '../support/fake_remote_covers.dart';
import '../support/test_app_paths.dart';

import 'package:hilody/src/media/domain/track_art.dart';

void main() {
  const key = 'ab/0123456789abcdef0123456789abcdef';
  late Directory cache;
  late CoverMissSink sink;
  late List<String> misses;

  setUp(() {
    cache = Directory.systemTemp.createTempSync('track_cover_test');
    sink = CoverMissSink();
    misses = [];
    sink.misses.listen(misses.add);
  });
  tearDown(() async {
    await sink.close();
    cache.deleteSync(recursive: true);
  });

  Widget app(String? coverKey) => ProviderScope(
    overrides: [
      appPathsProvider.overrideWithValue(TestAppPaths.single(cache)),
      coverMissesProvider.overrideWithValue(sink),
    ],
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: TrackCover(
        art: TrackArt.local(coverKey: coverKey, seed: 'album'),
        size: CoverSize.thumb,
        dimension: 48,
      ),
    ),
  );

  testWidgets('a valid key whose file is gone is reported once', (
    tester,
  ) async {
    await tester.runAsync(() => tester.pumpWidget(app(key)));
    await pumpUntil(tester, () => misses.isNotEmpty, what: 'a cover miss');
    expect(misses, [key]);
    expect(find.byType(KCover), findsOneWidget);
    expect(tester.widget<KCover>(find.byType(KCover)).image, isNull);
  });

  testWidgets('no key or a malformed key is a placeholder, not a miss', (
    tester,
  ) async {
    for (final k in <String?>[null, '../../etc/passwd']) {
      await tester.runAsync(() async {
        await tester.pumpWidget(app(k));
        // reuse-ok: test-real-sleep: negative-wait: no miss may be reported for a missing or malformed key; the check follows
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(tester.widget<KCover>(find.byType(KCover)).image, isNull);
    }
    expect(misses, isEmpty);
  });

  testWidgets('an existing file is shown and not reported', (tester) async {
    final file = File(
      '${cache.path}/${coverRelativePath(key, CoverSize.thumb)}',
    )..createSync(recursive: true);
    file.writeAsBytesSync(const [0]);
    await tester.runAsync(() => tester.pumpWidget(app(key)));
    await pumpUntil(
      tester,
      () => tester.widget<KCover>(find.byType(KCover)).image != null,
      what: 'the cover image',
    );
    expect(tester.widget<KCover>(find.byType(KCover)).image, isNotNull);
    expect(misses, isEmpty);
  });

  group('remote cover', () {
    const remote = RemoteTrackInfo(
      sourceId: 1,
      installId: 'inst',
      locator: 'a',
      coverUrl: 'https://cdn.example/a.jpg',
    );
    const files = RemoteCoverFiles(
      thumbPath: '/cache/online-covers/g/a.thumb.jpg',
      fullPath: '/cache/online-covers/g/a.full.jpg',
    );

    Widget remoteApp(
      FakeRemoteCovers covers, {
      String? coverKey,
      CoverSize size = CoverSize.thumb,
      bool show = true,
    }) => ProviderScope(
      overrides: [
        appPathsProvider.overrideWithValue(TestAppPaths.single(cache)),
        coverMissesProvider.overrideWithValue(sink),
        remoteCoversProvider.overrideWithValue(covers),
      ],
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: show
            ? TrackCover(
                art: TrackArt.remote(
                  remoteCoverOfTrack(remote),
                  seed: 'album',
                ).withCoverKey(coverKey),
                size: size,
                dimension: 48,
              )
            : const SizedBox(),
      ),
    );

    ImageProvider? shown(WidgetTester tester) {
      final image = tester.widget<KCover>(find.byType(KCover)).image;
      return image;
    }

    testWidgets('shows the thumb file, and the full file at full size', (
      tester,
    ) async {
      final covers = FakeRemoteCovers(answer: files);
      addTearDown(covers.close);
      await tester.pumpWidget(remoteApp(covers));
      await tester.pump();
      expect((shown(tester) as FileImage).file.path, files.thumbPath);
      expect(covers.loads.single.urgent, isFalse);

      final full = FakeRemoteCovers(answer: files);
      addTearDown(full.close);
      await tester.pumpWidget(remoteApp(full, size: CoverSize.full));
      await tester.pump();
      expect((shown(tester) as FileImage).file.path, files.fullPath);
      expect(full.loads.single.urgent, isTrue);
    });

    testWidgets('a miss is the placeholder and no cover miss is reported', (
      tester,
    ) async {
      final covers = FakeRemoteCovers(answer: const RemoteCoverNone());
      addTearDown(covers.close);
      await tester.pumpWidget(remoteApp(covers));
      await tester.pump();
      expect(shown(tester), isNull);
      expect(misses, isEmpty);
    });

    testWidgets('a valid local key wins: the port is never asked', (
      tester,
    ) async {
      final file = File(
        '${cache.path}/${coverRelativePath(key, CoverSize.thumb)}',
      )..createSync(recursive: true);
      file.writeAsBytesSync(const [0]);
      final covers = FakeRemoteCovers(answer: files);
      addTearDown(covers.close);
      await tester.runAsync(
        () => tester.pumpWidget(remoteApp(covers, coverKey: key)),
      );
      await tester.pump();
      expect(covers.loads, isEmpty);
      expect((shown(tester) as FileImage).file.path, file.path);
    });

    testWidgets('removing the widget releases the load', (tester) async {
      final covers = FakeRemoteCovers();
      addTearDown(covers.close);
      await tester.pumpWidget(remoteApp(covers));
      await tester.pump();
      expect(covers.held, 1);
      await tester.pumpWidget(remoteApp(covers, show: false));
      await tester.pump();
      await tester.pump();
      expect(covers.held, 0);
      expect(covers.released, 1);
    });

    testWidgets(
      'blankUntilImage paints nothing while remote full cover is pending or missing',
      (tester) async {
        for (final answer in <RemoteCoverResult?>[
          null,
          const RemoteCoverNone(),
        ]) {
          final covers = FakeRemoteCovers(answer: answer);
          addTearDown(covers.close);
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                appPathsProvider.overrideWithValue(TestAppPaths.single(cache)),
                coverMissesProvider.overrideWithValue(sink),
                remoteCoversProvider.overrideWithValue(covers),
              ],
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Stack(
                  children: [
                    const SizedBox(
                      key: ValueKey('thumb'),
                      width: 120,
                      height: 120,
                    ),
                    TrackCover(
                      art: TrackArt.remote(
                        remoteCoverOfTrack(remote),
                        seed: 'album',
                      ),
                      size: CoverSize.full,
                      dimension: 120,
                      blankUntilImage: true,
                    ),
                  ],
                ),
              ),
            ),
          );
          await tester.pump();
          expect(find.byKey(const ValueKey('thumb')), findsOneWidget);
          expect(
            find.descendant(
              of: find.byType(TrackCover),
              matching: find.byType(DecoratedBox),
            ),
            findsNothing,
          );
          expect(
            find.descendant(
              of: find.byType(TrackCover),
              matching: find.byType(Image),
            ),
            findsNothing,
          );
        }
      },
    );
  });
}
