import 'package:hilody/src/playback/data/mpv_options.dart';

/// An [MpvConsole] with media_kit's real contract: `set` never throws (a name
/// that is not accepted is silently ignored), `get` returns `""` for an
/// unknown or failed name. Every call is recorded.
class FakeMpvConsole implements MpvConsole {
  FakeMpvConsole({
    Map<String, String>? props,
    Set<String>? accepted,
    Set<String>? throwOnSet,
  }) : props = props ?? {},
       accepted = accepted ?? defaultAccepted,
       throwOnSet = throwOnSet ?? const {};

  /// Names `set` really stores.
  static const defaultAccepted = {
    'file-local-options/demuxer-lavf-format',
    'file-local-options/demuxer-lavf-o',
    'file-local-options/start',
    'stream-open-filename',
  };

  final Map<String, String> props;
  final Set<String> accepted;

  /// Property names for which [set] throws a [StateError]. Stands in for
  /// `Player.pause` / `Player.setVolume` throwing in engine tests; empty by
  /// default so the "set never throws" contract holds unless a test opts in.
  final Set<String> throwOnSet;

  /// mpv answers a list option without its brackets.
  bool stripBrackets = true;

  final sets = <(String, String)>[];
  final gets = <String>[];
  final commands = <List<String>>[];

  @override
  Future<void> set(String name, String value) async {
    sets.add((name, value));
    if (throwOnSet.contains(name)) {
      throw StateError('set $name failed');
    }
    if (!accepted.contains(name)) return;
    props[name] = stripBrackets && name.endsWith('demuxer-lavf-o')
        ? value.replaceAll('[', '').replaceAll(']', '')
        : value;
  }

  @override
  Future<String> get(String name) async {
    gets.add(name);
    return props[name] ?? '';
  }

  @override
  Future<void> command(List<String> args) async => commands.add(args);
}
