import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/tags/track_edits.dart';
import '../../state/favorites_providers.dart';
import 'song_info_path_row.dart';
import 'song_info_row_actions.dart';
import 'song_info_source_rows.dart';
import 'song_info_spec.dart';

/// The fields a row shows: [InfoRowId] rows without an entry are not tags
/// that can be edited.
const _rowFields = {
  InfoRowId.title: [TrackEditField.title],
  InfoRowId.artists: [TrackEditField.artist],
  InfoRowId.album: [TrackEditField.album],
  InfoRowId.albumArtist: [TrackEditField.albumArtist],
  InfoRowId.genre: [TrackEditField.genre],
  InfoRowId.composer: [TrackEditField.composer],
  InfoRowId.released: [TrackEditField.releaseDate],
  InfoRowId.trackNo: [TrackEditField.trackNo, TrackEditField.trackTotal],
  InfoRowId.disc: [TrackEditField.discNo, TrackEditField.discTotal],
  InfoRowId.language: [TrackEditField.language],
  InfoRowId.comment: [TrackEditField.comment],
  InfoRowId.description: [TrackEditField.description],
};

/// The first field of row [id] that is in [edited].
TrackEditField? editedFieldOf(InfoRowId id, Set<TrackEditField> edited) {
  for (final f in _rowFields[id] ?? const <TrackEditField>[]) {
    if (edited.contains(f)) return f;
  }
  return null;
}

/// One [InfoRowSpec] drawn as a `KInfoRow`.
class SongInfoRow extends ConsumerWidget {
  const SongInfoRow({
    super.key,
    required this.spec,
    required this.trackId,
    required this.actions,
    this.editField,
    this.canEdit = true,
  });

  /// The row's edited field the pencil opens; null: no pencil.
  final TrackEditField? editField;

  /// False (file gone, or not in the Library): the pencil is dimmed.
  final bool canEdit;

  final InfoRowSpec spec;
  final TrackId trackId;
  final SongInfoRowActions actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final unknown = l10n.libraryInfoUnknown;
    final pencil = _pencil(context, l10n);
    if (spec.soon) {
      return KInfoRow(label: spec.label, soon: l10n.appComingSoon);
    }
    switch (spec.kind) {
      case InfoRowKind.favorite:
        return _favorite(context, ref, l10n);
      case InfoRowKind.path:
        return SongInfoPathRow(spec: spec, actions: actions);
      case InfoRowKind.source:
        return SongInfoSourceRow(spec: spec, actions: actions);
      case InfoRowKind.webLink:
        return SongInfoWebLinkRow(spec: spec, actions: actions);
      case InfoRowKind.pieces:
        return KInfoRow(
          label: spec.label,
          valueWidget: _pieces(context),
          edit: pencil,
        );
      case InfoRowKind.links:
        if (spec.links.isEmpty) {
          return KInfoRow(
            label: spec.label,
            unknownText: unknown,
            edit: pencil,
          );
        }
        return KInfoRow(
          label: spec.label,
          valueWidget: _links(context),
          edit: pencil,
        );
      case InfoRowKind.text:
        if (spec.muted) {
          return KInfoRow(
            label: spec.label,
            valueWidget: Text(
              spec.value!,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          );
        }
        return KInfoRow(
          label: spec.label,
          value: spec.value,
          unknownText: spec.value == null ? unknown : null,
          copyText: spec.copyText,
          onCopied: actions.copied,
          onCopyFailed: actions.copyFailed,
          edit: pencil,
        );
    }
  }

  Widget? _pencil(BuildContext context, AppLocalizations l10n) {
    final field = editField;
    if (field == null) return null;
    // A 48 dp target, 40 with a mouse.
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    return KIconButton(
      icon: KIcons.edit,
      tooltip: l10n.libraryInfoEditedTooltip,
      semanticLabel: l10n.libraryInfoEditedSpoken(spec.label),
      size: KIconSize.sm,
      color: Theme.of(context).colorScheme.primary,
      padding: EdgeInsets.all(((desktop ? 40 : 48) - KIconSize.sm) / 2),
      onPressed: canEdit ? () => actions.edit(field) : null,
    );
  }

  /// Text with some stretches linked; the plain stretches between them stay
  /// in the same line. A stretch of only separators is not read out.
  Widget _pieces(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(fontWeight: FontWeight.w500);
    final word = RegExp(r'[\p{L}\p{N}]', unicode: true);
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final p in spec.pieces)
          if (p.link case final link?)
            KTextLink(
              text: p.text,
              semanticLabel: link.semanticLabel,
              overflow: KTextLinkOverflow.wrap,
              onTap: () => actions.openLink(link),
            )
          else if (p.text.contains(word))
            Text(p.text, style: style)
          else
            ExcludeSemantics(child: Text(p.text, style: style)),
      ],
    );
  }

  Widget _links(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(fontWeight: FontWeight.w500);
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 0,
      children: [
        for (var i = 0; i < spec.links.length; i++) ...[
          // The separator is not a link and not read out.
          if (i > 0) ExcludeSemantics(child: Text(', ', style: style)),
          KTextLink(
            text: spec.links[i].text,
            semanticLabel: spec.links[i].semanticLabel,
            overflow: KTextLinkOverflow.wrap,
            onTap: () => actions.openLink(spec.links[i]),
          ),
        ],
        if (spec.badge != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: KSpace.x2),
            child: KChip.tag(label: Text(spec.badge!)),
          ),
      ],
    );
  }

  Widget _favorite(BuildContext context, WidgetRef ref, AppLocalizations l10n) {
    final on = ref.watch(isFavoriteProvider(trackId));
    return KInfoRow(
      label: spec.label,
      valueWidget: Align(
        alignment: AlignmentDirectional.centerStart,
        child: KChip(
          selected: on,
          // The pill stays plain; only the heart turns `primary` when liked.
          tintWhenSelected: false,
          icon: Icon(
            on ? KIcons.heartFilled : KIcons.heart,
            color: on ? Theme.of(context).colorScheme.primary : null,
          ),
          label: Text(
            on ? l10n.libraryInfoFavoriteOn : l10n.libraryInfoFavoriteOff,
          ),
          onTap: () => actions.toggleFavorite(!on),
        ),
      ),
    );
  }
}
