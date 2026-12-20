import 'dart:ui' show Size, Tristate;

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/plugins/state/remote_sources_provider.dart';
import 'package:hilody/src/screens/now_playing/ui/queue_host.dart';
import 'package:hilody/src/screens/now_playing/ui/queue_panel.dart';

import '../../playback/support/ui_host.dart';
import 'support/song_menu_pump.dart';

const _playThis = 'Play this track';
const _moveUpNext = 'Move up next';

/// The queue menu of the first row, an online song of install `inst-1`
/// ([sources] says whether its plugin is live), opened by a right click.
Future<void> _open(WidgetTester tester, RemoteSources sources) async {
  final h = await pumpWithPlayer(
    tester,
    const QueuePanel(host: QueueHost.panel),
    play: false,
    remoteTracks: 1,
    overrides: <Override>[
      extensionRegistryProvider.overrideWithValue(ExtensionRegistry()),
      remoteSourcesProvider.overrideWithValue(sources),
    ],
    size: const Size(900, 1800),
  );
  await h.run(tester, () async {
    await h.h.play();
    // Play a later track so the remote row at index 0 is neither current nor
    // already next, isolating source availability from position gating.
    await h.h.c.playEntry(h.h.c.queueState.items[2].entryId);
  });
  await tester.pump();
  await tester.tap(
    find.text('Shape of You').first,
    buttons: kSecondaryButton,
    kind: PointerDeviceKind.mouse,
  );
  await menuLoads(tester, until: find.text(_playThis));
}

bool _enabled(WidgetTester tester, String label) =>
    tester.getSemantics(find.text(label)).flagsCollection.isEnabled ==
    Tristate.isTrue;

RemoteSources _live({bool locked = false}) => RemoteSources({
  'inst-1': RemoteSourceEntry(
    name: 'Audius',
    live: true,
    account: null,
    locked: locked,
  ),
});

void main() {
  testWidgets('a playable online song can be played from its queue menu', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _open(tester, _live());
    expect(_enabled(tester, _playThis), isTrue);
    expect(_enabled(tester, _moveUpNext), isTrue);
    semantics.dispose();
  });

  for (final (name, sources) in [
    ('removed', RemoteSources({})),
    ('locked', _live(locked: true)),
  ]) {
    testWidgets('a $name source: Play this and Play next are off', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _open(tester, sources);
      expect(_enabled(tester, _playThis), isFalse);
      expect(_enabled(tester, _moveUpNext), isFalse);
      // The rest of the menu still works.
      expect(_enabled(tester, 'Remove from queue'), isTrue);
      semantics.dispose();
    });
  }
}
