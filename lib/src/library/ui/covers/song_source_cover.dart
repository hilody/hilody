import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../media/domain/remote_covers.dart';
import '../../../media/state/remote_covers_provider.dart';
import '../edit/song_lookup_sources.dart';

const _size = 56.0;
const _badge = 18.0;
const _ring = 2.0;

/// The picture of a source's result: a 56 cover with the source's icon on its
/// corner, or the icon alone in the box when there is no picture to show.
/// A screen reader hears [sourceName].
class SongSourceCover extends ConsumerStatefulWidget {
  const SongSourceCover({
    super.key,
    required this.sourceId,
    required this.sourceName,
    this.artworks = const [],
  });

  final String sourceId;
  final String sourceName;

  /// Links with the install that gave each, the preferred one first. The next
  /// is asked only once the ones before are known to have no picture.
  final List<({String sourceId, String url})> artworks;

  @override
  ConsumerState<SongSourceCover> createState() => _SongSourceCoverState();
}

class _SongSourceCoverState extends ConsumerState<SongSourceCover> {
  /// The links whose files did not decode.
  final _broken = <({String sourceId, String url})>{};

  /// The link whose picture is shown. It stays first, so a source that answers
  /// late does not take its place.
  ({String sourceId, String url})? _shown;

  @override
  Widget build(BuildContext context) {
    String? path;
    ({String sourceId, String url})? art;
    final kept = widget.artworks.contains(_shown) ? _shown : null;
    for (final link in [?kept, ...widget.artworks.where((a) => a != kept)]) {
      if (_broken.contains(link)) continue;
      // One recording has many pictures, so the link is the cache item.
      final cover = RemoteCoverRef(
        installId: link.sourceId,
        kind: RemoteCoverKind.album,
        itemId: link.url,
        url: link.url,
      );
      final result = ref
          .watch(remoteCoverProvider((ref: cover, urgent: false)))
          .value;
      // Only a miss for good moves on to the next link.
      if (result case RemoteCoverNone(retryAt: null)) continue;
      if (result case RemoteCoverFiles(:final thumbPath)) {
        path = thumbPath;
        art = _shown = link;
      }
      break;
    }
    return Semantics(
      label: widget.sourceName,
      child: SizedBox.square(
        dimension: _size,
        child: path == null ? _alone(context) : _covered(context, path, art!),
      ),
    );
  }

  Widget _avatar(double size) =>
      SongSourceAvatar(widget.sourceId, widget.sourceName, size: size);

  Widget _alone(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: KRadius.sm,
    ),
    child: Center(child: _avatar(KIconSize.lg)),
  );

  Widget _covered(
    BuildContext context,
    String path,
    ({String sourceId, String url}) art,
  ) => Stack(
    clipBehavior: Clip.none,
    children: [
      // The row is a button, not an image, to a screen reader.
      ExcludeSemantics(
        child: KCover(
          // A new link must not start with the error of the one before.
          key: ValueKey(path),
          image: FileImage(File(path)),
          size: _size,
          placeholderSeed: widget.sourceId,
          errorFallback: Builder(
            builder: (context) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) setState(() => _broken.add(art));
              });
              return const SizedBox.square(dimension: _size);
            },
          ),
        ),
      ),
      PositionedDirectional(
        end: -KSpace.x1,
        bottom: -KSpace.x1,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(_badge / 4 + _ring),
          ),
          child: Padding(
            padding: const EdgeInsets.all(_ring),
            child: _avatar(_badge),
          ),
        ),
      ),
    ],
  );
}
