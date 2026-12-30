import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/covers/source_mark.dart';
import '../../domain/online/lyrics_source.dart';
import '../../domain/online/online_search_state.dart';
import '../online/online_source_providers.dart';
import 'picker_source_notes.dart';

/// The line under a source's name: what it is doing or why it has no results
/// (loading, failed, needs setup, paused), else its result count. There is no
/// retry here; a new search asks it again.
String _subtitle(
  BuildContext context,
  LyricsSource source,
  SourceSearch? part,
  int count,
) {
  final l10n = AppLocalizations.of(context);
  return switch (part?.phase) {
    SourceSearchPhase.loading => l10n.lyricsPickerSearching(source.name),
    SourceSearchPhase.failed ||
    SourceSearchPhase.needsConfig ||
    SourceSearchPhase.paused => pickerFailureMessage(
      context,
      part!,
      source.name,
    ),
    _ when count > 0 => l10n.lyricsPickerSourcesResults(count),
    _ => l10n.lyricsPickerSourcesNone,
  };
}

/// A source in "Nguồn tìm kiếm": a choice with its result count,
/// dimmed and not a choice while it has no results.
class SourceChoiceRow extends ConsumerWidget {
  const SourceChoiceRow({
    super.key,
    required this.source,
    required this.part,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final LyricsSource source;

  /// How far the source's part of this search has come; null before a search.
  final SourceSearch? part;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SelectionRow(
      leading: SourceMark.plugin(
        source.id,
        source.name,
        size: KIconSize.md,
        removed: ref.watch(onlineSourceRemovedProvider(source.id)),
      ),
      title: Text(source.name),
      subtitle: Text(_subtitle(context, source, part, count)),
      enabled: count > 0,
      selected: selected,
      onTap: onTap,
    );
  }
}
