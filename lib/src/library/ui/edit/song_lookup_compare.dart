import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/format/duration_clock.dart';
import '../../domain/song_lookup/song_candidate.dart';
import '../../domain/song_lookup/song_fill.dart';
import '../../domain/song_lookup/song_match.dart';
import '../../domain/tags/tag_editor.dart';
import '../../domain/tags/track_edits.dart';

/// The frame of every step: the title row, what stays above the scrolling body,
/// and the buttons.
class SongLookupFrame extends StatefulWidget {
  const SongLookupFrame({
    super.key,
    required this.scrollKey,
    required this.title,
    required this.body,
    required this.actions,
    this.subtitle,
    this.onBack,
    this.top,
  });

  /// A new one starts the body at its top.
  final String scrollKey;
  final String title;
  final String? subtitle;
  final VoidCallback? onBack;
  final Widget? top;
  final Widget body;
  final List<Widget> actions;

  @override
  State<SongLookupFrame> createState() => _SongLookupFrameState();
}

class _SongLookupFrameState extends State<SongLookupFrame> {
  /// Keeps the fields, and their focus, when they move into the scroll.
  final _topKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final SongLookupFrame(
      :scrollKey,
      :title,
      :subtitle,
      :onBack,
      :top,
      :body,
      :actions,
    ) = widget;
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    // With little height (keyboard, a phone on its side) the fields scroll.
    final pinned =
        MediaQuery.viewInsetsOf(context).bottom == 0 &&
        (FormFactor.of(context) == FormFactor.desktop ||
            MediaQuery.orientationOf(context) == Orientation.portrait);
    final padded = top == null
        ? null
        : Padding(
            key: _topKey,
            padding: const EdgeInsets.fromLTRB(
              KSpace.x4,
              KSpace.x1,
              KSpace.x4,
              KSpace.x2,
            ),
            child: top,
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            onBack == null ? KSpace.x6 : KSpace.x2,
            KSpace.x4,
            KSpace.x4,
            KSpace.x2,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: KSpace.x2,
            children: [
              if (onBack != null)
                KIconButton(
                  icon: KIcons.back,
                  tooltip: l10n.tagEditBack,
                  onPressed: onBack,
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: pickerTitleStyle(theme.textTheme),
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (pinned) ?padded,
        Expanded(
          child: SingleChildScrollView(
            key: ValueKey(scrollKey),
            padding: const EdgeInsets.only(bottom: KSpace.x2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [if (!pinned) ?padded, body],
            ),
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            KSpace.x4,
            KSpace.x2,
            KSpace.x4,
            KSpace.x3,
          ),
          child: Wrap(
            alignment: WrapAlignment.end,
            spacing: KSpace.x2,
            runSpacing: KSpace.x2,
            children: actions,
          ),
        ),
      ],
    );
  }
}

/// A plain paragraph of the body.
class SongLookupNote extends StatelessWidget {
  const SongLookupNote(this.text, {super.key, this.strong = false});

  final String text;

  /// In the text colour rather than the quieter one.
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: KSpace.x4,
        vertical: KSpace.x2,
      ),
      child: Text(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: strong
              ? theme.colorScheme.onSurface
              : theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// The margin around a notice card.
class SongLookupNotice extends StatelessWidget {
  const SongLookupNotice({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.all(KSpace.x2), child: child);
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        KSpace.x4,
        KSpace.x4,
        KSpace.x4,
        KSpace.x1,
      ),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// A row that goes on to another step.
class _NextRow extends StatelessWidget {
  const _NextRow({required this.child, required this.onTap, this.icon});

  final Widget child;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          KSpace.x4,
          KSpace.x2,
          KSpace.x2,
          KSpace.x2,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: KLayout.minTarget),
          child: Row(
            spacing: KSpace.x3,
            children: [
              if (icon != null) Icon(icon),
              Expanded(child: child),
              const Icon(KIcons.chevronRight),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Why a result is below a match, without what its length line already says.
String? _reasonText(
  AppLocalizations l10n,
  SongMatch match,
  SongMatchReason reason,
) {
  final c = match.candidate;
  return switch (reason) {
    .otherVersion => () {
      final note = c.version.isNotEmpty
          ? c.version
          : c.releases.firstOrNull?.album ?? '';
      return note.toLowerCase() == 'live'
          ? l10n.tagEditLookupWhyLive
          : l10n.tagEditLookupWhyVersion(note);
    }(),
    .otherAlbum => l10n.tagEditLookupWhyAlbum,
    .noArtist => l10n.tagEditLookupWhyNoArtist,
    .durationOff => l10n.tagEditLookupDurationOff(match.offSeconds ?? 0),
    .durationUnknown => l10n.tagEditLookupNoDuration,
    .otherTitle || .otherArtist => null,
  };
}

/// The answers, under their level.
class SongResultList extends StatelessWidget {
  const SongResultList({
    super.key,
    required this.matches,
    required this.source,
    required this.durationMs,
    required this.onPick,
  });

  final List<SongMatch> matches;
  final String source;

  /// Of the song being looked up.
  final int? durationMs;
  final ValueChanged<SongMatch> onPick;

  String _line(AppLocalizations l10n, SongCandidate c) {
    final length = c.durationMs;
    final own = durationMs;
    final String time;
    if (length == null) {
      time = l10n.tagEditLookupNoDuration;
    } else {
      final off = own == null ? null : ((own - length).abs() / 1000).round();
      time = [
        formatClock(Duration(milliseconds: length)),
        if (off != null)
          off == 0
              ? l10n.tagEditLookupExactDuration
              : l10n.tagEditLookupDurationOff(off),
      ].join(' · ');
    }
    final album = switch (c.releases) {
      [] => l10n.tagEditLookupNoAlbum,
      [final one] => one.album,
      [final first, ...final rest] => l10n.tagEditLookupAndOthers(
        rest.length,
        first.album,
      ),
    };
    return '$time · $album';
  }

  Widget _row(BuildContext context, SongMatch m) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final c = m.candidate;
    final why = m.level != .possible
        ? const <String>[]
        : [
            for (final r in m.reasons)
              if (r != .durationOff && r != .durationUnknown)
                ?_reasonText(l10n, m, r),
          ];
    return _NextRow(
      onTap: () => onPick(m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [c.title, if (c.version.isNotEmpty) c.version].join(' · '),
            style: theme.textTheme.bodyLarge,
          ),
          Text(c.artists.join(', '), style: theme.textTheme.bodySmall),
          Text(_line(l10n, c), style: theme.textTheme.bodySmall),
          if (why.isNotEmpty)
            Text(
              why.join(' · '),
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: KSpace.x4,
            vertical: KSpace.x1,
          ),
          child: Semantics(
            liveRegion: true,
            child: Text(
              l10n.tagEditLookupCount(source, matches.length),
              style: theme.textTheme.bodySmall,
            ),
          ),
        ),
        for (final (level, heading) in [
          (SongMatchLevel.match, l10n.tagEditLookupMatch),
          (SongMatchLevel.possible, l10n.tagEditLookupMaybe),
          (SongMatchLevel.other, l10n.tagEditLookupOther),
        ])
          if (matches.any((m) => m.level == level)) ...[
            _Heading(heading),
            for (final m in matches)
              if (m.level == level) _row(context, m),
          ],
      ],
    );
  }
}

/// The rows Fill would write. A whole group goes together.
List<SongFillRow> songSelectedRows(
  SongFill fill,
  Set<TrackEditField> ticked, {
  required bool group,
}) {
  bool on(SongFillRow r) => ticked.contains(r.cells.first.field);
  return [
    ...fill.rows.where(on),
    if (fill.albumMode == .wholeGroup)
      ...group ? fill.albumRows : const <SongFillRow>[]
    else
      ...fill.albumRows.where(on),
  ];
}

String _label(AppLocalizations l10n, TrackEditField f) => switch (f) {
  .title => l10n.tagEditFieldTitle,
  .artist => l10n.tagEditFieldArtist,
  .album => l10n.tagEditFieldAlbum,
  .albumArtist => l10n.tagEditFieldAlbumArtist,
  .releaseDate => l10n.tagEditFieldYear,
  .trackNo || .trackTotal => l10n.tagEditFieldTrack,
  .discNo || .discTotal => l10n.tagEditFieldDisc,
  // The source never fills the others.
  _ => f.name,
};

/// What one row shows: the two halves of a number pair read "no/total".
class _RowValues {
  _RowValues(AppLocalizations l10n, TagDraft draft, SongFillRow row)
    : field = row.cells.first.field,
      splitInto = row.cells.first.splitInto {
    final pair = switch (field) {
      .trackNo ||
      .trackTotal => (TrackEditField.trackNo, TrackEditField.trackTotal),
      .discNo ||
      .discTotal => (TrackEditField.discNo, TrackEditField.discTotal),
      _ => null,
    };
    label = _label(l10n, field);
    if (pair == null) {
      final cell = row.cells.first;
      from = cell.from;
      to = cell.to ?? '';
      sayFrom = from.isEmpty ? l10n.tagEditFillSayEmpty : from;
      sayTo = to;
      return;
    }
    // A half the row does not change keeps what the draft shows.
    String after(TrackEditField f) {
      for (final c in row.cells) {
        if (c.field == f) return c.to ?? '';
      }
      return draft.shown(f) ?? '';
    }

    final a = (draft.shown(pair.$1) ?? '', draft.shown(pair.$2) ?? '');
    final b = (after(pair.$1), after(pair.$2));
    String show((String, String) p) => p.$1.isEmpty && p.$2.isEmpty
        ? ''
        : '${p.$1.isEmpty ? '–' : p.$1}/${p.$2.isEmpty ? '–' : p.$2}';
    String say((String, String) p) => p.$1.isEmpty && p.$2.isEmpty
        ? l10n.tagEditFillSayEmpty
        : l10n.tagEditFillSayPair(
            p.$1.isEmpty ? l10n.tagEditFillSayEmpty : p.$1,
            p.$2.isEmpty ? l10n.tagEditFillSayEmpty : p.$2,
          );
    from = show(a);
    to = show(b);
    sayFrom = say(a);
    sayTo = say(b);
  }

  final TrackEditField field;
  final List<String>? splitInto;
  late final String label, from, to, sayFrom, sayTo;

  String spoken(AppLocalizations l10n) => to.isEmpty
      ? l10n.tagEditFillSayClear(sayFrom, label)
      : l10n.tagEditFillSayChange(sayFrom, sayTo, label);

  /// "old → **new**", and the names a joined artist text saves as.
  Widget diff(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final names = splitInto;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            text: '${from.isEmpty ? l10n.tagEditOriginEmpty : from} → ',
            children: [
              TextSpan(
                text: to.isEmpty ? l10n.tagEditFillCleared : to,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ],
          ),
          style: theme.textTheme.bodySmall,
        ),
        if (names != null)
          Text(
            '${field == .albumArtist ? l10n.tagEditSplitAlbumArtists(names.length) : l10n.tagEditSplitArtists(names.length)}: '
            '${names.join(' · ')}',
            style: theme.textTheme.bodySmall,
          ),
      ],
    );
  }
}

/// How much of an unticked album group still shows.
const _faded = 0.45;

/// One tick box at the start of its row.
class _CheckRow extends StatelessWidget {
  const _CheckRow({
    required this.checked,
    required this.title,
    required this.spoken,
    required this.onTap,
    this.subtitle,
    this.dimmed = false,
  });

  final bool checked;

  /// The texts are faded; the box stays as it is.
  final bool dimmed;
  final String title;
  final Widget? subtitle;

  /// The whole row for a screen reader.
  final String spoken;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    return Semantics(
      container: true,
      checked: checked,
      label: spoken,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: KLayout.minTarget),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: KSpace.x4,
              vertical: KSpace.x2,
            ),
            child: Row(
              spacing: KSpace.x4,
              children: [
                KCheckMark(
                  state: checked ? KCheckState.on : KCheckState.off,
                  size: desktop ? KIconSize.sm : KIconSize.md,
                ),
                Expanded(
                  child: Opacity(
                    opacity: dimmed ? _faded : 1,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                        ?subtitle,
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What the chosen result would change, one tick per field or one for a whole
/// other album.
class SongCompareBody extends StatelessWidget {
  const SongCompareBody({
    super.key,
    required this.draft,
    required this.match,
    required this.fill,
    required this.source,
    required this.ticked,
    required this.group,
    required this.onTick,
    required this.onGroup,
    required this.onPickAlbum,
  });

  final TagDraft draft;
  final SongMatch match;
  final SongFill fill;
  final String source;
  final Set<TrackEditField> ticked;
  final bool group;
  final ValueChanged<TrackEditField> onTick;
  final VoidCallback onGroup;
  final VoidCallback onPickAlbum;

  Widget _check(BuildContext context, SongFillRow row) {
    final l10n = AppLocalizations.of(context);
    final values = _RowValues(l10n, draft, row);
    return _CheckRow(
      checked: ticked.contains(values.field),
      title: values.label,
      subtitle: values.diff(context),
      spoken: values.spoken(l10n),
      onTap: () => onTick(values.field),
    );
  }

  List<Widget> _groupRows(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final album = fill.albumRows
        .where((r) => r.cells.first.field == .album)
        .firstOrNull
        ?.cells
        .first;
    final rest = [
      for (final r in fill.albumRows)
        if (r.cells.first.field != .album) _RowValues(l10n, draft, r),
    ];
    final from = album?.from ?? '';
    final to = album?.to ?? '';
    Widget dimmed(Widget child) =>
        Opacity(opacity: group ? 1 : _faded, child: child);
    return [
      _CheckRow(
        checked: group,
        dimmed: !group,
        title: l10n.tagEditFillGroup,
        subtitle: album == null
            ? null
            : Text(
                from.isEmpty
                    ? l10n.tagEditFillAlbumNew(to)
                    : l10n.tagEditFillAlbumChange(from, to),
                style: theme.textTheme.bodySmall,
              ),
        spoken: album == null
            // Only other fields differ: the album keeps its name.
            ? '${l10n.tagEditFillGroup}: ${fill.release!.album}'
            : l10n.tagEditFillSayGroup(
                rest.length,
                from.isEmpty ? l10n.tagEditFillSayEmpty : from,
                to,
              ),
        onTap: onGroup,
      ),
      for (final values in rest)
        dimmed(
          Padding(
            padding: const EdgeInsets.fromLTRB(
              KSpace.x4 * 2 + KIconSize.md,
              KSpace.x1,
              KSpace.x4,
              KSpace.x1,
            ),
            child: MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(values.label, style: theme.textTheme.bodyMedium),
                  values.diff(context),
                ],
              ),
            ),
          ),
        ),
      // A cleared field belongs to the album the song had.
      if (group &&
          songAlbums(draft).isNotEmpty &&
          fill.albumRows.any((r) => r.cells.any((c) => c.to == null)))
        SongLookupNote(l10n.tagEditFillClearedNote),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final mode = fill.albumMode;
    final nothing =
        fill.rows.isEmpty &&
        fill.albumRows.isEmpty &&
        mode != .choose &&
        mode != .none &&
        fill.releases.length < 2;
    final reason = match.level != .possible
        ? null
        : match.reasons
              .map((r) => _reasonText(l10n, match, r))
              .nonNulls
              .firstOrNull;
    final selected = songSelectedRows(fill, ticked, group: group);
    final cells = [for (final r in selected) ...r.cells];
    final albumArtist = cells.where((c) => c.field == .albumArtist).firstOrNull;
    // Without an album artist the artist decides which album the song is in.
    final artistWarning =
        cells.any((c) => c.field == .artist) &&
        songAlbums(draft).isNotEmpty &&
        (albumArtist != null
                ? albumArtist.to ?? ''
                : draft.shown(.albumArtist) ?? '')
            .trim()
            .isEmpty;
    final canChange =
        (fill.releases.length > 1 || mode == .wholeGroup) &&
        mode != .choose &&
        mode != .none;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (reason != null)
          SongLookupNotice(
            child: KInlineNotice(
              icon: KIcons.info,
              message: l10n.tagEditFillMaybeNotice(reason),
            ),
          ),
        if (nothing)
          SongLookupNotice(
            child: KInlineNotice(
              icon: KIcons.info,
              message: l10n.tagEditFillNothing,
            ),
          ),
        for (final row in fill.rows) _check(context, row),
        ...switch (mode) {
          .choose => [
            _NextRow(
              icon: KIcons.albums,
              onTap: onPickAlbum,
              child: Text(
                l10n.tagEditFillChooseAlbum(fill.releases.length),
                style: theme.textTheme.bodyLarge,
              ),
            ),
          ],
          .none => [SongLookupNote(l10n.tagEditFillNoRelease(source))],
          .wholeGroup =>
            fill.albumRows.isEmpty ? const [] : _groupRows(context),
          .sameAlbum =>
            fill.albumRows.isEmpty
                ? const []
                : [
                    _Heading(l10n.tagEditFillSameAlbum(fill.release!.album)),
                    for (final row in fill.albumRows) _check(context, row),
                  ],
        },
        if (artistWarning)
          Padding(
            padding: const EdgeInsets.all(KSpace.x2),
            child: Semantics(
              liveRegion: true,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: KSpace.x4,
                  vertical: KSpace.x3,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.secondaryContainer,
                  borderRadius: KRadius.md,
                ),
                child: Text(
                  l10n.tagEditFillArtistWarning,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSecondaryContainer,
                  ),
                ),
              ),
            ),
          ),
        if (fill.unchanged > 0)
          SongLookupNote(l10n.tagEditFillSame(fill.unchanged)),
        if (canChange)
          Padding(
            padding: const EdgeInsets.all(KSpace.x2),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: onPickAlbum,
                child: Text(l10n.tagEditFillChangeAlbum),
              ),
            ),
          ),
      ],
    );
  }
}

/// The releases of the chosen recording; a tap picks one.
class SongReleaseList extends StatelessWidget {
  const SongReleaseList({
    super.key,
    required this.releases,
    required this.selected,
    required this.onPick,
  });

  final List<SongRelease> releases;
  final SongRelease? selected;
  final ValueChanged<SongRelease> onPick;

  String _detail(AppLocalizations l10n, SongRelease r) {
    final no = r.trackNo;
    final total = r.trackTotal;
    final number = no == null ? null : [no, ?total].join('/');
    return [
      if (r.albumArtists.isNotEmpty) r.albumArtists.join(', '),
      ?r.date,
      if (number != null)
        (r.discTotal ?? 0) > 1 && r.discNo != null
            ? l10n.tagEditFillDiscTrack(number, r.discNo!)
            : l10n.tagEditFillTrack(number),
      if (r.compilation) l10n.tagEditFillCompilation,
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Column(
      children: [
        for (final r in releases)
          SelectionRow(
            title: Text(r.album),
            subtitle: Text(_detail(l10n, r)),
            selected: identical(r, selected),
            onTap: () => onPick(r),
          ),
      ],
    );
  }
}
