import '../../../l10n/gen/app_localizations.dart';
import '../state/minimised_items.dart';

/// What a minimised thing is called.
String minimisedName(AppLocalizations l10n, MinimisedItem item) =>
    item.name ?? l10n.appAiChat;
