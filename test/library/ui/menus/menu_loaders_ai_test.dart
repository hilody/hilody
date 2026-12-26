import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/domain/ask_ai_target.dart';
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/state/track_search_provider.dart';
import 'package:hilody/src/library/ui/menus/ask_ai_entry.dart';
import 'package:hilody/src/library/ui/menus/menu_actions.dart';
import 'package:hilody/src/library/ui/menus/menu_items.dart';
import 'package:hilody/src/library/ui/menus/menu_loaders.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';

import '../../../database/support/test_db.dart';
import '../../../support/memory_settings_store.dart';
import '../../browse/support/library_fixture.dart';
import 'menu_fixtures.dart';

class _Ask implements AskAiEntry {
  AskAiTarget? target;

  @override
  Future<void> ask(BuildContext context, AskAiTarget target) async =>
      this.target = target;
}

class _Context extends Fake implements BuildContext {}

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late TrackId open;
  late TrackId blocked;

  setUp(() async {
    db = openTestDb();
    addTearDown(db.close);
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        favoriteTrackIdsProvider.overrideWith(
          (ref) => Stream.value(<TrackId>{}),
        ),
      ],
    );
    addTearDown(container.dispose);
    final local = await addSource(db, name: 'Music');
    final other = await addSource(db, name: 'Cloud', kind: 'webdav');
    open = TrackId(await addLibraryTrack(db, source: local, locator: 'a.flac'));
    blocked = TrackId(
      await addLibraryTrack(db, source: other, locator: 'b.flac'),
    );
  });

  final askEnv = MenuEnv(
    l10n: l10n,
    canReveal: false,
    pathOf: (_) => null,
    askAi: _Ask(),
  );

  MenuItemSpec row(MenuEnv env) =>
      askAiRow(env, 'Ask', const AskAiTarget.nowPlaying());

  test(
    '"Ask AI" is dimmed with its reason when every song is blocked',
    () async {
      final one = row(
        await menuEnvForAi(container, askEnv, [blocked], song: true),
      );
      expect(one.enabled, isFalse);
      expect(one.subtitle, l10n.libraryAiNotForSong);
      final many = row(
        await menuEnvForAi(container, askEnv, [blocked, blocked]),
      );
      expect(many.enabled, isFalse);
      expect(many.subtitle, l10n.libraryAiNotForSongs);
    },
  );

  test('"Ask AI" stays while one song may be sent', () async {
    for (final ids in [
      [blocked, open],
      <TrackId>[],
    ]) {
      final spec = row(await menuEnvForAi(container, askEnv, ids));
      expect(spec.enabled, isTrue, reason: '$ids');
      expect(spec.subtitle, isNull);
    }
  });

  test('the menu of the selection asks about the selected songs', () async {
    container.read(librarySelectionProvider.notifier).toggle(blocked);
    final spec = await selectionMenuSpec(container, askEnv);
    final ai = spec.groups
        .expand((group) => group)
        .singleWhere((item) => item.id == MenuItemId.ai);
    expect(ai.enabled, isFalse);
    expect(ai.subtitle, l10n.libraryAiNotForSongs);
  });

  test('blocked songs take no place in the cut of a selection', () async {
    final selection = container.read(librarySelectionProvider.notifier);
    final source = await addSource(db, name: 'Big', kind: 'webdav');
    for (var i = 0; i < askAiMaxSongs; i++) {
      selection.toggle(
        TrackId(await addLibraryTrack(db, source: source, locator: 'x$i.flac')),
      );
    }
    selection.toggle(open);
    final asked = _Ask();
    final spec = await selectionMenuSpec(
      container,
      MenuEnv(l10n: l10n, canReveal: false, pathOf: (_) => null, askAi: asked),
    );
    final ai = spec.groups
        .expand((group) => group)
        .singleWhere((item) => item.id == MenuItemId.ai);
    expect(ai.enabled, isTrue);
    await (ai.action! as RunAction).run(_Context());
    final target = asked.target! as AskAiSongs;
    expect([for (final t in target.tracks) t.id], [open.value]);
    expect(target.total, 1);
  });

  test('the menus of an album and an artist of blocked songs', () async {
    final other = await addSource(db, name: 'Other', kind: 'webdav');
    await addLibraryTrack(
      db,
      source: other,
      locator: 'c.flac',
      artists: ['Hidden'],
      album: 'Vault',
    );
    final key = AlbumKey('hidden', 'vault');
    for (final spec in [
      await albumMenuSpec(container, askEnv, key, const MenuOrigin.list()),
      await artistMenuSpec(
        container,
        askEnv,
        ArtistKey('hidden'),
        const MenuOrigin.list(),
      ),
    ]) {
      final ai = [
        ...spec.groups,
        ...spec.pages.values.expand((page) => page.groups),
      ].expand((group) => group).singleWhere((i) => i.id == MenuItemId.ai);
      expect(ai.enabled, isFalse);
      expect(ai.subtitle, l10n.libraryAiNotForSongs);
    }
  });

  test('the running app reads the same reason for one track', () async {
    Future<bool> of(TrackId id) async {
      final sub = container.listen(aiBlockedTrackProvider(id), (_, _) {});
      addTearDown(sub.close);
      return container.read(aiBlockedTrackProvider(id).future);
    }

    expect(await of(blocked), isTrue);
    expect(await of(open), isFalse);
  });
}
