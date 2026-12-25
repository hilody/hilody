import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../extension/state/extension_providers.dart';
import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/state/cloud/cloud_accounts_providers.dart';
import '../../../online/ui/cloud/accounts/account_form_page.dart';
import '../../../online/ui/cloud/accounts/account_row.dart';
import '../../../online/ui/cloud/cloud_kind_sheet.dart';
import '../../../online/ui/cloud/cloud_kinds.dart';
import '../state/first_run_gate.dart';

class CloudSection extends ConsumerStatefulWidget {
  const CloudSection({super.key});
  @override
  ConsumerState<CloudSection> createState() => _CloudSectionState();
}

class _CloudSectionState extends ConsumerState<CloudSection> {
  final anchor = GlobalKey();
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final rows = ref.watch(cloudAccountsProvider).value;
    return SetupSection(
      title: Text(l.cloudTitle),
      subtitle: Text(l.cloudSetupHint),
      children: [
        if (rows != null)
          // An empty row would still take the rounded corners of the card.
          for (final a in rows)
            if (cloudKindOf(ref.read(extensionRegistryProvider), a.kind) !=
                null)
              CloudAccountRow(account: a),
        SetupRowFrame(
          key: anchor,
          leading: const Icon(KIcons.cloudAdd),
          title: Text(l.cloudConnect),
          onTap: () async {
            final kind = await showCloudKindSheet(context, anchor);
            if (kind != null && context.mounted) {
              context.push(
                firstRunPath,
                extra: CloudAccountFormPage(
                  kind: kind,
                  setupPath: firstRunPath,
                ),
              );
            }
          },
        ),
      ],
    );
  }
}
