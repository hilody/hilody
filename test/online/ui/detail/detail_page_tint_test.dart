import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/ui/detail/detail_header.dart';
import 'package:kanaru/src/library/ui/detail/detail_tint.dart';
import 'package:kanaru/src/media/domain/cover_colors.dart';
import 'package:kanaru/src/media/state/remote_cover_colors_provider.dart';
import 'package:kanaru/src/online/domain/contract/online_detail.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';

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
    await _open(tester, const AsyncData(_colors), []);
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
}
