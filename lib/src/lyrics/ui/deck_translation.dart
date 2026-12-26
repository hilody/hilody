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
  /// The request, opened the first time the page is shown with translation on
  /// and held while the song stays: swiping away drops nothing of it.
  ({TrackId id, ProviderSubscription<TranslationView> view})? _asked;

  @override
  void dispose() {
    _asked?.view.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.trackId;
    final layout = ref.watch(translationLayoutProvider(id));
    if (_asked != null && _asked!.id != id) {
      _asked!.view.close();
      _asked = null;
    }
    if (widget.visible && layout != null) {
      _asked ??= (
        id: id,
        view: ref.listenManual(
          trackTranslationProvider(id),
          (_, _) => setState(() {}),
        ),
      );
    }
    final last = _asked?.view.read();
    final view = last == null || last.status is StatusIdle ? null : last;
    return TranslationPresence(
      trackId: id,
      active: widget.visible && layout != null,
      child: widget.builder(context, layout, view),
    );
  }
}
