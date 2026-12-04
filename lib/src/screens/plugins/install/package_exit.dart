import '../../../plugins/domain/package/plugin_kind.dart';
import '../problems/install_problem.dart';

/// How the install / update screen ended (what its route pops with).
sealed class PackageExit {
  const PackageExit();
}

/// The plugin was written.
final class PackageInstalled extends PackageExit {
  const PackageInstalled({
    required this.installId,
    required this.name,
    required this.version,
    required this.updated,
    this.kind,
  });

  final String installId;
  final String name;
  final int version;

  /// An update of an installed plugin, not a new install.
  final bool updated;

  /// What kind of plugin was written (null when not known).
  final PluginKind? kind;
}

/// The package cannot be installed: the flow shows [problem] after the screen
/// has closed.
final class PackageRefused extends PackageExit {
  const PackageRefused(this.problem);

  final InstallProblem problem;
}
