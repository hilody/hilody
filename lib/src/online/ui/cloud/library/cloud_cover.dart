import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../library/state/cloud/browse/cloud_browse_providers.dart';
import '../cloud_kinds.dart';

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
    final bytes = ref
        .watch(
          cloudBrowseCoverProvider(
            CloudBrowseCoverRequest(
              kind: kind.name,
              uid: accountUid,
              cardPx: cardPx,
              coverRef: coverRef,
              localCoverKey: localCoverKey,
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
