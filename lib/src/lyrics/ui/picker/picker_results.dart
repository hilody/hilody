import 'package:clock/clock.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/domain/song_lookup/song_rows.dart';
import '../../../library/ui/covers/source_mark.dart';
import '../../../library/ui/source_status_card.dart';
import '../../../library/ui/steady_sliver.dart';
import '../../domain/online/lyrics_match.dart';
import '../../domain/online/online_search_state.dart';
import 'picker_view.dart';
import 'picker_more_cards.dart';
import 'picker_result_row.dart';
import 'picker_source_notes.dart';

/// The results of every source in one list, a title where the group changes,
/// under one card of the sources still searched or without an answer; with
/// neither, the empty state.
class PickerResults extends StatelessWidget {
  const PickerResults({
    super.key,
    required this.view,
    required this.selected,
    required this.onResult,
    required this.onRetry,
    required this.closePicker,
    this.controller,
    this.onHold,
  });

  final PickerView view;

  /// The chosen result of the desktop list; null on the touch shells.
  final ResultRef? selected;
  final void Function(PickerGroup group, LyricsMatch match) onResult;

  /// Asks one source again.
  final void Function(String sourceId) onRetry;

  final bool Function() closePicker;

  /// Called when the user touches or focuses a row, for a caller that does not
  /// wrap the whole list in a [PickerHold].
  final VoidCallback? onHold;

  /// Optional controller so enclosing layouts (like [KSheetPinnedLayout]) can
  /// preserve scroll position across layout changes.
  final ScrollController? controller;

  static const _listPadding = EdgeInsets.symmetric(vertical: KSpace.x2);

  static _PickerBody _resolveBody(
    BuildContext context, {
    required PickerView view,
    required void Function(String sourceId) onRetry,
    required bool Function() closePicker,
  }) {
    final l10n = AppLocalizations.of(context);
    if (view.waiting) {
      return _StaticBody(
        Align(
          alignment: Alignment.topCenter,
          child: PickerLoadingNote(label: l10n.lyricsSearchingTitle),
        ),
      );
    }
    final entries = _entriesOf(l10n, view);
    final card = _cardOf(
      context,
      view: view,
      onRetry: onRetry,
      closePicker: closePicker,
    );
    if (entries.isEmpty && card == null) {
      return _StaticBody(PickerEmpty(sourceCount: view.sourceCount));
    }
    return _EntriesBody(card, entries);
  }

  /// The card of the visible sources that are searched or have no answer; null
  /// when there is none. A source without results is not in it.
  static SourceStatusCard? _cardOf(
    BuildContext context, {
    required PickerView view,
    required void Function(String sourceId) onRetry,
    required bool Function() closePicker,
  }) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final waiting = searchingStatuses(l10n, [
      for (final g in view.visible)
        if (g.part.phase == SourceSearchPhase.loading)
          (
            key: g.source.id,
            name: g.source.name,
            mark: SourceMark.plugin(g.source.id, g.source.name, size: 32),
          ),
    ], listed: view.rows.isNotEmpty);
    final lines = [
      for (final g in view.visible)
        if (g.part.phase
            case SourceSearchPhase.failed ||
                SourceSearchPhase.needsConfig ||
                SourceSearchPhase.paused)
          pickerProblemStatus(
            l10n,
            g.source,
            g.part,
            onRetry: () => onRetry(g.source.id),
            closePicker: closePicker,
          ),
    ];
    if (waiting.isEmpty && lines.isEmpty) return null;
    return SourceStatusCard(
      waiting: waiting,
      lines: lines,
      color: FormFactor.of(context) == FormFactor.desktop
          ? scheme.surfaceContainerHighest
          : scheme.surfaceContainerHigh,
      announce: true,
      now: clock.now,
    );
  }

  /// Sliver equivalent of [PickerResults] for enclosing scroll views (such as
  /// [PickerMobile] when the viewport is too short to pin its header). Result
  /// rows build lazily via [SliverList.builder], and loading/empty states sit
  /// in [SliverToBoxAdapter] so they never trigger intrinsic measurements.
  static List<Widget> slivers(
    BuildContext context, {
    required PickerView view,
    required ResultRef? selected,
    required void Function(PickerGroup group, LyricsMatch match) onResult,
    required void Function(String sourceId) onRetry,
    required bool Function() closePicker,
    VoidCallback? onHold,
  }) {
    switch (_resolveBody(
      context,
      view: view,
      onRetry: onRetry,
      closePicker: closePicker,
    )) {
      case _StaticBody(:final child):
        return [SliverToBoxAdapter(child: child)];
      case _EntriesBody(:final card, :final entries):
        final selectable = FormFactor.of(context) == FormFactor.desktop;
        Widget? top = card == null
            ? null
            : Padding(
                padding: const EdgeInsets.fromLTRB(
                  KSpace.x4,
                  KSpace.x2,
                  KSpace.x4,
                  0,
                ),
                child: card,
              );
        if (top != null && onHold != null) {
          top = PickerHold(onHold: onHold, child: top);
        }
        return [
          // Always there, so a card that goes leaves the rows seen in place.
          SteadySliver(
            content: card?.content ?? '',
            child: SliverToBoxAdapter(child: top),
          ),
          SliverPadding(
            padding: _listPadding,
            sliver: SliverList.builder(
              itemCount: entries.length,
              // A reordered row keeps its state, so its cover does not flash.
              findChildIndexCallback: (key) {
                final at = entries.indexWhere(
                  (e) => e is _MatchEntry && _rowKey(e.match) == key,
                );
                return at < 0 ? null : at;
              },
              itemBuilder: (context, index) {
                final item = _buildEntry(
                  context,
                  entries[index],
                  view: view,
                  selected: selected,
                  selectable: selectable,
                  onResult: onResult,
                );
                return onHold == null
                    ? item
                    : PickerHold(key: item.key, onHold: onHold, child: item);
              },
            ),
          ),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final body = _resolveBody(
      context,
      view: view,
      onRetry: onRetry,
      closePicker: closePicker,
    );
    if (body case _StaticBody(:final child)) return child;
    return CustomScrollView(
      // Another source alone starts at its top.
      key: ValueKey(view.filter),
      controller: controller,
      slivers: slivers(
        context,
        view: view,
        selected: selected,
        onResult: onResult,
        onRetry: onRetry,
        closePicker: closePicker,
        onHold: onHold,
      ),
    );
  }

  static List<_PickerEntry> _entriesOf(AppLocalizations l10n, PickerView view) {
    final entries = <_PickerEntry>[];
    String? heading;
    for (final (:row, :group, :match) in view.rows) {
      final next = row.more
          ? l10n.tagEditLookupMore
          : switch (row.group) {
              SongRowGroup.main => null,
              SongRowGroup.otherVersion => l10n.tagEditLookupOtherVersion,
              SongRowGroup.other => l10n.tagEditLookupOther,
            };
      if (next != heading) {
        heading = next;
        if (next != null) entries.add(_HeadingEntry(next));
      }
      entries.add(_MatchEntry(group, match));
    }
    return entries;
  }

  static Key _rowKey(LyricsMatch match) =>
      ValueKey('${match.candidate.providerId}:${match.candidate.remoteId}');

  static Widget _buildEntry(
    BuildContext context,
    _PickerEntry entry, {
    required PickerView view,
    required ResultRef? selected,
    required bool selectable,
    required void Function(PickerGroup group, LyricsMatch match) onResult,
  }) {
    return switch (entry) {
      _HeadingEntry(:final text) => Semantics(
        header: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            KSpace.x6,
            KSpace.x4,
            KSpace.x4,
            KSpace.x1,
          ),
          child: Text(
            text,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
      _MatchEntry(:final group, :final match) => PickerResultRow(
        key: _rowKey(match),
        candidate: match.candidate,
        sourceName: group.source.name,
        songDuration: view.songDuration,
        selected: selectable && selected == match.candidate.ref,
        onTap: () => onResult(group, match),
      ),
    };
  }
}

/// Calls [onHold] when the user touches, scrolls or focuses what is inside:
/// nothing takes a new order under their eyes or finger.
class PickerHold extends StatelessWidget {
  const PickerHold({super.key, required this.onHold, required this.child});

  final VoidCallback onHold;
  final Widget child;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onFocusChange: (focused) {
      if (focused) onHold();
    },
    child: Listener(
      onPointerDown: (_) => onHold(),
      onPointerSignal: (_) => onHold(),
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (_) {
          onHold();
          return false;
        },
        child: child,
      ),
    ),
  );
}

sealed class _PickerBody {
  const _PickerBody();
}

final class _StaticBody extends _PickerBody {
  const _StaticBody(this.child);
  final Widget child;
}

final class _EntriesBody extends _PickerBody {
  const _EntriesBody(this.card, this.entries);
  final SourceStatusCard? card;
  final List<_PickerEntry> entries;
}

sealed class _PickerEntry {
  const _PickerEntry();
}

final class _HeadingEntry extends _PickerEntry {
  const _HeadingEntry(this.text);
  final String text;
}

final class _MatchEntry extends _PickerEntry {
  const _MatchEntry(this.group, this.match);
  final PickerGroup group;
  final LyricsMatch match;
}
