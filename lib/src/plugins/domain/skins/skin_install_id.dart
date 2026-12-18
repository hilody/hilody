import '../../../foundation/ids/stable_uid.dart';

const _prefix = 'skin-';
final _skinInstallId = RegExp(r'^skin-[0-9a-f]{32}$');

/// Whether [value] has the shape of a skin install id (`skin-` + 32 hex).
/// Every id is checked with this before it becomes part of a path.
bool isSkinInstallIdShape(String value) => _skinInstallId.hasMatch(value);

/// The id of a skin installed from a repository: `skin-` plus 32 hex
/// characters (128 bits) of the hash of the canonical [repoUrl] and [skinId].
///
/// [repoUrl] must be the canonical address from `canonicalRepoUrl`, so two
/// spellings of one repository give one id.
String repoSkinInstallId(String repoUrl, String skinId) =>
    '$_prefix${stableHashHex(['repo', repoUrl, skinId], 32)}';

/// The id of a skin installed from a `.zip` file: `skin-` plus 32 hex
/// characters of the hash of the manifest's [name] and [author] (null and ''
/// are the same), matching the plugin file install id scheme.
String fileSkinInstallId(String name, String? author) =>
    '$_prefix${stableHashHex(['file', name, author ?? ''], 32)}';
