import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/seek_bar_style.dart';
import '../domain/seek_style_resolver.dart';
import 'installed_skin_seek_styles_provider.dart';
import 'seek_bar_style_provider.dart';

/// The stored style and ★ resolved against the installed skins: the one source
/// for Now Playing, the seek bar page and the Giao diện label. Compared by
/// value, so it notifies only when something drawn or shown changes.
final resolvedSeekStyleProvider = Provider<ResolvedSeekStyles>((ref) {
  final installedSkins = ref.watch(installedSkinSeekStylesProvider);
  final skinFailures = ref.watch(skinDecodeFailuresProvider);
  return resolveSeekStyle(
    ref.watch(seekStyleChoiceProvider),
    ref.watch(seekFallbackChoiceProvider),
    // An error (the installed list cannot be read) counts as empty: a stored
    // skin is then drawn as Vạch; loading stays pending.
    installedSkins: installedSkins.hasError
        ? const {}
        : installedSkins.hasValue
        ? installedSkins.requireValue.byId
        : null,
    skinDecodeFailures: skinFailures,
  );
});

/// The fallback style that is shown (and marked ★) on the style page: what
/// the resolver draws as the ★, reduced to the built-in kind it is based on
/// (a skin ★ is flat, squiggle or strands based; an unreadable one is
/// Thanh phẳng). While a stored ★ is pending it is the stored built-in value.
/// Every write still compares against `seekBarFallbackProvider`, never this
/// one.
final seekBarFallbackShownProvider = Provider<SeekBarFallback>((ref) {
  final shown = ref.watch(
    resolvedSeekStyleProvider.select((r) => r.shownFallback),
  );
  final base = switch (shown) {
    DrawnBuiltin(:final style) => style,
    DrawnSkin(:final skin) => skin.base,
    null => null,
  };
  return switch (base) {
    SeekBarStyle.squiggle => SeekBarFallback.squiggle,
    SeekBarStyle.strands => SeekBarFallback.strands,
    SeekBarStyle.flat => SeekBarFallback.flat,
    _ => ref.watch(seekBarFallbackProvider),
  };
});
