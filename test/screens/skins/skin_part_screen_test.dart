import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style_choice.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/playback/state/seek_skin_random_provider.dart';
import 'package:hilody/src/plugins/domain/skins/skin_manifest_parser.dart';
import 'package:hilody/src/plugins/domain/skins/skin_store_models.dart';
import 'package:hilody/src/plugins/state/skins/skin_views_provider.dart';
import 'package:hilody/src/screens/skins/parts/lyrics_part_screen.dart';
import 'package:hilody/src/screens/skins/parts/seekbar_part_screen.dart';
import 'package:hilody/src/screens/skins/parts/skin_part_screen.dart';

import '../../support/memory_settings_store.dart';

const _id = 'skin-00000000000000000000000000000001';
const _other = 'skin-00000000000000000000000000000002';

InstalledSkinView _view(String kind) {
  final scene = kind == 'scene'
      ? ',"scene":{"rest":"assets/a.png","played":"assets/b.png",'
            '"tileHeight":360}'
      : kind == 'code'
      ? ',"reveal":"type"'
      : '';
  final wire = kind == 'scene' || kind == 'code' ? 'list' : kind;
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
    manifest: parseSkinManifest(
      '{"schema":1,"id":"x","version":1,"name":"X","license":"CC0",'
      '"lyrics":{"kind":"$wire"$scene}}',
    ).fold((m) => m.manifest, (e) => throw StateError('$e')),
  );
}

ProviderContainer _container([String kind = 'chat']) {
  final c = ProviderContainer(
    overrides: [
      settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
      installedSkinsProvider.overrideWithValue(AsyncData([_view(kind)])),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

final _l10n = AppLocalizationsEn();
final _lyrics = skinPartScreen('lyrics');

Future<void> _choose(ProviderContainer c, LyricsStyleChoice choice) =>
    c.read(lyricsStyleChoiceProvider.notifier).set(choice);

void main() {
  test('a set of which only one part was taken names that part', () {
    final l10n = AppLocalizationsEn();
    final taken = SkinUsed(message: (_, _) => '', undo: () {});
    final used = useSkinParts(
      {
        const LyricsPartScreen(): () => null,
        const SeekbarPartScreen(): () => taken,
      },
      set: true,
      had: const {},
    )!;
    expect(used.message(l10n, 'Hill'), l10n.skinsUsingSeekbarOfSet('Hill'));
  });

  test('installing a lyrics skin chooses it and leaves the seek bar and '
      'random alone', () async {
    final c = _container();
    final seek = c.read(seekStyleChoiceProvider);
    final version = c.read(seekRandomStateProvider.notifier).changeVersion;

    final used = _lyrics.beforeInstall(c)(_id);

    expect(c.read(lyricsStyleChoiceProvider), const SkinLyricsStyle(_id));
    expect(c.read(seekStyleChoiceProvider), seek);
    expect(c.read(seekRandomStateProvider.notifier).changeVersion, version);
    used!.undo();
    expect(
      c.read(lyricsStyleChoiceProvider),
      const BuiltinLyricsStyle(LyricsStyle.list),
    );
  });

  test('a style chosen while installing is not overwritten', () async {
    final c = _container();
    final choose = _lyrics.beforeInstall(c);
    await _choose(c, const BuiltinLyricsStyle(LyricsStyle.route));

    expect(choose(_id), isNull);
    expect(
      c.read(lyricsStyleChoiceProvider),
      const BuiltinLyricsStyle(LyricsStyle.route),
    );
  });

  test('removing the chosen skin goes to the style it drew over', () async {
    for (final (kind, base, name) in [
      ('chat', LyricsStyle.chat, 'Two-sided chat'),
      ('route', LyricsStyle.route, 'Train line'),
      ('scene', LyricsStyle.list, 'List'),
      ('code', LyricsStyle.list, 'List'),
    ]) {
      final c = _container(kind);
      await _choose(c, const SkinLyricsStyle(_id));
      final plan = _lyrics.planRemoval(c, _id);
      expect(plan.note(_l10n), 'Lyrics go back to $name.', reason: kind);

      final done = await plan.apply();

      expect(done(_l10n), plan.note(_l10n));
      expect(c.read(lyricsStyleChoiceProvider), BuiltinLyricsStyle(base));
    }
  });

  test('a style chosen while the dialog is open stays', () async {
    final c = _container();
    await _choose(c, const SkinLyricsStyle(_id));
    final plan = _lyrics.planRemoval(c, _id);
    await _choose(c, const BuiltinLyricsStyle(LyricsStyle.route));

    expect((await plan.apply())(_l10n), isNull);
    expect(
      c.read(lyricsStyleChoiceProvider),
      const BuiltinLyricsStyle(LyricsStyle.route),
    );
  });

  test('a skin of two parts names only the parts in use', () async {
    for (final (lyrics, seek) in [
      (_id, _id),
      (_id, _other),
      (_other, _id),
      (_other, _other),
    ]) {
      final c = _container();
      await _choose(c, SkinLyricsStyle(lyrics));
      await c.read(seekStyleChoiceProvider.notifier).set(SkinSeekStyle(seek));

      final notes = [
        for (final part in skinPartScreens)
          ?part.planRemoval(c, _id).note(_l10n),
      ];

      expect(notes, [
        if (lyrics == _id) 'Lyrics go back to Two-sided chat.',
        if (seek == _id) _l10n.pluginsRemoveSeekBars,
      ], reason: '$lyrics $seek');
    }
  });
}
