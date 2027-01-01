/// What an import did after the library was written: chosen covers, settings,
/// AI instructions and skills, and what the user has to add by hand.
library;

enum BackupExtraPart { covers, settings, guides }

/// Names from the file, cleaned, to show: the first few and how many more.
class BackupNames {
  const BackupNames([this.first = const [], this.more = 0]);

  final List<String> first;
  final int more;

  bool get isEmpty => first.isEmpty;
}

/// Named only: nothing of these is installed or added.
class BackupToAdd {
  const BackupToAdd({
    this.accounts = const BackupNames(),
    this.plugins = const BackupNames(),
    this.skins = const BackupNames(),
    this.skills = const BackupNames(),
    this.repos = const BackupNames(),
    this.readingPlugin = const BackupNames(),
  });

  final BackupNames accounts;
  final BackupNames plugins;
  final BackupNames skins;

  /// Skills from a repository, not the user's own.
  final BackupNames skills;
  final BackupNames repos;

  /// The plugin that read lyrics: picking it is also agreeing to send them to
  /// it, so the user picks it again.
  final BackupNames readingPlugin;

  bool get isEmpty => [
    accounts,
    plugins,
    skins,
    skills,
    repos,
    readingPlugin,
  ].every((names) => names.isEmpty);
}

class BackupExtras {
  const BackupExtras({
    this.covers = 0,
    this.settings = 0,
    this.guides = 0,
    this.invalid = 0,
    this.coversWaiting = 0,
    this.failed = const {},
    this.leftOut = false,
    this.toAdd = const BackupToAdd(),
  });

  /// Pictures, settings and guides written or changed by this import.
  final int covers;
  final int settings;
  final int guides;

  /// Lines left out because they do not fit.
  final int invalid;

  /// Pictures left out because their source is not on this device yet. They
  /// do not wait: the file has to be imported again.
  final int coversWaiting;

  /// Parts that could not be written; the others were.
  final Set<BackupExtraPart> failed;

  /// The file has settings or guides the user did not take.
  final bool leftOut;
  final BackupToAdd toAdd;

  int get added => covers + settings + guides;
}
