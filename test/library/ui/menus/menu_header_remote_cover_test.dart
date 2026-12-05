import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/ui/menus/menu_header.dart';
import 'package:kanaru/src/library/ui/menus/menu_model.dart';
import 'package:kanaru/src/media/domain/cover_files.dart';
import 'package:kanaru/src/media/domain/remote_covers.dart';
import 'package:kanaru/src/platform/state/platform_providers.dart';
import 'package:path/path.dart' as p;
import 'package:kanaru/src/media/state/remote_covers_provider.dart';

import '../../../support/fake_remote_covers.dart';
import '../../../support/test_app_paths.dart';

import 'package:kanaru/src/media/domain/track_art.dart';

void main() {
  testWidgets('a header without remoteCover never asks the remote covers', (
    tester,
  ) async {
    final covers = FakeRemoteCovers();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [remoteCoversProvider.overrideWithValue(covers)],
        child: const Directionality(
          textDirection: TextDirection.ltr,
          child: MenuHeaderView(
            header: MenuHeader(image: MenuImage.tile, title: 'Songs'),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(covers.loads, isEmpty);
  });

  testWidgets('a local coverKey wins: the remote cover is never loaded', (
    tester,
  ) async {
    final covers = FakeRemoteCovers();
    // The local cover file exists, so the header has no reason to ask for the
    // remote one.
    final cache = Directory.systemTemp.createTempSync('menu_header_cover');
    addTearDown(() => cache.deleteSync(recursive: true));
    final key = '00/${'a' * 32}';
    File(p.join(cache.path, coverRelativePath(key, CoverSize.thumb)))
      ..createSync(recursive: true)
      ..writeAsBytesSync(const [0]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          remoteCoversProvider.overrideWithValue(covers),
          appPathsProvider.overrideWithValue(TestAppPaths.single(cache)),
        ],
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: MenuHeaderView(
            header: MenuHeader(
              image: MenuImage.track,
              title: 'Blinding Lights',
              art: TrackArt.remote(
                RemoteCoverRef(
                  installId: 'i',
                  kind: RemoteCoverKind.track,
                  itemId: 'x',
                  url: 'https://img.example/x.jpg',
                ),
                seed: 's',
              ).withCoverKey(key),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(covers.loads, isEmpty);
  });
}
