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
    this.artwork,
  });

  final String sourceId;
  final String sourceName;

  /// The link and the install that gave it.
  final ({String sourceId, String url})? artwork;

  @override
  ConsumerState<SongSourceCover> createState() => _SongSourceCoverState();
}

class _SongSourceCoverState extends ConsumerState<SongSourceCover> {
  /// The link whose file did not decode.
  String? _broken;

  @override
  Widget build(BuildContext context) {
    final art = widget.artwork;
    String? path;
    if (art != null && art.url != _broken) {
      // One recording has many pictures, so the link is the cache item.
      final cover = RemoteCoverRef(
        installId: art.sourceId,
        kind: RemoteCoverKind.album,
        itemId: art.url,
        url: art.url,
      );
      final result = ref.watch(
        remoteCoverProvider((ref: cover, urgent: false)),
      );
      if (result.value case RemoteCoverFiles(:final thumbPath)) {
        path = thumbPath;
      }
    }
    return Semantics(
      label: widget.sourceName,
      child: SizedBox.square(
        dimension: _size,
        child: path == null ? _alone(context) : _covered(context, path),
      ),
    );
  }

  Widget _avatar(double size) =>
      SongSourceAvatar(widget.sourceId, widget.sourceName, size: size);

  Widget _alone(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      borderRadius: KRadius.sm,
    ),
    child: Center(child: _avatar(KIconSize.lg)),
  );

  Widget _covered(BuildContext context, String path) => Stack(
    clipBehavior: Clip.none,
    children: [
      KCover(
        image: FileImage(File(path)),
        size: _size,
        placeholderSeed: widget.sourceId,
        errorFallback: Builder(
          builder: (context) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) setState(() => _broken = widget.artwork?.url);
            });
            return const SizedBox.square(dimension: _size);
          },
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
