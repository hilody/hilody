import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/ui/detail/detail_header.dart';
import 'package:kanaru/src/library/ui/detail/detail_tint.dart';
import 'package:kanaru/src/media/domain/cover_colors.dart';
import 'package:kanaru/src/media/domain/remote_covers.dart';
import 'package:kanaru/src/media/state/remote_cover_colors_provider.dart';
import 'package:kanaru/src/media/state/remote_covers_provider.dart';
import 'package:kanaru/src/online/domain/contract/online_detail.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';

import '../../../support/fake_remote_covers.dart';
import 'detail_support.dart';

const _colors = CoverColors(seed: 0xFF000001, palette: [0xFF112233]);

DetailTint _tint(WidgetTester tester) =>
    tester.widget<DetailFrame>(find.byType(DetailFrame)).tint!;

Future<DetailHarness> _open(
  WidgetTester tester,
  AsyncValue<CoverColors?> colors,
  List<Object?> askedUrls,
) => pumpDetail(
  tester,
  overrides: [
    remoteCoverColorsProvider.overrideWith((ref, request) {
      askedUrls.add(request.ref.url);
      return colors;
    }),
  ],
);

void main() {
  const head = DetailHeader(
    title: 'After Hours',
    artworkUrl: 'https://cdn.example/hero.jpg',
  );

  testWidgets('loading skeleton: plain surface waiting for colours', (
    tester,
  ) async {
    // The colours are never read before the page has loaded.
    await pumpDetail(
      tester,
      overrides: [
        remoteCoverColorsProvider.overrideWith(
          (ref, request) => throw StateError('read while loading'),
        ),
      ],
    );
    await tester.pump();
    expect(_tint(tester).loading, isTrue);
    expect(_tint(tester).palette, isNull);
  });

  testWidgets('loaded page: tinted with the colours of the hero cover', (
    tester,
  ) async {
    final asked = <Object?>[];
    final h = await _open(tester, const AsyncData(_colors), asked);
    await h.answer(tester, answerWith(head: head, tracks: [albumSong(1)]));
    expect(_tint(tester).palette, [const Color(0xFF112233)]);
    expect(asked, contains('https://cdn.example/hero.jpg'));
  });

  testWidgets('loaded page, colours still loading: loading tint', (
    tester,
  ) async {
    final h = await _open(tester, const AsyncLoading(), []);
    await h.answer(tester, answerWith(head: head, tracks: [albumSong(1)]));
    expect(_tint(tester).loading, isTrue);
  });

  testWidgets('loaded page, cover without colours: no tint', (tester) async {
    final h = await _open(tester, const AsyncData(null), []);
    await h.answer(tester, answerWith(head: head, tracks: [albumSong(1)]));
    expect(_tint(tester), DetailTint.none);
  });

  testWidgets('empty page (no hero): no tint', (tester) async {
    final asked = <Object?>[];
    final h = await _open(tester, const AsyncData(_colors), asked);
    await h.answer(tester, answerWith(head: head));
    expect(_tint(tester), DetailTint.none);
  });

  testWidgets('failed page: no tint', (tester) async {
    final h = await _open(tester, const AsyncData(_colors), []);
    await h.answer(tester, failedWith(OnlineFailureKind.gone));
    expect(_tint(tester), DetailTint.none);
  });

  testWidgets('needs-config page: no tint', (tester) async {
    await pumpDetail(
      tester,
      configMissing: true,
      overrides: [
        remoteCoverColorsProvider.overrideWith(
          (ref, request) => const AsyncData(_colors),
        ),
      ],
    );
    expect(_tint(tester), DetailTint.none);
  });

  testWidgets('wide layout passes the tint too', (tester) async {
    final h = await pumpDetail(
      tester,
      width: 1280,
      overrides: [
        remoteCoverColorsProvider.overrideWith(
          (ref, request) => const AsyncData(_colors),
        ),
      ],
    );
    await h.answer(tester, answerWith(head: head, tracks: [albumSong(1)]));
    expect(_tint(tester).palette, [const Color(0xFF112233)]);
  });

  testWidgets('the tint and the hero share one urgent cover load', (
    tester,
  ) async {
    final covers = FakeRemoteCovers(
      answer: const RemoteCoverFiles(
        thumbPath: '/cache/t.jpg',
        fullPath: '/cache/f.jpg',
      ),
    );
    addTearDown(covers.close);
    final h = await pumpDetail(
      tester,
      overrides: [remoteCoversProvider.overrideWithValue(covers)],
    );
    await h.answer(tester, answerWith(head: head, tracks: [albumSong(1)]));
    // The track rows load their own covers; the page item loads once.
    final page = covers.loads.where((l) => l.ref.itemId == 'alb-1');
    expect(page, hasLength(1));
    expect(page.single.urgent, isTrue);
    expect(page.single.ref.url, 'https://cdn.example/hero.jpg');
  });
}
