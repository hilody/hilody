import 'dart:ui' show Rect;

import 'package:hilody_ui/hilody_ui.dart'
    show KStripPlan, seekSkinBleedCard, seekSkinBleedPage;

/// Allowed horizontal skin-layer bleed per seek host, in dp.
enum SeekBleedHost {
  /// Phone Now Playing, phone lyrics screen, and desktop track column (24 dp).
  page(seekSkinBleedPage),

  /// Desktop lyrics-only strip (8 dp).
  strip(KStripPlan.timeGap),

  /// Settings preview card, plugin customise sheet, and store card (12 dp).
  card(seekSkinBleedCard);

  const SeekBleedHost(this.bleed);

  final double bleed;
}

/// Outer frame a plugin skin layer may occupy for an inner touch band [inner]
/// in [host]. Vertical edges stay on [inner]; horizontal edges widen by
/// [host.bleed] on each side.
Rect seekBleedFrameFor(Rect inner, SeekBleedHost host) => Rect.fromLTRB(
  inner.left - host.bleed,
  inner.top,
  inner.right + host.bleed,
  inner.bottom,
);

/// Whether a `KSeekSkinLayer` rect [layer] stays inside the widened bleed frame
/// of [inner] for [host], within [tolerance] dp.
bool skinLayerFitsBleedFrame({
  required Rect layer,
  required Rect inner,
  required SeekBleedHost host,
  double tolerance = 0.5,
}) {
  final frame = seekBleedFrameFor(inner, host);
  return layer.left >= frame.left - tolerance &&
      layer.right <= frame.right + tolerance &&
      layer.top >= frame.top - tolerance &&
      layer.bottom <= frame.bottom + tolerance;
}
