import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show OffsetLayer, RenderBox;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/library/state/browse/selection_providers.dart';
import 'package:kanaru/src/library/state/browse/song_list_providers.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/media/domain/track_info.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/router/state/router_provider.dart';
import 'package:kanaru/src/screens/settings/state/display_settings.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart' show Material, Theme;
import 'package:path_provider/path_provider.dart'
    show getExternalStorageDirectory;

import 'package:kanaru/src/library/ui/songs/song_grid_card.dart'
    show SongGridCardPlaceholder;

import 'harness.dart';
import 'library_rows_scroll.dart';

/// Titles of the synthetic fixtures this self-check needs (see
/// `tool/make_fixtures.sh`).
const rowsAlbumTitle = 'IT Row Album';
const rowsBareAlbumTitle = 'IT Row Bare';
const rowsAlbumTracks = [
  'IT Row Album 1',
  'IT Row Album 2',
  'IT Row Album 101',
  'IT Row Album Plain',
];
const rowsNoArtist = 'IT Row No Artist';

/// What the states of the library rows self-check share: the running app,
/// the screenshot writer, navigation, finders and overlays.
class RowsRig {
  RowsRig(
    this.tester,
    this.app, {
    required this.platform,
    this.shotPrefix = 'rowslib',
  });

  final WidgetTester tester;
  final RunningApp app;
  final String platform;

  /// Start of every screenshot name (`<prefix>-<platform>-<theme>-<state>`).
  final String shotPrefix;

  /// `light` or `dark`, set by the test before each pass.
  String theme = 'light';

  ProviderContainer get container => app.container;
  LibrarySelection get selection =>
      container.read(librarySelectionProvider.notifier);

  /// Library track ids by fixture title (filled by the test).
  final Map<String, TrackId> ids = {};

  void log(String line) => debugPrint('ROWS-LIB $line');

  /// A few real frames, so lists measure and providers resolve.
  Future<void> settle() async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(tester.takeException(), isNull, reason: 'no exception');
  }

  AppLocalizations get l10n =>
      AppLocalizations.of(tester.element(find.byType(Navigator).first));

  Future<void> go(String location) async {
    container.read(routerProvider).go(location);
    await settle();
  }

  /// Loads the rows of [titles] from the real database.
  Future<List<TrackInfo>> infos(List<String> titles) =>
      container.read(trackRowLoaderProvider)([for (final t in titles) ids[t]!]);

  Future<void> waitForPlaying(bool playing) => app.pumpUntil(
    () => container.read(isPlayingProvider) == playing,
    what: 'playback to be ${playing ? 'playing' : 'paused'}',
  );

  /// Key of the root of the overlay put by [overlay]; [ov] scopes a finder
  /// to it, so the page and the player bar below never match.
  static const overlayKey = ValueKey('rows-selfcheck-overlay');

  Finder ov(Finder what) =>
      find.descendant(of: find.byKey(overlayKey), matching: what);

  /// Rows or cards still waiting for their data: the song rows' placeholder
  /// (a loading `KMediaCard`, also the skeleton lists of other pages) and the
  /// song grid's empty cell (no retry button). History, Most played and
  /// Albums build their rows from data that is already read.
  Finder get loadingRows => find.byWidgetPredicate(
    (w) =>
        (w is KMediaCard && w.loading) ||
        (w is SongGridCardPlaceholder && w.onRetry == null),
  );

  /// A row or card that is loaded (not a placeholder): the first real item of
  /// the page on screen.
  Finder get loadedItems => find.byWidgetPredicate(
    (w) => (w is KMediaCard && !w.loading) || w is KGridCard,
  );

  /// Waits for the page's first loaded item and its vertical list, so the
  /// list picked next is the page's own and not a progress state or the page
  /// before.
  Future<void> waitForItems() => app.pumpUntil(
    () =>
        loadedItems.evaluate().isNotEmpty &&
        find
            .byType(Scrollable)
            .evaluate()
            .any((e) => (e.widget as Scrollable).axis == Axis.vertical),
    what: 'the first loaded row or card of the page',
    timeout: const Duration(seconds: 120),
  );

  /// The text [title] inside a row or grid card, never anywhere on screen
  /// (the player bar shows the playing title too).
  Finder rowText(String title) => find.descendant(
    of: find.byWidgetPredicate((w) => w is KMediaCard || w is KGridCard),
    matching: find.text(title),
  );

  /// The card of the row titled [title] in the current screen.
  Finder card(String title) => find
      .ancestor(of: rowText(title), matching: find.byType(KMediaCard))
      .first;

  /// The vertical scrollable that holds the rows: the largest one on screen
  /// (not the sidebar, a tab strip or another horizontal scroller).
  Finder listScrollable() {
    final candidates = find
        .byType(Scrollable)
        .evaluate()
        .where((e) => (e.widget as Scrollable).axis == Axis.vertical)
        .toList();
    if (candidates.isEmpty) throw TestFailure('No vertical list on screen');
    Element best = candidates.first;
    var bestArea = -1.0;
    for (final e in candidates) {
      final size = (e.renderObject! as RenderBox).size;
      if (size.width * size.height > bestArea) {
        bestArea = size.width * size.height;
        best = e;
      }
    }
    return find.byElementPredicate((e) => e == best);
  }

  KMediaCard cardWidget(String title) => tester.widget<KMediaCard>(card(title));

  /// Scrolls the list from its top until a row or card titled [title] is
  /// built (lists build lazily and the phone has songs of its own: never
  /// assume positions).
  Future<void> reveal(String title) async {
    await waitForItems();
    await scrollTo(
      tester,
      rowText(title),
      listScrollable(),
      loading: loadingRows,
    );
    await settle();
  }

  /// Waits until [icons] is one playing mark with the state [playing]: the
  /// 3 s fixtures loop, and playback may read "not playing" for a moment.
  Future<void> waitForMark(Finder icons, {required bool playing}) =>
      app.pumpUntil(
        () {
          final marks = tester.widgetList<KEqualizerIcon>(icons).toList();
          return marks.length == 1 && marks.single.playing == playing;
        },
        what: 'the playing mark to be ${playing ? 'playing' : 'paused'}',
        timeout: const Duration(seconds: 20),
      );

  /// Makes the row of [title] painted: scrolls to it only when it is not
  /// built now (a lazy list or the phone's long page may have moved on).
  /// Call it right before every read, photo or selection of that row.
  Future<void> ensure(String title) async {
    if (rowText(title).evaluate().isEmpty) await reveal(title);
  }

  /// The card of [title], on screen.
  Future<KMediaCard> read(String title) async {
    await ensure(title);
    return cardWidget(title);
  }

  /// Whether the card of [title], on screen, shows a number badge.
  Future<bool> badge(String title) async {
    await ensure(title);
    return hasBadge(title);
  }

  /// Back to the top of the page's list, for a screenshot of the header.
  Future<void> scrollTop() async {
    final list = listScrollable();
    tester.state<ScrollableState>(list).position.jumpTo(0);
    await settle();
  }

  Finder inCard(String title, Finder what) =>
      find.descendant(of: card(title), matching: what);

  /// The number badge / column exists in the card of [title].
  bool hasBadge(String title) => inCard(
    title,
    find.byKey(KMediaCard.numberBadgeKey),
  ).evaluate().isNotEmpty;

  bool hasBars(String title) =>
      inCard(title, find.byType(KEqualizerIcon)).evaluate().isNotEmpty;

  /// Puts [child] full screen over the app (inside its own navigator, so it
  /// sees the providers, theme and l10n), returns the remover.
  VoidCallback overlay(Widget child) {
    final navigator = Navigator.of(
      tester.element(find.byType(Navigator).first),
      rootNavigator: true,
    );
    final entry = OverlayEntry(
      opaque: true,
      builder: (context) => Positioned.fill(
        child: Material(
          key: overlayKey,
          color: Theme.of(context).colorScheme.surface,
          child: SafeArea(child: child),
        ),
      ),
    );
    navigator.overlay!.insert(entry);
    return () {
      if (entry.mounted) entry.remove();
      entry.dispose();
    };
  }

  /// Screenshot of the root layer for the eye; a failure only logs.
  Future<void> shot(String state) async {
    final name = '$shotPrefix-$platform-$theme-$state';
    try {
      final view = tester.binding.renderViews.first;
      final layer = view.debugLayer! as OffsetLayer;
      final data = await tester.runAsync(() async {
        final image = await layer.toImage(
          Offset.zero & (view.size * tester.view.devicePixelRatio),
        );
        return image.toByteData(format: ui.ImageByteFormat.png);
      });
      final Directory dir;
      if (Platform.isAndroid) {
        final base = await tester.runAsync(getExternalStorageDirectory);
        dir = Directory('${base!.path}/rowslib-shots');
      } else {
        final root = Platform.environment['SHOT_DIR'];
        dir = Directory(
          root == null || root.isEmpty ? '/tmp/kanaru-it-shots' : root,
        );
      }
      dir.createSync(recursive: true);
      File('${dir.path}/$name.png')
          .writeAsBytesSync(data!.buffer.asUint8List());
      log('shot $name');
    } on Object catch (e) {
      log('screenshot $name FAILED: $e');
    }
  }

  int? _storedScale;

  /// Starts the run at one known text size: platform 1.0 and the app's text
  /// size setting 100 (the device may have its own). The old setting is read
  /// once and put back by [unpinTextScale].
  ///
  /// The app builds its text scaler so that it reads the platform value live,
  /// and Flutter notifies the widgets below only when the old and the new
  /// scaler differ. So every change here is made in an order that gives a
  /// different value before and after: the platform first (the old scaler
  /// follows it), then the setting.
  Future<void> pinTextScale() async {
    final notifier = container.read(appTextScaleProvider.notifier);
    _storedScale ??= container.read(appTextScaleProvider);
    tester.platformDispatcher.textScaleFactorTestValue = 1.0;
    // A setting already at 100 would change nothing: go through another value.
    if (container.read(appTextScaleProvider) == 100) await notifier.set(110);
    await notifier.set(100);
    await settle();
  }

  /// Text size 2.0 (the app's cap) on the open page, from the pinned size:
  /// the platform goes to 4/3 first (the old scaler reads 1.33), then the
  /// setting to 150 % (the new one gives min(4/3 x 1.5, 2.0) = 2.0), so the
  /// two differ and the widgets are notified.
  Future<void> textScale200() async {
    tester.platformDispatcher.textScaleFactorTestValue = 4 / 3;
    await container.read(appTextScaleProvider.notifier).set(150);
    await settle();
  }

  /// Back to the pinned size from [textScale200]: the platform first (the old
  /// scaler reads 1.5), then the setting to 100 (the new one gives 1.0).
  Future<void> resetTextScale() async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.0;
    await container.read(appTextScaleProvider.notifier).set(100);
    await settle();
  }

  /// Puts the platform value and the stored text size setting back (the end
  /// of the run, also after a failure).
  Future<void> unpinTextScale() async {
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    final old = _storedScale;
    _storedScale = null;
    if (old != null) {
      await container.read(appTextScaleProvider.notifier).set(old);
    }
    await settle();
  }

  /// The effective text scale the row of [title] sees (1.0 = none).
  double scaleOf(String title) =>
      MediaQuery.textScalerOf(tester.element(card(title))).scale(10) / 10;

  double heightOf(String title) => tester.getSize(card(title)).height;
}
