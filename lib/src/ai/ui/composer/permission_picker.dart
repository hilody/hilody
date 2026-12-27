import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/permission.dart';

/// The glyph of a permission level: an eye, a shield, a bolt.
IconData permissionIcon(AiPermission permission) => switch (permission) {
  AiPermission.readOnly => KIcons.eye,
  // The shield glyph; hilody_ui has no name for this use yet.
  AiPermission.ask => KIcons.clipping,
  AiPermission.auto => KIcons.bolt,
};

String permissionName(AppLocalizations l10n, AiPermission permission) =>
    switch (permission) {
      AiPermission.readOnly => l10n.aiChatPermissionReadOnly,
      AiPermission.ask => l10n.aiChatPermissionAsk,
      AiPermission.auto => l10n.aiChatPermissionAuto,
    };

String permissionDescription(AppLocalizations l10n, AiPermission permission) =>
    switch (permission) {
      AiPermission.readOnly => l10n.aiChatPermissionReadOnlyHint,
      AiPermission.ask => l10n.aiChatPermissionAskHint,
      AiPermission.auto => l10n.aiChatPermissionAutoHint,
    };
