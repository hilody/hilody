import 'dart:io' show File;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/remote_covers.dart';
import '../../../media/state/remote_cover_colors_provider.dart';
import '../../../media/state/remote_covers_provider.dart';
import '../../domain/contract/online_card.dart';
import '../../state/actions/online_copy_link.dart' show copyableLinkProvider;
import '../../state/match/match_states.dart';
import '../../state/search/online_list_key.dart' show OnlineListKey;
import '../match/match_line.dart';
import 'online_card_cover.dart' show onlineCardCoverRef;
import 'online_card_open.dart';
import 'online_source_name.dart';
import 'online_top_result_buttons.dart';
import 'online_top_result_content.dart';
import 'online_top_result_text.dart';

/// The "top result" card of a results page: cover, title, two lines (no kind
/// word, see [onlineTopResultLines]) and a right-aligned button group
/// ([onlineTopResultButtons]: Phát · ♥ · ⋮ for a track; Phát · Thêm vào… · ⋮
/// for an album, playlist or artist with a page; only ⋮ when the card has no
/// page but a link to copy). What the card itself does is
/// [OnlineCardActions]' rule: a track plays with [onPlay] and opens the song
/// menu; an album, playlist or artist opens its page. The surface is the
/// cover blurred under a
/// dark scrim with a white foreground ([KBlurredCoverBackground]).
///
/// Mobile puts the group on its own row under the head (card 160 high with
/// it, 96 without); desktop puts it at the end of the head row (96).
class OnlineTopResultCard extends ConsumerStatefulWidget {
  const OnlineTopResultCard({
    super.key,
    required this.card,
    required this.listKey,
    this.onPlay,
  });

  final OnlineCard card;
  final OnlineListKey listKey;
  final PlayCard? onPlay;

  @override
  ConsumerState<OnlineTopResultCard> createState() =>
      _OnlineTopResultCardState();
}

class _OnlineTopResultCardState extends ConsumerState<OnlineTopResultCard> {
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

  /// The ring marks the card itself: focus is on it, not on a button of its
  /// group (each draws its own focus) and not elsewhere.
  void _syncFocus() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    var own =
        ctx != null &&
        ctx.mounted &&
        ctx.findAncestorStateOfType<_OnlineTopResultCardState>() == this;
    if (own) {
      ctx.visitAncestorElements((e) {
        if (e.widget is OnlineTopResultButtonGroup) own = false;
        return own && e.widget is! OnlineTopResultCard;
      });
    }
    if (own != _focused) setState(() => _focused = own);
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    return OnlineCardActions(
      card: card,
      listKey: widget.listKey,
      onPlay: widget.onPlay,
      // Only a card that is not a track and has no page can still have a link
      // that copies; the answer is watched for that card alone.
      builder: (context, tap, _) => Consumer(
        builder: (context, ref, _) => _surface(
          context,
          tap,
          tap == null && card.kind != OnlineCardKind.track
              ? _linkCopyable(ref)
              : false,
          watchOnlineSourceName(ref, widget.listKey.installId, card),
          card.kind == OnlineCardKind.track
              ? ref.watch(
                  rowMatchProvider((
                    installId: widget.listKey.installId,
                    itemId: card.id,
                  )),
                )
              : null,
        ),
      ),
    );
  }

  /// The small cover picture and the palette of the card's cover: the same
  /// requests as the card's cover thumbnail, so one load serves all three.
  ({ImageProvider? image, List<Color>? palette}) _watchBackdrop(WidgetRef ref) {
    final request = (
      ref: onlineCardCoverRef(widget.listKey.installId, widget.card),
      urgent: false,
    );
    final cover = ref.watch(remoteCoverProvider(request)).value;
    final colors = ref.watch(remoteCoverColorsProvider(request)).value;
    final palette = colors == null
        ? null
        : [
            for (final c
                in colors.palette.isEmpty ? [colors.seed] : colors.palette)
              Color(c),
          ];
    return (
      image: cover is RemoteCoverFiles ? _imageOf(cover.thumbPath) : null,
      palette: palette,
    );
  }

  String? _imagePath;
  ImageProvider? _image;

  /// One provider per cover file, so a rebuild keeps the same image.
  ImageProvider _imageOf(String path) {
    if (path != _imagePath || _image == null) {
      _imagePath = path;
      _image = ResizeImage(FileImage(File(path)), width: _decodeWidth);
    }
    return _image!;
  }

  /// Width the cover is decoded at: small, the scaling up is the blur.
  static const _decodeWidth = 48;

  bool _linkCopyable(WidgetRef ref) {
    final url = widget.card.webUrl;
    return url != null &&
        (ref
                .watch(copyableLinkProvider((widget.listKey.installId, url)))
                .value ??
            false);
  }

  Widget _surface(
    BuildContext context,
    VoidCallback? tap,
    bool linkCopyable,
    String sourceName,
    RowMatch? match,
  ) {
    final l10n = AppLocalizations.of(context);
    final mobile = FormFactor.of(context) == FormFactor.mobile;
    final card = widget.card;
    final isTrack = card.kind == OnlineCardKind.track;
    final play = widget.onPlay;
    var lines = onlineTopResultLines(l10n, card, sourceName: sourceName);
    final state = matchLine(l10n, match);
    if (state != null && lines.isEmpty) lines = [lines.first, state];
    final buttons = onlineTopResultButtons(
      context,
      card: card,
      listKey: widget.listKey,
      onTrackPlay: isTrack && play != null ? () => play(card) : null,
      // A page is what makes the tap of a card that is not a track.
      hasPage: !isTrack && tap != null,
      linkCopyable: linkCopyable,
    );
    // Cover and text read as one label ("title, line2, line3"); the buttons
    // keep their own semantics.
    final label = [card.title, ...lines].join(', ');
    final inert = tap == null && buttons == null;
    final content = OnlineTopResultContent(
      installId: widget.listKey.installId,
      card: card,
      lines: lines,
      buttons: buttons,
      mobile: mobile,
      labelled: !inert,
      label: label,
      match: match,
    );
    final framed = Focus(
      // With an action the surface's own ink takes focus, with buttons they
      // do; a card with neither still takes it so a keyboard user can land.
      canRequestFocus: tap == null && buttons == null,
      // The ring is outside the dark surface, so it reads the page theme's
      // `primary`, not the card's white. The key moves the surface, with its
      // focus, between the ring's two shapes.
      child: KFocusRing(
        focused: _focused,
        radius: KRadius.lg,
        inset: 2,
        child: ClipRRect(
          key: _surfaceKey,
          borderRadius: KRadius.lg,
          child: Consumer(
            builder: (context, ref, child) {
              final back = _watchBackdrop(ref);
              return KBlurredCoverBackground(
                image: back.image,
                palette: back.palette,
                child: child!,
              );
            },
            child: Material(
              type: MaterialType.transparency,
              child: KPressable(
                onTap: tap,
                radius: KRadius.lg,
                child: Padding(
                  padding: const EdgeInsets.all(KSpace.x3),
                  // Dimmed, still tappable: the tap opens the sheet.
                  child: match?.phase == MatchPhase.none
                      ? Opacity(opacity: .5, child: content)
                      : content,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    // A card that does nothing and has no button is one labelled node.
    return inert
        ? Semantics(
            container: true,
            label: label,
            excludeSemantics: true,
            child: framed,
          )
        : framed;
  }
}
