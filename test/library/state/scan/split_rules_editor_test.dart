import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/scan/read_rules.dart';
import 'package:kanaru/src/library/state/scan/read_rules_settings.dart';
import 'package:kanaru/src/library/state/scan/split_rules_editor.dart';
import 'package:kanaru/src/library/state/scan_providers.dart';
import 'package:kanaru/src/platform/state/settings_providers.dart';

import '../../../support/fake_scan_commands.dart';
import '../../../support/memory_settings_store.dart';

void main() {
  test('apply updates patched lists and rescans once; undo restores', () async {
    final store = MemorySettingsStore();
    final scanner = FakeScanCommands();
    final container = ProviderContainer(
      overrides: [
        settingsStoreProvider.overrideWithValue(store),
        libraryScanCommandsProvider.overrideWithValue(scanner),
      ],
    );
    addTearDown(container.dispose);

    final editor = container.read(splitRulesEditorProvider);
    await editor.apply(
      const SplitRulesPatch(
        artistSeparators: [';'],
        artistKeepWhole: ['AC/DC', 'Earth, Wind & Fire'],
      ),
    );
    expect(container.read(artistSeparatorsProvider), [';']);
    expect(container.read(artistKeepWholeProvider), [
      'AC/DC',
      'Earth, Wind & Fire',
    ]);
    // Untouched lists remain default.
    expect(container.read(genreSeparatorsProvider), defaultGenreSeparators);
    expect(scanner.rescans, 1);

    final undone = await editor.undo();
    expect(undone, isTrue);
    expect(container.read(artistSeparatorsProvider), defaultArtistSeparators);
    expect(container.read(artistKeepWholeProvider), defaultArtistKeepWhole);
    expect(scanner.rescans, 2);
    expect(await editor.undo(), isFalse);
  });

  test('deferred rescan: apply(rescan: false) + undo(rescan: false) scans 0 '
      'times', () async {
    final store = MemorySettingsStore();
    final scanner = FakeScanCommands();
    final container = ProviderContainer(
      overrides: [
        settingsStoreProvider.overrideWithValue(store),
        libraryScanCommandsProvider.overrideWithValue(scanner),
      ],
    );
    addTearDown(container.dispose);

    final editor = container.read(splitRulesEditorProvider);
    await editor.apply(
      const SplitRulesPatch(artistSeparators: [], artistKeepWhole: []),
      rescan: false,
    );
    expect(container.read(artistSeparatorsProvider), isEmpty);
    expect(scanner.rescans, 0);

    await editor.undo(rescan: false);
    expect(container.read(artistSeparatorsProvider), defaultArtistSeparators);
    expect(scanner.rescans, 0);
  });
}
