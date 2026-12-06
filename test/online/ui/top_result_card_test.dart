import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/media/domain/remote_covers.dart';
import 'package:kanaru/src/media/state/remote_covers_provider.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/state/online_data_providers.dart';
import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:kanaru/src/online/ui/rows/online_top_result_card.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_remote_covers.dart';
import 'results_test_support.dart';

const _key = SearchListKey((installId: 'inst', query: 'q'));

Future<void> _pump(
  WidgetTester tester,
  Widget card, {
  required double width,
  FakeRemoteCovers? covers,
}) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        // The card opens no page: the plugin declares none.
        onlineCapabilitiesProvider.overrideWith((ref, installId) => null),
        if (covers != null) remoteCoversProvider.overrideWithValue(covers),
      ],
      child: MaterialApp(
        theme: buildKanaruTheme(brightness: Brightness.light),
        locale: const Locale('vi'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: Center(child: card)),
      ),
    ),
  );
}

void main() {
  testWidgets('Radio shows only with onRadio and calls it', (tester) async {
    var radios = 0;
    await _pump(
      tester,
      OnlineTopResultCard(
        card: topSong,
        listKey: _key,
        onPlay: (_) {},
        onRadio: () => radios++,
      ),
      width: 1400,
    );
    await tester.tap(find.bySemanticsLabel('Radio'));
    expect(radios, 1);
    await _pump(
      tester,
      OnlineTopResultCard(card: topSong, listKey: _key, onPlay: (_) {}),
      width: 1400,
    );
    expect(find.bySemanticsLabel('Radio'), findsNothing);
  });

  testWidgets('mobile: Radio sits beside Phát under the text', (tester) async {
    await _pump(
      tester,
      OnlineTopResultCard(
        card: topSong,
        listKey: _key,
        onPlay: (_) {},
        onRadio: () {},
      ),
      width: 412,
    );
    expect(
      tester.getCenter(find.bySemanticsLabel('Radio')).dy,
      tester.getCenter(find.text('Phát')).dy,
    );
    expect(
      tester.getTopLeft(find.text('Phát')).dy,
      greaterThan(tester.getBottomLeft(find.text('Blinding Lights')).dy),
    );
  });

  testWidgets('a track: both the card and Phát play', (tester) async {
    final semantics = tester.ensureSemantics();
    var plays = 0;
    await _pump(
      tester,
      OnlineTopResultCard(card: topSong, listKey: _key, onPlay: (_) => plays++),
      width: 412,
    );
    expect(find.text('Bài hát · The Weeknd'), findsOneWidget);
    await tester.tap(find.text('Phát'));
    await tester.tap(find.text('Blinding Lights'));
    expect(plays, 2);
    expect(
      tester.getSemantics(find.text('Phát')),
      isSemantics(isButton: true, hasTapAction: true),
    );
    semantics.dispose();
  });

  testWidgets('mobile puts Phát under the text, desktop beside it', (
    tester,
  ) async {
    await _pump(
      tester,
      OnlineTopResultCard(card: topSong, listKey: _key, onPlay: (_) {}),
      width: 412,
    );
    final title = tester.getTopLeft(find.text('Blinding Lights'));
    final button = tester.getTopLeft(find.text('Phát'));
    expect(button.dy, greaterThan(title.dy + 20));
    final cover = tester.getTopLeft(find.byType(KCover)).dx;
    // Indented to the start of the text: past the 72 dp cover and the gap.
    expect(title.dx - cover, 88);
    final buttonBox = tester.getTopLeft(find.byType(FilledButton)).dx;
    expect(buttonBox, closeTo(title.dx, 0.5));

    await _pump(
      tester,
      OnlineTopResultCard(card: topSong, listKey: _key, onPlay: (_) {}),
      width: 1280,
    );
    final t2 = tester.getTopLeft(find.text('Blinding Lights'));
    final b2 = tester.getTopLeft(find.text('Phát'));
    expect(b2.dx, greaterThan(t2.dx + 100));
    expect(b2.dy, lessThan(t2.dy + 60));
  });

  testWidgets(
    'mockup gaps: 16 under the head on mobile, 16 beside on desktop',
    (tester) async {
      await _pump(
        tester,
        OnlineTopResultCard(card: topSong, listKey: _key, onPlay: (_) {}),
        width: 412,
      );
      final coverBottom = tester.getBottomLeft(find.byType(KCover)).dy;
      expect(tester.getTopLeft(find.byType(FilledButton)).dy - coverBottom, 16);

      await _pump(
        tester,
        OnlineTopResultCard(card: topSong, listKey: _key, onPlay: (_) {}),
        width: 1280,
      );
      final coverRight = tester.getTopRight(find.byType(KCover)).dx;
      expect(
        tester.getTopLeft(find.text('Blinding Lights')).dx - coverRight,
        16,
      );
    },
  );

  for (final card in [albumCard, artistCard, playlistCard]) {
    testWidgets('${card.kind.name}: no button, not tappable', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(
        tester,
        OnlineTopResultCard(card: card, listKey: _key),
        width: 412,
      );
      expect(find.text('Phát'), findsNothing);
      expect(
        tester.getSemantics(find.text(card.title)),
        isNot(isSemantics(hasTapAction: true)),
      );
      semantics.dispose();
    });
  }

  testWidgets('kind label without an artist', (tester) async {
    await _pump(
      tester,
      OnlineTopResultCard(card: playlistCard, listKey: _key),
      width: 412,
    );
    expect(find.text('Playlist'), findsOneWidget);
    await _pump(
      tester,
      OnlineTopResultCard(card: albumCard, listKey: _key),
      width: 412,
    );
    expect(find.text('Album · The Weeknd'), findsOneWidget);
  });

  testWidgets('the ring marks the card, not its Phát button', (tester) async {
    await _pump(
      tester,
      OnlineTopResultCard(card: topSong, listKey: _key, onPlay: (_) {}),
      width: 412,
    );
    bool ring() => tester.widget<KFocusRing>(find.byType(KFocusRing)).focused;
    bool inButton(FocusNode n) {
      var found = false;
      n.context?.visitAncestorElements((e) {
        if (e.widget is ButtonStyleButton) found = true;
        return !found;
      });
      return found;
    }

    bool inCard(FocusNode n) =>
        n.context?.findAncestorWidgetOfExactType<OnlineTopResultCard>() != null;

    final nodes = FocusManager.instance.rootScope.descendants
        .where((n) => n.canRequestFocus && inCard(n))
        .toList();
    var onSurface = false;
    for (final n in nodes) {
      n.requestFocus();
      await tester.pumpAndSettle();
      if (inButton(n)) {
        expect(ring(), isFalse, reason: 'focus on the button');
      } else if (ring()) {
        onSurface = true;
      }
    }
    expect(onSurface, isTrue, reason: 'focus on the card surface');
  });

  testWidgets('a card that does nothing reads as title and kind', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pump(
      tester,
      OnlineTopResultCard(card: albumCard, listKey: _key),
      width: 412,
    );
    expect(
      tester.getSemantics(find.byType(OnlineTopResultCard)),
      isSemantics(label: 'After Hours, Album · The Weeknd'),
    );
    semantics.dispose();
  });

  testWidgets('the cover comes from the port with the given install id', (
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
      const OnlineTopResultCard(
        card: card,
        listKey: SearchListKey((installId: 'inst-9', query: 'q')),
      ),
      width: 412,
      covers: covers,
    );
    await tester.pump();
    final cover = tester.widget<KCover>(find.byType(KCover));
    expect((cover.image! as FileImage).file.path, files.thumbPath);
    expect(covers.loads.single.ref.installId, 'inst-9');
    expect(covers.loads.single.ref.itemId, 'top-1');
  });
}
