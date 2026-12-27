import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../database/support/test_db.dart';
import '../../library/browse/support/library_fixture.dart';
import '../../support/app_harness.dart';

/// Sets the window size and the system insets (the view's padding).
void setView(
  WidgetTester tester,
  Size size, {
  double left = 0,
  double top = 0,
  double right = 0,
  double bottom = 0,
}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  final pad = FakeViewPadding(
    left: left,
    top: top,
    right: right,
    bottom: bottom,
  );
  tester.view.padding = pad;
  tester.view.viewPadding = pad;
  addTearDown(tester.view.reset);
}

/// Whether a song is current: the test flips it to start and end playback.
class SongFlag extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool value) => state = value;
}

final songFlagProvider = NotifierProvider<SongFlag, bool>(SongFlag.new);

/// A page with state and a scroll position: a counter that survives only
/// while the page's State does, over a long list.
class StatefulPage extends StatefulWidget {
  const StatefulPage({super.key, required this.name});

  final String name;

  @override
  State<StatefulPage> createState() => StatefulPageState();
}

class StatefulPageState extends State<StatefulPage> {
  int count = 0;
  int builds = 0;
  final scroll = ScrollController();
  int rows = 60;

  void setRows(int value) => setState(() => rows = value);

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  /// The bottom inset this page sees (what the Scaffold's dock leaves).
  double get bottomInset => MediaQuery.paddingOf(context).bottom;

  @override
  Widget build(BuildContext context) {
    builds++;
    return _page(context);
  }

  Widget _page(BuildContext context) => Scaffold(
    body: Column(
      children: [
        PageHeader(title: widget.name),
        TextButton(
          onPressed: () => setState(() => count++),
          child: Text('${widget.name} count $count'),
        ),
        Expanded(
          child: ListView(
            controller: scroll,
            children: [
              for (var i = 0; i < rows; i++)
                SizedBox(height: 56, child: Text('${widget.name} row $i')),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Two tabs (Alpha at `/`, Beta at `/beta`) of [StatefulPage]s.
class StatefulNav implements HilodyExtension {
  const StatefulNav();

  @override
  String get id => 'stateful-nav';

  @override
  void register(ExtensionRegistry r) {
    NavItem item(String id, String path, int order) => NavItem(
      id: id,
      path: path,
      icon: KIcons.placeholder,
      selectedIcon: KIcons.placeholder,
      label: (_) => id[0].toUpperCase() + id.substring(1),
      order: order,
    );
    r
      ..addNavItem(item('alpha', '/', 10))
      ..addNavItem(item('beta', '/beta', 110))
      ..addRoute(
        GoRoute(
          path: '/',
          builder: (_, _) => const StatefulPage(name: 'A'),
          // A pushed page that keeps the dock.
          routes: [
            GoRoute(
              path: 'child',
              builder: (_, _) => const StatefulPage(name: 'C'),
            ),
          ],
        ),
      )
      ..addRoute(
        GoRoute(
          path: '/beta',
          builder: (_, _) => const StatefulPage(name: 'B'),
        ),
      );
  }
}

/// The app on [StatefulNav] with a song controlled by [songFlagProvider].
Future<ProviderContainer> pumpStatefulShell(
  WidgetTester tester, {
  double width = 393,
  double height = 852,
  bool song = true,
  List<HilodyExtension> extensions = const [StatefulNav()],
}) async {
  final c = await pumpHilodyApp(
    tester,
    extensions: extensions,
    width: width,
    height: height,
    overrides: [
      hasCurrentTrackProvider.overrideWith(
        (ref) => ref.watch(songFlagProvider),
      ),
    ],
  );
  if (song) {
    c.read(songFlagProvider.notifier).set(true);
    await tester.pumpAndSettle();
  }
  return c;
}

/// The state of the one [StatefulPage] on screen (page 'A' or 'B').
StatefulPageState pageState(WidgetTester tester) =>
    tester.state<StatefulPageState>(find.byType(StatefulPage));

/// Writes three songs and returns their ids.
Future<List<TrackId>> addThreeSongs(ProviderContainer c) async {
  final db = c.read(appDatabaseProvider);
  final source = await addSource(db);
  return [
    for (var i = 1; i <= 3; i++)
      TrackId(
        await addLibraryTrack(
          db,
          source: source,
          locator: 'a/$i.flac',
          title: 'Song $i',
          artists: ['Artist'],
        ),
      ),
  ];
}
