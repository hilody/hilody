import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../online/state/link/link_targets_provider.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../common/plugin_icon.dart';
import 'web_page_pill.dart';

/// The plugin and the address to open inside the app.
typedef WebPageExit = ({String installId, String url});

/// 🧩: lit when an installed plugin can open [url]. One plugin of this site
/// takes it straight away; several, or one of another site, are listed first.
class OpenInAppButton extends ConsumerStatefulWidget {
  const OpenInAppButton({
    super.key,
    required this.openerId,
    required this.url,
    required this.onPick,
  });

  /// The install whose page was opened; listed first.
  final String openerId;

  /// The address on screen; null while the page loads or has failed.
  final Uri? url;
  final ValueChanged<WebPageExit> onPick;

  /// How long the address must stay before the plugins are asked about it.
  static const settle = Duration(milliseconds: 300);

  @override
  ConsumerState<OpenInAppButton> createState() => _OpenInAppButtonState();
}

class _OpenInAppButtonState extends ConsumerState<OpenInAppButton> {
  Timer? _timer;
  String? _settled;
  var _choosing = false;

  @override
  void initState() {
    super.initState();
    _wait();
  }

  @override
  void didUpdateWidget(OpenInAppButton old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) _wait();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _wait() {
    _timer?.cancel();
    _settled = null;
    final url = widget.url?.toString();
    if (url == null) return;
    _timer = Timer(OpenInAppButton.settle, () {
      if (mounted) setState(() => _settled = url);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final url = _settled;
    final targets = url == null
        ? const <LinkTarget>[]
        : ref
                  .watch(
                    linkTargetsProvider((url: url, openerId: widget.openerId)),
                  )
                  .value ??
              const <LinkTarget>[];
    final usable = [
      for (final target in targets)
        if (!target.locked) target,
    ];
    final tooltip = usable.isNotEmpty
        ? l10n.pluginsWebOpenInHilody
        : targets.isNotEmpty
        ? l10n.pluginsWebSourceLocked
        : l10n.pluginsWebCannotOpen;
    return KIconButton(
      icon: KIcons.extension,
      tooltip: tooltip,
      padding: WebPagePill.buttonPadding,
      onPressed: url == null || usable.isEmpty
          ? null
          : () => unawaited(_open(url, usable)),
    );
  }

  Future<void> _open(String url, List<LinkTarget> targets) async {
    if (_choosing) return;
    if (targets.length == 1 && targets.single.ownSite) {
      widget.onPick((installId: targets.single.installId, url: url));
      return;
    }
    _choosing = true;
    final installId = await showKSheet<String>(
      context,
      builder: (_) => _PluginChoices(targets: targets),
    );
    _choosing = false;
    if (installId != null && mounted) {
      widget.onPick((installId: installId, url: url));
    }
  }
}

/// "Mở bằng plugin nào?": icon, name, author and version of each.
class _PluginChoices extends ConsumerWidget {
  const _PluginChoices({required this.targets});

  final List<LinkTarget> targets;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final rows = ref.watch(installedPluginsProvider).value ?? const [];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            KSpace.x6,
            KSpace.x2,
            KSpace.x6,
            KSpace.x2,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                namesRoute: true,
                child: Text(
                  l10n.pluginsWebPickTitle,
                  style: theme.textTheme.titleLarge,
                ),
              ),
              Text(
                l10n.pluginsWebPickCaption(targets.length),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: KSpace.x4),
            children: [
              for (final target in targets)
                for (final row in rows.where(
                  (r) => r.installId == target.installId,
                ))
                  SelectionRow.action(
                    leading: PluginIcon(
                      installId: target.installId,
                      kind: PluginKind.streaming,
                      dimension: KIconSize.xl,
                    ),
                    title: Text(target.name),
                    subtitle: Text(
                      l10n.pluginsPageByline(switch (row.author ?? '') {
                        '' => l10n.pluginsAuthorUnknown,
                        final author => l10n.pluginsPkgAuthorDeclared(author),
                      }, row.version),
                    ),
                    opensMore: true,
                    onTap: () => Navigator.of(context).pop(target.installId),
                  ),
            ],
          ),
        ),
      ],
    );
  }
}
