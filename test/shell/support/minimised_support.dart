import 'dart:async';

import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart' show chatHostOverride;
import 'package:hilody/src/ai/state/chat_view/composer_draft.dart';
import 'package:hilody/src/platform/state/edge_to_edge_provider.dart';
import 'package:hilody/src/playback/domain/small_player.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/small_player_providers.dart';
import 'package:hilody/src/screens/plugins/web/web_page_host.dart';
import 'package:hilody/src/shell/state/chat_place.dart';
import 'package:hilody/src/shell/state/minimised_items.dart';
import 'package:hilody/src/shell/ui/minimised_button.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../ai/ui/support/chat_ui_support.dart';
import '../../router/online_over_tabs_support.dart';
import '../../support/fake_web_view.dart';
import '../../support/icon_button_finders.dart';

const webHome = 'https://music.example.com/';

/// A frame of a 120 Hz screen, fine enough to see where a move ends.
const minimisedFrame = Duration(milliseconds: 8);

/// The place of the button, shown or not.
final buttonSlot = find.byType(MinimisedButton);
final webPageFinder = find.byType(WebPageView);

/// The button a person can hit.
final hitButton = find
    .descendant(of: buttonSlot, matching: find.byType(KIconButton))
    .hitTestable();

/// Whether the keyboard focus is in the button.
bool get focusInButton =>
    FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<MinimisedButton>() !=
    null;

/// What every label of the button ends with.
final buttonSaid = RegExp(r'minimised$');

bool buttonPainted(WidgetTester tester) =>
    buttonSlot.evaluate().isNotEmpty &&
    tester
        .widget<Visibility>(
          find
              .descendant(of: buttonSlot, matching: find.byType(Visibility))
              .first,
        )
        .visible;

/// Whether a person sees the button: painted, on stage, not faded, on screen.
bool buttonSeen(WidgetTester tester) {
  if (!buttonPainted(tester)) return false;
  var seen = true;
  find
      .descendant(of: buttonSlot, matching: find.byType(Visibility))
      .evaluate()
      .first
      .visitAncestorElements((e) {
        final seenThrough = switch (e.widget) {
          Offstage(:final offstage) => !offstage,
          Opacity(:final opacity) => opacity == 1,
          FadeTransition(:final opacity) => opacity.value == 1,
          _ => true,
        };
        return seen = seenThrough;
      });
  final window = tester.view.physicalSize / tester.view.devicePixelRatio;
  final rect = tester.getRect(buttonSlot);
  return seen &&
      rect.left >= 0 &&
      rect.top >= 0 &&
      rect.right <= window.width &&
      rect.bottom <= window.height;
}

/// What is cut out of the screen for the web page.
Rect webPageFrame(WidgetTester tester) => tester.getRect(
  find.ancestor(of: webPageFinder, matching: find.byType(ClipRRect)).first,
);

Future<void> settleFrames(WidgetTester tester) async {
  for (var frame = 0; frame < 20; frame++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The button alone where the dock would put it, without the app around it: a
/// web page and a chat minimised.
Future<ProviderContainer> pumpButtonAlone(
  WidgetTester tester, {
  String webName = 'music.example.com',
  TextDirection direction = TextDirection.ltr,
}) async {
  final container = ProviderContainer(
    overrides: chatUiOverrides(session: FakeChatSession()),
  );
  addTearDown(container.dispose);
  // Beside the bar, else beside the mini player.
  final narrow =
      tester.view.physicalSize.width / tester.view.devicePixelRatio < 600;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        // Around the navigator, so the fan's route gets it too.
        builder: (_, child) =>
            Directionality(textDirection: direction, child: child!),
        home: KMorphSheet(
          behind: Scaffold(
            body: Align(
              alignment: AlignmentDirectional.bottomEnd,
              child: Padding(
                padding: EdgeInsetsDirectional.only(
                  end: 16,
                  bottom: narrow ? 10 : 8,
                ),
                child: const MinimisedButton(),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  container.read(minimisedItemsProvider.notifier).setWebPage((
    kind: MinimisedKind.web,
    id: 'id',
    name: webName,
    detail: null,
    status: MinimisedStatus.idle,
    minimised: true,
  ));
  container.read(chatPlaceProvider.notifier).leaveBehind();
  container
      .read(composerDraftProvider.notifier)
      .set(const TextEditingValue(text: 'hello'));
  await tester.pumpAndSettle();
  return container;
}

/// The whole app on a phone with a current song, the small player as a card
/// or as a pill resting at the bottom, a web page to open over it and a chat
/// over a fake session.
class MinimisedRig {
  MinimisedRig(this.tester, this.app, this.web);

  final WidgetTester tester;
  final OverTabsRig app;
  final FakeWebViewPlatform web;

  static Future<MinimisedRig> pump(
    WidgetTester tester,
    SmallPlayer style,
    double width, {
    bool song = true,
    bool edgeToEdge = false,
    String chatTitle = '',
  }) async {
    final web = FakeWebViewPlatform.install();
    final app = await pumpOverTabs(
      tester,
      wide: false,
      width: width,
      overrides: [
        ...chatUiOverrides(session: FakeChatSession(), pluginIcons: false),
        chatHostOverride,
        hasCurrentTrackProvider.overrideWith((ref) => song),
        edgeToEdgeProvider.overrideWith(
          () => EdgeToEdgeNotifier(initial: edgeToEdge),
        ),
      ],
    );
    final container = app.container;
    if (chatTitle.isNotEmpty) {
      container.read(fakeChatTitlesProvider.notifier).set(1, chatTitle);
    }
    unawaited(container.read(smallPlayerProvider.notifier).set(style));
    unawaited(container.read(bubbleHideAfterProvider.notifier).set(0));
    unawaited(
      container
          .read(bubblePlaceProvider.notifier)
          .set(const BubblePlace(BubbleSide.right, 1)),
    );
    await tester.pumpAndSettle();
    return MinimisedRig(tester, app, web);
  }

  WebPageHostState get host =>
      tester.state<WebPageHostState>(find.byType(WebPageHost));

  Future<void> open([String url = webHome]) async {
    unawaited(host.open(sourceId, Uri.parse(url)));
    await settleFrames(tester);
    web.views.last.create();
    await settleFrames(tester);
    final view = web.views.last;
    final address = WebUri(url);
    view.params.onLoadStart!(view.controller, address);
    view.params.onPageCommitVisible!(view.controller, address);
    view.params.onLoadStop!(view.controller, address);
    await settleFrames(tester);
  }

  Future<void> chooseMinimise() async {
    await tester.tap(byIconButton('Options'));
    await settleFrames(tester);
    await tester.tap(find.text('Minimise'));
  }

  Future<void> minimise() async {
    await chooseMinimise();
    await settleFrames(tester);
  }

  Future<void> openMinimised([String url = webHome]) async {
    await open(url);
    await minimise();
  }

  /// Puts the chat into the button, with a draft to come back to.
  Future<void> minimiseChat({bool settle = true}) async {
    app.container
        .read(composerDraftProvider.notifier)
        .set(const TextEditingValue(text: 'hello'));
    app.container.read(chatPlaceProvider.notifier).leaveBehind();
    if (settle) await settleFrames(tester);
  }

  /// The kinds of the open things, newest last.
  List<MinimisedKind> get kinds => [
    for (final item in app.container.read(minimisedItemsProvider)) item.kind,
  ];

  /// Ends the app with its timers.
  Future<void> end() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }
}
