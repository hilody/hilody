import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/state/store_ops.dart' show pluginIconProvider;
import 'song_info_button_row.dart';
import 'song_info_row_actions.dart';
import 'song_info_spec.dart';

/// The Plugin row of an online song: the plugin's icon (20) and its name, a
/// link to its page. A removed plugin has a grey tile, its name as plain text
/// and a warning; a plugin of no known name says "unknown".
class SongInfoSourceRow extends ConsumerWidget {
  const SongInfoSourceRow({
    super.key,
    required this.spec,
    required this.actions,
  });

  final InfoRowSpec spec;
  final SongInfoRowActions actions;

  static const double _tile = 20;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final name = spec.value;
    final link = spec.links.isEmpty ? null : spec.links.first;
    final Widget tile = spec.gone
        ? const _GoneTile()
        : KSourceAvatar(
            label: name ?? '',
            size: _tile,
            imageBytes: ref.watch(pluginIconProvider(spec.installId!)).value,
          );
    final Widget text;
    if (link != null) {
      text = KTextLink(
        text: link.text,
        semanticLabel: link.semanticLabel,
        overflow: KTextLinkOverflow.wrap,
        onTap: () => actions.openLink(link),
      );
    } else if (name != null) {
      text = Text(
        name,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w500,
        ),
      );
    } else {
      text = Text(
        l10n.libraryInfoUnknown,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontStyle: FontStyle.italic,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      );
    }
    return KInfoRow(
      label: spec.label,
      valueWidget: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              tile,
              const KGap(KSpace.x2),
              Flexible(child: text),
            ],
          ),
          if (spec.gone)
            Padding(
              padding: const EdgeInsets.only(top: KSpace.x1),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    KIcons.warning,
                    size: KIconSize.xs,
                    color: theme.colorScheme.error,
                  ),
                  const KGap(KSpace.x1),
                  Flexible(
                    child: Text(
                      l10n.libraryRowPluginGone,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The grey tile of a removed plugin: an extension icon, no picture.
class _GoneTile extends StatelessWidget {
  const _GoneTile();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: SongInfoSourceRow._tile,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.outlineVariant,
            borderRadius: BorderRadius.circular(SongInfoSourceRow._tile / 4),
          ),
          child: Icon(
            KIcons.extension,
            size: KIconSize.xs,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// The Link row of an online song: the web link as text that wraps anywhere,
/// with "copy link" and "open on {plugin}" buttons. Same layout as the path
/// row. It works for a removed plugin too: it is a plain web link.
class SongInfoWebLinkRow extends StatelessWidget {
  const SongInfoWebLinkRow({
    super.key,
    required this.spec,
    required this.actions,
  });

  final InfoRowSpec spec;
  final SongInfoRowActions actions;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final url = spec.value!;
    return songInfoButtonRow(
      context,
      label: spec.label,
      value: songInfoLongValue(context, url),
      buttons: [
        KIconButton(
          tooltip: l10n.onlineMenuCopyLink,
          icon: KIcons.copy,
          size: KIconSize.sm,
          onPressed: () => actions.copyLink(url),
        ),
        KIconButton(
          tooltip: spec.openLabel ?? l10n.onlineOpenLink,
          icon: KIcons.openInNew,
          size: KIconSize.sm,
          onPressed: () => actions.openWeb(url),
        ),
      ],
    );
  }
}
