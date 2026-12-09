import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/library/state/favorites_providers.dart';
import 'package:kanaru/src/library/state/home/home_store_provider.dart';
import 'package:kanaru/src/library/ui/songs/song_tile.dart';
import 'package:kanaru/src/platform/state/settings_providers.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/screens/home/ui/see_all/home_added_page.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/home/state/fake_home_store.dart';
import '../../../support/blocked_source_support.dart';
import '../../../support/fake_playback_commands.dart';
import '../../../support/memory_settings_store.dart';

/// What holds the focus: the chip, the play / shuffle button or a song row.
String? _holder() {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return null;
  bool inside<W extends Widget>(bool Function(W w) test) {
    var found = false;
    context.visitAncestorElements((e) {
      final w = e.widget;
      if (w is W && test(w)) {
        found = true;
        return false;
      }
      return true;
    });
    return found;
  }

  if (inside<KChip>((_) => true)) return 'chip';
  if (inside<KIconButton>((w) => w.tooltip == 'Play')) return 'play';
  if (inside<KIconButton>((w) => w.tooltip == 'Shuffle')) return 'shuffle';
  if (inside<SongTile>((_) => true)) return 'row';
  return 'other';
}

void main() {
  testWidgets('Tab goes through the chips, the bar, then the rows', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1400, 900);
    addTearDown(tester.view.reset);
    final store = FakeHomeStore()
      ..added = FakeHomeStore.ids(1, 3)
      ..newest = DateTime(2026, 12, 9, 11).millisecondsSinceEpoch
      ..bounds = (
        first: DateTime(2026, 12, 1).millisecondsSinceEpoch,
        last: DateTime(2026, 12, 9).millisecondsSinceEpoch,
      );
    addTearDown(store.close);
    late ProviderContainer container;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          homeStoreProvider.overrideWithValue(store),
          homeClockProvider.overrideWithValue(() => DateTime(2026, 12, 9, 12)),
          playbackCommandsProvider.overrideWithValue(FakePlaybackCommands()),
          favoriteTrackIdsProvider.overrideWith(
            (ref) => Stream.value(const {}),
          ),
          isCurrentTrackProvider.overrideWith((ref, id) => false),
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          ...blockedSourceOverrides(),
        ],
        child: Builder(
          builder: (context) {
            container = ProviderScope.containerOf(context);
            return MaterialApp(
              theme: buildKanaruTheme(brightness: Brightness.light),
              locale: const Locale('en'),
              localizationsDelegates: [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: const HomeAddedPage(),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    final order = <String>[];
    for (var i = 0; i < 30; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final holder = _holder();
      if (holder != null && (order.isEmpty || order.last != holder)) {
        order.add(holder);
      }
    }
    final first = {
      for (final k in ['chip', 'play', 'shuffle', 'row']) k: order.indexOf(k),
    };
    expect(first.values, everyElement(isNonNegative), reason: '$order');
    expect(first['chip']! < first['play']!, isTrue, reason: '$order');
    expect(first['play']! < first['shuffle']!, isTrue, reason: '$order');
    expect(first['shuffle']! < first['row']!, isTrue, reason: '$order');

    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(seconds: 1));
  });
}
