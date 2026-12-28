import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Path of the phone's chat page.
const String chatPath = '/chat';

/// What the chat needs from the app around it. The shell implements it (the
/// chat never imports `shell/` or `screens/`): on desktop the chat is the
/// shell's right panel, on the phone it is a page on the root navigator.
abstract interface class ChatHost {
  /// The chat is shown in the desktop right panel (else as the phone page).
  bool get isPanel;

  /// The chat's mark in the shell's round button: the phone's chat page wears
  /// it while it grows out of there.
  Widget get buttonIcon;

  /// Where the phone's chat page shrinks into as it leaves, in the whole app;
  /// null and it slides down. Asked while the page is popped.
  Rect? placeToShrinkInto();

  /// Closes the panel, or pops the page; the phone's chat then waits in the
  /// shell's round button.
  void close();

  /// Shows the queue. Desktop swaps the shared right panel to the queue (the
  /// chat keeps its state); the phone opens the queue sheet over the chat.
  void openQueue();

  /// Goes to [location] (a settings page, the plugin store). The phone page
  /// closes first so the destination is not hidden under it.
  void openSettings(String location);
}

/// The app's [ChatHost]; the app overrides it (`lib/hilody.dart`).
final chatHostProvider = Provider<ChatHost>(
  (ref) => throw StateError('chatHostProvider must be overridden by the app'),
);
