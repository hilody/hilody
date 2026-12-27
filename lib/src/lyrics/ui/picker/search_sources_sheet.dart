import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/track_id.dart';
import '../../state/online/lyrics_sources_provider.dart';
import 'picker_controller.dart';
import 'picker_view.dart';
import 'search_sources_rows.dart';

/// Opens "Nguồn tìm kiếm" over the picker: which source the list shows. A
/// bottom sheet on the touch shells, a dialog from 600 dp.
Future<void> showSearchSourcesSheet(BuildContext context, TrackId trackId) =>
    showKSheet<void>(
      context,
      useRootNavigator: true,
      stacked: true,
      builder: (_) => SearchSourcesSheet(trackId: trackId),
    );

/// "Tất cả nguồn" and every source with its result count. Choosing a row sets
/// the picker's filter and closes the sheet.
class SearchSourcesSheet extends ConsumerWidget {
  const SearchSourcesSheet({super.key, required this.trackId});

  final TrackId trackId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final view = ref.watch(pickerViewProvider(trackId));
    final sources = ref.watch(lyricsSourcesProvider);
    final controller = ref.read(pickerControllerProvider(trackId).notifier);
    final text = Theme.of(context).textTheme;
    final byId = {for (final g in view.groups) g.source.id: g.part};
    int count(String id) => byId[id]?.matches.length ?? 0;
    final total = view.groups.fold<int>(0, (n, g) => n + count(g.source.id));

    void choose(String? id) {
      controller.setFilter(id);
      Navigator.of(context).pop();
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            KSpace.x6,
            KSpace.x2,
            KSpace.x2,
            KSpace.x2,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  l10n.lyricsPickerSourcesTitle,
                  style: pickerTitleStyle(text),
                ),
              ),
              if (FormFactor.of(context) == FormFactor.desktop)
                KIconButton(
                  icon: KIcons.close,
                  tooltip: l10n.lyricsModalClose,
                  padding: const EdgeInsets.all(KSpace.x3),
                  onPressed: () => Navigator.of(context).pop(),
                ),
            ],
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SelectionRow(
                  leading: const Icon(KIcons.selectAll),
                  title: Text(l10n.lyricsPickerSourcesAll),
                  subtitle: Text(l10n.lyricsPickerSourcesResults(total)),
                  selected: view.filter == null,
                  onTap: () => choose(null),
                ),
                for (final s in sources)
                  SourceChoiceRow(
                    source: s,
                    part: byId[s.id],
                    count: count(s.id),
                    selected: view.filter == s.id,
                    onTap: () => choose(s.id),
                  ),
                const KGap(KSpace.x2),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
