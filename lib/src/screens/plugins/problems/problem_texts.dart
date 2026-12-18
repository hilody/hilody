import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/install/held_package.dart';
import '../../../plugins/domain/install/update_diff.dart';
import '../../../plugins/domain/package/host_rules.dart';
import '../../../plugins/domain/package/image_header.dart' show ImageProblem;
import '../../../plugins/domain/package/package_limits.dart'
    show maxSeekbarImageSide;
import '../../../plugins/domain/package/package_problem.dart';
import '../../../plugins/domain/package/seekbar_limits.dart'
    show seekbarThumbSizeRange;
import 'install_problem.dart';

/// The line of the "Lý do" box for [reason].
String reasonText(AppLocalizations l10n, ProblemReason reason) =>
    switch (reason) {
      PackageReason(:final problem) => packageProblemText(l10n, problem),
      ScriptReason(:final error) =>
        error.problem.line == null
            ? l10n.pluginsReasonScriptError(error.file)
            : l10n.pluginsReasonScriptErrorLine(
                error.file,
                error.problem.line!,
              ),
      MismatchReason(:final field) => switch (field) {
        CatalogMismatch.kind => l10n.pluginsMismatchKind,
        CatalogMismatch.version => l10n.pluginsMismatchVersion,
        CatalogMismatch.hosts => l10n.pluginsMismatchHosts,
        CatalogMismatch.sha256 => l10n.pluginsMismatchSha,
        CatalogMismatch.size => l10n.pluginsMismatchSize,
      },
      SameVersionReason() => l10n.pluginsReasonSameVersion,
      OlderVersionReason() => l10n.pluginsReasonOlderVersion,
      KindChangeReason() => l10n.pluginsReasonKindChange,
      OtherOriginReason(:final existing) => l10n.pluginsReasonOtherOrigin(
        originText(l10n, existing),
      ),
      CheckUnavailableReason() => l10n.pluginsReasonCheckUnavailable,
      UnknownReason() => l10n.pluginsReasonInvalidManifestPlain,
    };

/// Where an installed plugin came from, for "đã được cài từ …".
String originText(AppLocalizations l10n, HeldSource? source) =>
    switch (source) {
      RepoHeldSource(:final repoUrl) => l10n.pluginsOriginRepo(repoUrl),
      FileHeldSource(:final fileName) => l10n.pluginsOriginFile(fileName),
      LinkHeldSource() => l10n.pluginsOriginLink,
      null => l10n.pluginsOriginOther,
    };

/// One reason of a package that could not be read.
String packageProblemText(AppLocalizations l10n, PackageProblem problem) {
  final detail = problem.detail;
  return switch (problem) {
    InvalidManifest() =>
      detail.isEmpty
          ? l10n.pluginsReasonInvalidManifestPlain
          : l10n.pluginsReasonInvalidManifest(detail),
    UnknownConfigFormat() => l10n.pluginsReasonUnknownFormat(detail),
    NeedsNewerApp() => l10n.pluginsReasonNeedsNewerApp,
    UnsupportedFeature() => l10n.pluginsReasonNeedsNewerApp,
    UnsupportedKind() => l10n.pluginsReasonUnsupportedKind,
    InvalidHost() => l10n.pluginsReasonBadHost(detail),
    InvalidWildcardHost() => l10n.pluginsReasonBadWildcard(detail),
    WildcardHostNotAllowed() => l10n.pluginsReasonWildcardNotAllowed(detail),
    SharedHostingWildcard() => l10n.pluginsReasonSharedHosting(detail),
    TooManyWildcardHosts() => l10n.pluginsReasonTooManyWildcards(
      detail,
      maxHostWildcards,
    ),
    NotAZip() => l10n.pluginsReasonNotZip,
    PackageTooLarge() => l10n.pluginsReasonTooLarge,
    CodeNotAllowed() => l10n.pluginsReasonSeekbarCode(detail),
    UnsafeEntry() => l10n.pluginsReasonUnsafeEntry(detail),
    TooManyEntries() => l10n.pluginsReasonTooManyEntries,
    MissingManifest() => l10n.pluginsReasonMissingManifest,
    MissingScript() => l10n.pluginsReasonMissingScript(detail),
    ScriptNotUtf8() => l10n.pluginsReasonScriptNotUtf8(detail),
    MissingAsset() => l10n.pluginsReasonAssetMissing(detail),
    InvalidAsset(:final reason) when detail.endsWith('.json') =>
      l10n.pluginsReasonAssetLottie(detail, lottieReasonToken(reason)),
    InvalidAsset(:final reason, :final width, :final height) =>
      switch (reason) {
        ImageProblem.format => l10n.pluginsReasonAssetFormat(detail),
        ImageProblem.animated => l10n.pluginsReasonAssetAnimated(detail),
        ImageProblem.extension => l10n.pluginsReasonAssetExtension(detail),
        ImageProblem.size => _assetSizeText(l10n, detail, width, height),
        'frames' => l10n.pluginsReasonAssetFrames(detail),
        _ => l10n.pluginsReasonAssetOther(detail),
      },
    ThumbTooLarge(:final width, :final height) =>
      l10n.pluginsReasonThumbTooLarge(
        seekbarThumbSizeRange.max.toInt(),
        _thumbSideText(width),
        _thumbSideText(height),
      ),
  };
}

String _thumbSideText(double value) =>
    value >= 0 && value <= 999999 && value == value.truncateToDouble()
    ? '${value.toInt()}'
    : '$value';

String _assetSizeText(
  AppLocalizations l10n,
  String detail,
  int? width,
  int? height,
) {
  if (width == null || height == null) {
    return l10n.pluginsReasonAssetSize(detail, maxSeekbarImageSide);
  }
  if (width < 1 || height < 1) {
    return l10n.pluginsReasonAssetSizeZero(detail);
  }
  return l10n.pluginsReasonAssetSizeOver(
    detail,
    width,
    height,
    maxSeekbarImageSide,
  );
}

/// Whether an image of a seek bar package is among the reasons (the box then
/// adds its note on what images are allowed).
bool hasImageReason(InstallProblem problem) => problem.reasons.any(
  (r) =>
      r is PackageReason &&
      (r.problem is InvalidAsset || r.problem is MissingAsset),
);

/// Whether a host line is among the reasons (the box then adds its note that
/// only public names are allowed).
bool hasHostReason(InstallProblem problem) => problem.reasons.any(
  (r) =>
      r is PackageReason &&
      (r.problem is InvalidHost ||
          r.problem is InvalidWildcardHost ||
          r.problem is WildcardHostNotAllowed ||
          r.problem is SharedHostingWildcard ||
          r.problem is TooManyWildcardHosts),
);

/// The select token of a Lottie rule code (`parent-cycle` to `parentCycle`);
/// a code the texts do not know gives `other`.
String lottieReasonToken(String code) => switch (code) {
  'frame-rate' => 'frameRate',
  '3d' => 'threeD',
  'star-points' => 'starPoints',
  'layer-type' => 'layerType',
  'layer-index' => 'layerIndex',
  'parent-cycle' => 'parentCycle',
  'format' ||
  'depth' ||
  'nodes' ||
  'duration' ||
  'canvas' ||
  'assets' ||
  'layers' ||
  'matte' ||
  'effects' ||
  'expression' ||
  'shape' ||
  'parent' ||
  'recolor' ||
  'paused' ||
  'slots' ||
  'dash' ||
  'gradient' ||
  'key' ||
  'number' ||
  'easing' ||
  'decode' => code,
  _ => 'other',
};
