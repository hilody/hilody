import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/ui/menus/menu_header.dart';
import 'package:kanaru/src/library/ui/menus/menu_model.dart';
import 'package:kanaru/src/media/domain/remote_covers.dart';
import 'package:kanaru/src/media/state/remote_covers_provider.dart';

import '../../../support/fake_remote_covers.dart';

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
    await tester.pumpWidget(
      ProviderScope(
        overrides: [remoteCoversProvider.overrideWithValue(covers)],
        child: const Directionality(
          textDirection: TextDirection.ltr,
          child: MenuHeaderView(
            header: MenuHeader(
              image: MenuImage.track,
              title: 'Blinding Lights',
              coverKey: 'local-key',
              remoteCover: RemoteCoverRef(
                installId: 'i',
                kind: RemoteCoverKind.track,
                itemId: 'x',
                url: 'https://img.example/x.jpg',
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(covers.loads, isEmpty);
  });
}
