import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../media/domain/track_id.dart';
import '../state/translation/translation_layout_provider.dart';
import '../state/translation/translation_providers.dart';
import '../state/translation/translation_view.dart';
import '../domain/translation/translation_status.dart';
import 'translation/shown_translation.dart';

/// The translation of a place on the Now Playing deck: asked for only while
/// its page is [visible], and kept for the song once seen.
class DeckTranslation extends ConsumerStatefulWidget {
  const DeckTranslation({
    super.key,
    required this.trackId,
    required this.visible,
    required this.builder,
  });

  final TrackId trackId;
  final bool visible;

  /// Both null while translation is off; the view also before the first ask.
  final Widget Function(
    BuildContext context,
    TranslationLayout? layout,
    TranslationView? view,
  )
  builder;

  @override
  ConsumerState<DeckTranslation> createState() => _DeckTranslationState();
}

class _DeckTranslationState extends ConsumerState<DeckTranslation> {
  /// The translation last seen on the shown page: the request is let go while
  /// another page shows, and a new one starts with nothing.
  ({TrackId id, TranslationView view})? _held;

  @override
  Widget build(BuildContext context) {
    final id = widget.trackId;
    final layout = ref.watch(translationLayoutProvider(id));
    final live = widget.visible && layout != null
        ? ref.watch(trackTranslationProvider(id))
        : null;
    final asked = live != null && live.status is! StatusIdle;
    if (asked) _held = (id: id, view: live);
    final view = asked
        ? live
        : _held?.id == id
        ? _held!.view
        : null;
    return TranslationPresence(
      trackId: id,
      active: widget.visible && layout != null,
      child: widget.builder(context, layout, view),
    );
  }
}
