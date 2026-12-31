import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart' show Element, Navigator, Text;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/ui/track_cover.dart';
import 'package:hilody/src/plugins/domain/catalog/repo_url.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:hilody/src/plugins/domain/install/repo_results.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/plugin_services_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody_ui/hilody_ui.dart' show KCover;
import 'package:material_ui/material_ui.dart' show Tooltip;

import 'harness.dart';

const servedPluginsRepository = 'http://localhost:8765/plugins.json';

/// One `SELFCHECK:` line, the marker the driver greps for in the run log.
void selfcheck(String line) => debugPrint('SELFCHECK: $line');

/// Plugins the self-check can run on: slug -> display name. Only plugins
/// that search without user config and whose manifest `hosts` allow their
/// artwork hosts (`*.sndcdn.com`, `*.jamendo.com`, `i.ytimg.com`). Audius is
/// not listed: its artwork lives on content nodes its manifest does not allow.
/// YouTube is the option whose cards may lack a duration (the engine's
/// duration fallback then has to fill the row).
const coversPlugins = {
  'soundcloud': 'SoundCloud',
  'jamendo': 'Jamendo',
  'youtube': 'YouTube',
};

/// The plugin slug of this run: `--dart-define=COVERS_PLUGIN=<slug>`.
const coversPluginSlug = String.fromEnvironment(
  'COVERS_PLUGIN',
  defaultValue: 'soundcloud',
);

/// Display name of [coversPluginSlug].
String get coversPluginName {
  final name = coversPlugins[coversPluginSlug];
  if (name == null) {
    throw ArgumentError(
      'COVERS_PLUGIN=$coversPluginSlug unknown; use ${coversPlugins.keys}',
    );
  }
  return name;
}

/// Adds the served plugins repository (once) and installs the plugin
/// [coversPluginSlug] from it. Returns the install id and the repository id the caller removes again
/// when [addedRepo] is true.
Future<({String installId, int repoId, bool addedRepo})> installCoversPlugin(
  ProviderContainer c,
) async {
  final services = c.read(pluginServicesProvider);
  final added = await services.repos.add(servedPluginsRepository);
  final int repoId;
  var addedRepo = false;
  switch (added) {
    case RepoAdded(repoId: final id):
      repoId = id;
      addedRepo = true;
    case RepoAddFailed(error: RepoError.duplicate):
      repoId =
          (await c
                  .read(pluginRepoRowsProvider)
                  .byUrl(canonicalRepoUrl(servedPluginsRepository)!))!
              .id;
    case RepoAddFailed(:final error):
      throw TestFailure(
        'repository $servedPluginsRepository refused ($error); is '
        '`python3 -m http.server 8765` running in the plugins clone '
        '(and `adb reverse tcp:8765 tcp:8765` on the phone)?',
      );
  }
  final prepared = await services.held
      .prepareFromRepo(repoId, coversPluginSlug)
      .result;
  final held = switch (prepared) {
    Ok(:final value) => value,
    Err(:final error) => throw TestFailure(
      '$coversPluginName package not ready: $error',
    ),
  };
  final installed = await c
      .read(pluginActionsProvider)
      .installer
      .install(held.token);
  if (installed is! Installed) {
    throw TestFailure(
      '$coversPluginName install ended as ${installed.runtimeType}',
    );
  }
  return (installId: held.installId, repoId: repoId, addedRepo: addedRepo);
}

/// The thumb and full JPEG of the item [itemKey] inside [group], or null
/// until both exist. Files are `<itemKey>.<coverKey>.{thumb,full}.jpg`.
({File thumb, File full})? coverPair(Directory group, String itemKey) {
  if (!group.existsSync()) return null;
  for (final e in group.listSync().whereType<File>()) {
    final name = e.uri.pathSegments.last;
    if (!name.startsWith('$itemKey.') || !name.endsWith('.thumb.jpg')) {
      continue;
    }
    final full = File(
      '${e.path.substring(0, e.path.length - '.thumb.jpg'.length)}.full.jpg',
    );
    if (full.existsSync()) return (thumb: e, full: full);
  }
  return null;
}

/// True when [file] starts with the JPEG marker FF D8.
bool hasJpegMagic(File file) {
  final raf = file.openSync();
  try {
    final head = raf.readSync(2);
    return head.length == 2 && head[0] == 0xFF && head[1] == 0xD8;
  } finally {
    raf.closeSync();
  }
}

/// Decoded width and height of [file] (real async work: runs outside the
/// test's fake zone).
Future<({int width, int height})> imageSize(
  WidgetTester tester,
  File file,
) async {
  final size = await tester.runAsync(() async {
    final codec = await ui.instantiateImageCodec(await file.readAsBytes());
    try {
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final out = (width: image.width, height: image.height);
      image.dispose();
      return out;
    } finally {
      codec.dispose();
    }
  });
  return size!;
}

/// How many plugin-song covers under [scope] (the whole tree when null)
/// draw an image rather than the placeholder: a [TrackCover] with `remote`
/// set whose [KCover] has a non-null image. State, not pixels.
int remoteCoversShown({Finder? scope}) {
  var shown = 0;
  for (final element in _remoteCovers(scope)) {
    final cover = find.descendant(
      of: find.byElementPredicate((e) => e == element),
      matching: find.byType(KCover),
    );
    final hasImage = cover.evaluate().any(
      (e) => (e.widget as KCover).image != null,
    );
    if (hasImage) shown++;
  }
  return shown;
}

/// How many plugin-song covers exist under [scope] (placeholders included).
int remoteCoversTotal({Finder? scope}) => _remoteCovers(scope).length;

Iterable<Element> _remoteCovers(Finder? scope) {
  final covers = scope == null
      ? find.byType(TrackCover)
      : find.descendant(of: scope, matching: find.byType(TrackCover));
  return covers.evaluate().where(
    (e) => (e.widget as TrackCover).art.remote != null,
  );
}

/// The `mpris:artUrl` of Hilody's MPRIS player, or null when this is not
/// Linux or no Hilody player is readable (the caller then logs it for the
/// driver to check by hand). Tries `playerctl` first, then `busctl --user`.
Future<String?> mprisArtUrl(WidgetTester tester) async {
  if (!Platform.isLinux) return null;
  return tester.runAsync<String?>(() async {
    return await _artViaPlayerctl() ?? await _artViaBusctl();
  });
}

Future<String?> _artViaPlayerctl() async {
  try {
    final list = await Process.run('playerctl', ['-l']);
    if (list.exitCode != 0) return null;
    final names = (list.stdout as String)
        .split('\n')
        .map((s) => s.trim())
        .where((s) => s.toLowerCase().contains('hilody'));
    for (final name in names) {
      final art = await Process.run('playerctl', [
        '-p',
        name,
        'metadata',
        'mpris:artUrl',
      ]);
      final url = (art.stdout as String).trim();
      if (art.exitCode == 0 && url.isNotEmpty) return url;
    }
  } on ProcessException {
    // playerctl not installed: the caller falls back to busctl.
  }
  return null;
}

/// Reads the art over D-Bus: lists `org.mpris.MediaPlayer2.*` names on the
/// session bus, then `busctl --user get-property ... Metadata` (output like
/// `a{sv} 3 "mpris:artUrl" s "file:///..." ...`).
Future<String?> _artViaBusctl() async {
  try {
    final list = await Process.run('busctl', ['--user', '--no-pager', 'list']);
    if (list.exitCode != 0) return null;
    final names = <String>{
      for (final m in RegExp(
        r'org\.mpris\.MediaPlayer2\.\S+',
      ).allMatches(list.stdout as String))
        m.group(0)!,
    }.where((n) => n.toLowerCase().contains('hilody'));
    for (final name in names) {
      final res = await Process.run('busctl', [
        '--user',
        'get-property',
        name,
        '/org/mpris/MediaPlayer2',
        'org.mpris.MediaPlayer2.Player',
        'Metadata',
      ]);
      if (res.exitCode != 0) continue;
      final m = RegExp(r'"mpris:artUrl"\s+s\s+"([^"]*)"')
          .firstMatch(res.stdout as String);
      final url = m?.group(1) ?? '';
      if (url.isNotEmpty) return url;
    }
  } on ProcessException {
    // busctl missing: no reader available.
  }
  return null;
}

/// Localizations of the running app (the app's own locale, not a fixed one).
AppLocalizations appL10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(Navigator).first));

/// Taps [button], waits for the menu (a [KMenuRowTile] list) or the "no longer
/// in your library" notice, whichever comes first, and fails on the notice.
/// Returns the menu row texts it found for the log. Closes the menu again.
Future<List<String>> openMenuExpectNoGoneNotice(
  RunningApp app,
  WidgetTester tester,
  Finder button, {
  required String what,
}) async {
  final l10n = appL10n(tester);
  final gone = find.text(l10n.libraryNotFoundMessage);
  // KLayeredMenu is private to hilody_ui: a menu is "open" when one of the
  // song menu's queue / playlist rows is on screen.
  // They are footer tiles: the full name is the tile's tooltip.
  final actions = [l10n.libraryMenuPlayNext, l10n.libraryMenuAddToPlaylist];
  List<String> seen() => [
    for (final a in actions)
      if (find
          .byWidgetPredicate((w) => w is Tooltip && w.message == a)
          .evaluate()
          .isNotEmpty)
        a,
  ];
  expect(button, findsWidgets, reason: 'no ⋮ button for $what');
  await tester.tap(button.first);
  await app.pumpUntil(
    () => seen().isNotEmpty || gone.evaluate().isNotEmpty,
    what: 'the $what menu (or the gone notice)',
    timeout: const Duration(seconds: 15),
  );
  // The notice can land a frame after the sheet starts to open.
  await tester.pump(const Duration(milliseconds: 600));
  expect(
    gone,
    findsNothing,
    reason: '$what ⋮ raised "${l10n.libraryNotFoundMessage}"',
  );
  final rows = seen();
  expect(rows, isNotEmpty, reason: '$what menu has no queue / playlist row');
  // Close: Escape (desktop); a pop route (phone sheet) when still open.
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await pumpFor(tester);
  if (seen().isNotEmpty) {
    await tester.binding.handlePopRoute();
    await pumpFor(tester);
  }
  expect(seen(), isEmpty, reason: '$what menu did not close');
  return rows;
}

/// The part after the last " · " of the first Text under [hero] that has
/// one: the playlist hero's total duration ("12 songs · 3 min"), or null.
String? heroTotalText(Finder hero) {
  for (final e
      in find.descendant(of: hero, matching: find.byType(Text)).evaluate()) {
    final data = (e.widget as Text).data;
    if (data != null && data.contains(' · ')) {
      return data.split(' · ').last;
    }
  }
  return null;
}

/// Bounded replacement for `pumpAndSettle`: audio keeps the seek bar,
/// equalizer and marquee animating, so the tree never settles. Pumps [total]
/// in 50 ms frames.
Future<void> pumpFor(
  WidgetTester tester, [
  Duration total = const Duration(milliseconds: 500),
]) async {
  const step = Duration(milliseconds: 50);
  for (var t = Duration.zero; t < total; t += step) {
    await tester.pump(step);
  }
}

/// Pauses playback and waits until the engine reports it.
Future<void> pausePlayback(RunningApp app) async {
  final c = app.container;
  await c.read(playerControllerProvider).pause();
  await app.pumpUntil(
    () => !c.read(isPlayingProvider),
    what: 'the player to pause',
    timeout: const Duration(seconds: 10),
  );
}
