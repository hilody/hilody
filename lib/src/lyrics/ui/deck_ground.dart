import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../state/resolved_lyrics_style_provider.dart';
import 'style/lyrics_style_look.dart';

/// The top corners of a ground on the deck.
const BorderRadius deckGroundCorners = BorderRadius.vertical(
  top: Radius.circular(24),
);

/// Finds the ground of a dialog skin on the deck; a code skin's is
/// `codeGroundKey`.
const Key deckGroundKey = ValueKey('deck-ground');

/// [child], a page of the deck with lyrics, on the ground of the lyrics style,
/// if it has one of its own.
class DeckGround extends ConsumerWidget {
  const DeckGround({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final resolved = ref.watch(resolvedLyricsStyleProvider);
    return lyricsStyleLook(
      resolved.style,
      const [],
      skin: resolved.skin,
    ).deckGround(child);
  }
}
