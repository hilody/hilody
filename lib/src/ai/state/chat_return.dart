import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Where Back from a settings page opened inside the phone chat leads: the
/// page the chat covered, then the chat itself again.
class ChatReturn {
  const ChatReturn({required this.settingsPath, required this.underLocation});

  /// Path of the settings page the chat opened. Back applies at exactly this
  /// page; pages pushed above it pop to it first.
  final String settingsPath;

  /// Location of the page the chat was opened over.
  final String underLocation;
}

/// The pending return to the phone chat, or null (no chat to go back to).
final chatReturnProvider = NotifierProvider<ChatReturnNotifier, ChatReturn?>(
  ChatReturnNotifier.new,
);

class ChatReturnNotifier extends Notifier<ChatReturn?> {
  @override
  ChatReturn? build() => null;

  void set(ChatReturn value) => state = value;

  void clear() => state = null;
}
