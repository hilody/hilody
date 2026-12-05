import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/cover_files.dart';
import 'package:kanaru/src/media/domain/remote_covers.dart';
import 'package:kanaru/src/media/state/remote_covers_provider.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/ui/rows/online_card_cover.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../../support/fake_remote_covers.dart';

const _files = RemoteCoverFiles(
  thumbPath: '/cache/online-covers/g/c.thumb.jpg',
  fullPath: '/cache/online-covers/g/c.full.jpg',
);

OnlineCard _card(OnlineCardKind kind) => OnlineCard(
  kind: kind,
  id: 'card-1',
  title: 'Blinding Lights',
  artworkUrl: 'https://cdn.example/c.jpg',
);

Widget _host(FakeRemoteCovers covers, Widget child) => ProviderScope(
  overrides: [remoteCoversProvider.overrideWithValue(covers)],
  child: Directionality(textDirection: TextDirection.ltr, child: child),
);

void main() {
  testWidgets('shows the cover file once it is on disk', (tester) async {
    final covers = FakeRemoteCovers(answer: _files);
    addTearDown(covers.close);
    await tester.pumpWidget(
      _host(
        covers,
        OnlineCardCover(
          installId: 'inst',
          card: _card(OnlineCardKind.album),
          dimension: 56,
        ),
      ),
    );
    await tester.pump();
    final cover = tester.widget<KCover>(find.byType(KCover));
    expect((cover.image! as FileImage).file.path, _files.thumbPath);
    final ref = covers.loads.single.ref;
    expect(ref.kind, RemoteCoverKind.album);
    expect(ref.itemId, 'card-1');
    expect(ref.url, 'https://cdn.example/c.jpg');
    expect(ref.installId, 'inst');
  });

  testWidgets('full size asks urgently for the full file', (tester) async {
    final covers = FakeRemoteCovers(answer: _files);
    addTearDown(covers.close);
    await tester.pumpWidget(
      _host(
        covers,
        OnlineCardCover(
          installId: 'inst',
          card: _card(OnlineCardKind.track),
          dimension: 200,
          coverSize: CoverSize.full,
        ),
      ),
    );
    await tester.pump();
    final cover = tester.widget<KCover>(find.byType(KCover));
    expect((cover.image! as FileImage).file.path, _files.fullPath);
    expect(covers.loads.single.urgent, isTrue);
  });

  testWidgets('no cover is the placeholder seeded by the card id', (
    tester,
  ) async {
    final covers = FakeRemoteCovers(answer: const RemoteCoverNone());
    addTearDown(covers.close);
    await tester.pumpWidget(
      _host(
        covers,
        OnlineCardCover(
          installId: 'inst',
          card: _card(OnlineCardKind.playlist),
          dimension: 56,
        ),
      ),
    );
    await tester.pump();
    final cover = tester.widget<KCover>(find.byType(KCover));
    expect(cover.image, isNull);
    expect(cover.placeholderSeed, 'card-1');
  });

  testWidgets('only an artist cover is round', (tester) async {
    final covers = FakeRemoteCovers(answer: _files);
    addTearDown(covers.close);
    await tester.pumpWidget(
      _host(
        covers,
        OnlineCardCover(
          installId: 'inst',
          card: _card(OnlineCardKind.artist),
          dimension: 56,
        ),
      ),
    );
    await tester.pump();
    expect(tester.widget<KCover>(find.byType(KCover)).circle, isTrue);
    expect(covers.loads.single.ref.kind, RemoteCoverKind.artist);

    await tester.pumpWidget(
      _host(
        covers,
        OnlineCardCover(
          installId: 'inst',
          card: _card(OnlineCardKind.album),
          dimension: 56,
        ),
      ),
    );
    await tester.pump();
    expect(tester.widget<KCover>(find.byType(KCover)).circle, isFalse);
  });

  test('a page ref has the item key of the card that opened it', () {
    final card = _card(OnlineCardKind.artist);
    expect(
      remoteCoverItemKey(
        onlineItemCoverRef('inst', card.kind, card.id, card.artworkUrl),
      ),
      remoteCoverItemKey(onlineCardCoverRef('inst', card)),
    );
  });
}
