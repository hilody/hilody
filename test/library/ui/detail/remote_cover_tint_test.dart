import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/ui/detail/detail_tint.dart';
import 'package:kanaru/src/media/domain/cover_colors.dart';
import 'package:kanaru/src/media/domain/remote_covers.dart';
import 'package:kanaru/src/media/state/remote_cover_colors_provider.dart';

const _cover = RemoteCoverRef(
  installId: 'src',
  kind: RemoteCoverKind.album,
  itemId: 'a1',
  url: 'https://cdn.example/a.jpg',
);

Future<(DetailTint, List<bool>)> _tintOf(
  WidgetTester tester,
  RemoteCoverRef? cover,
  AsyncValue<CoverColors?> answer,
) async {
  late DetailTint tint;
  final urgent = <bool>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        remoteCoverColorsProvider.overrideWith((ref, request) {
          urgent.add(request.urgent);
          return answer;
        }),
      ],
      child: Consumer(
        builder: (context, ref, _) {
          tint = watchRemoteCoverTint(ref, cover);
          return const SizedBox.shrink();
        },
      ),
    ),
  );
  return (tint, urgent);
}

void main() {
  testWidgets('no cover: no tint, nothing read', (tester) async {
    final (tint, asked) = await _tintOf(
      tester,
      null,
      const AsyncData<CoverColors?>(null),
    );
    expect(tint, DetailTint.none);
    expect(asked, isEmpty);
  });

  testWidgets('colours not known yet: loading, no palette', (tester) async {
    final (tint, _) = await _tintOf(
      tester,
      _cover,
      const AsyncLoading<CoverColors?>(),
    );
    expect(tint.loading, isTrue);
    expect(tint.palette, isNull);
  });

  testWidgets('cover without colours (miss, gray): no tint', (tester) async {
    final (tint, _) = await _tintOf(
      tester,
      _cover,
      const AsyncData<CoverColors?>(null),
    );
    expect(tint, DetailTint.none);
  });

  testWidgets('error: no tint', (tester) async {
    final (tint, _) = await _tintOf(
      tester,
      _cover,
      AsyncError<CoverColors?>('boom', StackTrace.empty),
    );
    expect(tint, DetailTint.none);
  });

  testWidgets('colours found: the palette, asked like the full-size cover', (
    tester,
  ) async {
    final (tint, asked) = await _tintOf(
      tester,
      _cover,
      const AsyncData<CoverColors?>(
        CoverColors(seed: 0xFF000001, palette: [0xFF112233, 0xFF445566]),
      ),
    );
    expect(tint.palette, [const Color(0xFF112233), const Color(0xFF445566)]);
    expect(tint.loading, isFalse);
    expect(asked, [true]);
  });

  testWidgets('an empty palette falls back to the seed', (tester) async {
    final (tint, _) = await _tintOf(
      tester,
      _cover,
      const AsyncData<CoverColors?>(CoverColors(seed: 0xFF112233, palette: [])),
    );
    expect(tint.palette, [const Color(0xFF112233)]);
  });
}
