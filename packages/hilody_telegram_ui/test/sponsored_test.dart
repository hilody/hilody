import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_telegram/hilody_telegram.dart';
import 'package:hilody_telegram_ui/hilody_telegram_ui.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'shot_support.dart';
import 'sponsored_support.dart';
import 'support.dart';

final button = find.widgetWithText(FilledButton, 'Xem thêm');

/// The kinds of the mockup.
Map<String, TgSponsored> kinds(FakeSponsoredApp app) => {
  'plain': ad(1),
  'photo': ad(2, photo: file(app, 102, pixel)),
  'media': ad(3, media: TgAdMedia(TgAdMediaKind.photo, file(app, 103, pixel))),
  'video': ad(
    4,
    media: TgAdMedia(TgAdMediaKind.silentVideo, file(app, 104, [1, 2, 3])),
  ),
  'sound': ad(
    5,
    media: TgAdMedia(TgAdMediaKind.video, file(app, 105, [1, 2, 3])),
  ),
  'link': ad(
    6,
    message: 'Xem ở example.com/dia trước.',
    links: const [TgTextLink(6, 15, 'https://example.com/dia')],
  ),
  'rec': ad(7, recommended: true),
  'long': ad(8, message: 'Chữ ví dụ rất dài. ' * 40),
  'color': ad(9, color: 3),
  'accent': ad(11, color: 9, accent: 0x2F8F7A, accentDark: 0x7FD1BF),
  'bare': ad(10, canReport: false, info: null),
};

Future<void> tapAt(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  await settle(tester);
}

void main() {
  setUpAll(loadFonts);

  testWidgets('every kind fits both shells, large text and both themes', (
    tester,
  ) async {
    for (final size in [phone, smallPhone, desktop]) {
      for (final name in kinds(FakeSponsoredApp()).keys) {
        for (final (scale, brightness) in [
          (1.0, Brightness.light),
          (2.0, Brightness.dark),
        ]) {
          final app = FakeSponsoredApp();
          final post = kinds(app)[name]!;
          app.ads([post]);
          final feed = await showAds(
            tester,
            app,
            size: size,
            text: scale,
            brightness: brightness,
          );
          expect(tester.takeException(), isNull, reason: '$name $size $scale');
          expect(find.byType(SponsoredRow), findsOneWidget, reason: name);
          expect(
            find.text(name == 'rec' ? 'Đề xuất' : 'Được tài trợ'),
            findsOneWidget,
          );
          // The whole text, never cut.
          if (name != 'link') {
            expect(find.text(post.message), findsOneWidget);
          }
          expect(
            find.byType(KMoreButton),
            name == 'bare' ? findsNothing : findsOneWidget,
          );
          expect(tester.getSize(find.byType(SponsoredRow)).width, size.width);
          if (scale == 1) await shot(tester, '${size.width.toInt()}-$name');
          if (scale == 2 && size == smallPhone) {
            await shot(tester, '360-$name-200-dark');
          }
          await done(tester, feed);
        }
      }
    }
  });

  testWidgets('the edge takes the colour of the message, by the theme', (
    tester,
  ) async {
    for (final brightness in Brightness.values) {
      final dark = brightness == Brightness.dark;
      for (final (post, expected) in [
        (
          ad(1, color: 9, accent: 0x2F8F7A, accentDark: 0x7FD1BF),
          Color(dark ? 0xFF7FD1BF : 0xFF2F8F7A),
        ),
        (ad(1, color: 9), null),
        (ad(1, color: 3), const Color(0xFF40A920)),
      ]) {
        final app = FakeSponsoredApp()..ads([post]);
        final feed = await showAds(tester, app, brightness: brightness);
        final edge = tester
            .widgetList<Container>(
              find.ancestor(of: button, matching: find.byType(Container)),
            )
            .map((box) => box.decoration)
            .whereType<BoxDecoration>()
            .single
            .border!;
        expect(
          edge.top.color,
          expected ?? Theme.of(tester.element(button)).colorScheme.outline,
          reason: '$brightness ${post.color} ${post.accent}',
        );
        await done(tester, feed);
      }
    }
  });

  testWidgets('a picture holds its place before it is read', (tester) async {
    final app = FakeSponsoredApp();
    app.ads([
      ad(1, media: TgAdMedia(TgAdMediaKind.photo, file(app, 1, pixel))),
    ]);
    final hold = Completer<void>();
    app.telegram.holds['part'] = hold.future;
    final feed = await showAds(tester, app);
    final before = tester.getRect(button);
    hold.complete();
    await settle(tester);
    expect(find.byType(Image), findsOneWidget);
    expect(tester.getRect(button), before);
    await done(tester, feed);
  });

  testWidgets('a video shows its still picture, a photo never asks', (
    tester,
  ) async {
    for (final kind in TgAdMediaKind.values) {
      final app = FakeSponsoredApp()..telegram.cover = pixel;
      app.ads([ad(1, media: TgAdMedia(kind, file(app, 1, pixel)))]);
      final feed = await showAds(tester, app);
      final video = kind != TgAdMediaKind.photo;
      expect(app.telegram.count('thumbnail'), video ? 1 : 0, reason: '$kind');
      expect(app.telegram.parts, video ? isEmpty : isNotEmpty);
      expect(find.byType(Image), findsOneWidget, reason: '$kind');
      expect(
        find.byIcon(KIcons.playCircle),
        kind == TgAdMediaKind.video ? findsOneWidget : findsNothing,
      );
      await done(tester, feed);
    }
  });

  testWidgets('a video without a still picture stays empty', (tester) async {
    for (final (why, cover, fails) in [
      ('none', null, false),
      ('an error', pixel, true),
      ('too big', Uint8List(8 * 1024 * 1024 + 1), false),
    ]) {
      final app = FakeSponsoredApp()..telegram.cover = cover;
      if (fails) {
        app.telegram.failures['thumbnail'] = [
          const TelegramFailure(TelegramFailureKind.network),
        ];
      }
      app.ads([
        ad(1, media: TgAdMedia(TgAdMediaKind.video, file(app, 1, [1, 2, 3]))),
      ]);
      final feed = await showAds(tester, app);
      expect(app.telegram.count('thumbnail'), 1, reason: why);
      expect(tester.takeException(), isNull, reason: why);
      expect(find.byType(Image), findsNothing, reason: why);
      expect(find.byType(SponsoredStill), findsOneWidget, reason: why);
      // A video with sound keeps only its play mark.
      expect(find.byIcon(KIcons.video), findsNothing, reason: why);
      await done(tester, feed);
    }
  });

  testWidgets('a silent video without a still shows the video mark', (
    tester,
  ) async {
    final app = FakeSponsoredApp();
    app.ads([
      ad(
        1,
        media: TgAdMedia(TgAdMediaKind.silentVideo, file(app, 1, [1, 2, 3])),
      ),
    ]);
    final feed = await showAds(tester, app);
    expect(find.byIcon(KIcons.video), findsOneWidget);
    await done(tester, feed);
  });

  testWidgets('a still picture is asked once and given up with the page', (
    tester,
  ) async {
    final app = FakeSponsoredApp()..telegram.cover = pixel;
    final video = file(app, 1, [1, 2, 3]);
    app.ads([ad(1, media: TgAdMedia(TgAdMediaKind.video, video))]);
    app.telegram.holds['thumbnail'] = Completer<void>().future;
    // A player keeps the connection of the account open.
    final player = app.source.open(
      CloudOpenRequest(
        http: app.http,
        accountUid: 'uid1',
        login: FakeLogin(),
        loginGeneration: 'g1',
      ),
    );
    await (player as AccountSponsored).sponsored(folder, cancel: CancelToken());
    final scroll = ScrollController();
    final feed = await showAds(tester, app, controller: scroll);
    scroll.jumpTo(900);
    await settle(tester);
    expect(find.byType(SponsoredRow), findsNothing);
    scroll.jumpTo(0);
    await settle(tester);
    expect(find.byType(SponsoredRow), findsOneWidget);
    expect(app.telegram.count('thumbnail'), 1);

    var ended = false;
    unawaited(feed.still(video).then((_) => ended = true));
    await settle(tester);
    expect(ended, isFalse);
    feed.dispose();
    await settle(tester);

    expect(ended, isTrue);
    expect(app.telegram.clients.last.closed, isFalse);
    await (player as ClosableProvider).close();
    await done(tester, feed);
  });

  testWidgets('a broken still picture leaves one play mark', (tester) async {
    final app = FakeSponsoredApp()
      ..telegram.cover = Uint8List.fromList([0, 1, 2]);
    app.ads([
      ad(1, media: TgAdMedia(TgAdMediaKind.video, file(app, 1, [1, 2, 3]))),
    ]);
    final feed = await showAds(tester, app);
    expect(tester.takeException(), isNull);
    expect(find.byType(SponsoredStill), findsOneWidget);
    expect(find.byIcon(KIcons.playCircle), findsOneWidget);
    expect(find.byIcon(KIcons.image), findsNothing);
    await done(tester, feed);
  });

  testWidgets('a broken picture stays a still of the same size', (
    tester,
  ) async {
    final app = FakeSponsoredApp();
    app.ads([
      ad(1, media: TgAdMedia(TgAdMediaKind.photo, file(app, 1, [0, 1, 2]))),
    ]);
    final feed = await showAds(tester, app);
    expect(tester.takeException(), isNull);
    expect(find.byType(SponsoredStill), findsOneWidget);
    await done(tester, feed);
  });

  group('a view', () {
    testWidgets('counts once while the whole text is on screen', (
      tester,
    ) async {
      final app = FakeSponsoredApp();
      app.ads([ad(1)]);
      final scroll = ScrollController();
      final feed = await showAds(tester, app, controller: scroll);
      expect(app.viewed, hasLength(1));
      scroll.jumpTo(800);
      await settle(tester);
      scroll.jumpTo(0);
      await settle(tester);
      expect(app.viewed, hasLength(1));
      await done(tester, feed);
    });

    testWidgets('waits until the text scrolls into view', (tester) async {
      final app = FakeSponsoredApp();
      app.ads([ad(1)]);
      final scroll = ScrollController();
      final feed = await showAds(tester, app, controller: scroll, before: 1000);
      expect(app.viewed, isEmpty);
      scroll.jumpTo(600);
      await settle(tester);
      expect(app.viewed, hasLength(1));
      await done(tester, feed);
    });

    testWidgets('does not count a text only partly on screen', (tester) async {
      final app = FakeSponsoredApp()..ads([ad(1)]);
      final scroll = ScrollController();
      // The title is on screen, the words under it are not.
      final feed = await showAds(tester, app, controller: scroll, before: 820);
      expect(tester.getRect(find.text('Nhà tài trợ mẫu')).top, lessThan(915));
      expect(app.viewed, isEmpty);
      scroll.jumpTo(100);
      await settle(tester);
      expect(app.viewed, hasLength(1));
      await done(tester, feed);
    });

    testWidgets('does not count what a floating player covers', (tester) async {
      final app = FakeSponsoredApp();
      app.ads([ad(1)]);
      // The text starts under the player: 915 - 120 = 795.
      final feed = await showAds(tester, app, before: 730, covered: 120);
      expect(app.viewed, isEmpty);
      await done(tester, feed);
      final free = FakeSponsoredApp()..ads([ad(1)]);
      final other = await showAds(tester, free, before: 730);
      expect(free.viewed, hasLength(1));
      await done(tester, other);
    });

    testWidgets('does not count under a snack bar that leaves a gap below', (
      tester,
    ) async {
      final app = FakeSponsoredApp()
        ..ads([ad(1, message: 'Chữ ví dụ rất dài. ' * 18)]);
      final feed = SponsoredFeed(app, 'uid1', folder);
      final scroll = ScrollController();
      await show(
        tester,
        // As in the mobile shell: the bar sits 8 above what is under it.
        SnackBarTheme(
          data: const SnackBarThemeData(
            behavior: SnackBarBehavior.floating,
            insetPadding: EdgeInsets.fromLTRB(15, 5, 15, 8),
          ),
          child: ChannelList(feed: feed, controller: scroll, before: 1000),
        ),
      );
      showAppSnackBar(tester.element(find.byType(ListView)), 'Đã thêm');
      await settle(tester);
      final bar = tester.getRect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.byType(Material),
        ),
      );
      expect(bar.bottom, phone.height - 8);
      // The last line of the words comes into the gap under the bar.
      final words = find.textContaining('rất dài', skipOffstage: false);
      scroll.jumpTo(tester.getRect(words).bottom - (phone.height - 3));
      await settle(tester);
      final title = tester.getRect(find.text('Nhà tài trợ mẫu'));
      expect(title.top, greaterThan(0));
      expect(tester.getRect(words).bottom, greaterThan(bar.bottom));
      expect(tester.getRect(words).center.dy, lessThan(bar.top));
      expect(app.viewed, isEmpty);
      // Gone, and the whole text is free.
      await tester.pump(const Duration(seconds: 5));
      await settle(tester);
      expect(find.byType(SnackBar), findsNothing);
      expect(app.viewed, hasLength(1));
      await done(tester, feed);
    });

    testWidgets('does not count with a bubble over one side of the text', (
      tester,
    ) async {
      // The card keeps 32 on each side of its text.
      for (final left in [20.0, phone.width - 68]) {
        final app = FakeSponsoredApp()..ads([ad(1)]);
        final hold = Completer<void>();
        app.telegram.holds['sponsored'] = hold.future;
        final feed = SponsoredFeed(app, 'uid1', folder);
        final shown = ValueNotifier(true);
        await show(
          tester,
          Stack(
            children: [
              ChannelList(feed: feed),
              ValueListenableBuilder(
                valueListenable: shown,
                builder: (_, on, _) => Positioned(
                  left: left,
                  top: 70,
                  child: on
                      ? const ColoredBox(
                          color: Colors.red,
                          child: SizedBox.square(dimension: 48),
                        )
                      : const SizedBox(),
                ),
              ),
            ],
          ),
        );
        hold.complete();
        await settle(tester);
        expect(app.viewed, isEmpty, reason: '$left');
        shown.value = false;
        await settle(tester);
        expect(app.viewed, hasLength(1), reason: '$left');
        await done(tester, feed);
      }
    });

    testWidgets('does not count while the app is in the background', (
      tester,
    ) async {
      final app = FakeSponsoredApp();
      app.ads([ad(1)]);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      final feed = await showAds(tester, app);
      expect(app.viewed, isEmpty);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
      expect(app.viewed, hasLength(1));
      await done(tester, feed);
    });

    testWidgets(
      'of a text taller than the screen counts once it was all seen',
      (tester) async {
        final app = FakeSponsoredApp();
        app.ads([ad(1, message: 'Chữ ví dụ rất dài. ' * 200)]);
        final scroll = ScrollController();
        final feed = await showAds(
          tester,
          app,
          size: smallPhone,
          controller: scroll,
        );
        expect(app.viewed, isEmpty);
        final end = tester.getRect(button).top;
        // A jump to the end leaves a part nobody saw.
        scroll.jumpTo(end - 200);
        await settle(tester);
        expect(app.viewed, isEmpty);
        for (var at = 200.0; at < end - 200; at += 400) {
          scroll.jumpTo(at);
          await settle(tester);
        }
        expect(app.viewed, hasLength(1));
        await done(tester, feed);
      },
    );
  });

  group('a view in the shell of the app', () {
    /// The page has a navigator of its own, under the one of the dialogs.
    Future<(SponsoredFeed, GlobalKey<NavigatorState>)> nested(
      WidgetTester tester,
      FakeSponsoredApp app,
      Widget Function(Widget list) first,
    ) async {
      final feed = SponsoredFeed(app, 'uid1', folder);
      final pages = GlobalKey<NavigatorState>();
      await show(
        tester,
        Navigator(
          key: pages,
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            builder: (_) => first(ChannelList(feed: feed)),
          ),
        ),
      );
      return (feed, pages);
    }

    testWidgets('does not count under a dialog, and does once it closed', (
      tester,
    ) async {
      final app = FakeSponsoredApp()..ads([ad(1)]);
      final hold = Completer<void>();
      app.telegram.holds['sponsored'] = hold.future;
      final (feed, pages) = await nested(tester, app, (list) => list);
      unawaited(showNotice(pages.currentContext!, title: 'over'));
      await settle(tester);
      hold.complete();
      await settle(tester);
      expect(find.byType(SponsoredRow), findsOneWidget);
      expect(app.viewed, isEmpty);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(app.viewed, hasLength(1));
      await done(tester, feed);
    });

    testWidgets('does not count behind a player that hides the page', (
      tester,
    ) async {
      final app = FakeSponsoredApp()..ads([ad(1)]);
      final hidden = ValueNotifier(true);
      final (feed, _) = await nested(
        tester,
        app,
        (list) => ValueListenableBuilder(
          valueListenable: hidden,
          child: list,
          builder: (_, off, child) => Offstage(offstage: off, child: child),
        ),
      );
      await settle(tester);
      expect(app.viewed, isEmpty);
      hidden.value = false;
      await settle(tester);
      expect(app.viewed, hasLength(1));
      await done(tester, feed);
    });

    testWidgets('counts on a page that slid in, without a scroll', (
      tester,
    ) async {
      final app = FakeSponsoredApp()..ads([ad(1)]);
      final (feed, pages) = await nested(tester, app, (_) => const SizedBox());
      await settle(tester);
      unawaited(
        pages.currentState!.push(
          PageRouteBuilder<void>(
            pageBuilder: (_, _, _) => ChannelList(feed: feed),
            transitionsBuilder: (_, animation, _, child) => SlideTransition(
              position: animation.drive(
                Tween(begin: const Offset(1, 0), end: Offset.zero),
              ),
              child: child,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final left = tester.getRect(find.byType(SponsoredRow)).left;
      expect(left, allOf(greaterThan(0), lessThan(200)));
      expect(app.viewed, isEmpty);
      await settle(tester);
      expect(app.viewed, hasLength(1));
      await done(tester, feed);
    });

    testWidgets('of a tall text starts again when the screen turns', (
      tester,
    ) async {
      final app = FakeSponsoredApp();
      app.ads([ad(1, message: 'Chữ ví dụ rất dài. ' * 120)]);
      final feed = await showAds(tester, app, size: smallPhone);
      expect(app.viewed, isEmpty);
      tester.view.physicalSize =
          const Size(800, 360) * tester.view.devicePixelRatio;
      await settle(tester);
      expect(tester.getRect(button).top, greaterThan(360));
      expect(app.viewed, isEmpty);
      await done(tester, feed);
    });
  });

  group('a click', () {
    testWidgets('asks first, reports once however often tapped', (
      tester,
    ) async {
      final app = FakeSponsoredApp();
      app.ads([ad(1)]);
      final hold = Completer<void>();
      app.telegram.holds['sponsoredClicked'] = hold.future;
      final feed = await showAds(tester, app);
      await tapAt(tester, button);
      // The button runs and takes no second tap, nor does the title.
      expect(find.byType(KSpinner), findsOneWidget);
      await tester.tap(find.byType(FilledButton), warnIfMissed: false);
      await tester.ensureVisible(find.text('Nhà tài trợ mẫu'));
      await tester.pump();
      await tester.tap(find.text('Nhà tài trợ mẫu'));
      await settle(tester);
      expect(app.telegram.count('sponsoredClicked'), 1);
      hold.complete();
      await settle(tester);
      expect(find.text('Mở liên kết này?'), findsOneWidget);
      expect(find.textContaining('https://example.com/a'), findsOneWidget);
      await tapAt(tester, find.text('Mở'));
      expect(app.opened, [Uri.parse('https://example.com/a')]);
      expect(app.telegram.clicked, hasLength(1));
      await done(tester, feed);
    });

    testWidgets('opens nothing when the user says no', (tester) async {
      final app = FakeSponsoredApp()..ads([ad(1)]);
      final feed = await showAds(tester, app);
      await tapAt(tester, button);
      await tapAt(tester, find.text('Huỷ'));
      expect(app.opened, isEmpty);
      await done(tester, feed);
    });

    testWidgets('of a Telegram host opens at once', (tester) async {
      final app = FakeSponsoredApp()..ads([ad(1, url: 'https://t.me/fake')]);
      final feed = await showAds(tester, app);
      expect(find.byIcon(KIcons.openInNew), findsNothing);
      await tapAt(tester, button);
      expect(find.text('Mở liên kết này?'), findsNothing);
      expect(app.opened, [Uri.parse('https://t.me/fake')]);
      await done(tester, feed);
    });

    testWidgets('of a page left while reporting opens nothing', (tester) async {
      final app = FakeSponsoredApp()..ads([ad(1, url: 'https://t.me/fake')]);
      final hold = Completer<void>();
      app.telegram.holds['sponsoredClicked'] = hold.future;
      final feed = await showAds(tester, app);
      await tapAt(tester, button);
      await tester.pumpWidget(const SizedBox());
      feed.dispose();
      hold.complete();
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(app.opened, isEmpty);
      await done(tester, feed);
    });

    testWidgets('shows the link without letters that turn it around', (
      tester,
    ) async {
      for (final url in [
        'https://example.com/\u202Egro.elpmaxe',
        'https://moc.elpmaxe\u202E.example/',
        'https://example.com/${'a' * 5000}',
      ]) {
        final app = FakeSponsoredApp()..ads([ad(1, url: url)]);
        final feed = await showAds(tester, app);
        await tapAt(tester, button);
        final uri = Uri.parse(url);
        expect(find.textContaining('$uri'), findsOneWidget);
        expect(find.textContaining('\u202E'), findsNothing);
        await tester.tap(find.text('Mở'));
        await settle(tester);
        expect(app.opened, [uri]);
        await done(tester, feed);
      }
    });

    testWidgets('that cannot be opened says so', (tester) async {
      final app = FakeSponsoredApp()..ads([ad(1, url: 'https://t.me/fake')]);
      app.openError = StateError('no browser');
      final feed = await showAds(tester, app);
      await tapAt(tester, button);
      expect(find.text('Không mở được liên kết.'), findsOneWidget);
      await done(tester, feed);
    });

    testWidgets('on a link the app refuses reports nothing and says so', (
      tester,
    ) async {
      const bad = 'https://name@example.com/x';
      final words = find.text('Không mở được liên kết.');
      for (final (way, kind, tap) in <(String, TgAdMediaKind?, Finder)>[
        ('button', null, button),
        ('title', null, find.text('Nhà tài trợ mẫu')),
        ('link in the text', null, find.text('t.me/x')),
        (
          'photo',
          TgAdMediaKind.photo,
          find.bySemanticsLabel(RegExp('Mở liên kết')),
        ),
        (
          'silent video',
          TgAdMediaKind.silentVideo,
          find.bySemanticsLabel(RegExp('Mở liên kết')),
        ),
      ]) {
        final app = FakeSponsoredApp();
        app.ads([
          ad(
            1,
            // The link of the text is refused on its own, whatever the post's.
            url: way == 'link in the text' ? 'https://example.com/a' : bad,
            message: 'Xem t.me/x nhé',
            links: const [TgTextLink(4, 6, bad)],
            media: kind == null ? null : TgAdMedia(kind, file(app, 1, pixel)),
          ),
        ]);
        final feed = await showAds(tester, app);
        await tapAt(tester, tap.first);
        expect(words, findsOneWidget, reason: way);
        expect(find.text('Mở liên kết này?'), findsNothing, reason: way);
        expect(app.telegram.clicked, isEmpty, reason: way);
        expect(app.opened, isEmpty, reason: way);
        await done(tester, feed);
      }
    });

    testWidgets('on a video of a refused link plays it, and opens no link', (
      tester,
    ) async {
      final app = FakeSponsoredApp();
      app.ads([
        ad(
          1,
          url: 'https://name@example.com/x',
          media: TgAdMedia(TgAdMediaKind.video, file(app, 1, [1, 2, 3])),
        ),
      ]);
      final feed = await showAds(tester, app);
      await tapAt(tester, find.bySemanticsLabel(RegExp('Mở toàn màn hình')));
      expect(find.text('PLAYER'), findsOneWidget);
      // It opened the video, which is a click whatever the link is.
      expect(app.telegram.clicked.single.media, isTrue);
      expect(app.telegram.clicked.single.fullscreen, isFalse);
      for (final tap in [find.bySemanticsLabel(RegExp('^Video của')), button]) {
        await tapAt(tester, tap.last);
        expect(find.text('Không mở được liên kết.'), findsOneWidget);
        expect(find.text('Mở liên kết này?'), findsNothing);
        expect(app.telegram.clicked, hasLength(1));
        expect(app.opened, isEmpty);
        ScaffoldMessenger.of(tester.element(find.text('PLAYER')))
            .removeCurrentSnackBar();
        await settle(tester);
      }
      await done(tester, feed);
    });

    testWidgets('on a picture or a video reports the media', (tester) async {
      for (final kind in [TgAdMediaKind.photo, TgAdMediaKind.silentVideo]) {
        final app = FakeSponsoredApp();
        app.ads([
          ad(
            1,
            url: 'https://t.me/fake',
            media: TgAdMedia(kind, file(app, 1, pixel)),
          ),
        ]);
        final feed = await showAds(tester, app);
        await tapAt(tester, find.bySemanticsLabel(RegExp('Mở liên kết')).first);
        expect(app.telegram.clicked.single.media, isTrue, reason: '$kind');
        expect(app.telegram.clicked.single.fullscreen, isFalse);
        expect(app.opened, hasLength(1));
        await done(tester, feed);
      }
    });

    testWidgets('on a link in the text opens that link', (tester) async {
      final app = FakeSponsoredApp();
      app.ads([
        ad(
          1,
          message: 'Xem t.me/x nhé',
          links: const [TgTextLink(4, 6, 'https://t.me/x')],
        ),
      ]);
      final feed = await showAds(tester, app);
      await tapAt(tester, find.text('t.me/x'));
      expect(app.opened, [Uri.parse('https://t.me/x')]);
      await done(tester, feed);
    });
  });

  testWidgets('odd links and offsets stay plain text', (tester) async {
    final app = FakeSponsoredApp();
    const message = 'một 😀 hai ba';
    app.ads([
      ad(
        1,
        message: message,
        url: 'javascript:alert(1)',
        links: const [
          TgTextLink(0, 3, 'javascript:alert(1)'),
          TgTextLink(0, 3, 'file:///etc/passwd'),
          // Ends inside the emoji, past the end, before the start, empty.
          TgTextLink(4, 1, 'https://t.me/a'),
          TgTextLink(8, 99, 'https://t.me/b'),
          TgTextLink(-2, 3, 'https://t.me/c'),
          TgTextLink(1, 0, 'https://t.me/d'),
        ],
      ),
    ]);
    final feed = await showAds(tester, app);
    expect(tester.takeException(), isNull);
    expect(find.text(message, findRichText: true), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(SponsoredRow),
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && (w.properties.link ?? false),
        ),
      ),
      findsNothing,
    );
    await tapAt(tester, button);
    expect(app.opened, isEmpty);
    expect(app.telegram.clicked, isEmpty);
    await done(tester, feed);
  });

  group('a video', () {
    FakeSponsoredApp video(TgAdMediaKind kind, {bool fails = false}) {
      final app = FakeSponsoredApp()..videoFails = fails;
      app.ads([
        ad(
          1,
          url: 'https://t.me/fake',
          media: TgAdMedia(kind, file(app, 1, [1, 2, 3])),
        ),
      ]);
      return app;
    }

    testWidgets('never plays in the list and expands without a click', (
      tester,
    ) async {
      for (final kind in [TgAdMediaKind.silentVideo, TgAdMediaKind.video]) {
        final app = video(kind);
        final feed = await showAds(tester, app);
        expect(app.video, isNull);
        await tapAt(tester, find.byIcon(KIcons.openFull));
        expect(find.text('PLAYER'), findsOneWidget);
        expect(app.video!.sound, kind == TgAdMediaKind.video);
        expect(app.telegram.clicked, isEmpty);
        expect(app.opened, isEmpty);
        await shotScreen(tester, 'fullscreen-${kind.name}');
        await done(tester, feed);
      }
    });

    testWidgets('with sound opens full screen first, then the link', (
      tester,
    ) async {
      final app = video(TgAdMediaKind.video);
      final feed = await showAds(tester, app);
      await tapAt(tester, find.bySemanticsLabel(RegExp('Mở toàn màn hình')));
      expect(find.text('PLAYER'), findsOneWidget);
      expect(app.opened, isEmpty);
      expect(app.telegram.clicked.single, (
        post: app.telegram.clicked.single.post,
        media: true,
        fullscreen: false,
      ));
      await tapAt(tester, find.bySemanticsLabel(RegExp('^Video của')));
      expect(app.telegram.clicked.last.media, isTrue);
      expect(app.telegram.clicked.last.fullscreen, isTrue);
      await tapAt(tester, button.last);
      expect(app.telegram.clicked.last.media, isFalse);
      expect(app.telegram.clicked.last.fullscreen, isTrue);
      expect(app.opened, hasLength(2));
      await done(tester, feed);
    });

    testWidgets('that cannot play keeps the still and the link', (
      tester,
    ) async {
      final app = video(TgAdMediaKind.silentVideo, fails: true)
        ..telegram.cover = pixel;
      final feed = await showAds(tester, app);
      await tapAt(tester, find.byIcon(KIcons.openFull));
      expect(find.text('PLAYER'), findsNothing);
      expect(find.byType(Image), findsOneWidget);
      await tapAt(tester, button.last);
      expect(app.opened, hasLength(1));
      await done(tester, feed);
    });

    testWidgets('has its still under the player, whole like the video', (
      tester,
    ) async {
      final app = video(TgAdMediaKind.video)..telegram.cover = pixel;
      final feed = await showAds(tester, app);
      expect(tester.widget<Image>(find.byType(Image)).fit, BoxFit.cover);
      await tapAt(tester, find.byIcon(KIcons.openFull));
      expect(find.text('PLAYER'), findsOneWidget);
      expect(tester.widget<Image>(find.byType(Image)).fit, BoxFit.contain);
      await done(tester, feed);
    });

    testWidgets('has the name and the button on one line on the desktop', (
      tester,
    ) async {
      for (final size in [phone, desktop]) {
        for (final scale in [1.0, 2.0]) {
          final app = FakeSponsoredApp();
          app.ads([
            ad(
              1,
              title: 'Nhà tài trợ mẫu có cái tên rất dài ' * 3,
              media: TgAdMedia(
                TgAdMediaKind.silentVideo,
                file(app, 1, [1, 2, 3]),
              ),
            ),
          ]);
          final feed = await showAds(tester, app, size: size, text: scale);
          await tapAt(tester, find.byIcon(KIcons.openFull));
          expect(tester.takeException(), isNull, reason: '$size $scale');
          final name = tester.getRect(find.textContaining('cái tên rất dài'));
          final link = tester.getRect(button);
          expect(
            link.left >= name.right,
            size == desktop,
            reason: '$size $scale',
          );
          await done(tester, feed);
        }
      }
    });

    testWidgets('gives the player the bytes, and closes on Back', (
      tester,
    ) async {
      final app = video(TgAdMediaKind.video);
      final feed = await showAds(tester, app);
      await tapAt(tester, find.byIcon(KIcons.openFull));
      final read = await app.video!.open(cancel: CancelToken());
      final body = (read as Ok<SourceStreamResponse, SourceError>).value.body;
      List<int>? bytes;
      unawaited(body.expand((chunk) => chunk).toList().then((b) => bytes = b));
      await settle(tester);
      expect(bytes, [1, 2, 3]);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.text('PLAYER'), findsNothing);
      await done(tester, feed);
    });
  });

  testWidgets('a video goes with the page under it', (tester) async {
    final app = FakeSponsoredApp();
    app.ads([
      ad(1, media: TgAdMedia(TgAdMediaKind.video, file(app, 1, [1, 2, 3]))),
    ]);
    final feed = await showAds(tester, app);
    await tapAt(tester, find.byIcon(KIcons.openFull));
    expect(find.byIcon(KIcons.openInNew), findsOneWidget);
    feed.dispose();
    await settle(tester);
    expect(find.text('PLAYER'), findsNothing);
    await done(tester, feed);
  });

  testWidgets('a video goes with the account it came from', (tester) async {
    final app = FakeSponsoredApp();
    app.ads([
      ad(1, media: TgAdMedia(TgAdMediaKind.video, file(app, 1, [1, 2, 3]))),
    ]);
    final feed = await showAds(tester, app);
    await tapAt(tester, find.byIcon(KIcons.openFull));
    expect(find.text('PLAYER'), findsOneWidget);
    app.dropped.cancel();
    await settle(tester);
    expect(find.text('PLAYER'), findsNothing);
    await done(tester, feed);
  });

  group('the menu', () {
    Future<(FakeSponsoredApp, SponsoredFeed)> open(
      WidgetTester tester,
      List<TgReportStep> steps, {
      Size size = phone,
    }) async {
      final app = FakeSponsoredApp()..ads([ad(1)]);
      app.telegram.reportSteps.addAll(steps);
      final feed = await showAds(tester, app, size: size);
      await tapAt(tester, find.byType(KMoreButton));
      return (app, feed);
    }

    testWidgets('is headed by the small picture, or else a letter', (
      tester,
    ) async {
      for (final size in [phone, desktop]) {
        for (final photo in [true, false]) {
          final app = FakeSponsoredApp();
          app.ads([ad(1, photo: photo ? file(app, 1, pixel) : null)]);
          final feed = await showAds(tester, app, size: size, text: 2);
          await tapAt(tester, find.byType(KMoreButton));
          expect(tester.takeException(), isNull, reason: '$size $photo');
          // The one of the row, and the one of the menu.
          expect(find.byType(Image), findsNWidgets(photo ? 2 : 0));
          expect(find.text('N'), photo ? findsNothing : findsOneWidget);
          expect(find.byIcon(KIcons.report), findsOneWidget);
          await done(tester, feed);
        }
      }
    });

    testWidgets('has the letter when the picture cannot be read', (
      tester,
    ) async {
      final app = FakeSponsoredApp();
      // Too big to be read.
      const photo = TgFile(
        chat: channel,
        message: 1,
        documentId: 1,
        size: 9 * 1024 * 1024,
        mimeType: 'image/png',
      );
      app.ads([ad(1, photo: photo)]);
      final feed = await showAds(tester, app);
      await tapAt(tester, find.byType(KMoreButton));
      expect(find.byType(Image), findsNothing);
      expect(find.text('N'), findsOneWidget);
      await done(tester, feed);
    });

    testWidgets('follows a theme that changes while it is open', (
      tester,
    ) async {
      final app = FakeSponsoredApp()..ads([ad(1)]);
      final feed = await showAds(tester, app);
      await tapAt(tester, find.byType(KMoreButton));
      await show(
        tester,
        RepaintBoundary(
          key: shotKey,
          child: ChannelList(feed: feed),
        ),
        brightness: Brightness.dark,
      );
      await settle(tester);
      final letter = find.text('N');
      expect(
        tester.widget<Text>(letter).style!.color,
        Theme.of(tester.element(letter)).colorScheme.onSurfaceVariant,
      );
      expect(Theme.of(tester.element(letter)).brightness, Brightness.dark);
      await done(tester, feed);
    });

    testWidgets('tells who the sponsor is', (tester) async {
      for (final size in [phone, desktop]) {
        final (_, feed) = await open(tester, const [], size: size);
        await shotScreen(tester, '${size.width.toInt()}-menu');
        await tapAt(tester, find.text('Thông tin nhà tài trợ'));
        expect(find.text('Công ty Mẫu'), findsOneWidget);
        await done(tester, feed);
      }
    });

    testWidgets('reports in the steps Telegram gives', (tester) async {
      final (app, feed) = await open(tester, const [
        TgReportChoose('Lý do?', [
          TgReportOption('Lừa đảo', [1]),
        ]),
        TgReportChoose('Kiểu nào?', [
          TgReportOption('Giả mạo', [1, 2]),
        ]),
        TgReportDone(TgReportOutcome.reported),
      ]);
      await tapAt(tester, find.text('Báo xấu…'));
      await shotScreen(tester, '412-report');
      await tapAt(tester, find.text('Lừa đảo'));
      await tapAt(tester, find.text('Giả mạo'));
      expect(app.telegram.reported.map((r) => r.option), [
        <int>[],
        [1],
        [1, 2],
      ]);
      expect(find.text('Đã báo xấu tin này cho Telegram'), findsOneWidget);
      await tapAt(tester, find.byType(KMoreButton));
      await tapAt(tester, find.text('Đã báo xấu tin này'));
      expect(app.telegram.reported, hasLength(3));
      expect(find.byType(SponsoredRow), findsOneWidget);
      await done(tester, feed);
    });

    for (final (outcome, words, kept) in [
      (TgReportOutcome.adsHidden, 'Telegram đã ẩn mọi tin', 0),
      (TgReportOutcome.expired, 'Tin này đã hết hạn', 1),
      (TgReportOutcome.needsPremium, 'Telegram Premium', 1),
    ]) {
      testWidgets('says $outcome', (tester) async {
        final (_, feed) = await open(tester, [TgReportDone(outcome)]);
        await tapAt(tester, find.text('Báo xấu…'));
        expect(find.textContaining(words), findsOneWidget);
        expect(find.byType(SponsoredRow), findsNWidgets(kept));
        await done(tester, feed);
      });
    }

    testWidgets('says when a report did not go', (tester) async {
      final (app, feed) = await open(tester, const []);
      app.telegram.failures['reportSponsored'] = [
        const TelegramFailure(TelegramFailureKind.network),
      ];
      await tapAt(tester, find.text('Báo xấu…'));
      expect(find.textContaining('Chưa gửi được'), findsOneWidget);
      await done(tester, feed);
    });
  });

  group('the rows', () {
    testWidgets('keep their places as more songs are read', (tester) async {
      final app = FakeSponsoredApp()
        ..ads([ad(1, title: 'first'), ad(2, title: 'second')], between: 10);
      final feed = await showAds(tester, app, songs: 4);
      expect(feed.inserts(songs: 4).map((r) => r.beforeSong), [0]);
      final grown = feed.inserts(songs: 30);
      expect(grown.map((r) => r.beforeSong), [0, 10]);
      expect(grown.first.key, feed.inserts(songs: 4).single.key);
      expect(feed.inserts().map((r) => r.beforeSong), [0, 10]);
      await done(tester, feed);
    });

    testWidgets('hold the connection while shown, and let it go', (
      tester,
    ) async {
      final app = FakeSponsoredApp()..ads([ad(1)]);
      final feed = await showAds(tester, app);
      expect((app.held, app.released), (1, 0));
      await done(tester, feed);
      expect((app.held, app.released), (1, 1));
    });

    testWidgets('are asked again when the account is dropped', (tester) async {
      final app = FakeSponsoredApp()..ads([ad(1, title: 'before')]);
      final feed = await showAds(tester, app);
      final old = app.dropped;
      app.dropped = CancelToken();
      app.ads([ad(2, title: 'after')]);
      // The answer is kept five minutes on the connection that goes.
      await tester.pump(const Duration(minutes: 6));
      old.cancel();
      await settle(tester);
      expect((app.held, app.released), (2, 1));
      expect(find.text('before'), findsNothing);
      expect(find.text('after'), findsOneWidget);
      expect(app.viewed.map((p) => p.title), ['before', 'after']);
      await done(tester, feed);
    });

    testWidgets('are gone when the account is removed', (tester) async {
      final app = FakeSponsoredApp()..ads([ad(1, media: null)]);
      final feed = await showAds(tester, app);
      app.dropped.cancel();
      await settle(tester);
      expect(find.byType(SponsoredRow), findsNothing);
      expect((app.held, app.released), (2, 2));
      await done(tester, feed);
    });

    testWidgets('are none when the channel has none or fails', (tester) async {
      final app = FakeSponsoredApp();
      app.telegram.failures['sponsored'] = [
        const TelegramFailure(TelegramFailureKind.network),
      ];
      final feed = await showAds(tester, app);
      expect(tester.takeException(), isNull);
      expect(feed.inserts(), isEmpty);
      await done(tester, feed);
    });
  });
}
