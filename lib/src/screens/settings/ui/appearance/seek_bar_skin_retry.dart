import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../playback/domain/skin_seek_style.dart';
import '../../../../playback/state/installed_skin_seek_styles_provider.dart';
import '../../../../playback/state/seek_skin_providers.dart';

final _log = Logger('seek_bar_skin_retry');

/// Monotonic retry counter per container + installId so a superseded retry
/// never records a stale failure after a newer attempt starts.
final _retrySeq = Expando<Map<String, int>>('seekBarSkinRetrySeq');

/// A retry can help: the package is complete and only this session's decode
/// of it failed.
bool canRetrySkinDecode(
  InstalledSkinSeekStyle raw,
  SkinDecodeFailures failures,
) => raw.unreadable == null && raw.spec != null && failures.isFailed(raw);

/// Clears a session runtime decode failure for [raw] from
/// [skinDecodeFailuresProvider], invalidates cached decodes/previews, and
/// immediately re-reads its assets once.
///
/// If the decode future throws an unexpected error (and was not cancelled or
/// superseded by a newer retry / updated stamp), logs the error and records a
/// failure for the still-current stamp so the card does not look usable.
void retrySkinDecode(BuildContext context, InstalledSkinSeekStyle raw) {
  final container = ProviderScope.containerOf(context, listen: false);
  final dpr = MediaQuery.devicePixelRatioOf(context);
  final dark = Theme.of(context).brightness == Brightness.dark;
  final seqMap = _retrySeq[container] ??= <String, int>{};
  final seq = (seqMap[raw.installId] ?? 0) + 1;
  seqMap[raw.installId] = seq;

  container
      .read(skinDecodeFailuresProvider.notifier)
      .clearFailure(raw.installId);
  final key = seekSkinStyleKey(raw, dpr);
  container.invalidate(seekSkinStyleProvider(key));
  container.invalidate(skinPreviewImageProvider((style: raw, dark: dark)));
  unawaited(() async {
    final sub = container.listen(seekSkinStyleProvider(key), (_, _) {});
    try {
      await container.read(seekSkinStyleProvider(key).future);
    } on Object catch (error, stackTrace) {
      if (seqMap[raw.installId] != seq) return;
      try {
        final latest = sub.read();
        if (!latest.hasError || latest.isLoading) return;
        if (container.read(skinDecodeFailuresProvider).isFailed(raw)) return;
        final current = container
            .read(installedSkinSeekStylesProvider)
            .value
            ?.byId[raw.installId];
        if (current == null || current.decodeStamp != raw.decodeStamp) return;
        _log.warning(
          'Retrying skin decode failed: ${error.runtimeType}',
          error,
          stackTrace,
        );
        container.read(skinDecodeFailuresProvider.notifier).markFailed(raw);
      } on StateError {
        // Container disposed while retry was in flight (cancelled).
      }
    } finally {
      sub.close();
    }
  }());
}
