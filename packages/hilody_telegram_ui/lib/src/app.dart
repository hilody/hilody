import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_telegram/hilody_telegram.dart';

import 'strings.dart';

/// The account a sign-in ended in. With [existing] the bot was already added:
/// nothing was added.
typedef SavedBot = ({String uid, String name, bool existing});

/// What the pages need from the app. Every method may be called after the page
/// that asked has gone, so none of them may depend on its context.
///
/// A token never reaches the app: only the session of the sign-in does.
abstract interface class TelegramBotApp {
  /// The one source object the app registered: it holds the connections.
  TelegramBotSource get source;

  /// Whether the device keyring can be written, asked before a token is.
  Future<bool> keyringWorks();

  /// Saves a new account named [name] with the session [auth]. A session that
  /// is not kept (the bot is there already, or this throws) must be signed out.
  /// Throws a [SourceError], with `loginStoreUnavailable` for the keyring.
  Future<SavedBot> addAccount(Map<String, Object?> auth, String name);

  /// Gives account [uid] the new session [auth]. False when it is the session of
  /// another bot; it is then signed out. Throws as [addAccount].
  Future<bool> signInAgain(String uid, Map<String, Object?> auth);

  /// Removes an account added a moment ago and replaced by another bot.
  Future<void> removeAccount(String uid);

  /// Runs [body] on the connection account [uid] plays through; the token is
  /// cancelled when the account is removed or signs in again.
  Future<Result<T, SourceError>> withAccount<T>(
    String uid,
    Future<Result<T, SourceError>> Function(
      StorageProvider provider,
      CancelToken cancel,
    )
    body,
  );

  /// Whether [folderKey] of account [uid] is in the Library.
  Future<bool> hasFolder(String uid, String folderKey);

  /// Adds the folder to the Library under [name]; adding one that is there
  /// does nothing.
  Future<void> addFolder(String uid, String folderKey, String name);

  /// Opens a `https` link outside the app.
  Future<void> openLink(Uri url);

  Future<void> copy(String text);

  /// Blocks screenshots while true (Android); nothing elsewhere.
  Future<void> secureScreen(bool secure);

  /// A short message (SnackBar) that stays when the page is left. [message] is
  /// given the strings of the app's language.
  void say(String Function(BotStrings strings) message);
}
