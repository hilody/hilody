import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/ui/browse/library_list_scaffold.dart';
import '../cloud_kinds.dart';

/// Search bar + plain account switcher icon button under the cloud page header.
class CloudSearchField extends StatelessWidget {
  const CloudSearchField({
    super.key,
    required this.kind,
    required this.accountName,
    required this.controller,
    required this.accountButtonKey,
    required this.onChanged,
    required this.onOpenAccounts,
    this.enabled = true,
    this.folderName,
  });

  final CloudKind kind;
  final String accountName;
  final TextEditingController controller;
  final GlobalKey accountButtonKey;
  final ValueChanged<String> onChanged;
  final VoidCallback onOpenAccounts;
  final bool enabled;

  /// The open folder, when the search stays in it.
  final String? folderName;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final mobile = FormFactor.of(context) == FormFactor.mobile;
    final gutter = libraryGutter(context);
    final accountLabel = l10n.cloudAccountButtonLabel(
      kind.shortTitle(context),
      accountName,
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, KSpace.x1, gutter, KSpace.x2),
      child: Row(
        children: [
          Expanded(
            child: KFilterField(
              controller: controller,
              hint: switch (folderName) {
                final folder? => l10n.cloudSearchFolderHint(folder),
                null => l10n.cloudSearchHint(accountName),
              },
              closeTooltip: l10n.cloudSearchClear,
              persistent: true,
              autofocus: false,
              enabled: enabled,
              onClose: () {},
              onChanged: onChanged,
            ),
          ),
          const KGap(KSpace.x2),
          KIconButton(
            key: accountButtonKey,
            icon: KIcons.personSettings,
            tooltip: accountLabel,
            semanticLabel: accountLabel,
            padding: EdgeInsets.symmetric(
              horizontal: KSpace.x2,
              vertical: mobile ? KSpace.x3 : KSpace.x2,
            ),
            onPressed: onOpenAccounts,
          ),
        ],
      ),
    );
  }
}
