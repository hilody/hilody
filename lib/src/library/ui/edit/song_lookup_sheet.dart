import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/format/duration_clock.dart';
import '../../domain/duration_delta.dart';
import '../../domain/song_lookup/song_fill.dart';
import '../../domain/song_lookup/song_match.dart';
import '../../domain/song_lookup/song_rows.dart';
import '../../domain/tags/tag_editor.dart';
import '../../state/scan/read_rules_settings.dart';
import '../../state/song_lookup/song_lookup_providers.dart';
import '../../state/song_lookup/song_sources_providers.dart';
import '../covers/song_source_cover.dart';
import '../duration_delta_label.dart';
import 'song_lookup_model.dart';
import 'song_lookup_sources.dart';

export 'song_lookup_model.dart' show songLookupShowAfter;

/// The result the user tapped and the name of the source it is filled from.
typedef SongLookupPick = ({SongRowEntry entry, String source});

/// Asks every source that is on about the one song of [draft] and lets the
/// user tap a result. Null when closed. [draft] is only read.
Future<SongLookupPick?> showSongLookup(
  BuildContext context, {
  required TagDraft draft,
}) => showKSheet<SongLookupPick>(
  context,
  maxWidth: 460,
  desktopMaxHeight: 640,
  fixedHeight: true,
  builder: (context) => _SongLookupSheet(draft: draft),
);

class _SongLookupSheet extends ConsumerStatefulWidget {
  const _SongLookupSheet({required this.draft});

  final TagDraft draft;

  @override
  ConsumerState<_SongLookupSheet> createState() => _SongLookupSheetState();
}

class _SongLookupSheetState extends ConsumerState<_SongLookupSheet> {
  late final SongLookupModel _model;

  @override
  void initState() {
    super.initState();
    final draft = widget.draft;
    final rules = ref.read(currentReadRulesProvider).artistSplit;
    final sources = ref.read(songSourcesProvider) ?? const <SongSource>[];
    final round = ref.read(songLookupClientProvider).ask(
      songLookupQuery(
        draft.shown(.title) ?? '',
        draft.shown(.artist) ?? '',
        rules: rules,
      ),
      [
        for (final s in sources)
          if (s.enabled) s.id,
      ],
    );
    _model = SongLookupModel(
      round: round,
      sources: sources,
      results: SongResults(
        query: round.query,
        sourceOrder: [for (final s in sources) s.id],
        albums: songAlbums(draft),
        durationMs: draft.songs.single.durationMs,
        rules: rules,
      ),
    );
  }

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(songSourcesProvider, (_, next) => _model.keep(next ?? const []));
    return PopScope(
      // Nothing more is sent from the moment the sheet starts to close.
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _model.round.cancel();
      },
      child: ListenableBuilder(
        listenable: _model,
        builder: (context, _) => _frame(context),
      ),
    );
  }

  Widget _frame(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final query = _model.round.query;
    final states = _model.states;
    final allOff = states.isEmpty && query.title.trim().isNotEmpty;
    // With no row, only a switched off source is left to pick.
    final sourceField =
        query.title.trim().isNotEmpty &&
        (_model.results.rows.isNotEmpty ||
            !_model.searchingFirst &&
                _model.sources.values.any((s) => !s.enabled));
    // With little height (keyboard, a phone on its side) the header scrolls.
    final pinned =
        MediaQuery.viewInsetsOf(context).bottom == 0 &&
        (FormFactor.of(context) == FormFactor.desktop ||
            MediaQuery.orientationOf(context) == Orientation.portrait);
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            KSpace.x6,
            KSpace.x4,
            KSpace.x4,
            KSpace.x2,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  l10n.tagEditLookupTitle,
                  style: pickerTitleStyle(theme.textTheme),
                ),
              ),
              Text(
                [
                  query.title,
                  query.artist,
                ].where((t) => t.isNotEmpty).join(' · '),
                style: theme.textTheme.bodySmall,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        if (sourceField)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              KSpace.x4,
              0,
              KSpace.x4,
              KSpace.x2,
            ),
            child: Semantics(
              container: true,
              liveRegion: true,
              label: switch (_model.firstCount) {
                final n? => l10n.lyricsPickerSourcesResults(n),
                null => null,
              },
              child: _sourceField(l10n),
            ),
          ),
      ],
    );
    final items = _items(l10n, allOff: allOff);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (pinned) header,
        Expanded(
          child: CustomScrollView(
            // Another source is another list: it starts at its top.
            key: ValueKey(_model.filter),
            slivers: [
              if (!pinned) SliverToBoxAdapter(child: header),
              SliverList.builder(
                itemCount: items.length,
                itemBuilder: (context, i) => items[i](context),
              ),
            ],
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
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: () => unawaited(Navigator.of(context).maybePop()),
              child: Text(l10n.tagEditLookupClose),
            ),
          ),
        ),
      ],
    );
  }

  Widget _sourceField(AppLocalizations l10n) {
    final filter = _model.filter;
    final label = filter == null
        ? l10n.lyricsPickerFilterAll
        : _model.name(filter);
    return KChip.field(
      onRaised: true,
      semanticLabel: label,
      onTap: () => unawaited(showSongSourcesSheet(context, _model)),
      label: Row(
        spacing: KSpace.x2,
        children: [
          if (filter != null) SongSourceAvatar(filter, label, size: 16),
          Expanded(
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          const Icon(KIcons.collapse),
        ],
      ),
    );
  }

  /// The scrolling body, built lazily: there can be hundreds of rows.
  List<WidgetBuilder> _items(AppLocalizations l10n, {required bool allOff}) {
    if (_model.round.query.title.trim().isEmpty) {
      return [(_) => _said(_note(l10n.tagEditLookupNeedTitle))];
    }
    if (allOff) {
      return [(_) => _said(_note(l10n.tagEditLookupAllOff))];
    }
    if (_model.firstCount == null) {
      if (_model.anyPending) {
        return [(_) => _said(_searching(l10n))];
      }
      return _empty(l10n);
    }
    final rows = _model.rows;
    final filter = _model.filter;
    String? heading(SongRow row) => row.more
        ? l10n.tagEditLookupMore
        : switch (row.group) {
            SongRowGroup.main => null,
            SongRowGroup.otherVersion => l10n.tagEditLookupOtherVersion,
            SongRowGroup.other => l10n.tagEditLookupOther,
          };
    return [
      for (final (i, row) in rows.indexed) ...[
        if (heading(row) case final text?
            when i == 0 || heading(rows[i - 1]) != text)
          (_) => _heading(text),
        (context) => _row(context, row),
      ],
      if (filter == null ? _model.anyPending : _model.pending(filter))
        (_) => _searching(l10n),
      ..._problems(l10n),
    ];
  }

  /// Every source has answered and none has a row.
  List<WidgetBuilder> _empty(AppLocalizations l10n) {
    final results = [
      for (final state in _model.states.values)
        if (state is SongSourceDone) state.result,
    ];
    // A source that only timed out says nothing about the network.
    if (results.every((r) => r is SongLookupNoConnection && !r.timedOut)) {
      final ids = _model.states.keys.toList();
      return [
        (_) => _said(
          _card(
            KInlineNotice(
              icon: KIcons.offlineNetwork,
              message: l10n.tagEditLookupOffline,
              actionLabel: l10n.tagEditLookupRetry,
              onAction: () => ids.forEach(_model.round.ask),
            ),
          ),
        ),
      ];
    }
    return [
      if (results.any((r) => r is SongLookupNotFound))
        (_) => _said(
          _card(
            KInlineNotice(icon: KIcons.info, message: l10n.tagEditLookupNone),
          ),
        ),
      ..._problems(l10n, live: true),
    ];
  }

  /// One line for each source that did not answer.
  List<WidgetBuilder> _problems(AppLocalizations l10n, {bool live = false}) {
    final filter = _model.filter;
    final lines = <Widget>[];
    final appBusy = <String>[];
    for (final MapEntry(key: id, value: state) in _model.states.entries) {
      if (state is! SongSourceDone || (filter != null && filter != id)) {
        continue;
      }
      final name = _model.name(id);
      final text = switch (state.result) {
        SongLookupServerBusy() => l10n.tagEditLookupSourceBusy(name),
        SongLookupNoConnection() => l10n.tagEditLookupNetwork(name),
        SongLookupPluginFailed() => l10n.tagEditLookupPluginError(name),
        SongLookupPluginRemoved() => l10n.tagEditLookupRemoved(name),
        SongLookupPluginUpdated() => l10n.tagEditLookupUpdated(name),
        SongLookupAppBusy() ||
        SongLookupFound() ||
        SongLookupNotFound() ||
        SongLookupCancelled() => null,
      };
      if (state.result is SongLookupAppBusy) appBusy.add(id);
      if (text == null) continue;
      lines.add(
        _problem(
          l10n,
          text,
          avatar: SongSourceAvatar(id, name, size: 16),
          // A removed plugin has nothing to ask again.
          onRetry: state.result is SongLookupPluginRemoved
              ? null
              : () => _model.round.ask(id),
        ),
      );
    }
    if (appBusy.isNotEmpty) {
      lines.add(
        _problem(
          l10n,
          l10n.tagEditLookupAppBusy,
          onRetry: () => appBusy.forEach(_model.round.ask),
        ),
      );
    }
    return [for (final line in lines) (_) => live ? _said(line) : line];
  }

  Widget _problem(
    AppLocalizations l10n,
    String text, {
    Widget? avatar,
    VoidCallback? onRetry,
  }) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: KSpace.x4,
      vertical: KSpace.x1,
    ),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: KSpace.x2,
      children: [
        Text.rich(
          TextSpan(
            children: [
              if (avatar != null) ...[
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: avatar,
                ),
                const TextSpan(text: ' '),
              ],
              TextSpan(text: text),
            ],
          ),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (onRetry != null)
          TextButton(onPressed: onRetry, child: Text(l10n.tagEditLookupRetry)),
      ],
    ),
  );

  static Widget _said(Widget child) =>
      Semantics(liveRegion: true, child: child);

  static Widget _card(Widget child) =>
      Padding(padding: const EdgeInsets.all(KSpace.x2), child: child);

  Widget _note(String text) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: KSpace.x6,
      vertical: KSpace.x2,
    ),
    child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
  );

  Widget _searching(AppLocalizations l10n) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: KSpace.x6,
      vertical: KSpace.x3,
    ),
    child: Row(
      spacing: KSpace.x3,
      children: [
        SizedBox.square(
          dimension: KIconSize.sm,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            value: MediaQuery.disableAnimationsOf(context) ? 0.3 : null,
          ),
        ),
        Expanded(
          child: Text(
            l10n.tagEditLookupSearching,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    ),
  );

  Widget _heading(String text) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        KSpace.x6,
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

  Widget _row(BuildContext context, SongRow row) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final entry = row.entries.first;
    final c = entry.match.candidate;
    final release = entry.release;
    final source = _model.name(entry.sourceId);
    final length = switch (c.durationMs) {
      final ms? => Duration(milliseconds: ms),
      null => null,
    };
    final delta = durationDelta(
      length,
      switch (widget.draft.songs.single.durationMs) {
        final ms? => Duration(milliseconds: ms),
        null => null,
      },
    );
    final year = release?.date;
    final artists = c.artists.join(', ');
    final details = <InlineSpan>[
      if (length != null)
        TextSpan(
          children: [
            TextSpan(text: formatClock(length)),
            if (delta != null) ...[
              const TextSpan(text: ' '),
              WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                // A WidgetSpan does not take the style of its text.
                child: DefaultTextStyle.merge(
                  style: theme.textTheme.bodySmall,
                  child: DurationDeltaLabel(delta: delta, spoken: true),
                ),
              ),
            ],
          ],
        ),
      if (year != null && year.length >= 4)
        TextSpan(text: year.substring(0, 4)),
      if (release?.trackNo case final no?)
        TextSpan(
          text: l10n.tagEditLookupTrack(
            release?.trackTotal == null ? '$no' : '$no/${release!.trackTotal}',
          ),
        ),
      if (artists.isNotEmpty) TextSpan(text: artists),
    ];
    // With large text the details wrap instead of being cut. Android 14 gives
    // slightly less than 1.3 for its 130 % step.
    final wrap = MediaQuery.textScalerOf(context).scale(1) > 1.29;
    final edges = KRowEdgesScope.maybeOf(context);
    return Semantics(
      button: true,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: edges.sideGap),
        child: InkWell(
          customBorder: KShape.of(edges.corners(KRadius.md)),
          onTap: () =>
              Navigator.of(context).pop((entry: entry, source: source)),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              KSpace.x6 - edges.sideGap,
              KSpace.x2,
              KSpace.x4,
              KSpace.x2,
            ),
            child: Row(
              spacing: KSpace.x4,
              children: [
                SongSourceCover(
                  sourceId: entry.sourceId,
                  sourceName: source,
                  artworks: row.artworks,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(songRowTitle(c), style: theme.textTheme.bodyLarge),
                      if (release?.album case final album?
                          when album.isNotEmpty)
                        Text(
                          album,
                          style: theme.textTheme.bodySmall,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      if (details.isNotEmpty)
                        Text.rich(
                          TextSpan(
                            children: [
                              for (final (i, part) in details.indexed) ...[
                                if (i > 0) const TextSpan(text: ' · '),
                                part,
                              ],
                            ],
                          ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          maxLines: wrap ? null : 1,
                          overflow: wrap ? null : TextOverflow.ellipsis,
                        ),
                    ],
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
