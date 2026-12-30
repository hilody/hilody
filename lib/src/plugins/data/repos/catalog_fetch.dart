import 'package:logging/logging.dart';

import '../../../foundation/result.dart';
import '../../domain/catalog/catalog.dart';
import '../../domain/catalog/catalog_parser.dart';
import '../../domain/install/repo_results.dart';
import '../../domain/net/address_rules.dart';
import '../../../foundation/async/cancel_token.dart';
import '../../domain/net/fetch_failure.dart';
import '../../domain/net/net_policy.dart';
import '../net/fetcher.dart';
import 'catalog_codec.dart';

final _log = Logger('plugin_repos');

/// A catalog fetched and parsed, in the form the repository row stores.
class FetchedCatalog {
  const FetchedCatalog({
    required this.catalog,
    required this.stored,
    required this.kind,
    this.skinsDroppedReason,
  });

  final Catalog catalog;

  /// `encodeCatalogChecked(catalog).json`.
  final String stored;

  /// The address class the fetch ended with (`public` once any hop was
  /// public).
  final AddressKind kind;

  /// Non-null when `skins` was dropped while encoding to stay within 1 MiB.
  final CatalogSkinsDropReason? skinsDroppedReason;
}

/// The error of a failed catalog fetch with its details.
class CatalogFetchError {
  const CatalogFetchError(this.error, {this.reason, this.status});

  final RepoError error;
  final AddressProblem? reason;
  final int? status;
}

/// Fetches [url] under the `repo` policy and parses the answer with the
/// address rules of the class the fetch ended with. Never throws.
Future<Result<FetchedCatalog, CatalogFetchError>> fetchCatalog(
  HttpFetcher fetcher,
  Uri url, {
  CancelToken? cancel,
}) async {
  final Result<FetchResult, FetchFailure> got;
  try {
    got = await fetcher.get(url, NetPolicy.repo, cancel: cancel);
  } on Object {
    return const Err(CatalogFetchError(RepoError.network));
  }
  switch (got) {
    case Err(:final error):
      return Err(_asError(error));
    case Ok(:final value):
      final fetched = value;
      return switch (parseCatalog(
        fetched.bytes,
        fetched.finalUrl,
        isReferenceAllowed: isCatalogReferenceAllowed(fetched.kind),
      )) {
        Ok(:final value) => _finishFetch(value, fetched.kind),
        Err(:final error) => Err(
          CatalogFetchError(
            error == CatalogProblem.tooLarge
                ? RepoError.tooLarge
                : RepoError.notACatalog,
          ),
        ),
      };
  }
}

Result<FetchedCatalog, CatalogFetchError> _finishFetch(
  Catalog parsed,
  AddressKind kind,
) {
  // Dropped entries are not stored, so the log is the only trace of them (a
  // reserved host name such as `*.example` is one way to get here).
  if (parsed.dropped > 0) {
    _log.warning('Catalog: ${parsed.dropped} invalid entries left out');
  }
  final encoded = encodeCatalogChecked(parsed);
  final droppedByCodec =
      encoded.skinsDroppedReason == CatalogSkinsDropReason.encodedTooLarge &&
      parsed.skins.isNotEmpty;
  final catalog = droppedByCodec
      ? Catalog(
          name: parsed.name,
          author: parsed.author,
          entries: parsed.entries,
          dropped: parsed.dropped,
          skins: const [],
          droppedSkins: parsed.droppedSkins + parsed.skins.length,
          skinsDropReason: CatalogSkinsDropReason.encodedTooLarge,
          skills: parsed.skills,
          newerSkills: parsed.newerSkills,
          droppedSkills: parsed.droppedSkills,
        )
      : parsed;
  return Ok(
    FetchedCatalog(
      catalog: catalog,
      stored: encoded.json,
      kind: kind,
      skinsDroppedReason: encoded.skinsDroppedReason,
    ),
  );
}

CatalogFetchError _asError(FetchFailure failure) => switch (failure.kind) {
  FetchFailureKind.network => const CatalogFetchError(RepoError.network),
  FetchFailureKind.timeout => const CatalogFetchError(RepoError.timeout),
  FetchFailureKind.tooLarge => const CatalogFetchError(RepoError.tooLarge),
  FetchFailureKind.invalidUrl => const CatalogFetchError(RepoError.invalidUrl),
  FetchFailureKind.cancelled => const CatalogFetchError(RepoError.cancelled),
  FetchFailureKind.badStatus => CatalogFetchError(
    RepoError.badStatus,
    status: failure.status,
  ),
  FetchFailureKind.blockedAddress =>
    failure.reason == AddressProblem.publicNeedsHttps
        ? const CatalogFetchError(RepoError.needsHttps)
        : CatalogFetchError(RepoError.blocked, reason: failure.reason),
};
