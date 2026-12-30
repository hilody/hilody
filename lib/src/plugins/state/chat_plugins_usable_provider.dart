import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether `ai-chat` plugins have anything to run them. The app turns it off
/// in a build without a chat engine, which this module cannot see itself.
final chatPluginsUsableProvider = Provider<bool>((_) => true);
