import '../../../foundation/async/cancel_token.dart';
import '../../../foundation/result.dart';
import '../install/install_result.dart';
import '../install/prepare_result.dart';
import 'skin_install_rules.dart';
import 'skin_package.dart';

/// A blocking problem found while preparing a skin package.
sealed class SkinHeldProblem {
  const SkinHeldProblem();
}

/// The downloaded zip did not match the catalog entry (`size`, `sha256`, etc.).
final class SkinCatalogDiffers extends SkinHeldProblem {
  const SkinCatalogDiffers(this.fields);

  final List<String> fields;
}

/// SKINDEC failed to decode a referenced image or Lottie asset at prepare time.
final class SkinDecodeFailed extends SkinHeldProblem {
  const SkinDecodeFailed(this.problem);

  final SkinDecodeProblem problem;
}

/// The skin is already installed from another origin (repo vs file).
final class SkinOtherOrigin extends SkinHeldProblem {
  const SkinOtherOrigin();
}

/// A validated skin package held in memory under [token] until installed or
/// discarded.
class HeldSkinPackage {
  const HeldSkinPackage({
    required this.token,
    required this.package,
    required this.installId,
    required this.source,
    required this.rowGeneration,
    this.repoGeneration,
    this.problems = const [],
  });

  final String token;
  final SkinPackage package;
  final String installId;
  final SkinHeldSource source;

  /// Full row generation captured before downloading/reading.
  final SkinRowGeneration rowGeneration;

  /// Source repository and catalog entry generation captured before download.
  final RepoSourceGeneration? repoGeneration;

  /// Live row snapshot when prepared; null when not currently installed.
  SkinInstallSnapshot? get snapshot => rowGeneration.liveSnapshot;

  /// Non-empty when the package cannot be installed.
  final List<SkinHeldProblem> problems;

  bool get hasProblems => problems.isNotEmpty;
}

/// Result of a skin install, update, repair or restore call. Never carries
/// package bytes (audit 10-R01). Never thrown.
sealed class SkinInstallResult {
  const SkinInstallResult();
}

final class SkinInstalled extends SkinInstallResult {
  const SkinInstalled(this.installId, this.outcome);

  final String installId;
  final InstallOutcome outcome;
}

final class SkinInstallRefused extends SkinInstallResult {
  const SkinInstallRefused(
    this.failure, {
    this.decodeProblem,
    this.catalogMismatches = const [],
  });

  final InstallFailure failure;

  /// Set when SKINDEC refused an asset; names the failing file and reason.
  final SkinDecodeProblem? decodeProblem;

  /// Set when [failure] is [InstallFailure.catalogMismatch].
  final List<String> catalogMismatches;
}

final class SkinInstallPrepareFailed extends SkinInstallResult {
  const SkinInstallPrepareFailed(this.failure);

  final PrepareFailure failure;
}

/// Refusal built from [problems] on a [HeldSkinPackage].
SkinInstallRefused refusalOfSkinProblems(List<SkinHeldProblem> problems) {
  for (final problem in problems) {
    if (problem is SkinOtherOrigin) {
      return const SkinInstallRefused(InstallFailure.otherOrigin);
    }
  }
  for (final problem in problems) {
    if (problem is SkinCatalogDiffers) {
      return SkinInstallRefused(
        InstallFailure.catalogMismatch,
        catalogMismatches: problem.fields,
      );
    }
  }
  for (final problem in problems) {
    if (problem is SkinDecodeFailed) {
      return SkinInstallRefused(
        InstallFailure.hasProblems,
        decodeProblem: problem.problem,
      );
    }
  }
  return const SkinInstallRefused(InstallFailure.hasProblems);
}

/// A running skin prepare call: cancellable, reports stages, resolves to a
/// [HeldSkinPackage] or a [PrepareFailure]. Never throws.
class SkinPrepareOperation {
  const SkinPrepareOperation(this.cancel, this.progress, this.result);

  final CancelToken cancel;
  final Stream<PrepareProgress> progress;
  final Future<Result<HeldSkinPackage, PrepareFailure>> result;
}
