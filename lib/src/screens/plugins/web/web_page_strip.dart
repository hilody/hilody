import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../common/plugin_icon.dart';

/// The content of the minimised web page: icon of the plugin that opened it,
/// page name, host, ✕. The strip around it speaks for the texts.
class WebPageStrip extends StatelessWidget {
  const WebPageStrip({
    super.key,
    required this.installId,
    required this.title,
    required this.detail,
    required this.detailIsHost,
    required this.onClose,
  });

  static const double _icon = 28;

  final String installId;
  final String title;

  /// The host, or how to load a dead page again; null when [title] says it.
  final String? detail;
  final bool detailIsHost;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: KSpace.x3),
      child: Row(
        spacing: KSpace.x3,
        children: [
          Expanded(
            child: ExcludeSemantics(
              child: Row(
                spacing: KSpace.x3,
                children: [
                  PluginIcon(
                    installId: installId,
                    kind: PluginKind.streaming,
                    dimension: _icon,
                  ),
                  Expanded(
                    child: KKeptDetailLine(
                      title,
                      detail: detail,
                      keepDetailEnd: detailIsHost,
                    ),
                  ),
                ],
              ),
            ),
          ),
          KIconButton(
            icon: KIcons.close,
            tooltip: AppLocalizations.of(context).pluginsWebCloseStrip,
            onPressed: onClose,
          ),
        ],
      ),
    );
  }
}
