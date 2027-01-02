import 'package_facts.dart';

/// The text files of a package, as its author wrote them.
typedef PackageTexts = ({String manifestText, Map<String, String> scripts});

enum FileChange { added, changed, removed }

/// What a new package brings compared with the installed one.
class PackageChanges {
  const PackageChanges({
    required this.files,
    required this.newHosts,
    required this.newApis,
  });

  /// `plugin.json` first, then `src/…` by name; files that stay the same are
  /// left out.
  final Map<String, FileChange> files;

  /// Addresses seen in the new code only.
  final List<String> newHosts;

  /// Host API used by the new code only.
  final List<PluginApi> newApis;
}

/// Compares two packages and the facts already read from them.
PackageChanges packageChanges({
  required PackageTexts installed,
  required PackageFacts installedFacts,
  required PackageTexts candidate,
  required PackageFacts candidateFacts,
}) {
  final names = {...installed.scripts.keys, ...candidate.scripts.keys}.toList()
    ..sort();
  return PackageChanges(
    files: {
      if (installed.manifestText != candidate.manifestText)
        'plugin.json': FileChange.changed,
      for (final name in names)
        if (installed.scripts[name] != candidate.scripts[name])
          'src/$name': !installed.scripts.containsKey(name)
              ? FileChange.added
              : candidate.scripts.containsKey(name)
              ? FileChange.changed
              : FileChange.removed,
    },
    newHosts: [
      for (final host in candidateFacts.hosts.keys)
        if (!installedFacts.hosts.containsKey(host)) host,
    ],
    newApis: [
      for (final api in candidateFacts.apis.keys)
        if (!installedFacts.apis.containsKey(api)) api,
    ],
  );
}
