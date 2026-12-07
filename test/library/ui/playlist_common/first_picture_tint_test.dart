import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/state/browse/custom_cover_index_providers.dart';
import 'package:kanaru/src/library/state/custom_cover_providers.dart';
import 'package:kanaru/src/library/ui/detail/detail_tint.dart';
import 'package:kanaru/src/library/ui/playlist_common/first_picture_tint.dart';
import 'package:kanaru/src/media/domain/cover_colors.dart';
import 'package:kanaru/src/media/domain/remote_covers.dart';
import 'package:kanaru/src/media/domain/track_art.dart';
import 'package:kanaru/src/media/state/remote_cover_colors_provider.dart';
import 'package:kanaru/src/playback/state/cover_providers.dart';

const _remote = RemoteCoverRef(
  installId: 'inst-1',
  kind: RemoteCoverKind.track,
  itemId: 'r1',
  url: 'https://cdn.example/a.jpg',
);
const _localKey = 'ab/0123456789abcdef0123456789abcdef';
const _customKey = 'cd/fedcba9876543210fedcba9876543210';
const _red = Color(0xFFCC3322);
const _green = Color(0xFF22AA44);
const _blue = Color(0xFF2233CC);

const _item = (kind: CustomCoverKind.playlist, itemKey: 'pl1');

final _localArt = const TrackArt.local(coverKey: _localKey, seed: 'a');
final _remoteArt = const TrackArt.remote(_remote, seed: 'b');

Future<DetailTint> _tint(
  WidgetTester tester,
  DetailTint Function(WidgetRef ref) read, {
  Set<String> customItems = const {},
}) async {
  late DetailTint tint;
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        coverColorsProvider.overrideWith(
          (ref, key) => Stream.value(
            CoverColors(
              seed: (key == _customKey ? _blue : _red).toARGB32(),
              palette: [(key == _customKey ? _blue : _red).toARGB32()],
            ),
          ),
        ),
        remoteCoverColorsProvider.overrideWith(
          (ref, request) => AsyncData<CoverColors?>(
            CoverColors(seed: _green.toARGB32(), palette: [_green.toARGB32()]),
          ),
        ),
        customCoverIndexProvider.overrideWith(
          (ref, kind) => Stream.value(customItems),
        ),
        customCoverFileProvider.overrideWith(
          (ref, item) => Stream.value(File('/covers/$_customKey.jpg')),
        ),
      ],
      child: Consumer(
        builder: (context, ref, _) {
          tint = read(ref);
          return const SizedBox.shrink();
        },
      ),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump();
  }
  return tint;
}

void main() {
  group('watchFirstPictureTint', () {
    testWidgets('no picture: no tint', (tester) async {
      expect(
        await _tint(tester, (ref) => watchFirstPictureTint(ref, null)),
        DetailTint.none,
      );
    });

    testWidgets('a local cover: its colours', (tester) async {
      final tint = await _tint(
        tester,
        (ref) => watchFirstPictureTint(ref, _localArt),
      );
      expect(tint.palette, [_red]);
    });

    testWidgets('a plugin cover only: its colours', (tester) async {
      final tint = await _tint(
        tester,
        (ref) => watchFirstPictureTint(ref, _remoteArt),
      );
      expect(tint.palette, [_green]);
    });

    testWidgets('neither a cover key nor a plugin cover: none', (tester) async {
      final tint = await _tint(
        tester,
        (ref) => watchFirstPictureTint(
          ref,
          const TrackArt.local(coverKey: null, seed: 'x'),
        ),
      );
      expect(tint, DetailTint.none);
    });
  });

  group('watchPlaylistTint', () {
    testWidgets('a plugin first picture tints the page', (tester) async {
      final tint = await _tint(
        tester,
        (ref) => watchPlaylistTint(ref, _item, _remoteArt),
      );
      expect(tint.palette, [_green]);
    });

    testWidgets('a local first picture keeps its own colours', (tester) async {
      final tint = await _tint(
        tester,
        (ref) => watchPlaylistTint(ref, _item, _localArt),
      );
      expect(tint.palette, [_red]);
    });

    testWidgets('a custom cover wins over a plugin picture', (tester) async {
      final tint = await _tint(
        tester,
        (ref) => watchPlaylistTint(ref, _item, _remoteArt),
        customItems: {'pl1'},
      );
      expect(tint.palette, [_blue]);
    });
  });
}
