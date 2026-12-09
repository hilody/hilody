import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/extension/state/registry_entries.dart';
import 'package:kanaru/src/platform/state/settings_providers.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/playback/state/sleep_estimates.dart';
import 'package:kanaru/src/playback/state/sleep_timer_provider.dart';
import 'package:kanaru/src/shell/ui/desktop_sidebar.dart';
import 'package:kanaru/src/shell/ui/mobile_sidebar.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../playback/ui/sleep_timer/sleep_timer_modal_host.dart'
    show FakeSleepTimer, sleepEstimates;
import '../../support/memory_settings_store.dart';

/// Twelve items in three bands and Settings as the footer: more than a
/// 600 dp window shows, so the list scrolls.
List<NavItem> sidebarTestItems() {
  NavItem item(String id, int order, {bool footer = false}) => NavItem(
    id: id,
    path: '/$id',
    icon: KIcons.placeholder,
    selectedIcon: KIcons.placeholder,
    label: (_) => id == 'settings' ? 'Settings' : 'Item $id',
    order: order,
    footer: footer,
    pushed: footer,
  );
  return [
    for (var i = 0; i < 12; i++) item('i$i', (i ~/ 4) * 100 + i),
    item('settings', 900, footer: true),
  ];
}

/// A sidebar on its own, in an app with the providers it reads replaced.
class SidebarRig {
  SidebarRig(this.container);

  final ProviderContainer container;
  final expanded = ValueNotifier<bool>(true);
  final selectedId = ValueNotifier<String?>('i0');
  final selected = <String>[];

  FakeSleepTimer get timer =>
      container.read(sleepTimerProvider.notifier) as FakeSleepTimer;
}

/// Pumps the desktop or the mobile sidebar in a window of [width] x [height].
Future<SidebarRig> pumpSidebar(
  WidgetTester tester, {
  bool mobile = false,
  bool expanded = true,
  double width = 400,
  double height = 600,
  double textScale = 1,
  Locale locale = const Locale('vi'),
  bool hasTrack = true,
  Override? hasTrackOverride,
  SleepTimerState? timer,
  QueueEndShort? queue,
  FakeViewPadding padding = FakeViewPadding.zero,
  bool reduceMotion = false,
  List<Override> overrides = const [],
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height);
  tester.view.padding = padding;
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      FakeAccessibilityFeatures(disableAnimations: reduceMotion);
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
  });
  final container = ProviderContainer(
    overrides: [
      settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
      hasTrackOverride ?? hasCurrentTrackProvider.overrideWithValue(hasTrack),
      sleepTimerProvider.overrideWith(FakeSleepTimer.new),
      queueEndShortProvider.overrideWithValue(queue),
      ...sleepEstimates(),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  final rig = SidebarRig(container)..expanded.value = expanded;
  if (timer != null) rig.timer.set(timer);
  final items = sidebarTestItems();
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildKanaruTheme(brightness: Brightness.light),
        locale: locale,
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, app) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: app!,
        ),
        home: Material(
          child: ListenableBuilder(
            listenable: Listenable.merge([rig.expanded, rig.selectedId]),
            builder: (context, _) => Row(
              children: [
                if (mobile)
                  MobileSidebar(
                    items: items,
                    selectedId: rig.selectedId.value,
                    onSelect: (i) => rig.selected.add(i.id),
                  )
                else
                  DesktopSidebar(
                    items: items,
                    selectedId: rig.selectedId.value,
                    expanded: rig.expanded.value,
                    onSelect: (i) => rig.selected.add(i.id),
                  ),
                const Expanded(child: SizedBox()),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return rig;
}

/// The sidebar's rows (nav rows, theme row, sleep row), top to bottom.
Finder get navRows => find.byType(KNavRow);

/// The row whose label is [label].
Finder navRowLabelled(String label) => find.byWidgetPredicate(
  (w) => w is KNavRow && w.label == label,
  description: 'KNavRow "$label"',
);

/// Scroll offset of the sidebar's list.
double scrollOffset(WidgetTester tester) => tester
    .state<ScrollableState>(find.byType(Scrollable).first)
    .position
    .pixels;
