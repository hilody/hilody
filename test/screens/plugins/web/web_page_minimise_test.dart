import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/hilody.dart' show onlineWebPageOverride;
import 'package:hilody/src/ai/ui/chat_host.dart';
import 'package:hilody/src/online/data/link/link_pattern_match.dart';
import 'package:hilody/src/online/data/run/online_browse_client.dart';
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/domain/link/pasted_link.dart';
import 'package:hilody/src/online/state/link/link_pattern_provider.dart';
import 'package:hilody/src/online/state/link/link_targets_provider.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/ui/search/online_locations.dart';
import 'package:hilody/src/online/ui/sheet/source_hold.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/plugins/common/plugin_icon.dart';
import 'package:hilody/src/screens/plugins/plugin_paths.dart';
import 'package:hilody/src/screens/plugins/web/web_page_host.dart';
import 'package:hilody/src/shell/state/right_panel.dart';
import 'package:hilody/src/shell/ui/chat_host_shell.dart';
import 'package:hilody/src/shell/ui/minimised_button.dart';
import 'package:hilody/src/shell/ui/mobile_dock.dart';
import 'package:hilody/src/shell/ui/mobile_shell.dart';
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
    AiRunOptions? aiOptions,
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
    await tester.tap(_button);
    await _settle(tester);
  }

  /// Closes the minimised page the way a screen reader does: the button's own
  /// action. Needs `tester.ensureSemantics()`.
  Future<void> closeFromButton({bool settle = true}) async {
    tester.semantics.performAction(
      find.semantics.byLabel(_said),
      SemanticsAction.customAction,
      args: CustomSemanticsAction.getIdentifier(
        const CustomSemanticsAction(label: 'Close the web page'),
      ),
    );
    if (settle) await _settle(tester);
  }

  /// What a screen reader says for the button.
  String get label => tester
      .widget<KIconButton>(
        find.descendant(of: _slot, matching: find.byType(KIconButton)),
      )
      .semanticLabel!;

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

/// The button's place in the tree, the button shown or not: nothing here
/// means there is no button at all.
Finder get _slot => find.byType(MinimisedButton);

/// The button a person can hit. The place alone proves nothing: it is in the
/// tree, unseen, while the page is up.
Finder get _button => find
    .descendant(of: _slot, matching: find.byType(KIconButton))
    .hitTestable();

/// What every label of the button ends with.
final _said = RegExp(r'minimised$');

/// A test whose timers of the app are ended with it.
void _test(String name, Future<void> Function(WidgetTester) body) =>
    testWidgets(name, (tester) async {
      await body(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });

void main() {
  _test('a minimised page comes back for its own plugin only', (tester) async {
    final rig = await _Rig.pump(tester);
    await rig.open(_album);
    await rig.minimise();

    expect(rig.host.showExisting('another'), isFalse);
    await _settle(tester);
    expect(_page, findsNothing);

    expect(rig.host.showExisting(sourceId), isTrue);
    await _settle(tester);
    expect(_page, findsOneWidget);
    expect(rig.web.views, hasLength(1));
  });

  _test('a held source opens its page, then brings that one back', (
    tester,
  ) async {
    final rig = await _Rig.pump(tester, overrides: [onlineWebPageOverride]);
    void hold(String url) {
      final context = tester.element(
        find
            .descendant(
              of: find.byType(WebPageHost),
              matching: find.byType(Scaffold),
            )
            .first,
      );
      ProviderScope.containerOf(context).read(onlineWebPageProvider)!(
        context,
        installId: sourceId,
        url: Uri.parse(url),
      );
    }

    hold(_album);
    await _settle(tester);
    rig.view.create();
    await _settle(tester);
    await rig.commit(_album);
    await rig.minimise();

    hold(_home);
    await _settle(tester);
    expect(_page, findsOneWidget);
    expect(rig.web.views, hasLength(1));
  });

  _test('progress and title do not rebuild the shell', (tester) async {
    final rig = await _Rig.pump(tester);
    await rig.open();
    var rebuilt = 0;

    Future<void> progress() async {
      debugOnRebuildDirtyWidget = (e, _) {
        if (e.widget is MobileShell || e.widget is MobileDock) rebuilt++;
      };
      for (var i = 1; i <= 10; i++) {
        rig.view.params.onProgressChanged!(rig.view.controller, i * 9);
        rig.view.params.onTitleChanged!(rig.view.controller, 'Song $i');
        await tester.pump(const Duration(milliseconds: 16));
      }
      debugOnRebuildDirtyWidget = null;
    }

    await progress();
    await rig.minimise();
    await progress();
    expect(rebuilt, 0);
    expect(rig.label, 'Song 10, music.example.com, minimised');
  });

  _test(
    'back from a plugin page the button stays, only what comes back rises',
    (tester) async {
      final rig = await _Rig.pump(tester, song: true);
      await rig.open();
      await rig.minimise();
      final router = GoRouter.of(tester.element(find.byType(MobileShell)));
      unawaited(router.push<void>(PluginPaths.plugin(sourceId)));
      await _settle(tester);
      expect(_button, findsOneWidget);
      expect(find.byType(MiniPlayer), findsNothing);

      router.pop();
      await tester.pump();
      final button = tester.getRect(_slot);
      final mini = tester.getRect(find.byType(MiniPlayer));
      await _settle(tester);
      expect(tester.getRect(_slot), button);
      expect(tester.getRect(find.byType(MiniPlayer)).top, lessThan(mini.top));
    },
  );

  _test('a dialog while the new page slides up is shown', (tester) async {
    final rig = await _Rig.pump(tester);
    unawaited(rig.host.open(sourceId, Uri.parse(_home)));
    for (var i = 0; i < 10 && rig.web.views.isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    rig.view.create();
    await tester.pump(const Duration(milliseconds: 100));
    unawaited(
      Future.sync(
        () => rig.view.params.onJsConfirm!(
          rig.view.controller,
          JsConfirmRequest(url: WebUri(_home), message: 'Sure?'),
        ),
      ),
    );
    await _settle(tester);
    expect(_page, findsOneWidget);
    expect(find.text('Sure?'), findsOneWidget);
  });

  _test('a dialog while the finger holds the page is refused', (tester) async {
    final rig = await _Rig.pump(tester);
    await rig.open();
    final drag = await tester.startGesture(
      tester.getCenter(find.byType(KPullArea).first),
    );
    await drag.moveBy(const Offset(0, 60));
    await tester.pump(const Duration(milliseconds: 100));
    await drag.moveBy(const Offset(0, 60));
    await tester.pump(const Duration(milliseconds: 100));
    final answer = await rig.view.params.onJsConfirm!(
      rig.view.controller,
      JsConfirmRequest(url: WebUri(_home), message: 'Sure?'),
    );
    expect(answer!.action, JsConfirmResponseAction.CANCEL);
    await drag.up();
    await _settle(tester);
  });

  _test('a dead page opened before its session has closed loads again', (
    tester,
  ) async {
    final rig = await _Rig.pump(tester);
    await rig.open();
    await rig.commit(_album);
    await rig.minimise();
    rig.die();
    // Same frame: the old session has not closed yet.
    tester.state<KMorphSheetState>(find.byType(KMorphSheet)).expand();
    await _settle(tester);
    expect(rig.web.views, hasLength(2));
    expect(rig.web.views.first.disposed, isTrue);
    rig.view.create();
    await _settle(tester);
    expect(rig.web.log, contains('load $_album'));
    expect(_page, findsOneWidget);
    expect(rig.view.disposed, isFalse);
  });

  _test('opened again elsewhere, a way back to the first place minimises it', (
    tester,
  ) async {
    final rig = await _Rig.pump(tester);
    await rig.open();
    await rig.minimise();
    rig.tabs.router.go('/online');
    await _settle(tester);
    await rig.expand();
    rig.tabs.router.go('/');
    await _settle(tester);
    expect(_page, findsNothing);
    expect(_button, findsOneWidget);
  });

  _test('a page opened over a minimised one leaves the dialogs of the '
      'user', (tester) async {
    final rig = await _Rig.pump(tester);
    await rig.open();
    await rig.minimise();
    unawaited(
      showDialog<void>(
        context: rig.host.context,
        builder: (_) => const AlertDialog(content: Text('mine')),
      ),
    );
    await _settle(tester);
    unawaited(rig.host.open(sourceId, Uri.parse(_album)));
    await _settle(tester);
    expect(find.text('mine'), findsOneWidget);
  });

  _test('at Home Android is told that Back is taken while minimised', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final rig = await _Rig.pump(tester);
    final takes = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
          takes.add(call.arguments);
        }
        return null;
      },
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await rig.open();
    await rig.minimise();
    expect(takes.last, isTrue);
    await rig.closeFromButton();
    expect(takes.last, isFalse);
    semantics.dispose();
  });

  _test('wide, minimised: the page is closed when the app goes', (
    tester,
  ) async {
    final rig = await _Rig.pump(tester);
    await rig.open();
    await rig.minimise();
    tester.view.physicalSize = const Size(1300, 800);
    await _settle(tester);
    rig.web.log.clear();
    void to(List<AppLifecycleState> states) {
      for (final state in states) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
    }

    to([AppLifecycleState.resumed, AppLifecycleState.inactive]);
    to([AppLifecycleState.hidden, AppLifecycleState.paused]);
    await _settle(tester);
    expect(rig.web.log, isNot(contains('dispose')));
    to([AppLifecycleState.detached]);
    await _settle(tester);
    // No frame is drawn here, yet the page has already been left.
    expect(rig.web.log, contains('load about:blank'));
    to([AppLifecycleState.resumed]);
    await _settle(tester);
    expect(rig.web.log, contains('dispose'));
    expect(_held, findsNothing);
  });

  _test('a page without a title is named once', (tester) async {
    final semantics = tester.ensureSemantics();
    final rig = await _Rig.pump(tester);
    await rig.open();
    await rig.minimise();
    expect(
      find.bySemanticsLabel('music.example.com, minimised'),
      findsOneWidget,
    );
    semantics.dispose();
  });

  _test('minimised, the page stays; opened again it is not loaded again', (
    tester,
  ) async {
    final rig = await _Rig.pump(tester);
    await rig.open();
    rig.web.log.clear();

    await rig.minimise();
    expect(_page, findsNothing);
    expect(_held, findsOneWidget);
    expect(_button, findsOneWidget);
    expect(rig.web.log, ['pause']);

    await rig.expand();
    expect(_page, findsOneWidget);
    expect(rig.web.views, hasLength(1));
    expect(rig.web.log, ['pause', 'resume']);
  });

  _test('the button names the page and is read once', (tester) async {
    final semantics = tester.ensureSemantics();
    final rig = await _Rig.pump(tester);
    await rig.open();
    rig.view.params.onTitleChanged!(rig.view.controller, 'Top songs');
    await rig.minimise();

    expect(
      find.bySemanticsLabel('Top songs, music.example.com, minimised'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp('Top songs')), findsOneWidget);
    // Closing is an action of its own, and does not open the page.
    await rig.closeFromButton(settle: false);
    await tester.pump();
    expect(_slot, findsNothing);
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
    expect(rig.label, endsWith(', Tap to reload, minimised'));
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
    expect(_slot, findsNothing);
    expect(rig.view.disposed, isTrue);
    expect(find.text('removing'), findsOneWidget);
  });

  for (final inset in [0.0, 24.0, 48.0]) {
    _test('Settings has the button at the foot, inset $inset', (tester) async {
      tester.view.padding = FakeViewPadding(bottom: inset);
      tester.view.viewPadding = FakeViewPadding(bottom: inset);
      final rig = await _Rig.pump(tester);
      await rig.open();
      await rig.minimise();

      rig.tabs.router.go('/settings');
      await _settle(tester);

      expect(_button, findsOneWidget);
      final button = tester.getRect(_slot);
      // The root is a tab: the button is in the bottom bar's row.
      final bar = tester.getRect(find.byType(KBottomBar));
      expect(bar.bottom, 800 - (inset < 8 ? 8 : inset));
      expect(button.center.dy, bar.center.dy);
      expect(button.left - bar.right, 8);
      expect(button.size, const Size(56, 56));
      final list = find.byType(Scrollable).first;
      final position = tester.state<ScrollableState>(list).position;
      position.jumpTo(position.maxScrollExtent);
      await _settle(tester);
      final texts = find.descendant(of: list, matching: find.byType(Text));
      final lowest = [
        for (var i = 0; i < texts.evaluate().length; i++)
          tester.getRect(texts.at(i)).bottom,
      ].reduce((a, b) => a > b ? a : b);
      expect(lowest, lessThanOrEqualTo(bar.top));
    });
  }

  _test('below Settings only a plugin page keeps the button, the web page '
      'living on', (tester) async {
    final rig = await _Rig.pump(tester);
    await rig.open();
    await rig.minimise();
    final router = rig.tabs.router;

    for (final (path, shown) in [
      (PluginPaths.plugin(sourceId), true),
      (PluginPaths.pluginLogs(sourceId), false),
      (PluginPaths.store, false),
      ('/settings', true),
    ]) {
      router.go('/settings');
      await _settle(tester);
      if (path != '/settings') unawaited(router.push<void>(path));
      await _settle(tester);
      expect(
        shown ? _button : _slot,
        shown ? findsOneWidget : findsNothing,
        reason: path,
      );
      expect(rig.view.disposed, isFalse, reason: path);
    }
    await rig.expand();
    expect(_page, findsOneWidget);
  });

  _test('a folded dock hides the button, and is whole again before the page '
      'shrinks into it', (tester) async {
    final semantics = tester.ensureSemantics();
    final read = find.semantics.byLabel(_said);
    final rig = await _Rig.pump(tester);
    await rig.open();
    await rig.minimise();
    tester.view.physicalSize = const Size(400, 600);
    rig.tabs.router.go('/settings');
    await _settle(tester);
    final button = tester.getRect(_slot);
    expect(read, findsOne);

    await tester.dragFrom(const Offset(200, 250), const Offset(0, -80));
    // The fold has just started: the button is still on the screen.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.getRect(_slot).top, lessThan(600));
    expect(_button, findsNothing);
    // A hit test, not a tap: a tap would fall through to the row below and
    // leave this page.
    final parts = {
      for (final element
          in find
              .descendant(
                of: _slot,
                matching: find.byWidgetPredicate(
                  (w) => w is RenderObjectWidget,
                ),
                matchRoot: true,
              )
              .evaluate())
        element.renderObject,
    };
    final hit = tester.hitTestOnBinding(tester.getCenter(_slot));
    expect(
      hit.path.where((e) => parts.contains(e.target)),
      isEmpty,
      reason: 'a hiding button takes no tap',
    );
    await _settle(tester);
    expect(_page, findsNothing, reason: 'a hiding button takes no tap');
    expect(tester.getRect(_slot).top, greaterThan(button.top));
    expect(read, findsNothing);

    unawaited(rig.host.open(sourceId, Uri.parse(_album)));
    await _settle(tester);
    expect(_page, findsOneWidget);
    await rig.minimise();
    expect(tester.getRect(_slot), button);
    expect(_button, findsOneWidget);
    semantics.dispose();
  });

  _test('the button is not pulled up; the mini player pulls up Now Playing '
      'only', (tester) async {
    final rig = await _Rig.pump(tester, song: true);
    await rig.open();
    await rig.minimise();
    bool panel() => rig.tabs.container.read(nowPlayingPanelProvider).open;

    await tester.drag(_button, const Offset(0, -500));
    await _settle(tester);
    expect(_page, findsNothing);
    expect(panel(), isFalse);

    await tester.drag(find.byType(MiniPlayer), const Offset(0, -500));
    await _settle(tester);
    expect(panel(), isTrue);
    expect(_page, findsNothing);
  });

  _test('under Now Playing the button takes no tap and is not read', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final rig = await _Rig.pump(tester, song: true);
    await rig.open();
    await rig.minimise();
    final label = find.bySemanticsLabel(_said);
    expect(label, findsOneWidget);

    rig.tabs.container.read(nowPlayingPanelProvider.notifier).open();
    await _settle(tester);
    expect(label, findsNothing);
    // A hit test where the button was does not reach it. No raw tap there:
    // Now Playing has a control of its own in that corner.
    expect(_button, findsNothing);

    await rig.back();
    expect(rig.tabs.container.read(nowPlayingPanelProvider).open, isFalse);
    expect(label, findsOneWidget);
    expect(_button, findsOneWidget);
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
    expect(_button, findsOneWidget);
    expect(rig.web.log, ['pause']);

    await rig.back();
    expect(rig.tabs.pushed, isEmpty);
    expect(_button, findsOneWidget);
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
    final place = tester.getRect(
      find.byType(MinimisedButton, skipOffstage: false),
    );
    await tester.tap(byIconButton('Open in Hilody'));
    await _settle(tester);
    rig.tabs.container.read(_hasTrack.notifier).set(true);
    await _settle(tester);

    expect(find.byType(MobileNowPlaying), findsOneWidget);
    expect(_page, findsNothing);

    await rig.back();
    expect(rig.tabs.pushed, isEmpty);
    expect(_button, findsOneWidget);
    expect(tester.getRect(_slot), place);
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

  _test('⋮ has its four rows; ← → stay as they were after reopening', (
    tester,
  ) async {
    final rig = await _Rig.pump(tester);
    await rig.open();
    rig.view.controller
      ..back = true
      ..forward = true;
    await rig.commit(_album);
    await tester.tap(byIconButton('Options'));
    await _settle(tester);
    final tops = [
      for (final title in [
        'Reload',
        'Minimise',
        'Copy link',
        'Clear website data',
      ])
        tester.getTopLeft(find.text(title)).dy,
    ];
    expect(tops, [...tops]..sort());
    await tester.tap(find.text('Minimise'));
    await _settle(tester);
    await rig.expand();

    for (final name in ['Back', 'Forward']) {
      expect(
        tester.widget<KIconButton>(byIconButton(name)).onPressed,
        isNotNull,
        reason: name,
      );
    }
  });

  _test('a route change behind the page minimises it', (tester) async {
    final rig = await _Rig.pump(tester);
    await rig.open();

    rig.tabs.router.go('/online');
    await _settle(tester);

    expect(_page, findsNothing);
    expect(_button, findsOneWidget);
    expect(find.text(onlineRootText), findsOneWidget);

    // Opened again it covers the new place, and stays.
    await rig.expand();
    expect(_page, findsOneWidget);
  });

  _test('a wide window hides the button and keeps the page', (tester) async {
    final rig = await _Rig.pump(tester);
    await rig.open();
    await rig.minimise();

    tester.view.physicalSize = const Size(1300, 800);
    await _settle(tester);
    expect(_slot, findsNothing);
    expect(_held, findsOneWidget);

    tester.view.physicalSize = const Size(400, 800);
    await _settle(tester);
    expect(_button, findsOneWidget);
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
    expect(_button, findsOneWidget);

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
    expect(rig.label, 'other.example.org, minimised');
    final icon = tester.widget<PluginIcon>(
      find.descendant(of: _slot, matching: find.byType(PluginIcon)),
    );
    expect(icon.installId, 'other');
    expect(icon.kind, PluginKind.streaming);
  });
}
