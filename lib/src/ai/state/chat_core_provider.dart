import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/chat_core.dart';

/// The chat engine, registered by an extension; null in a build without one.
final chatCoreProvider = Provider<ChatCore?>((_) => null);
