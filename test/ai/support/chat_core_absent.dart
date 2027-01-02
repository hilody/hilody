import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:hilody/hilody.dart';
import 'package:hilody/src/ai/state/chat_core_provider.dart';

/// The app's own wiring in a build without a chat engine.
List<Override> withoutChatEngine() => [
  chatCoreProvider.overrideWithValue(null),
  chatHostOverride,
  askAiEntryOverride,
  chatPluginsUsableOverride,
  webPluginsUsableOverride,
];

/// The two layouts of the app, by window width.
const shellWidths = {'phone': 400.0, 'desktop': 1280.0};
