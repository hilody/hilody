import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/ui/chat_host.dart';
import 'package:hilody/src/online/data/link/link_pattern_match.dart';
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/domain/link/pasted_link.dart';
import 'package:hilody/src/online/state/link/link_pattern_provider.dart';
import 'package:hilody/src/online/state/link/link_targets_provider.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/ui/search/online_locations.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/plugins/web/web_page_host.dart';
import 'package:hilody/src/screens/plugins/web/web_page_strip.dart';
import 'package:hilody/src/shell/state/right_panel.dart';
import 'package:hilody/src/shell/ui/chat_host_shell.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../online/ui/online_ui_support.dart' show audiusInstalled;
import '../../../online/ui/results_test_support.dart' show FakePlay;
import '../../../router/online_over_tabs_support.dart';
import '../../../support/fake_web_view.dart';
import '../../../support/icon_button_finders.dart';

const _home = 'https://music.example.com/';
const _album = '${_home}album/divide';

/// Answers `resolve` with a card of [kind].
class _Resolve extends InstantBrowse {
  _Resolve(this.kind);

  final OnlineCardKind kind;

  @override
  Future<OnlineResult<OnlineCard>> resolve(
    DeclaredScripts scripts,
    CheckedLink link, {
    required RunCancel cancel,
  }) async =>
      OnlineOk(OnlineCard(kind: kind, id: 'id-1', title: 'Shape of You'));
}

class _HasTrack extends Notifier<bool> {
  @override
  bool build() => false;
  void set(bool value) => state = value;
}

final _hasTrack = NotifierProvider<_HasTrack, bool>(_HasTrack.new);

Future<void> _settle(WidgetTester tester) async {
  for (var frame = 0; frame < 20; frame++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

class _Rig {
  _Rig(this.tester, this.tabs, this.web);

  final WidgetTester tester;
  final OverTabsRig tabs;
  final FakeWebViewPlatform web;

  static Future<_Rig> pump(
    WidgetTester tester, {
    double width = 400,
    bool song = false,
    FakeWebViewPlatform? platform,
    List<Override> overrides = const [],
    List<Override>? pluginOverrides,
    InstantBrowse? browse,
  }) async {
    final web = platform ?? FakeWebViewPlatform.install();
    final tabs = await pumpOverTabs(
      tester,
      wide: width >= 1200,
      width: width,
      browse: browse,
      pluginOverrides: pluginOverrides,
      overrides: [
        hasCurrentTrackProvider.overrideWith(
          (ref) => song || ref.watch(_hasTrack),
        ),
        ...overrides,
      ],
    );
    return _Rig(tester, tabs, web);
  }

  FakeWebView get view => web.views.last;

  WebPageHostState get host =>
      tester.state<WebPageHostState>(find.byType(WebPageHost));

  Future<void> open([String url = _home, String installId = sourceId]) async {
    unawaited(host.open(installId, Uri.parse(url)));
    await _settle(tester);
    view.create();
    await _settle(tester);
    await commit(url);
  }

  Future<void> commit(String url) async {
    final address = WebUri(url);
    view.params.onLoadStart!(view.controller, address);
    view.params.onPageCommitVisible!(view.controller, address);
    view.params.onLoadStop!(view.controller, address);
    await _settle(tester);
  }

  Future<void> minimise() async {
    await tester.tap(byIconButton('Options'));
    await _settle(tester);
    await tester.tap(find.text('Minimise'));
    await _settle(tester);
  }

  Future<void> expand() async {
    await tester.tap(find.byType(WebPageStrip));
    await _settle(tester);
  }

  Future<void> back() async {
    await tester.binding.handlePopRoute();
    await _settle(tester);
  }

  void die() => view.params.onRenderProcessGone!(
    view.controller,
    RenderProcessGoneDetail(didCrash: false),
  );
}

/// The page is on screen.
Finder get _page => find.byType(WebPageView);

/// The page is in the tree, shown or not.
Finder get _held => find.byType(WebPageView, skipOffstage: false);
Finder get _strip => find.byType(WebPageStrip);

/// A test whose timers of the app are ended with it.
void _test(String name, Future<void> Function(WidgetTester) body) =>
    testWidgets(name, (tester) async {
      await body(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });

void main() {
  _test('minimised, the page stays; opened again it is not loaded again', (
    tester,
  ) async {
    final rig = await _Rig.pump(tester);
    await rig.open();
    rig.web.log.clear();

    await rig.minimise();
    expect(_page, findsNothing);
    expect(_held, findsOneWidget);
    expect(_strip, findsOneWidget);
    expect(rig.web.log, ['pause']);

    await rig.expand();
    expect(_page, findsOneWidget);
    expect(rig.web.views, hasLength(1));
    expect(rig.web.log, ['pause', 'resume']);
  });

  _test('the strip names the page and is read once', (tester) async {
    final semantics = tester.ensureSemantics();
    final rig = await _Rig.pump(tester);
    await rig.open();
    rig.view.params.onTitleChanged!(rig.view.controller, 'Top songs');
    await rig.minimise();

    expect(find.text('Top songs'), findsOneWidget);
    expect(find.text(' · music.example.com'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Web page Top songs, music.example.com'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp('Top songs')), findsOneWidget);
    // ✕ stays a button of its own, and does not open the page.
    await tester.tap(byIconButton('Close the web page'));
    await tester.pump();
    expect(_strip, findsNothing);
    expect(_page, findsNothing);
    await _settle(tester);
    expect(_held, findsNothing);
    expect(rig.view.disposed, isTrue);
    semantics.dispose();
  });

  _test('a minimised page asks for nothing', (tester) async {
    final rig = await _Rig.pump(tester);
    await rig.open();
    await rig.minimise();

    final params = rig.view.params;
    final answer = await params.onJsConfirm!(
      rig.view.controller,
      JsConfirmRequest(url: WebUri(_home), message: 'Sure?'),
    );
    await params.onDownloadStarting!(
      rig.view.controller,
      DownloadStartRequest(url: WebUri('${_home}a.mp3'), contentLength: 1),
    );
    await _settle(tester);

    expect(answer!.action, JsConfirmResponseAction.CANCEL);
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('Sure?'), findsNothing);
  });

  _test('a page that dies minimised is loaded again when opened', (
    tester,
  ) async {
    final rig = await _Rig.pump(tester);
    await rig.open();
    await rig.commit(_album);
    await rig.minimise();

    rig.die();
    await _settle(tester);
    expect(rig.web.views.single.disposed, isTrue);
    expect(find.text(' · Tap to reload'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(rig.web.views, hasLength(1));

    await rig.expand();
    expect(rig.web.views, hasLength(2));
    rig.view.create();
    await _settle(tester);
    expect(rig.web.log, contains('load $_album'));
    expect(_page, findsOneWidget);
  });

  _test('a removed plugin takes its minimised page, not the dialog', (
    tester,
  ) async {
    final rig = await _Rig.pump(tester);
    await rig.open();
    await rig.minimise();
    unawaited(
      showDialog<void>(
        context: rig.host.context,
        builder: (_) => const AlertDialog(content: Text('removing')),
      ),
    );
    await _settle(tester);

    await rig.tabs.setInstalledNoSettle(false);
    await _settle(tester);

    expect(_held, findsNothing);
    expect(_strip, findsNothing);
    expect(rig.view.disposed, isTrue);
    expect(find.text('removing'), findsOneWidget);
  });

  for (final inset in [0.0, 24.0, 48.0]) {
    _test('Settings has the strip at the foot, inset $inset', (tester) async {
      tester.view.padding = FakeViewPadding(bottom: inset);
      tester.view.viewPadding = FakeViewPadding(bottom: inset);
      final rig = await _Rig.pump(tester);
      await rig.open();
      await rig.minimise();

      rig.tabs.router.go('/settings');
      await _settle(tester);

      final strip = tester.getRect(find.byType(KMorphStrip));
      expect(strip.bottom, 800 - (inset < 8 ? 8 : inset));
      expect(strip.height, 48);
      final list = find.byType(Scrollable).first;
      final position = tester.state<ScrollableState>(list).position;
      position.jumpTo(position.maxScrollExtent);
      await _settle(tester);
      final texts = find.descendant(of: list, matching: find.byType(Text));
      final lowest = [
        for (var i = 0; i < texts.evaluate().length; i++)
          tester.getRect(texts.at(i)).bottom,
      ].reduce((a, b) => a > b ? a : b);
      expect(lowest, lessThanOrEqualTo(strip.top));
    });
  }

  _test('each strip pulls up its own page', (tester) async {
    final rig = await _Rig.pump(tester, song: true);
    await rig.open();
    await rig.minimise();
    bool panel() => rig.tabs.container.read(nowPlayingPanelProvider).open;

    await tester.drag(find.byType(KMorphStrip), const Offset(0, -500));
    await _settle(tester);
    expect(_page, findsOneWidget);
    expect(panel(), isFalse);
    await rig.minimise();

    await tester.drag(find.byType(MiniPlayer), const Offset(0, -500));
    await _settle(tester);
    expect(panel(), isTrue);
    expect(_page, findsNothing);
  });

  _test('under Now Playing the strip takes no tap and is not read', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final rig = await _Rig.pump(tester, song: true);
    await rig.open();
    await rig.minimise();
    final label = find.bySemanticsLabel(RegExp('^Web page '));
    expect(label, findsOneWidget);
    final centre = tester.getCenter(find.byType(KMorphStrip));

    rig.tabs.container.read(nowPlayingPanelProvider.notifier).open();
    await _settle(tester);
    expect(label, findsNothing);
    await tester.tapAt(centre);
    await _settle(tester);
    expect(_page, findsNothing);

    await rig.back();
    expect(rig.tabs.container.read(nowPlayingPanelProvider).open, isFalse);
    expect(label, findsOneWidget);
    semantics.dispose();
  });

  List<Override> targets() => [
    linkTargetsProvider.overrideWith(
      (ref, key) async => key.url == _album
          ? [(installId: sourceId, name: 'Demo', ownSite: true, locked: false)]
          : const [],
    ),
    linkPatternProvider(sourceId).overrideWithValue('example'),
    linkMatcherProvider.overrideWithValue(
      (String p, String i, {LinkMatchHandle? handle}) async => true,
    ),
  ];

  _test('🧩 on an album: one push behind, the page minimised', (tester) async {
    final rig = await _Rig.pump(
      tester,
      overrides: targets(),
      browse: _Resolve(OnlineCardKind.album),
    );
    await rig.open(_album);
    rig.web.log.clear();

    await tester.tap(byIconButton('Open in Hilody'));
    await _settle(tester);

    expect(rig.tabs.pushed, [OnlineLocations.album(sourceId, 'id-1')]);
    expect(_page, findsNothing);
    expect(_strip, findsOneWidget);
    expect(rig.web.log, ['pause']);

    await rig.back();
    expect(rig.tabs.pushed, isEmpty);
    expect(_strip, findsOneWidget);
    expect(rig.web.views.single.disposed, isFalse);
  });

  _test('🧩 on a song: Now Playing opens, the page minimised', (tester) async {
    final rig = await _Rig.pump(
      tester,
      overrides: [
        ...targets(),
        onlinePlayActionProvider.overrideWithValue(FakePlay()),
      ],
      browse: _Resolve(OnlineCardKind.track),
    );
    await rig.open(_album);
    await tester.tap(byIconButton('Open in Hilody'));
    await _settle(tester);
    rig.tabs.container.read(_hasTrack.notifier).set(true);
    await _settle(tester);

    expect(find.byType(MobileNowPlaying), findsOneWidget);
    expect(_page, findsNothing);

    await rig.back();
    expect(rig.tabs.pushed, isEmpty);
    expect(_strip, findsOneWidget);
  });

  _test('wide: 🧩 closes the page, and ⋮ has no Minimise', (tester) async {
    final rig = await _Rig.pump(
      tester,
      width: 1300,
      overrides: targets(),
      browse: _Resolve(OnlineCardKind.album),
    );
    await rig.open(_album);
    await tester.tap(byIconButton('Options'));
    await _settle(tester);
    expect(find.text('Copy link'), findsOneWidget);
    expect(find.text('Minimise'), findsNothing);
    await rig.back();

    await tester.tap(byIconButton('Open in Hilody'));
    await _settle(tester);

    expect(_held, findsNothing);
    expect(rig.view.disposed, isTrue);
  });

  _test('a route change behind the page minimises it', (tester) async {
    final rig = await _Rig.pump(tester);
    await rig.open();

    rig.tabs.router.go('/online');
    await _settle(tester);

    expect(_page, findsNothing);
    expect(_strip, findsOneWidget);
    expect(find.text(onlineRootText), findsOneWidget);

    // Opened again it covers the new place, and stays.
    await rig.expand();
    expect(_page, findsOneWidget);
  });

  _test('a wide window hides the strip and keeps the page', (tester) async {
    final rig = await _Rig.pump(tester);
    await rig.open();
    await rig.minimise();

    tester.view.physicalSize = const Size(1300, 800);
    await _settle(tester);
    expect(_strip, findsNothing);
    expect(_held, findsOneWidget);

    tester.view.physicalSize = const Size(400, 800);
    await _settle(tester);
    expect(_strip, findsOneWidget);
    expect(rig.view.disposed, isFalse);
  });

  _test('the chat moving to its page minimises, it does not close', (
    tester,
  ) async {
    late final _Rig rig;
    rig = await _Rig.pump(
      tester,
      width: 1300,
      overrides: [
        chatHostProvider.overrideWith(
          (ref) => ChatHostShell(ref, () => rig.tabs.router),
        ),
      ],
    );
    rig.tabs.container
        .read(rightPanelProvider.notifier)
        .show(RightPanelKind.chat);
    await _settle(tester);
    await rig.open();

    tester.view.physicalSize = const Size(400, 800);
    await _settle(tester);

    expect(_held, findsOneWidget);
    expect(rig.view.disposed, isFalse);
    expect(rig.web.log, contains('pause'));
  });

  _test('Back leaves a minimised page; at Home it closes before the exit', (
    tester,
  ) async {
    final rig = await _Rig.pump(tester);
    await rig.open();
    await rig.minimise();
    rig.tabs.router.go('/online');
    await _settle(tester);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemNavigator.pop') rig.web.log.add('exit');
        return null;
      },
    );
    rig.web.log.clear();

    await rig.back();
    expect(rig.tabs.base, '/');
    expect(rig.web.log, isEmpty);
    expect(_strip, findsOneWidget);

    // Not awaited before the frames: the page needs them to leave.
    unawaited(tester.binding.handlePopRoute());
    await _settle(tester);
    expect(
      rig.web.log,
      containsAllInOrder(['load about:blank', 'dispose', 'exit']),
    );
  });

  _test('another plugin’s page replaces the minimised one', (tester) async {
    final rows = [
      audiusInstalled(),
      audiusInstalled().copyWith(installId: 'other'),
    ];
    final rig = await _Rig.pump(
      tester,
      pluginOverrides: [
        installedPluginsProvider.overrideWith((ref) => Stream.value(rows)),
      ],
    );
    await rig.open();
    rig.view.params.onTitleChanged!(rig.view.controller, 'Top songs');
    await rig.minimise();

    await rig.open('https://other.example.org/', 'other');

    expect(rig.web.views.where((v) => !v.disposed), hasLength(1));
    expect(_page, findsOneWidget);
    await rig.minimise();
    expect(find.text('other.example.org'), findsOneWidget);
    expect(find.text('Top songs'), findsNothing);
    expect(tester.widget<WebPageStrip>(_strip).installId, 'other');
  });
}
