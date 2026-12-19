final _installId = RegExp(r'^plugin-[0-9a-f]{32}$');
final _packageDir = RegExp(r'^v\d{1,9}-\d{1,15}$');

/// Whether [value] has the shape of a plugin install id (`plugin-` + 32 hex).
/// Every id is checked with this before it becomes part of a path.
bool isInstallIdShape(String value) => _installId.hasMatch(value);

/// Whether [value] has the shape of a package folder name
/// (`v<version>-<epochMs>`).
bool isPackageDirShape(String value) => _packageDir.hasMatch(value);
