import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/state/store_ops.dart' show pluginIconProvider;
import '../../state/song_lookup/song_lookup_providers.dart';
import 'song_lookup_model.dart';

/// A source's plugin icon, or its initial.
class SongSourceAvatar extends ConsumerWidget {
  const SongSourceAvatar(this.id, this.name, {super.key, required this.size});

  final String id;
  final String name;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) => KSourceAvatar(
    label: name,
    size: size,
    imageBytes: ref.watch(pluginIconProvider(id)).value,
  );
}

/// "Nguồn tìm kiếm" over the lookup sheet: which source the list shows, and
/// the sources that are off, each asked only with its own button.
Future<void> showSongSourcesSheet(
  BuildContext context,
  SongLookupModel model,
) => showKSheet<void>(
  context,
  stacked: true,
  maxWidth: 400,
  builder: (context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) => _SongSources(model),
  ),
);

class _SongSources extends StatelessWidget {
  const _SongSources(this.model);

  final SongLookupModel model;

  int _count(String id) => model.results.of(id).length;

  String _line(AppLocalizations l10n, String id) {
    if (model.pending(id)) return l10n.tagEditLookupSearching;
    final count = _count(id);
    if (count > 0) return l10n.lyricsPickerSourcesResults(count);
    return switch (model.states[id]) {
      SongSourceDone(result: SongLookupServerBusy() || SongLookupAppBusy()) =>
        l10n.tagEditLookupBusyShort,
      SongSourceDone(
        result: SongLookupNoConnection() ||
            SongLookupPluginFailed() ||
            SongLookupPluginRemoved() ||
            SongLookupPluginUpdated(),
      ) =>
        l10n.tagEditLookupFailedShort,
      _ => l10n.lyricsPickerSourcesNone,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final quiet = theme.colorScheme.onSurfaceVariant;
    final sources = model.sources.values.toList();

    void choose(String? id) {
      model.filter = id;
      Navigator.of(context).pop();
    }

    Widget avatar(String id) =>
        SongSourceAvatar(id, model.name(id), size: KIconSize.md);

    Widget choice(String id) => SelectionRow(
      leading: avatar(id),
      title: Text(model.name(id)),
      subtitle: Text(_line(l10n, id)),
      enabled: _count(id) > 0,
      selected: model.filter == id,
      onTap: () => choose(id),
    );

    final off = [
      for (final s in sources)
        if (!s.enabled) s,
    ];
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
                child: Semantics(
                  header: true,
                  child: Text(
                    l10n.lyricsPickerSourcesTitle,
                    style: pickerTitleStyle(theme.textTheme),
                  ),
                ),
              ),
              if (FormFactor.of(context) == FormFactor.desktop)
                KIconButton(
                  icon: KIcons.close,
                  tooltip: l10n.tagEditLookupClose,
                  padding: const EdgeInsets.all(KSpace.x3),
                  onPressed: () => Navigator.of(context).pop(),
                ),
            ],
          ),
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: KSpace.x2),
            children: [
              SelectionRow(
                leading: const Icon(KIcons.selectAll),
                title: Text(l10n.lyricsPickerSourcesAll),
                subtitle: Text(
                  l10n.lyricsPickerSourcesResults(model.results.rows.length),
                ),
                selected: model.filter == null,
                onTap: () => choose(null),
              ),
              for (final s in sources)
                if (s.enabled) choice(s.id),
              if (off.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    KSpace.x6,
                    KSpace.x3,
                    KSpace.x6,
                    0,
                  ),
                  child: Semantics(
                    header: true,
                    child: Text(
                      l10n.lyricsPickerSourcesOff,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: quiet,
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    KSpace.x6,
                    0,
                    KSpace.x6,
                    KSpace.x2,
                  ),
                  child: Text(
                    l10n.lyricsPickerSourcesOffCaption,
                    style: theme.textTheme.bodySmall?.copyWith(color: quiet),
                  ),
                ),
                for (final s in off)
                  // Asked and answered: a choice like the others.
                  if (model.states[s.id] is SongSourceDone)
                    choice(s.id)
                  else
                    KListRow(
                      leading: avatar(s.id),
                      title: Text(s.name),
                      subtitle: Text(
                        model.pending(s.id)
                            ? l10n.tagEditLookupSearching
                            : l10n.lyricsPickerSourcesNotAsked,
                      ),
                      trailing: model.pending(s.id)
                          ? null
                          : KModalButton(
                              label: l10n.lyricsPickerMoreAction,
                              emphasis: KModalEmphasis.tonal,
                              onPressed: () => model.round.ask(s.id),
                            ),
                    ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
