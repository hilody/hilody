import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/domain/song_lookup/song_rows.dart';
import '../../domain/online/lyrics_match.dart';
import '../../domain/online/online_search_state.dart';
import 'picker_view.dart';
import 'picker_more_cards.dart';
import 'picker_result_row.dart';
import 'picker_source_notes.dart';

/// The results of every source in one list, a title where the group changes,
/// then the loading / failure line of each source; with nothing to list, the
/// empty state.
class PickerResults extends StatelessWidget {
  const PickerResults({
    super.key,
    required this.view,
    required this.selected,
    required this.onResult,
    required this.closePicker,
    this.controller,
    this.onHold,
  });

  final PickerView view;

  /// The chosen result of the desktop list; null on the touch shells.
  final ResultRef? selected;
  final void Function(PickerGroup group, LyricsMatch match) onResult;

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
    if (entries.isEmpty) {
      return _StaticBody(PickerEmpty(sourceCount: view.sourceCount));
    }
    return _EntriesBody(entries);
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
    required bool Function() closePicker,
    VoidCallback? onHold,
  }) {
    switch (_resolveBody(context, view: view)) {
      case _StaticBody(:final child):
        return [SliverToBoxAdapter(child: child)];
      case _EntriesBody(:final entries):
        final selectable = FormFactor.of(context) == FormFactor.desktop;
        return [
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
                  closePicker: closePicker,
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
    final body = _resolveBody(context, view: view);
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
    for (final g in view.visible) {
      switch (g.part.phase) {
        case SourceSearchPhase.empty:
        case SourceSearchPhase.results:
          break;
        case SourceSearchPhase.loading:
          entries.add(_LoadingEntry(g));
        case SourceSearchPhase.failed:
        case SourceSearchPhase.needsConfig:
        case SourceSearchPhase.paused:
          entries.add(_FailureEntry(g));
      }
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
    required bool Function() closePicker,
  }) {
    final l10n = AppLocalizations.of(context);
    return switch (entry) {
      _LoadingEntry(:final group) => PickerLoadingNote(
        label: l10n.lyricsPickerSearching(group.source.name),
      ),
      _FailureEntry(:final group) => PickerFailureNote(
        sourceId: group.source.id,
        name: group.source.name,
        part: group.part,
        closePicker: closePicker,
      ),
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
  const _EntriesBody(this.entries);
  final List<_PickerEntry> entries;
}

sealed class _PickerEntry {
  const _PickerEntry();
}

final class _LoadingEntry extends _PickerEntry {
  const _LoadingEntry(this.group);
  final PickerGroup group;
}

final class _FailureEntry extends _PickerEntry {
  const _FailureEntry(this.group);
  final PickerGroup group;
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
