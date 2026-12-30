import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/database/tables.dart' show PluginRow;
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/source_scripts.dart';
import 'package:hilody/src/online/state/online_browse_providers.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/ui/online_root/online_source_root.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../state/browse/browse_test_support.dart';
import 'online_ui_support.dart';
import 'source/source_page_support.dart' show BrowsePlay;

/// The row of the install the page was keyed by; a test swaps it to show a
/// new install generation.
final rootScriptsProvider = NotifierProvider<_Scripts, SourceScripts>(
  _Scripts.new,
);

/// What the scripts provider answers; [initial] is read once at build.
SourceScripts _initialScripts = SourceReady(browseScripts);

class _Scripts extends Notifier<SourceScripts> {
  @override
  SourceScripts build() => _initialScripts;

  void set(SourceScripts v) => state = v;
}

final rootRowProvider = NotifierProvider<_Row, AsyncValue<PluginRow?>>(
  _Row.new,
);

class _Row extends Notifier<AsyncValue<PluginRow?>> {
  @override
  AsyncValue<PluginRow?> build() => _initialRow ?? AsyncData(audius());

  void set(PluginRow row) => state = AsyncData(row);
}

/// What the row provider answers first; null is the installed Audius row.
AsyncValue<PluginRow?>? _initialRow;

/// The shell's header Search button is among the scope's root actions, as on
/// the phone: the root page shows its own header and must not show it.
Widget rootBody(BuildContext _) => PageHeaderScope(
  trailing: const [],
  rootTrailing: [
    KIconButton(icon: KIcons.search, tooltip: 'Search', onPressed: () {}),
  ],
  child: const OnlineSourceRoot(),
);

/// The shell's stand-in button of [rootBody].
Finder get shellSearchButton => find.byWidgetPredicate(
  (w) => w is KIconButton && w.tooltip == 'Search',
  description: 'the shell Search button',
);

Finder get searchButton => iconButton(KIcons.search);

class RootEnv {
  RootEnv(this.client, this.container);

  final FakeBrowse client;
  final ProviderContainer container;

  void scripts(SourceScripts v) =>
      container.read(rootScriptsProvider.notifier).set(v);
}

Future<RootEnv> pumpRoot(
  WidgetTester tester, {
  SourceScripts? scripts,
  AsyncValue<PluginRow?>? row,
  List<String> configMissing = const [],
  double width = 412,
  double textScale = 1,

  /// Width of a side panel (the AI chat) beside the page; the window keeps its
  /// width, so the page is laid out narrower on the desktop shell.
  double panel = 0,
  List<Override> extraOverrides = const [],
  List<RouteBase> extraRoutes = const [],
}) async {
  final client = FakeBrowse();
  _initialScripts = scripts ?? SourceReady(browseScripts);
  _initialRow = row;
  final h = await pumpOnline(
    tester,
    location: '/online',
    width: width,
    textScale: textScale,
    extraRoutes: extraRoutes,
    rootBody: panel == 0
        ? rootBody
        : (c) => Row(
            children: [
              Expanded(child: rootBody(c)),
              SizedBox(width: panel),
            ],
          ),
    configMissing: configMissing,
    pluginOverride: installedPluginProvider(sourceId)
        .overrideWith((ref) => ref.watch(rootRowProvider)),
    store: {'plugins.streamingSlot': sourceId},
    history: ['Shape of You'],
    overrides: <Override>[
      onlineBrowseClientProvider.overrideWithValue(client),
      onlineSourceScriptsProvider(sourceId)
          .overrideWith((ref) => ref.watch(rootScriptsProvider)),
      nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
      onlinePlayActionProvider.overrideWithValue(BrowsePlay()),
      ...extraOverrides,
    ],
  );
  return RootEnv(client, h.container);
}

SourceScripts onlyScripts(Iterable<String> keys) =>
    SourceReady(DeclaredScripts(sourceId, {for (final k in keys) k: '$k.js'}));
