import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/contract/online_card.dart';
import 'online_card_cover.dart';
import 'online_card_kind_label.dart';

/// The "top result" card of a results page: cover, title, "kind · artist" and
/// a [Phát] button. [onPlay] null = a card that does nothing (not a track):
/// no button, no ripple, no tap action (unless [onOpen]), still focusable.
///
/// Mobile puts the button on a row under the text (indented to the text
/// start); desktop puts it beside the text.
class OnlineTopResultCard extends StatefulWidget {
  const OnlineTopResultCard({
    super.key,
    required this.installId,
    required this.card,
    this.onPlay,
    this.onOpen,
  });

  final String installId;
  final OnlineCard card;
  final VoidCallback? onPlay;

  /// Opens the card's own page; the card's tap when it has no [onPlay].
  final VoidCallback? onOpen;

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
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final mobile = FormFactor.of(context) == FormFactor.mobile;
    final card = widget.card;
    final onPlay = widget.onPlay;
    final tap = onPlay ?? widget.onOpen;
    final artist = card.artist;
    final kind = onlineCardKindLabel(l10n, card.kind);
    final button = onPlay == null
        ? null
        : FilledButton.icon(
            onPressed: onPlay,
            icon: Icon(KIcons.play, size: KIconSize.xs),
            label: Text(l10n.onlinePlay),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, KLayout.compactButton),
            ),
          );
    final head = Row(
      spacing: KSpace.x4,
      children: [
        OnlineCardCover(
          installId: widget.installId,
          card: card,
          dimension: OnlineTopResultCard._cover,
          radius: KMediaCard.coverRadius,
        ),
        Expanded(
          child: _Text(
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

class _Text extends StatelessWidget {
  const _Text(this.title, this.subtitle);

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleLarge?.copyWith(
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
