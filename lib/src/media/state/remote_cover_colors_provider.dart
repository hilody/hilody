import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../domain/cover_colors.dart';
import '../domain/remote_cover_colors.dart';
import '../domain/remote_covers.dart';
import 'remote_covers_provider.dart';

final _log = Logger('remote_cover_colors');

/// Error objects already logged. The provider body reruns on every watch
/// change, so each error is logged once by identity, not once per rebuild.
final _logged = Expando<bool>('remoteCoverColorsLogged');

void _logOnce(String step, Object error) {
  // An Expando rejects strings, numbers, booleans and records as keys: those
  // errors (rare) are logged every time instead of deduplicated.
  final keyable =
      error is! String && error is! num && error is! bool && error is! Record;
  if (keyable) {
    if (_logged[error] ?? false) return;
    _logged[error] = true;
  }
  _log.warning('Cover colours skipped, $step failed: ${error.runtimeType}');
}

/// Where the colours of a cached plugin cover come from. Today's default
/// gives none; the app overrides it with the online module's implementation.
/// App-lifetime: read, never watched.
final remoteCoverColorsSourceProvider = Provider<RemoteCoverColors>(
  (ref) => const NoRemoteCoverColors(),
);

/// Colours of one remote cover from the colour source; autoDispose, no retry.
final remoteCoverColorsEnsureProvider = FutureProvider.autoDispose
    .family<CoverColors?, RemoteCoverFiles>(
      (ref, files) => ref.read(remoteCoverColorsSourceProvider).colorsOf(files),
      retry: (_, _) => null,
    );

/// Colours of the cover of a plugin item: loading while the cover or its
/// colours are not known yet, data(null) when it has none (no cover, a miss,
/// gray), data(colours) otherwise. Same key as [remoteCoverProvider], so a
/// widget showing that cover and this share one load.
final remoteCoverColorsProvider = Provider.autoDispose
    .family<AsyncValue<CoverColors?>, RemoteCoverRequest>((ref, request) {
      final cover = ref.watch(remoteCoverProvider(request));
      if (!cover.hasValue) {
        if (!cover.hasError) return const AsyncLoading();
        _logOnce('cover load', cover.error!);
        return const AsyncData(null);
      }
      // A retry reload keeps the previous answer: none stays none until found.
      final files = cover.value;
      if (files is! RemoteCoverFiles || files.coverKey == null) {
        return const AsyncData(null);
      }
      final colors = ref.watch(remoteCoverColorsEnsureProvider(files));
      if (!colors.hasValue) {
        if (!colors.hasError) return const AsyncLoading();
        _logOnce('colour lookup', colors.error!);
        return const AsyncData(null);
      }
      return AsyncData(colors.value);
    });
