/// What the account page of the app shows for a Telegram account. The counts,
/// the rows and the dialogs shared with other sources stay the app's.
library;

import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'account_strings.dart';

/// The session no longer works.
class TelegramSignInNotice extends StatelessWidget {
  const TelegramSignInNotice({super.key, required this.onSignIn});

  /// Opens [TelegramSignInPage] for this account.
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) {
    final s = TelegramStrings.of(context);
    return KInlineNotice(
      icon: KIcons.warning,
      tone: KInlineNoticeTone.errorFilled,
      title: s.authTitle,
      message: s.needSignInBody,
      actionLabel: s.signInAgain,
      onAction: onSignIn,
    );
  }
}

/// The keyring cannot be read: try again, or sign in again if it is broken.
class TelegramKeyringNotice extends StatelessWidget {
  const TelegramKeyringNotice({
    super.key,
    required this.onRetry,
    required this.onSignIn,
  });

  final VoidCallback onRetry;

  /// Opens [TelegramSignInPage] for this account.
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) {
    final s = TelegramStrings.of(context);
    return KInlineNotice(
      icon: KIcons.lockClosed,
      tone: KInlineNoticeTone.errorFilled,
      title: s.keyringTitle,
      message: s.keyringLockedBody,
      actionLabel: s.retry,
      onAction: onRetry,
      secondaryActionLabel: s.signInAgain,
      onSecondaryAction: onSignIn,
    );
  }
}

/// Asks before a channel or group leaves the Library. [browsable]: its page
/// under Online can be opened now.
Future<bool> confirmRemoveTelegramFolder(
  BuildContext context,
  String name, {
  required bool browsable,
}) {
  final s = TelegramStrings.of(context);
  return confirmAction(
    context,
    title: s.removeTitle(name),
    message: s.removeBody,
    details: Text(
      browsable ? '${s.channelsStay} ${s.stillBrowsable}' : s.channelsStay,
    ),
    confirmLabel: s.remove,
    cancelLabel: s.cancel,
    destructive: true,
  );
}
