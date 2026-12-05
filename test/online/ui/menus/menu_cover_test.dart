import 'dart:io' show File;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/ui/menus/menu_header.dart';
import 'package:kanaru/src/media/domain/remote_covers.dart';
import 'package:kanaru/src/media/state/remote_covers_provider.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:kanaru/src/online/ui/rows/online_card_tile.dart';
import 'package:kanaru/src/online/ui/rows/online_song_row.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../../../support/fake_remote_covers.dart';
import '../../state/browse/browse_fixtures.dart' show browseKey;
import '../online_ui_support.dart' show sourceId;
import 'menu_support.dart';

const _listKey = SearchListKey((installId: sourceId, query: 'q'));

const _files = RemoteCoverFiles(
  thumbPath: '/covers/t.jpg',
  fullPath: '/covers/f.jpg',
);

const _song = OnlineCard(
  kind: OnlineCardKind.track,
  id: 'blinding-lights',
  title: 'Blinding Lights',
  artist: 'The Weeknd',
  artworkUrl: 'https://img.example/bl.jpg',
  webUrl: 'https://music.audius.co/the-weeknd/blinding-lights',
);

const _artist = OnlineCard(
  kind: OnlineCardKind.artist,
  id: 'the-weeknd',
  title: 'The Weeknd',
  artworkUrl: 'https://img.example/tw.jpg',
);

const _album = OnlineCard(
  kind: OnlineCardKind.album,
  id: 'after-hours',
  title: 'After Hours',
  artist: 'The Weeknd',
  artworkUrl: 'https://img.example/ah.jpg',
  webUrl: 'https://music.audius.co/the-weeknd/after-hours',
);

Finder get _headerCover => find.descendant(
  of: find.byType(MenuHeaderView),
  matching: find.byType(KCover),
);

KCover _cover(WidgetTester tester) => tester.widget<KCover>(_headerCover);

void main() {
  testWidgets('a song menu header shows the cover of the card', (tester) async {
    final covers = FakeRemoteCovers(answer: _files);
    final rig = MenuRig();
    await rig.pump(
      tester,
      OnlineSongRow(
        card: _song,
        listKey: BrowseListKey(browseKey, 0),
        onPlay: () {},
      ),
      extra: [remoteCoversProvider.overrideWithValue(covers)],
    );
    await tester.tap(find.byIcon(KIcons.moreVert));
    await settleMenu(tester);
    final wanted = RemoteCoverRef(
      installId: sourceId,
      kind: RemoteCoverKind.track,
      itemId: _song.id,
      url: _song.artworkUrl,
    );
    expect(covers.loads.map((l) => l.ref), everyElement(wanted));
    expect(_cover(tester).image, FileImage(File(_files.thumbPath)));
    expect(_cover(tester).circle, isFalse);
  });

  testWidgets('an artist card menu header is round; no link = placeholder', (
    tester,
  ) async {
    final covers = FakeRemoteCovers(answer: const RemoteCoverNone());
    final rig = MenuRig();
    await rig.pump(
      tester,
      SizedBox(
        width: 180,
        height: 260,
        child: OnlineCardTile(card: _artist, listKey: _listKey),
      ),
      extra: [remoteCoversProvider.overrideWithValue(covers)],
    );
    await tester.longPress(find.text(_artist.title));
    await settleMenu(tester);
    expect(
      covers.loads.map((l) => l.ref.kind),
      everyElement(RemoteCoverKind.artist),
    );
    expect(_cover(tester).circle, isTrue);
    expect(_cover(tester).image, isNull);
    expect(tester.getSize(_headerCover), const Size.square(56));
  });

  testWidgets('an album card menu header is square with the card cover', (
    tester,
  ) async {
    final covers = FakeRemoteCovers(answer: _files);
    final rig = MenuRig();
    await rig.pump(
      tester,
      SizedBox(
        width: 180,
        height: 260,
        child: OnlineCardTile(card: _album, listKey: _listKey),
      ),
      extra: [remoteCoversProvider.overrideWithValue(covers)],
    );
    await tester.longPress(find.text(_album.title));
    await settleMenu(tester);
    final wanted = RemoteCoverRef(
      installId: sourceId,
      kind: RemoteCoverKind.album,
      itemId: _album.id,
      url: _album.artworkUrl,
    );
    expect(covers.loads.map((l) => l.ref), everyElement(wanted));
    expect(_cover(tester).circle, isFalse);
    expect(_cover(tester).image, FileImage(File(_files.thumbPath)));
  });
}
