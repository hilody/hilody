import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether `web` plugins have anything to run them. The app turns it off
/// while the assistant has no web search tool, which this module cannot see
/// itself.
final webPluginsUsableProvider = Provider<bool>((_) => true);
