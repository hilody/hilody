import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Theme;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/media/domain/cover_colors.dart';
import 'package:kanaru/src/media/domain/remote_covers.dart';
import 'package:kanaru/src/media/state/remote_cover_colors_provider.dart';
import 'package:kanaru/src/media/state/remote_covers_provider.dart';
import 'package:kanaru/src/online/domain/contract/online_capabilities.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:kanaru/src/online/ui/rows/online_top_result_buttons.dart';
import 'package:kanaru/src/online/ui/rows/online_top_result_card.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show AsyncData, AsyncLoading;
import 'package:flutter_riverpod/misc.dart' show Override;

import '../../support/fake_remote_covers.dart';
import 'menus/menu_support.dart';
import 'online_ui_support.dart' show sourceId;
import 'results_test_support.dart';

const _key = SearchListKey((installId: sourceId, query: 'q'));
const _pages = OnlineCapabilities(album: true, artist: true, playlist: true);

AppLocalizations get _en => lookupAppLocalizations(const Locale('en'));

OnlineCard _linked(OnlineCard c) => OnlineCard(
  kind: c.kind,
  id: c.id,
  title: c.title,
  artist: c.artist,
  subtitle: c.subtitle,
  webUrl: 'https://music.audius.co/${c.id}',
);

Future<MenuRig> _pump(
  WidgetTester tester,
  OnlineCard card, {
  double width = 412,
  bool onPlay = true,
  OnlineCapabilities capabilities = _pages,
  bool copyable = true,
  List<Override> extra = const [],
}) async {
  final rig = MenuRig(capabilities: capabilities, copyable: copyable);
  await rig.pump(
    tester,
    Center(
      child: OnlineTopResultCard(
        card: card,
        listKey: _key,
        onPlay: onPlay ? (_) {} : null,
      ),
    ),
    width: width,
    extra: extra,
  );
  return rig;
}

Finder _label(String label) => find.bySemanticsLabel(label);
Finder get _play => find.text(_en.onlinePlay);
Finder get _heart => _label(_en.libraryFavoriteLabel);
Finder get _more => _label(_en.libraryMenuMore);
Finder get _addTo => _label(_en.onlineAddTo);

/// The card's surface (the first clip under it; the cover's comes later).
Finder get _surface => find
    .descendant(
      of: find.byType(OnlineTopResultCard),
      matching: find.byType(ClipRRect),
    )
    .first;
double _height(WidgetTester tester) => tester.getSize(_surface).height;

final _both = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.linux,
});

void main() {
  group('lines', () {
    testWidgets('a track: artist, then subtitle, album or length', (
      tester,
    ) async {
      await _pump(tester, topSong);
      expect(find.text('The Weeknd'), findsOneWidget);
      expect(find.text('3:20'), findsOneWidget);
      expect(find.textContaining('·'), findsNothing, reason: 'no kind word');
      expect(find.text(_en.onlineKindSong), findsNothing);

      await _pump(
        tester,
        const OnlineCard(
          kind: OnlineCardKind.track,
          id: 't',
          title: 'Blinding Lights',
          artist: 'The Weeknd',
          album: CardRef(name: 'After Hours'),
          duration: Duration(minutes: 3),
        ),
      );
      expect(find.text('After Hours'), findsOneWidget);
      expect(find.text('3:00'), findsNothing, reason: 'album wins');

      await _pump(
        tester,
        const OnlineCard(
          kind: OnlineCardKind.track,
          id: 't',
          title: 'Blinding Lights',
          artist: 'The Weeknd',
          subtitle: '2019 single',
          album: CardRef(name: 'After Hours'),
        ),
      );
      expect(find.text('2019 single'), findsOneWidget);
      expect(find.text('After Hours'), findsNothing, reason: 'subtitle wins');
    });

    testWidgets('a track: unknown artist, missing third line dropped', (
      tester,
    ) async {
      await _pump(
        tester,
        const OnlineCard(
          kind: OnlineCardKind.track,
          id: 't',
          title: 'Radio One',
        ),
      );
      expect(find.text(_en.libraryInfoUnknownArtist), findsOneWidget);
      // Exactly two parts: the title and the unknown-artist line.
      expect(
        find.bySemanticsLabel('Radio One, ${_en.libraryInfoUnknownArtist}'),
        findsOneWidget,
      );
    });

    testWidgets('album / playlist / artist: owner, else subtitle, else '
        '"kind · source" on line 2; the subtitle under an owner', (
      tester,
    ) async {
      await _pump(
        tester,
        const OnlineCard(
          kind: OnlineCardKind.album,
          id: 'a',
          title: 'After Hours',
          artist: 'The Weeknd',
          subtitle: '2020 · 14 songs',
        ),
      );
      expect(find.text('The Weeknd'), findsOneWidget);
      expect(find.text('2020 · 14 songs'), findsOneWidget);
      expect(find.text(_en.onlineKindAlbum), findsNothing);

      await _pump(
        tester,
        const OnlineCard(
          kind: OnlineCardKind.playlist,
          id: 'p',
          title: "Today's Top Hits",
          subtitle: '50 songs',
        ),
      );
      expect(find.text('50 songs'), findsOneWidget);
      expect(find.text(_en.onlineKindPlaylist), findsNothing);

      // Neither an owner nor a subtitle: the kind and the source, so line 2
      // is never empty.
      await _pump(tester, artistCard);
      expect(find.text('Dua Lipa'), findsOneWidget);
      expect(find.text('${_en.onlineKindArtist} · Audius'), findsOneWidget);
    });

    testWidgets('artists[] stands in for a missing artist on every kind', (
      tester,
    ) async {
      for (final kind in OnlineCardKind.values) {
        await _pump(
          tester,
          OnlineCard(
            kind: kind,
            id: 'k',
            title: 'Dawn FM',
            artists: const [
              CardRef(name: 'The Weeknd'),
              CardRef(name: 'Lil Wayne'),
            ],
          ),
        );
        expect(
          find.text('The Weeknd, Lil Wayne'),
          findsOneWidget,
          reason: kind.name,
        );
      }
    });

    testWidgets('a card with neither says "kind · source" for each kind', (
      tester,
    ) async {
      for (final (kind, label) in [
        (OnlineCardKind.album, _en.onlineKindAlbum),
        (OnlineCardKind.playlist, _en.onlineKindPlaylist),
        (OnlineCardKind.artist, _en.onlineKindArtist),
      ]) {
        await _pump(tester, OnlineCard(kind: kind, id: 'k', title: 'Dawn FM'));
        expect(find.text('$label · Audius'), findsOneWidget, reason: label);
      }
    });

    testWidgets('the card reads as "title, line 2, line 3", with buttons '
        'too', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, topSong);
      expect(_label('Blinding Lights, The Weeknd, 3:20'), findsOneWidget);
      expect(_play, findsOneWidget);
      expect(_more, findsOneWidget, reason: 'buttons keep their semantics');

      await _pump(tester, albumCard, capabilities: const OnlineCapabilities());
      expect(
        tester.getSemantics(find.byType(OnlineTopResultCard)),
        isSemantics(label: 'After Hours, The Weeknd'),
      );
      semantics.dispose();
    });
  });

  group('buttons', () {
    testWidgets('a track: Phát, ♥, ⋮; nothing else', (tester) async {
      await _pump(tester, topSong);
      expect(_play, findsOneWidget);
      expect(_heart, findsOneWidget);
      expect(_more, findsOneWidget);
      expect(_addTo, findsNothing);
      expect(find.text('Radio'), findsNothing);
    });

    testWidgets('a track nobody plays keeps ♥ and ⋮ without Phát', (
      tester,
    ) async {
      await _pump(tester, topSong, onPlay: false);
      expect(_play, findsNothing);
      expect(_heart, findsOneWidget);
      expect(_more, findsOneWidget);
    });

    for (final card in [albumCard, artistCard, playlistCard]) {
      testWidgets('${card.kind.name} with a page: Phát, Thêm vào…, ⋮', (
        tester,
      ) async {
        await _pump(tester, card);
        expect(_play, findsOneWidget);
        expect(_addTo, findsOneWidget);
        expect(_more, findsOneWidget);
        expect(_heart, findsNothing);
      });

      testWidgets('${card.kind.name} without a page and a copyable link: '
          'only ⋮', (tester) async {
        await _pump(
          tester,
          _linked(card),
          capabilities: const OnlineCapabilities(),
        );
        expect(_more, findsOneWidget);
        expect(_play, findsNothing);
        expect(_addTo, findsNothing);
      });

      testWidgets('${card.kind.name} without a page and no usable link: no '
          'buttons', (tester) async {
        await _pump(
          tester,
          _linked(card),
          capabilities: const OnlineCapabilities(),
          copyable: false,
        );
        expect(_more, findsNothing);
        expect(_play, findsNothing);
        await _pump(tester, card, capabilities: const OnlineCapabilities());
        expect(_more, findsNothing, reason: 'no link at all');
      });
    }

    testWidgets('the group is right-aligned, gap 4, icon buttons 36', (
      tester,
    ) async {
      await _pump(tester, topSong, width: 1280);
      final card = tester.getRect(_surface);
      final more = tester.getRect(_more);
      // 12 padding to the card's edge.
      expect(card.right - more.right, 12);
      expect(more.size, const Size(36, 36));
      expect(tester.getSize(_heart), const Size(36, 36));
      expect(
        tester.getRect(_more).left - tester.getRect(_heart).right,
        KSpace.x1,
      );
    });
  });

  group('layout', () {
    testWidgets('mobile card with buttons is 160 high, without 96; desktop '
        'always 96', (tester) async {
      await _pump(tester, topSong);
      expect(_height(tester), 160);
      await _pump(tester, _linked(albumCard), capabilities: _pages);
      expect(_height(tester), 160);
      await _pump(
        tester,
        _linked(albumCard),
        capabilities: const OnlineCapabilities(),
      );
      expect(_height(tester), 160, reason: 'a ⋮-only card has its row too');
      await _pump(tester, albumCard, capabilities: const OnlineCapabilities());
      expect(_height(tester), 96);

      await _pump(tester, topSong, width: 1280);
      expect(_height(tester), 96);
      await _pump(tester, albumCard, width: 1280);
      expect(_height(tester), 96);
    }, variant: _both);

    testWidgets('mobile: group on its own row, aligned to the end, 16 under '
        'the head; desktop: beside the text', (tester) async {
      await _pump(tester, topSong);
      final cover = tester.getBottomLeft(find.byType(KCover)).dy;
      final row = tester.getRect(_more);
      // 16 gap, then the row centres the 36 dp button in its 48 dp.
      expect(row.top - cover, 16 + 6);
      expect(tester.getRect(_surface).right - row.right, 12);

      await _pump(tester, topSong, width: 1280);
      final title = tester.getTopLeft(find.text('Blinding Lights'));
      final cover2 = tester.getTopRight(find.byType(KCover)).dx;
      expect(title.dx - cover2, 16);
      expect(tester.getTopLeft(_play).dx, greaterThan(title.dx + 100));
      expect(
        tester.getCenter(_play).dy,
        closeTo(tester.getCenter(find.byType(KCover)).dy, 1),
      );
    }, variant: _both);
  });

  group('focus', () {
    testWidgets('the ring marks the card, never a button of its group', (
      tester,
    ) async {
      await _pump(tester, topSong);
      bool ring() => tester.widget<KFocusRing>(find.byType(KFocusRing)).focused;
      bool inGroup(FocusNode n) =>
          n.context
              ?.findAncestorWidgetOfExactType<OnlineTopResultButtonGroup>() !=
          null;
      bool inCard(FocusNode n) =>
          n.context?.findAncestorWidgetOfExactType<OnlineTopResultCard>() !=
          null;
      final nodes = FocusManager.instance.rootScope.descendants
          .where((n) => n.canRequestFocus && inCard(n))
          .toList();
      var buttons = 0;
      var onSurface = false;
      for (final n in nodes) {
        n.requestFocus();
        await tester.pumpAndSettle();
        if (inGroup(n)) {
          buttons++;
          expect(ring(), isFalse, reason: 'focus on a button');
        } else if (ring()) {
          onSurface = true;
        }
      }
      expect(buttons, greaterThanOrEqualTo(3), reason: 'Phát, ♥, ⋮');
      expect(onSurface, isTrue, reason: 'focus on the card surface');
    });
  });

  group('backdrop', () {
    // The blurred picture: a resized image drawn to cover at high quality.
    final backdropImage = find.byWidgetPredicate(
      (w) =>
          w is Image &&
          w.image is ResizeImage &&
          w.fit == BoxFit.cover &&
          w.filterQuality == FilterQuality.high,
    );
    KBlurredCoverBackground back(WidgetTester tester) => tester
        .widget<KBlurredCoverBackground>(find.byType(KBlurredCoverBackground));

    const files = RemoteCoverFiles(
      thumbPath: '/cache/online-covers/g/c.thumb.jpg',
      fullPath: '/cache/online-covers/g/c.full.jpg',
    );

    testWidgets('neutral surface with no picture and no palette before the '
        'cover and its colours are known', (tester) async {
      await _pump(
        tester,
        topSong,
        extra: [
          remoteCoverColorsProvider.overrideWith(
            (ref, request) => const AsyncLoading(),
          ),
        ],
      );
      expect(back(tester).image, isNull);
      expect(back(tester).palette, isNull);
      expect(backdropImage, findsNothing);
    });

    testWidgets('a small picture of the thumbnail and the palette once known; '
        'one request for both, not urgent', (tester) async {
      final urgent = <bool>[];
      await _pump(
        tester,
        topSong,
        extra: [
          remoteCoverColorsProvider.overrideWith((ref, request) {
            urgent.add(request.urgent);
            return const AsyncData(
              CoverColors(seed: 0xFF000001, palette: [0xFF112233]),
            );
          }),
          remoteCoverProvider.overrideWith((ref, request) {
            urgent.add(request.urgent);
            return files;
          }),
        ],
      );
      expect(back(tester).palette, [const Color(0xFF112233)]);
      final image = back(tester).image! as ResizeImage;
      expect((image.imageProvider as FileImage).file.path, files.thumbPath);
      expect(image.width, lessThanOrEqualTo(64));
      expect(backdropImage, findsOneWidget);
      expect(urgent, isNotEmpty);
      expect(urgent, everyElement(isFalse));
    });

    Color? colour(WidgetTester tester, String text) =>
        tester.widget<Text>(find.text(text)).style?.color;

    void expectWhite(WidgetTester tester) {
      expect(colour(tester, 'Blinding Lights'), const Color(0xFFFFFFFF));
      final line = colour(tester, 'The Weeknd')!;
      expect(line.withValues(alpha: 1), const Color(0xFFFFFFFF));
      expect(line.a, closeTo(0.85, 0.01));
      final theme = Theme.of(tester.element(find.text('Blinding Lights')));
      expect(theme.colorScheme.brightness, Brightness.light);
      expect(theme.colorScheme.primary, const Color(0xFFFFFFFF));
    }

    testWidgets('the focus ring sits outside the card and uses the page '
        'primary', (tester) async {
      await _pump(tester, topSong);
      final ring = find.byType(KFocusRing);
      expect(
        find.descendant(
          of: find.byType(KBlurredCoverBackground),
          matching: ring,
        ),
        findsNothing,
      );
      final page = Theme.of(tester.element(ring)).colorScheme.primary;
      expect(page, isNot(const Color(0xFFFFFFFF)));
      expect(tester.widget<KFocusRing>(ring).inset, 2);
    });

    testWidgets('title and lines are white in the light theme before the '
        'picture', (tester) async {
      await _pump(
        tester,
        topSong,
        extra: [
          remoteCoverColorsProvider.overrideWith(
            (ref, request) => const AsyncLoading(),
          ),
        ],
      );
      expectWhite(tester);
    });

    testWidgets('and the same white once the picture is there', (tester) async {
      await _pump(
        tester,
        topSong,
        extra: [
          remoteCoverColorsProvider.overrideWith(
            (ref, request) => const AsyncData(
              CoverColors(seed: 0xFFF5F2EA, palette: [0xFFF5F2EA]),
            ),
          ),
        ],
      );
      expectWhite(tester);
    });
  });

  testWidgets('the cover comes from the port with the install id', (
    tester,
  ) async {
    const files = RemoteCoverFiles(
      thumbPath: '/cache/online-covers/g/c.thumb.jpg',
      fullPath: '/cache/online-covers/g/c.full.jpg',
    );
    final covers = FakeRemoteCovers(answer: files);
    addTearDown(covers.close);
    const card = OnlineCard(
      kind: OnlineCardKind.track,
      id: 'top-1',
      title: 'Blinding Lights',
      artworkUrl: 'https://cdn.example/t.jpg',
    );
    await _pump(
      tester,
      card,
      extra: [remoteCoversProvider.overrideWithValue(covers)],
    );
    await tester.pump();
    final cover = tester.widget<KCover>(find.byType(KCover));
    expect((cover.image! as FileImage).file.path, files.thumbPath);
    expect(covers.loads.single.ref.installId, sourceId);
    expect(covers.loads.single.ref.itemId, 'top-1');
  });

  testWidgets(
    'the artist card cover has a round outline, a track a square one',
    (tester) async {
      await _pump(tester, artistCard);
      await tester.pump();
      var d =
          tester.widget<DecoratedBox>(find.byKey(kCoverOutlineKey)).decoration
              as BoxDecoration;
      expect(d.shape, BoxShape.circle);
      await _pump(tester, albumCard);
      await tester.pump();
      d =
          tester.widget<DecoratedBox>(find.byKey(kCoverOutlineKey)).decoration
              as BoxDecoration;
      expect(d.shape, BoxShape.rectangle);
    },
  );
}
