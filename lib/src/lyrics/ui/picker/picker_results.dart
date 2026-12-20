import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/online/lyrics_match.dart';
import '../../domain/online/online_search_state.dart';
import 'picker_view.dart';
import 'picker_more_cards.dart';
import 'picker_result_row.dart';
import 'picker_source_notes.dart';

/// The results of the picker grouped by source: a group title, then the
/// results, or the source's loading / failure line. After them the card that
/// offers the sources that are off; with nothing to list, the empty state.
class PickerResults extends StatelessWidget {
  const PickerResults({
    super.key,
    required this.view,
    required this.selected,
    required this.onResult,
    required this.onSearchOff,
    required this.closePicker,
    this.controller,
  });

  final PickerView view;

  /// The chosen result of the desktop list; null on the touch shells.
  final ResultRef? selected;
  final void Function(PickerGroup group, LyricsMatch match) onResult;

  /// Asks the sources that are off, now.
  final VoidCallback onSearchOff;
  final bool Function() closePicker;

  /// Optional controller so enclosing layouts (like [KSheetPinnedLayout]) can
  /// preserve scroll position across layout changes.
  final ScrollController? controller;

  static const _listPadding = EdgeInsets.symmetric(vertical: KSpace.x2);

  static bool _hasContent(PickerGroup g) => switch (g.part.phase) {
    SourceSearchPhase.empty => false,
    SourceSearchPhase.results => g.part.matches.isNotEmpty,
    _ => true,
  };

  static _PickerBody _resolveBody(
    BuildContext context, {
    required PickerView view,
    required VoidCallback onSearchOff,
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
    final visible = view.visible;
    if (!visible.any(_hasContent)) {
      return _StaticBody(
        PickerEmpty(
          enabledCount: view.enabledCount,
          pending: view.filter == null ? view.pending : const [],
          onSearchOff: view.filter == null ? onSearchOff : null,
        ),
      );
    }
    return _EntriesBody(_entriesOf(view, visible));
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
    required VoidCallback onSearchOff,
    required bool Function() closePicker,
  }) {
    switch (_resolveBody(context, view: view, onSearchOff: onSearchOff)) {
      case _StaticBody(:final child):
        return [SliverToBoxAdapter(child: child)];
      case _EntriesBody(:final entries):
        final selectable = FormFactor.of(context) == FormFactor.desktop;
        return [
          SliverPadding(
            padding: _listPadding,
            sliver: SliverList.builder(
              itemCount: entries.length,
              itemBuilder: (context, index) => _buildEntry(
                context,
                entries[index],
                view: view,
                selected: selected,
                selectable: selectable,
                onResult: onResult,
                onSearchOff: onSearchOff,
                closePicker: closePicker,
              ),
            ),
          ),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    switch (_resolveBody(context, view: view, onSearchOff: onSearchOff)) {
      case _StaticBody(:final child):
        return child;
      case _EntriesBody(:final entries):
        final selectable = FormFactor.of(context) == FormFactor.desktop;
        return ListView.builder(
          controller: controller,
          padding: _listPadding,
          itemCount: entries.length,
          itemBuilder: (context, index) => _buildEntry(
            context,
            entries[index],
            view: view,
            selected: selected,
            selectable: selectable,
            onResult: onResult,
            onSearchOff: onSearchOff,
            closePicker: closePicker,
          ),
        );
    }
  }

  static List<_PickerEntry> _entriesOf(
    PickerView view,
    List<PickerGroup> visible,
  ) {
    final entries = <_PickerEntry>[];
    for (final g in visible) {
      switch (g.part.phase) {
        case SourceSearchPhase.empty:
          break;
        case SourceSearchPhase.loading:
          entries.add(_LoadingEntry(g));
        case SourceSearchPhase.failed:
        case SourceSearchPhase.needsConfig:
        case SourceSearchPhase.paused:
          entries.add(_FailureEntry(g));
        case SourceSearchPhase.results:
          entries.add(_GroupHeaderEntry(g));
          for (final m in g.part.matches) {
            entries.add(_MatchEntry(g, m));
          }
      }
    }
    final all = view.filter == null;
    if (all && view.pending.isNotEmpty) {
      entries.add(const _MoreCardEntry());
    } else if (all && view.askedOff && !view.searching) {
      entries.add(const _AllAskedEntry());
    }
    return entries;
  }

  static Widget _buildEntry(
    BuildContext context,
    _PickerEntry entry, {
    required PickerView view,
    required ResultRef? selected,
    required bool selectable,
    required void Function(PickerGroup group, LyricsMatch match) onResult,
    required VoidCallback onSearchOff,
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
      _GroupHeaderEntry(:final group) => Semantics(
        header: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            KSpace.x6,
            KSpace.x3,
            KSpace.x6,
            KSpace.x1,
          ),
          child: Text(
            group.off
                ? l10n.lyricsPickerGroupOff(
                    group.source.name,
                    group.part.matches.length,
                  )
                : l10n.lyricsPickerGroup(
                    group.source.name,
                    group.part.matches.length,
                  ),
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
      _MatchEntry(:final group, :final match) => PickerResultRow(
        key: ValueKey(
          '${match.candidate.providerId}:${match.candidate.remoteId}',
        ),
        candidate: match.candidate,
        sourceName: group.source.name,
        sourceOff: group.off,
        songDuration: view.songDuration,
        selected: selectable && selected == match.candidate.ref,
        onTap: () => onResult(group, match),
      ),
      _MoreCardEntry() => PickerMoreCard(
        pending: view.pending,
        onSearch: onSearchOff,
      ),
      _AllAskedEntry() => Padding(
        padding: const EdgeInsets.fromLTRB(
          KSpace.x4,
          KSpace.x3,
          KSpace.x4,
          KSpace.x2,
        ),
        child: Text(
          l10n.lyricsPickerAllAsked,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ),
    };
  }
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

final class _GroupHeaderEntry extends _PickerEntry {
  const _GroupHeaderEntry(this.group);
  final PickerGroup group;
}

final class _MatchEntry extends _PickerEntry {
  const _MatchEntry(this.group, this.match);
  final PickerGroup group;
  final LyricsMatch match;
}

final class _MoreCardEntry extends _PickerEntry {
  const _MoreCardEntry();
}

final class _AllAskedEntry extends _PickerEntry {
  const _AllAskedEntry();
}
