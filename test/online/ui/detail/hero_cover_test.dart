import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/remote_covers.dart';
import 'package:kanaru/src/media/state/remote_covers_provider.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/domain/contract/online_detail.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../../../support/fake_remote_covers.dart';
import '../online_ui_support.dart' show sourceId;
import 'detail_support.dart';

const _files = RemoteCoverFiles(
  thumbPath: '/cache/online-covers/g/c.thumb.jpg',
  fullPath: '/cache/online-covers/g/c.full.jpg',
);

Future<(FakeRemoteCovers, DetailHarness)> _openWith(
  WidgetTester tester,
  OnlineCardKind kind,
  String id,
) async {
  final covers = FakeRemoteCovers(answer: _files);
  addTearDown(covers.close);
  final h = await pumpDetail(
    tester,
    kind: kind,
    id: id,
    overrides: [remoteCoversProvider.overrideWithValue(covers)],
  );
  await h.answer(
    tester,
    answerWith(
      tracks: [albumSong(1)],
      head: const DetailHeader(
        title: 'After Hours',
        artworkUrl: 'https://cdn.example/hero.jpg',
      ),
    ),
  );
  await tester.pump();
  return (covers, h);
}

Future<FakeRemoteCovers> _open(
  WidgetTester tester,
  OnlineCardKind kind,
  String id,
) async => (await _openWith(tester, kind, id)).$1;

void main() {
  testWidgets('the album hero asks urgently for the full cover', (
    tester,
  ) async {
    final covers = await _open(tester, OnlineCardKind.album, 'alb-1');
    final ref = covers.loads.first.ref;
    expect(ref.kind, RemoteCoverKind.album);
    expect(ref.itemId, 'alb-1');
    expect(ref.installId, sourceId);
    expect(ref.url, 'https://cdn.example/hero.jpg');
    expect(covers.loads.first.urgent, isTrue);
    final cover = tester.widget<KCover>(find.byType(KCover).first);
    expect((cover.image! as FileImage).file.path, _files.fullPath);
    expect(cover.circle, isFalse);
  });

  testWidgets('the artist hero cover is round', (tester) async {
    final covers = await _open(tester, OnlineCardKind.artist, 'ar1');
    expect(covers.loads.first.ref.kind, RemoteCoverKind.artist);
    final cover = tester.widget<KCover>(find.byType(KCover).first);
    expect(cover.circle, isTrue);
    expect((cover.image! as FileImage).file.path, _files.fullPath);
  });

  testWidgets('one load serves the hero and leaving the page releases it', (
    tester,
  ) async {
    // The online hero never sets framedCover, so the cover is built once.
    final (covers, h) = await _openWith(tester, OnlineCardKind.album, 'alb-1');
    // The track rows draw their own covers (kind track); count the hero's.
    final hero = covers.loads.where(
      (l) => l.ref.kind == RemoteCoverKind.album && l.ref.itemId == 'alb-1',
    );
    expect(hero, hasLength(1));
    expect(hero.where((l) => !l.released), hasLength(1));
    h.router.pop();
    await tester.pumpAndSettle();
    await tester.pump();
    expect(find.text('online stub'), findsOneWidget);
    expect(covers.held, 0);
    expect(hero.every((l) => l.released), isTrue);
  });
}
