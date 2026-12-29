import 'package:path/path.dart' as p;

import 'architecture_config.dart';

export 'architecture_config.dart';
export 'architecture_helpers.dart';

/// Message of the violation for a file placed directly in `lib/src/`.
const outsideModuleMessage =
    "File sits in 'lib/src/' outside any module folder; move it into a module.";

/// Violation for an app package file at [fileRel] (relative to lib/src) that
/// sits outside every module folder, or null.
Violation? fileOutsideModule(String fileRel) =>
    Place.of(fileRel) == null ? Violation('module_dependency', outsideModuleMessage) : null;

/// Packages under `packages/` that must not know the app. `hilody_extensions`
/// is not one: it registers Pro features and may import the app.
const workspacePackages = ['hilody_ui'];

/// Violation when a file of [package] (one of [workspacePackages]) imports the
/// app package.
Violation? packageImportsApp(ArchitectureConfig config, String uri, String package) =>
    uri.startsWith('package:${config.package}/')
        ? Violation('package_imports_app',
            "$package may not import the app ('$uri').")
        : null;

const _sourceApi = 'package:hilody_source_api/';

/// A directive on a source package; group 1 is the package.
final _sourcePackage =
    RegExp(r'^package:(hilody_subsonic|hilody_webdav|hilody_server_ui)/');

/// The one app file (relative to lib/src) that registers the sources.
const _sourceRegistration = 'online/online_extension.dart';

/// The one app file (relative to lib/src) that wires the sign-in form.
const _serverForm = 'online/ui/cloud/accounts/account_form_page.dart';

/// Violation when [uri] uses a source package from anywhere but the main door
/// in [_sourceRegistration], or, for the sign-in form, in [_serverForm];
/// [fileRel] is null outside lib/src.
Violation? _closedSourceDoor(String uri, String? fileRel) {
  final name = _sourcePackage.firstMatch(uri)?[1];
  if (name == null) return null;
  final openTo = [
    _sourceRegistration,
    if (name == 'hilody_server_ui') _serverForm,
  ];
  if (openTo.contains(fileRel) && uri == 'package:$name/$name.dart') {
    return null;
  }
  return Violation('source_api_door',
      "'$uri' is closed here: the app uses only '$name.dart', and only in "
      '${openTo.map((f) => 'lib/src/$f').join(' and ')}.');
}

/// The door rule of `hilody_source_api` for one directive of the file [fileRel]
/// (relative to lib/src); [shown] holds the `show` names, null without `show`.
bool _sourceApiDoorOpen(String uri, String fileRel, Set<String>? shown) {
  final door = uri.substring(_sourceApi.length);
  if (door == 'hilody_source_api.dart') return true;
  if (door != 'net.dart') return false;
  if (const ['library/data/', 'library/state/'].any(fileRel.startsWith)) {
    return true;
  }
  return fileRel == 'platform/data/limited_http_body.dart' &&
      shown != null &&
      shown.every(const {'limitedHttpBody', 'discardBody'}.contains);
}

/// Violation when a file of lib/ outside lib/src/ (the composition root) uses a
/// door of `hilody_source_api` that is open to no app file, or any door of a
/// source package.
Violation? closedDoorFromRoot(String uri) =>
    uri == '${_sourceApi}testing.dart' || uri.startsWith('${_sourceApi}src/')
        ? Violation('source_api_door', "'$uri' is never open to the app.")
        : _closedSourceDoor(uri, null);

/// All violations for one directive. [fileRel] is the importing file relative
/// to lib/src (null when the file is outside lib/src). [targetRel] comes from
/// `resolveToLibSrc`, [targetRootFile] from `resolveToCompositionRoot`.
List<Violation> checkDirective({
  required ArchitectureConfig config,
  required String? fileRel,
  required String uri,
  required String? targetRel,
  String? targetRootFile,
  Set<String>? shown,
}) {
  final out = <Violation>[];
  if (fileRel == null) return out;
  final from = Place.of(fileRel);
  if (from == null) {
    // A loose file would launder any edge: it is an error as importer.
    out.add(Violation('module_dependency', outsideModuleMessage));
    return out;
  }

  if (targetRootFile != null) {
    out.add(Violation('module_dependency',
        "Modules may not import the composition root 'lib/$targetRootFile'."));
  }
  if (from.layer == 'domain' && config.isForbiddenInDomain(uri)) {
    out.add(Violation('domain_no_flutter',
        "'domain/' must stay pure Dart; '$uri' depends on Flutter."));
  }
  if (uri.startsWith(_sourceApi) && !_sourceApiDoorOpen(uri, fileRel, shown)) {
    out.add(Violation('source_api_door',
        "'$uri' is closed here: only 'hilody_source_api.dart' is open everywhere, "
        "and 'net.dart' only to library/data/ and library/state/."));
  }
  final sourceDoor = _closedSourceDoor(uri, fileRel);
  if (sourceDoor != null) out.add(sourceDoor);
  final to = targetRel == null ? null : Place.of(targetRel);
  if (targetRel != null && to == null) {
    out.add(Violation('module_dependency', "Import target '$targetRel' is outside any module."));
    return out;
  }
  if (to == null) return out;

  if (from.layer == 'domain' && (to.layer == 'data' || to.layer == 'state' || to.layer == 'ui')) {
    out.add(Violation('domain_layer',
        "'domain/' may not import '${to.layer}/' (found '${to.module}/${to.layer}')."));
  }
  // By path segment: `screens/<page>/state/` has no `Place.layer`.
  if (p.posix.split(fileRel).contains('state') &&
      p.posix.split(targetRel!).contains('ui')) {
    out.add(Violation('state_no_ui', "'state/' may not import 'ui/' ('$targetRel')."));
  }
  if (to.module == 'rust' && from.module != 'rust' && from.layer != 'data') {
    out.add(Violation('rust_only_from_data',
        "'rust/' (generated FFI) can only be imported from '<module>/data/'."));
  }
  if (from.module == 'screens' && to.module != 'screens' &&
      (to.layer == 'data' || to.module == 'database')) {
    out.add(Violation('screens_no_data',
        "'screens/' may not import data/ or database/ (found '${to.module}${to.layer == 'data' ? '/data' : ''}')."));
  }
  if (to.module != from.module && !config.special.contains(to.module)) {
    final ok = config.allowed[from.module];
    if (ok == null) {
      out.add(Violation('module_dependency',
          "Module '${from.module}' is not declared in architecture.yaml."));
    } else if (!config.direct.containsKey(to.module)) {
      out.add(Violation('module_dependency',
          "Module '${to.module}' is not declared in architecture.yaml."));
    } else if (!ok.contains(to.module)) {
      out.add(Violation('module_dependency',
          "'${from.module}' may not depend on '${to.module}' (allowed: ${ok.toList()..sort()})."));
    }
  }
  return out;
}
