import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../library/state/cloud/browse/cloud_browse_providers.dart';
import '../../../../library/ui/detail/detail_tint.dart';
import '../../../../media/domain/cover_colors.dart';
import '../../../state/cloud/cloud_cover_colors_provider.dart';
import '../cloud_kinds.dart';

/// Pixel side matching [KDetailHero]'s cover request so [watchCloudDetailTint]
/// and [CloudDetailHero] share a single [cloudBrowseCoverProvider] fetch.
double cloudDetailHeroCardPx(BuildContext context, {bool circle = false}) {
  final side = KDetailLayout.isWide(context)
      ? (circle
            ? KDetailLayout.columnWidth - KSpace.x4 * 2
            : KDetailLayout.columnWidth)
      : KDetailHero.coverSize;
  return side * MediaQuery.devicePixelRatioOf(context);
}

DetailTint _tintOfCoverColors(CoverColors? value) {
  if (value == null) return DetailTint.none;
  final ints = value.palette.isEmpty ? [value.seed] : value.palette;
  return DetailTint(palette: [for (final c in ints) Color(c)]);
}

/// Resolves a [DetailTint] for a cloud detail hero from local library colours
/// (when cached in `cover_colors`) or the fetched [cloudBrowseCoverProvider]
/// bytes via the app's native cover colours pipeline ([cloudCoverBytesColorsProvider]).
/// Returns loading while pending, and [DetailTint.none] when no cover or no
/// saturated colours exist.
DetailTint watchCloudDetailTint(
  BuildContext context,
  WidgetRef ref, {
  required CloudKind kind,
  required String accountUid,
  String? coverRef,
  String? localCoverKey,
  String? albumTitle,
  String? albumArtist,
  List<String> trackLocators = const [],
  bool circle = false,
}) {
  final hasRef = coverRef != null && coverRef.trim().isNotEmpty;
  final hasAlbumPair =
      albumTitle != null &&
      albumTitle.trim().isNotEmpty &&
      albumArtist != null &&
      albumArtist.trim().isNotEmpty;
  if (!hasRef &&
      localCoverKey == null &&
      trackLocators.isEmpty &&
      !hasAlbumPair) {
    return DetailTint.none;
  }

  final request = CloudBrowseCoverRequest(
    kind: kind.name,
    uid: accountUid,
    cardPx: cloudDetailHeroCardPx(context, circle: circle),
    coverRef: coverRef,
    localCoverKey: localCoverKey,
    albumTitle: albumTitle,
    albumArtist: albumArtist,
    trackLocators: trackLocators,
  );

  final String? effectiveKey;
  if (localCoverKey != null) {
    effectiveKey = localCoverKey;
  } else {
    final resolved = ref.watch(cloudLocalCoverKeyProvider(request));
    if (resolved.isLoading && !resolved.hasValue) {
      return const DetailTint(loading: true);
    }
    effectiveKey = resolved.value;
  }
  if (effectiveKey != null) {
    final localTint = watchCoverTint(ref, effectiveKey);
    if (localTint.loading || localTint.palette != null) return localTint;
  }

  final cover = ref.watch(cloudBrowseCoverProvider(request));
  if (!cover.hasValue) {
    return cover.hasError ? DetailTint.none : const DetailTint(loading: true);
  }
  final bytes = cover.value;
  if (bytes == null || bytes.isEmpty) return DetailTint.none;
  final colors = ref.watch(cloudCoverBytesColorsProvider(bytes));
  if (!colors.hasValue) {
    return colors.hasError ? DetailTint.none : const DetailTint(loading: true);
  }
  return _tintOfCoverColors(colors.value);
}

/// Cover image for a cloud browse card, song row, or detail hero.
///
/// Requests artwork via [cloudBrowseCoverProvider], forwarding any local cover
/// hints ([localCoverKey], [albumTitle], [albumArtist], [trackLocators]) so
/// locally cached library artwork is reused before issuing a network request.
class CloudCover extends ConsumerWidget {
  const CloudCover({
    super.key,
    required this.kind,
    required this.accountUid,
    required this.placeholderSeed,
    required this.dimension,
    this.coverRef,
    this.radius,
    this.circle = false,
    this.placeholderIcon,
    this.localCoverKey,
    this.albumTitle,
    this.albumArtist,
    this.fileLocator,
    this.trackLocators = const [],
    this.anyAccount = false,
  });

  /// True = the picture of an account that may not be the viewed one.
  final bool anyAccount;

  final CloudKind kind;
  final String accountUid;
  final String? coverRef;
  final String placeholderSeed;
  final double dimension;
  final BorderRadius? radius;
  final bool circle;
  final IconData? placeholderIcon;
  final String? localCoverKey;
  final String? albumTitle;
  final String? albumArtist;
  final String? fileLocator;
  final List<String> trackLocators;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cardPx = dimension * MediaQuery.devicePixelRatioOf(context);
    final request = CloudBrowseCoverRequest(
      kind: kind.name,
      uid: accountUid,
      cardPx: cardPx,
      coverRef: coverRef,
      localCoverKey: localCoverKey,
      albumTitle: albumTitle,
      albumArtist: albumArtist,
      fileLocator: fileLocator,
      trackLocators: trackLocators,
    );
    final bytes = ref
        .watch(
          anyAccount
              ? cloudAccountCoverProvider(request)
              : cloudBrowseCoverProvider(request),
        )
        .value;
    return KCover(
      image: bytes == null ? null : MemoryImage(bytes),
      size: dimension,
      placeholderSeed: placeholderSeed,
      radius: radius,
      circle: circle,
      placeholderIcon: placeholderIcon,
    );
  }
}
