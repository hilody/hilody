import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../online_root/online_root_header.dart';
import '../cloud_kinds.dart';

/// Root frame for a cloud kind page: single-line title ([CloudKind.shortTitle])
/// and the kind's own icon button on the right to open the source sheet, with
/// no search icon and no shell actions.
class CloudPageHeader extends StatelessWidget {
  const CloudPageHeader({
    super.key,
    required this.kind,
    required this.onSources,
    required this.sourcesFocus,
    required this.child,
  });

  final CloudKind kind;
  final VoidCallback onSources;
  final FocusNode sourcesFocus;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final label = l10n.cloudSourceButton(kind.title(context));
    return OnlineRootFrame(
      title: kind.shortTitle(context),
      actions: [
        KIconButton(
          icon: kind.icon,
          tooltip: label,
          semanticLabel: label,
          focusNode: sourcesFocus,
          onPressed: onSources,
        ),
      ],
      child: child,
    );
  }
}
