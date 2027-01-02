import 'package:hilody/src/ai/domain/settings/tool_groups.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool_registry.dart';
import 'package:hilody/src/ai/domain/tools/tool_env.dart';

/// A tool with the name, group and risk of one of the app's tools. It does
/// nothing.
class StandInTool extends AiTool {
  const StandInTool(this.name, this.group, [this.risk = ToolRisk.read]);

  @override
  final String name;
  @override
  final AiToolGroup group;
  @override
  final ToolRisk risk;

  @override
  String get description => 'stand-in $name';

  @override
  Map<String, Object?> get parameters => const {
    'type': 'object',
    'properties': <String, Object?>{},
  };

  @override
  Future<ToolOutcome> call(Map<String, Object?> args, ToolEnv env) async =>
      const ToolOutcome.ok('{}');
}

const standInToolProvider = BuiltinToolProvider([
  StandInTool('get_now_playing', AiToolGroup.nowPlaying),
  StandInTool('get_queue', AiToolGroup.queue),
  StandInTool('search_library', AiToolGroup.librarySearch),
  StandInTool('get_library_overview', AiToolGroup.librarySearch),
  StandInTool('get_lyrics', AiToolGroup.lyrics),
  StandInTool('get_track_info', AiToolGroup.trackInfo),
  StandInTool('get_listening_stats', AiToolGroup.listeningStats),
  StandInTool('list_playlists', AiToolGroup.playlists),
  StandInTool('get_playlist_tracks', AiToolGroup.playlists),
  StandInTool('list_sources', AiToolGroup.onlineSources),
  StandInTool('search_source', AiToolGroup.onlineSources),
  StandInTool('browse_source', AiToolGroup.onlineSources),
  StandInTool('play_tracks', AiToolGroup.playControl, ToolRisk.write),
  StandInTool('queue_tracks', AiToolGroup.queueEdit, ToolRisk.write),
  StandInTool('remove_from_queue', AiToolGroup.queueEdit, ToolRisk.write),
  StandInTool('create_playlist', AiToolGroup.playlistCreate, ToolRisk.write),
  StandInTool('add_to_playlist', AiToolGroup.playlistEdit, ToolRisk.write),
  StandInTool('remove_from_playlist', AiToolGroup.playlistEdit, ToolRisk.write),
]);

class _StandInWebTool extends StandInTool {
  const _StandInWebTool() : super('web_search', AiToolGroup.webSearch);

  @override
  bool get readsOutside => true;

  @override
  bool get onlyWhenAsked => true;
}

/// Kept apart from [standInToolProvider], which has to match what an engine
/// that has no web search registers.
const standInWebToolProvider = BuiltinToolProvider([_StandInWebTool()]);
