import 'declared_scripts.dart';

/// What is known of the scripts of one online source.
sealed class SourceScripts {
  const SourceScripts();
}

/// The lock state or the manifest is still loading.
class SourceScriptsLoading extends SourceScripts {
  const SourceScriptsLoading();

  @override
  bool operator ==(Object other) => other is SourceScriptsLoading;

  @override
  int get hashCode => 1;
}

class SourceNotInstalled extends SourceScripts {
  const SourceNotInstalled();

  @override
  bool operator ==(Object other) => other is SourceNotInstalled;

  @override
  int get hashCode => 2;
}

/// The manifest or the lock state could not be read.
class SourceUnreadable extends SourceScripts {
  const SourceUnreadable();

  @override
  bool operator ==(Object other) => other is SourceUnreadable;

  @override
  int get hashCode => 3;
}

/// The install is locked (Free tier): it offers no script.
class SourceLocked extends SourceScripts {
  const SourceLocked();

  @override
  bool operator ==(Object other) => other is SourceLocked;

  @override
  int get hashCode => 4;
}

class SourceReady extends SourceScripts {
  const SourceReady(this.scripts);

  final DeclaredScripts scripts;

  @override
  bool operator ==(Object other) =>
      other is SourceReady && other.scripts == scripts;

  @override
  int get hashCode => scripts.hashCode;
}
