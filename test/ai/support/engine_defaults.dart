import 'package:hilody/src/ai/domain/hilody_chat_core.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool_registry.dart';
import 'package:hilody/src/ai/domain/tools/read_tools.dart';
import 'package:hilody/src/ai/domain/tools/write_tools.dart';

/// The app's own engine and tools, for a `ChatHarness` that runs real turns.
const engineCore = HilodyChatCore();
final engineTools = <AiToolProvider>[readToolProvider, writeToolProvider];
