import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/contract/online_card.dart';
import '../../state/search/online_list_key.dart' show OnlineListKey;
import 'online_card_cover.dart';
import 'online_card_kind_label.dart';
import 'online_card_open.dart';
import 'online_top_result_text.dart';

/// The "top result" card of a results page: cover, title, "kind · artist" and
/// a [Phát] button (and [Radio] when [onRadio] is given). What the card does
/// is [OnlineCardActions]' rule: a track plays with [onPlay] (the card and
/// the button) and opens the song menu; an album, playlist or artist opens its
/// page. A card that does nothing has no button, no ripple and no tap action,
/// but is still focusable.
///
/// Mobile puts the button on a row under the text (indented to the text
/// start); desktop puts it beside the text.
class OnlineTopResultCard extends StatefulWidget {
  const OnlineTopResultCard({
    super.key,
    required this.card,
    required this.listKey,
    this.onPlay,
    this.onRadio,
  });

  final OnlineCard card;
  final OnlineListKey listKey;
  final PlayCard? onPlay;

  /// Starts a radio from a track card; null = no Radio button.
  final VoidCallback? onRadio;

  static const double _cover = 72;

  @override
  State<OnlineTopResultCard> createState() => _OnlineTopResultCardState();
}

class _OnlineTopResultCardState extends State<OnlineTopResultCard> {
  bool _focused = false;

  /// `KFocusRing` puts its child in a `Stack` once the ring shows, which
  /// would remount the surface and drop the focus that just arrived (the
  /// first Tab onto the card ended on the page again). The key moves the
  /// surface, with its focus, between the two shapes.
  final _surfaceKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_syncFocus);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_syncFocus);
    super.dispose();
  }

  /// The ring marks the card itself: focus is on it, not on its button
  /// (which draws its own focus) and not elsewhere.
  void _syncFocus() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    var own =
        ctx != null &&
        ctx.mounted &&
        ctx.findAncestorStateOfType<_OnlineTopResultCardState>() == this;
    if (own) {
      ctx.visitAncestorElements((e) {
        if (e.widget is ButtonStyleButton) own = false;
        return own && e.widget is! OnlineTopResultCard;
      });
    }
    if (own != _focused) setState(() => _focused = own);
  }

  @override
  Widget build(BuildContext context) => OnlineCardActions(
    card: widget.card,
    listKey: widget.listKey,
    onPlay: widget.onPlay,
    builder: _surface,
  );

  Widget _surface(BuildContext context, VoidCallback? tap) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final mobile = FormFactor.of(context) == FormFactor.mobile;
    final card = widget.card;
    final artist = card.artist;
    final kind = onlineCardKindLabel(l10n, card.kind);
    final playable = card.kind == OnlineCardKind.track && tap != null;
    final radio = widget.onRadio;
    final button = !playable
        ? null
        : Row(
            mainAxisSize: MainAxisSize.min,
            spacing: KSpace.x2,
            children: [
              FilledButton.icon(
                onPressed: tap,
                icon: Icon(KIcons.play, size: KIconSize.xs),
                label: Text(l10n.onlinePlay),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, KLayout.compactButton),
                ),
              ),
              if (radio != null)
                OutlinedButton.icon(
                  onPressed: radio,
                  icon: Icon(KIcons.trend, size: KIconSize.xs),
                  label: Text(l10n.onlineKindRadio),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, KLayout.compactButton),
                  ),
                ),
            ],
          );
    final head = Row(
      spacing: KSpace.x4,
      children: [
        OnlineCardCover(
          installId: widget.listKey.installId,
          card: card,
          dimension: OnlineTopResultCard._cover,
          radius: KMediaCard.coverRadius,
        ),
        Expanded(
          child: OnlineTopResultText(
            card.title,
            artist == null ? kind : l10n.onlineKindLine(kind, artist),
          ),
        ),
        if (!mobile && button != null) button,
      ],
    );
    final content = mobile && button != null
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              head,
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: OnlineTopResultCard._cover + KSpace.x4,
                  top: KSpace.x4,
                ),
                child: button,
              ),
            ],
          )
        : head;
    final label = artist == null
        ? '${card.title}, $kind'
        : '${card.title}, ${l10n.onlineKindLine(kind, artist)}';
    final framed = Focus(
      // With an action the surface's own ink takes focus; without one the
      // card still takes it so a keyboard user can land on it.
      canRequestFocus: tap == null,
      child: KFocusRing(
        focused: _focused,
        radius: KRadius.lg,
        inset: 2,
        child: Material(
          key: _surfaceKey,
          color: scheme.surfaceContainerHigh,
          borderRadius: KRadius.lg,
          clipBehavior: Clip.antiAlias,
          child: KPressable(
            onTap: tap,
            radius: KRadius.lg,
            child: Padding(
              padding: const EdgeInsets.all(KSpace.x3),
              child: content,
            ),
          ),
        ),
      ),
    );
    // A card that does nothing is read as one label (it has no button).
    return tap == null
        ? Semantics(
            container: true,
            label: label,
            excludeSemantics: true,
            child: framed,
          )
        : framed;
  }
}
