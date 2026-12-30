import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/chat_core.dart';
import '../domain/hilody_chat_core.dart';

/// The chat engine; null in a build without one.
final chatCoreProvider = Provider<ChatCore?>((_) => const HilodyChatCore());
