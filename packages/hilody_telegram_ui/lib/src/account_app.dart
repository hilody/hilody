import 'package:hilody_telegram/hilody_telegram.dart';

import 'account_strings.dart';

/// The account a sign-in ended in. With [existing] it was already added:
/// nothing was added.
typedef SavedTelegramAccount = ({String uid, String name, bool existing});

/// What the sign-in pages of an account need from the app. Every method may be
/// called after the page that asked has gone, so none of them may depend on its
/// context.
///
/// A phone number, a code, a password and a QR link never reach the app: only
/// the session of the sign-in does.
abstract interface class TelegramAccountApp {
  /// The one source object the app registered: it holds the connections.
  TelegramSource get source;

  /// Whether the device keyring can be written, asked before anything is typed.
  Future<bool> keyringWorks();

  /// Saves a new account named [name] with the session [auth]. A session that
  /// is not kept (the account is there already, or this throws) must be signed
  /// out. Throws a [SourceError], with `loginStoreUnavailable` for the keyring.
  Future<SavedTelegramAccount> addAccount(
    Map<String, Object?> auth,
    String name,
  );

  /// Gives account [uid] the new session [auth]. False when it is the session
  /// of somebody else; it is then signed out. Throws as [addAccount].
  Future<bool> signInAgain(String uid, Map<String, Object?> auth);

  /// Opens a `https` link outside the app.
  Future<void> openLink(Uri url);

  /// Blocks screenshots while true (Android); nothing elsewhere.
  Future<void> secureScreen(bool secure);

  /// A short message (SnackBar) that stays when the page is left. [message] is
  /// given the strings of the app's language.
  void say(String Function(TelegramStrings strings) message);
}
