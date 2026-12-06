import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/cover_colors.dart';
import '../domain/remote_cover_colors.dart';
import '../domain/remote_covers.dart';
import 'remote_covers_provider.dart';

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
        return cover.hasError ? const AsyncData(null) : const AsyncLoading();
      }
      // A retry reload keeps the previous answer: none stays none until found.
      final files = cover.value;
      if (files is! RemoteCoverFiles || files.coverKey == null) {
        return const AsyncData(null);
      }
      final colors = ref.watch(remoteCoverColorsEnsureProvider(files));
      if (!colors.hasValue) {
        return colors.hasError ? const AsyncData(null) : const AsyncLoading();
      }
      return AsyncData(colors.value);
    });
