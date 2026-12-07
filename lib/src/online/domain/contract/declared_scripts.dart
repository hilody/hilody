import 'package:collection/collection.dart';

import 'contract_limits.dart';
import 'online_capabilities.dart';

/// Manifest keys the contract itself defines; a plugin output may not point
/// a tab, lazy section or "more" at them.
const fixedStreamingScripts = {
  'search',
  'stream',
  'autocomplete',
  'lyrics',
  'home',
  'genre',
  'album',
  'playlist',
  'artist',
  'related',
  'resolve',
};

final _scriptName = RegExp(r'^[A-Za-z0-9_.-]{1,64}$');

/// Whether [name] is shaped like a script key or file name (1 to
/// [maxScriptNameChars] of `A-Za-z0-9_.-`, not `.` or `..`). Syntax only:
/// whether an install declares it is [DeclaredScripts.resolve]'s question.
bool isScriptName(String name) =>
    name.length <= maxScriptNameChars &&
    _scriptName.hasMatch(name) &&
    name != '.' &&
    name != '..';

/// The scripts one install declares (manifest key to file). Built only by
/// `onlineSourceScriptsProvider` (and tests). There is no "none" value:
/// search readers take `scripts: null`.
class DeclaredScripts {
  DeclaredScripts(this.installId, Map<String, String> keyToFile)
    : keyToFile = Map.unmodifiable(Map.of(keyToFile));

  final String installId;
  final Map<String, String> keyToFile;

  OnlineCapabilities get capabilities =>
      OnlineCapabilities.fromScripts(keyToFile.keys);

  /// The manifest key a plugin output means by [name] (a key or a file name),
  /// or null when it is not exactly one non-fixed key whose file is not the
  /// file of a fixed key.
  String? resolve(String name) {
    if (!isScriptName(name)) return null;
    String? key;
    if (keyToFile.containsKey(name)) {
      key = name;
    } else {
      final keys = keyToFile.entries
          .where((e) => e.value == name)
          .map((e) => e.key)
          .toList();
      if (keys.length != 1) return null;
      key = keys.single;
    }
    if (fixedStreamingScripts.contains(key)) return null;
    final fixedFiles = {
      for (final k in fixedStreamingScripts)
        if (keyToFile[k] != null) keyToFile[k],
    };
    if (fixedFiles.contains(keyToFile[key])) return null;
    return key;
  }

  @override
  bool operator ==(Object other) =>
      other is DeclaredScripts &&
      other.installId == installId &&
      const MapEquality<String, String>().equals(other.keyToFile, keyToFile);

  @override
  int get hashCode => Object.hash(
    installId,
    const MapEquality<String, String>().hash(keyToFile),
  );

  @override
  String toString() => 'DeclaredScripts($installId)';
}
