export '../../../foundation/ids/plugin_install_id.dart'
    show isInstallIdShape, isPackageDirShape;

/// Largest catalog text a repository row keeps (UTF-8 bytes).
const maxCatalogJsonBytes = 1024 * 1024;

/// Largest config text of one plugin, and of its custom choices (UTF-8
/// bytes each).
const maxConfigJsonBytes = 64 * 1024;

final _sha256 = RegExp(r'^[0-9a-f]{64}$');

/// Whether [value] is a lower-case hex SHA-256.
bool isSha256Shape(String value) => _sha256.hasMatch(value);
