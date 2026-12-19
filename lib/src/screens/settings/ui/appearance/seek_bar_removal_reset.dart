import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:logging/logging.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/plugin_style_origin.dart';
import '../../../../playback/domain/seek_bar_style.dart';
import '../../../../playback/domain/seek_style_choice.dart';
import '../../../../playback/state/seek_bar_style_provider.dart';

final _log = Logger('seek_removal_reset');

/// Which seek bar settings were actually reset after removing a skin or plugin.
typedef SeekRemovalReset = ({bool chosen, bool fallback});

/// Resets `playback.seek_bar_style` to Vạch and `playback.seek_bar_fallback` to
/// Thanh phẳng if they still name [installId], then drops its tuning entry.
///
/// Re-reads each setting right before writing so a change made while a
/// confirmation dialog or an earlier write was in flight is never clobbered.
/// Failed writes are logged and never block subsequent resets (the resolver
/// already falls back for a missing skin or plugin).
Future<SeekRemovalReset> resetSeekBarAfterRemoval(
  ProviderContainer container, {
  required String installId,
  required bool skin,
}) async {
  final kind = skin ? 'skin' : 'seek bar plugin';
  Future<bool> attempt(String what, Future<void> Function() write) async {
    try {
      await write();
      return true;
    } on Object catch (error) {
      _log.warning('Could not reset $what after $kind removal: $error');
      return false;
    }
  }

  final expectedChoice = skin
      ? SkinSeekStyle(installId)
      : PluginSeekStyle(installId);
  final expectedFallback = skin
      ? SkinFallback(installId)
      : PluginFallback(installId);
  final tuningId = PluginStyleOrigin.tuningId(installId, skin: skin);

  var chosen = false;
  var fallback = false;
  if (container.read(seekStyleChoiceProvider) == expectedChoice) {
    chosen = await attempt(
      'seek bar style',
      () => container
          .read(seekStyleChoiceProvider.notifier)
          .set(const BuiltinSeekStyle(SeekBarStyle.bars)),
    );
  }
  if (container.read(seekFallbackChoiceProvider) == expectedFallback) {
    fallback = await attempt(
      'seek bar fallback',
      () => container
          .read(seekFallbackChoiceProvider.notifier)
          .set(const BuiltinFallback(SeekBarFallback.flat)),
    );
  }
  await attempt(
    'seek bar tuning',
    () => container
        .read(seekStyleTuningProvider.notifier)
        .update((t) => t.withoutStyle(tuningId)),
  );
  return (chosen: chosen, fallback: fallback);
}

/// "Thanh tua về Vạch." / "★ về Thanh phẳng." / both on one line; null when
/// neither setting was affected.
String? seekRemovalNote(
  AppLocalizations l10n, {
  required bool chosen,
  required bool fallback,
}) {
  final parts = [
    if (chosen) l10n.pluginsRemoveSeekBars,
    if (fallback) l10n.pluginsRemoveSeekStar,
  ];
  return parts.isEmpty ? null : parts.join(' ');
}
