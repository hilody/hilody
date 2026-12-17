import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Variable;
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderException;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../database/app_database.dart';
import '../../../../database/state/database_providers.dart';
import '../../../../library/state/cloud/browse/cloud_browse_providers.dart';
import '../../../../library/ui/detail/detail_tint.dart';
import '../../../../media/domain/library_keys.dart' show groupKey;
import '../cloud_kinds.dart';

/// Account-scoped lookup index of local library `cover_key` values for tracks
/// already imported from a cloud account.
final class CloudLocalCoverIndex {
  const CloudLocalCoverIndex({
    this.byLocator = const {},
    this.byCoverRef = const {},
    this.byAlbum = const {},
  });

  const CloudLocalCoverIndex.empty() : this();

  final Map<String, String> byLocator;
  final Map<String, String> byCoverRef;
  final Map<(String, String), String> byAlbum;

  /// Resolves the best matching local `cover_key` for a browse item, or null.
  String? resolve({
    String? coverRef,
    List<String> trackLocators = const [],
    String? albumTitle,
    String? albumArtist,
  }) {
    for (final locator in trackLocators) {
      final hit = byLocator[locator];
      if (hit != null) return hit;
    }
    final trimmedRef = coverRef?.trim();
    if (trimmedRef != null && trimmedRef.isNotEmpty) {
      final hit = byCoverRef[trimmedRef];
      if (hit != null) return hit;
    }
    final trimmedTitle = albumTitle?.trim();
    final trimmedArtist = albumArtist?.trim();
    if (trimmedTitle != null &&
        trimmedTitle.isNotEmpty &&
        trimmedArtist != null &&
        trimmedArtist.isNotEmpty) {
      final hit = byAlbum[(groupKey(trimmedTitle), groupKey(trimmedArtist))];
      if (hit != null) return hit;
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is CloudLocalCoverIndex &&
      mapEquals(other.byLocator, byLocator) &&
      mapEquals(other.byCoverRef, byCoverRef) &&
      mapEquals(other.byAlbum, byAlbum);

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(
      byLocator.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    Object.hashAllUnordered(
      byCoverRef.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    Object.hashAllUnordered(
      byAlbum.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );
}

/// Live account-scoped index of local library `cover_key` values so cloud
/// cards, song rows, menus, and detail heroes can pass a direct
/// `localCoverKey` hint in [CloudBrowseCoverRequest].
final cloudLocalCoverKeysProvider = StreamProvider.autoDispose
    .family<CloudLocalCoverIndex, String>((ref, accountUid) {
      final AppDatabase db;
      try {
        db = ref.watch(appDatabaseProvider);
      } on UnimplementedError {
        return Stream.value(const CloudLocalCoverIndex.empty());
      } on ProviderException catch (e) {
        if (e.exception is UnimplementedError) {
          return Stream.value(const CloudLocalCoverIndex.empty());
        }
        rethrow;
      }
      return db
          .customSelect(
            'SELECT t.locator, t.cover_key, td.cover_src, '
            't.album_title_key, t.album_artist_key '
            'FROM tracks t '
            'JOIN sources s ON s.id = t.source_id '
            'LEFT JOIN track_details td ON td.track_id = t.id '
            'WHERE s.uid = ? AND s.deleted_at IS NULL '
            'AND t.cover_key IS NOT NULL',
            variables: [Variable.withString(accountUid)],
            readsFrom: {db.tracks, db.sources, db.trackDetails},
          )
          .watch()
          .map((rows) {
            final byLocator = <String, String>{};
            final byCoverRef = <String, String>{};
            final byAlbum = <(String, String), String>{};
            for (final r in rows) {
              final key = r.read<String>('cover_key');
              final locator = r.read<String>('locator');
              byLocator.putIfAbsent(locator, () => key);
              final coverSrc = r.readNullable<String>('cover_src')?.trim();
              if (coverSrc != null && coverSrc.isNotEmpty) {
                byCoverRef.putIfAbsent(coverSrc, () => key);
              }
              final titleKey = r.readNullable<String>('album_title_key');
              final artistKey = r.readNullable<String>('album_artist_key');
              if (titleKey != null &&
                  titleKey.isNotEmpty &&
                  artistKey != null &&
                  artistKey.isNotEmpty) {
                byAlbum.putIfAbsent((titleKey, artistKey), () => key);
              }
            }
            return CloudLocalCoverIndex(
              byLocator: byLocator,
              byCoverRef: byCoverRef,
              byAlbum: byAlbum,
            );
          })
          .distinct();
    });

/// Extracts up to 4 readable saturated colours from raw RGBA pixel bytes,
/// returning null when no sufficiently saturated pixels are present.
List<Color>? extractPaletteFromRgba(Uint8List rgba) {
  final counts = List<int>.filled(12, 0);
  final sumR = List<int>.filled(12, 0);
  final sumG = List<int>.filled(12, 0);
  final sumB = List<int>.filled(12, 0);
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    if (rgba[i + 3] < 128) continue;
    final r = rgba[i];
    final g = rgba[i + 1];
    final b = rgba[i + 2];
    final hsl = HSLColor.fromColor(Color.fromARGB(255, r, g, b));
    if (hsl.saturation < 0.12 || hsl.lightness < 0.08 || hsl.lightness > 0.92) {
      continue;
    }
    final bin = (hsl.hue / 30).floor() % 12;
    counts[bin]++;
    sumR[bin] += r;
    sumG[bin] += g;
    sumB[bin] += b;
  }
  final ranked = [
    for (var i = 0; i < 12; i++)
      if (counts[i] > 0) i,
  ]..sort((a, b) => counts[b].compareTo(counts[a]));
  if (ranked.isEmpty) return null;
  return [
    for (final bin in ranked.take(4))
      Color.fromARGB(
        255,
        (sumR[bin] / counts[bin]).round(),
        (sumG[bin] / counts[bin]).round(),
        (sumB[bin] / counts[bin]).round(),
      ),
  ];
}

/// Extracts up to 4 readable saturated colours from raw cover image bytes,
/// returning null for empty, invalid, or near-gray images.
Future<List<Color>?> extractCloudCoverPalette(Uint8List bytes) async {
  if (bytes.isEmpty) return null;
  ui.Codec? codec;
  ui.Image? image;
  try {
    codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 32,
      targetHeight: 32,
    );
    final frame = await codec.getNextFrame();
    image = frame.image;
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) return null;
    return extractPaletteFromRgba(data.buffer.asUint8List());
  } on Object {
    return null;
  } finally {
    image?.dispose();
    codec?.dispose();
  }
}

/// Colour extractor for cloud cover bytes; overridable in tests.
final cloudCoverPaletteExtractorProvider =
    Provider<Future<List<Color>?> Function(Uint8List)>(
      (ref) => extractCloudCoverPalette,
    );

/// Extracts a [DetailTint] palette from resolved cover bytes.
final cloudCoverBytesPaletteProvider = FutureProvider.autoDispose
    .family<List<Color>?, Uint8List>(
      (ref, bytes) => ref.read(cloudCoverPaletteExtractorProvider)(bytes),
    );

/// Resolves a [DetailTint] for a cloud detail hero from local library colours
/// (when cached in `cover_colors`) or the fetched [cloudBrowseCoverProvider]
/// bytes. Returns loading while pending, and [DetailTint.none] when no cover
/// or no saturated colours exist.
DetailTint watchCloudDetailTint(
  WidgetRef ref, {
  required CloudKind kind,
  required String accountUid,
  String? coverRef,
  String? localCoverKey,
  String? albumTitle,
  String? albumArtist,
  List<String> trackLocators = const [],
}) {
  final String? effectiveKey;
  if (localCoverKey != null) {
    effectiveKey = localCoverKey;
  } else {
    final localIndex = ref.watch(cloudLocalCoverKeysProvider(accountUid));
    if (localIndex.isLoading && !localIndex.hasValue) {
      return const DetailTint(loading: true);
    }
    effectiveKey = localIndex.value?.resolve(
      coverRef: coverRef,
      trackLocators: trackLocators,
      albumTitle: albumTitle,
      albumArtist: albumArtist,
    );
  }
  if (effectiveKey != null) {
    final localTint = watchCoverTint(ref, effectiveKey);
    if (localTint.loading || localTint.palette != null) return localTint;
  }
  final hasRef = coverRef != null && coverRef.trim().isNotEmpty;
  if (!hasRef &&
      effectiveKey == null &&
      trackLocators.isEmpty &&
      (albumTitle == null || albumArtist == null)) {
    return DetailTint.none;
  }
  final cover = ref.watch(
    cloudBrowseCoverProvider(
      CloudBrowseCoverRequest(
        kind: kind.name,
        uid: accountUid,
        cardPx: 150,
        coverRef: coverRef,
        localCoverKey: effectiveKey,
        albumTitle: albumTitle,
        albumArtist: albumArtist,
        trackLocators: trackLocators,
      ),
    ),
  );
  if (!cover.hasValue) {
    return cover.hasError ? DetailTint.none : const DetailTint(loading: true);
  }
  final bytes = cover.value;
  if (bytes == null || bytes.isEmpty) return DetailTint.none;
  final palette = ref.watch(cloudCoverBytesPaletteProvider(bytes));
  if (!palette.hasValue) {
    return palette.hasError ? DetailTint.none : const DetailTint(loading: true);
  }
  final colors = palette.value;
  return colors == null || colors.isEmpty
      ? DetailTint.none
      : DetailTint(palette: colors);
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
    this.trackLocators = const [],
  });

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
  final List<String> trackLocators;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cardPx = dimension * MediaQuery.devicePixelRatioOf(context);
    final String? effectiveLocalCoverKey;
    if (localCoverKey != null) {
      effectiveLocalCoverKey = localCoverKey;
    } else {
      final localIndex = ref.watch(cloudLocalCoverKeysProvider(accountUid));
      if (localIndex.isLoading && !localIndex.hasValue) {
        return KCover(
          image: null,
          size: dimension,
          placeholderSeed: placeholderSeed,
          radius: radius,
          circle: circle,
          placeholderIcon: placeholderIcon,
        );
      }
      effectiveLocalCoverKey = localIndex.value?.resolve(
        coverRef: coverRef,
        trackLocators: trackLocators,
        albumTitle: albumTitle,
        albumArtist: albumArtist,
      );
    }
    final bytes = ref
        .watch(
          cloudBrowseCoverProvider(
            CloudBrowseCoverRequest(
              kind: kind.name,
              uid: accountUid,
              cardPx: cardPx,
              coverRef: coverRef,
              localCoverKey: effectiveLocalCoverKey,
              albumTitle: albumTitle,
              albumArtist: albumArtist,
              trackLocators: trackLocators,
            ),
          ),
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
