import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations_vi.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/translation/translation_services_provider.dart';
import 'package:hilody/src/lyrics/state/translation/translation_settings.dart';
import 'package:hilody/src/lyrics/state/translation/translation_target_provider.dart';
import 'package:hilody/src/lyrics/ui/translation/translate_entry_state.dart';
import 'package:hilody/src/lyrics/ui/translation/translate_labels.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';

import '../../../support/memory_settings_store.dart';

void main() {
  const service = TranslateService(installId: 'a', name: 'A', ai: false);
  for (final (name, services, text) in [
    (
      'no translate plugin',
      const TranslateServices(all: []),
      'Chưa có plugin dịch',
    ),
    (
      'none chosen',
      const TranslateServices(all: [service]),
      'Chưa chọn dịch vụ dịch',
    ),
    (
      'one chosen',
      const TranslateServices(all: [service], current: service),
      'Đang dịch sang Tiếng Việt',
    ),
  ]) {
    test('translation on with $name reads "$text"', () async {
      final c = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          playingLyricsProvider.overrideWithValue(
            const PlayingLyrics(trackId: TrackId(1), lyrics: LyricsNone()),
          ),
          effectiveTranslationTargetProvider.overrideWith((ref, id) => 'vi'),
          translateServicesProvider.overrideWithValue(AsyncData(services)),
        ],
      );
      addTearDown(c.dispose);
      await c.read(translationOnProvider.notifier).set(true);
      c.listen(translateEntryProvider, (_, _) {});

      expect(
        translateStateText(
          AppLocalizationsVi(),
          c.read(translateEntryProvider),
        ),
        text,
      );
    });
  }
}
