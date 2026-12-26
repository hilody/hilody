import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style_choice.dart';
import 'package:hilody/src/lyrics/state/lyrics_scene_provider.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/state/lyrics_style_follows_skins_provider.dart';
import 'package:hilody/src/lyrics/state/resolved_lyrics_style_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/data/skins/skin_files.dart';
import 'package:hilody/src/plugins/domain/skins/skin_manifest.dart';
import 'package:hilody/src/plugins/domain/skins/skin_manifest_parser.dart';
import 'package:hilody/src/plugins/domain/skins/skin_store_models.dart';
import 'package:hilody/src/plugins/state/skins/installed_skin_lyrics_source.dart';
import 'package:hilody/src/plugins/state/skins/skin_store_providers.dart';
import 'package:hilody/src/plugins/state/skins/skin_views_provider.dart';

import '../../screens/skins/support/skin_store_fixtures.dart';
import '../../support/memory_settings_store.dart';

const _id = 'skin-00000000000000000000000000000001';

InstalledSkinView _view({
  String kind = 'route',
  SkinUnreadableReason? unreadable,
  SkinManifest? without,
}) {
  final manifest = parseSkinManifest(
    '{"schema":1,"id":"x","version":1,"name":"X","license":"CC0",'
    '"lyrics":{"kind":"$kind"}}',
  ).fold((m) => m.manifest, (e) => throw StateError('$e'));
  return InstalledSkinView(
    installId: _id,
    id: 'x',
    version: 1,
    parts: const ['lyrics'],
    name: 'X',
    author: '',
    description: '',
    license: 'CC0',
    size: 1,
    origin: null,
    repoUrl: null,
    packageDir: 'v1-1',
    installedAt: 1,
    updatedAt: 1,
    manifest: without ?? manifest,
    unreadableReason: unreadable,
  );
}

class _List extends Notifier<AsyncValue<List<InstalledSkinView>>> {
  @override
  AsyncValue<List<InstalledSkinView>> build() => const AsyncLoading();

  void set(AsyncValue<List<InstalledSkinView>> value) => state = value;
}

final _list = NotifierProvider<_List, AsyncValue<List<InstalledSkinView>>>(
  _List.new,
);

void main() {
  late MemorySettingsStore store;

  Future<ProviderContainer> container(Object? stored) async {
    store = MemorySettingsStore();
    if (stored != null) await store.write('lyrics.style', stored);
    final c = ProviderContainer(
      overrides: [
        settingsStoreProvider.overrideWithValue(store),
        installedSkinsProvider.overrideWith((ref) => ref.watch(_list)),
        skinUpdatesProvider.overrideWithValue(const AsyncData([])),
        skinFilesProvider.overrideWithValue(SkinFiles(Directory.systemTemp)),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('the style key reads a built-in or a skin, else the list', () async {
    for (final (stored, read) in [
      ('chat', const BuiltinLyricsStyle(LyricsStyle.chat)),
      ('skin:$_id', const SkinLyricsStyle(_id)),
      ('skin:../x', const BuiltinLyricsStyle(LyricsStyle.list)),
      (null, const BuiltinLyricsStyle(LyricsStyle.list)),
    ]) {
      final c = await container(stored);
      expect(c.read(lyricsStyleChoiceProvider), read, reason: '$stored');
    }
  });

  test('a skin draws over its kind; one that cannot be read shows the list '
      'and stays chosen', () async {
    final c = await container('skin:$_id');
    final sub = c.listen(resolvedLyricsStyleProvider, (_, _) {});
    ResolvedLyricsStyle now() => sub.read();
    final list = c.read(_list.notifier);

    expect(now().pending, isTrue);

    list.set(AsyncData([_view()]));
    await c.pump();
    expect((now().style, now().skin != null), (LyricsStyle.route, true));

    // Broken pictures leave the built-in style of the same kind.
    final record = c.read(installedLyricsSkinsSourceProvider).value!.single;
    c.read(lyricsSceneFailuresProvider.notifier).add(record.scene!.id);
    expect((now().style, now().skin), (LyricsStyle.route, null));
    c.invalidate(lyricsSceneFailuresProvider);

    // A failed refresh keeps the last good list.
    list.set(AsyncError(StateError('db'), StackTrace.current));
    await c.pump();
    expect(now().style, LyricsStyle.route);

    for (final gone in [
      [_view(unreadable: SkinUnreadableReason.packageMissing)],
      <InstalledSkinView>[],
    ]) {
      list.set(AsyncData(gone));
      await c.pump();
      expect((now().style, now().pending), (LyricsStyle.list, false));
      expect(store.read('lyrics.style'), 'skin:$_id');
    }
  });

  test('a new version without lyrics leaves the style the old one stood on; '
      'a removed skin leaves the choice', () async {
    for (final (next, stored) in [
      (
        [_view(without: sampleSkinManifest(id: 'x'))],
        const BuiltinLyricsStyle(LyricsStyle.chat),
      ),
      (const <InstalledSkinView>[], const SkinLyricsStyle(_id)),
    ]) {
      final c = await container('skin:$_id');
      c.read(_list.notifier).set(AsyncData([_view(kind: 'chat')]));
      followLyricsStyle(c);
      c.read(_list.notifier).set(AsyncData(next));
      await Future<void>.delayed(Duration.zero);
      expect(c.read(lyricsStyleChoiceProvider), stored);
    }
  });
}
