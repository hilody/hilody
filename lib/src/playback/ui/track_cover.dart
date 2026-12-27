import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:path/path.dart' as p;

import '../../media/domain/cover_files.dart';
import '../../media/domain/remote_covers.dart';
import '../../media/domain/track_art.dart';
import '../../media/state/remote_covers_provider.dart';
import '../../platform/state/platform_providers.dart';
import '../state/cover_providers.dart';

/// Cover of a track from the cache folder. Falls back to the placeholder
/// (coloured from [TrackArt.seed]: album key or title) when the key is null, malformed
/// or its file is gone. A valid key whose file is missing is reported once to
/// [coverMissesProvider] so the scanner can extract it again. After the
/// covers are extracted the widget stays on the placeholder until it is
/// rebuilt with a new key or remounted.
///
/// An art without a valid cover key that came from a plugin ([TrackArt.remote])
/// shows the cover the remote covers port holds for it (the 256 px file, or the
/// 1024 px one for [CoverSize.full]); a local cover always wins and the port
/// is not read for it.
class TrackCover extends ConsumerStatefulWidget {
  const TrackCover({
    super.key,
    required this.art,
    required this.size,
    required this.dimension,
    this.radius,
    this.circle = false,
    this.blankUntilImage = false,
    this.decodeSize,
    this.decodePixels,
    this.filterQuality = FilterQuality.medium,
    this.blurSigma,
    this.thumbWhileLoading = false,
  });

  final TrackArt art;
  final CoverSize size;
  final double dimension;
  final BorderRadius? radius;
  final bool circle;
  final bool blankUntilImage;
  final double? decodeSize;

  /// See [KCover.decodePixels] and [KCover.filterQuality].
  final int? decodePixels;
  final FilterQuality filterQuality;

  /// Draws the cover blurred this much, as a ground for text; a song without
  /// one is a plain colour.
  final double? blurSigma;

  /// Until the picture is there, draws the thumb as the small players hold it
  /// in memory (decoded for a card), for a cover that takes over from one of
  /// them.
  final bool thumbWhileLoading;

  @override
  ConsumerState<TrackCover> createState() => _TrackCoverState();
}

class _TrackCoverState extends ConsumerState<TrackCover> {
  File? _file;
  bool _missing = false;
  int _check = 0;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(TrackCover old) {
    super.didUpdateWidget(old);
    if (old.art.coverKey != widget.art.coverKey || old.size != widget.size) {
      _resolve();
    }
  }

  void _resolve() {
    final key = widget.art.coverKey;
    final ticket = ++_check;
    _missing = false;
    if (key == null || !isCoverKey(key)) {
      _file = null;
      return;
    }
    final cache = ref.read(appPathsProvider).cacheDir.path;
    final file = _file = File(
      p.join(cache, coverRelativePath(key, widget.size)),
    );
    // The image is tried at once; this check only reports an evicted file.
    file.exists().then((exists) {
      if (!mounted || ticket != _check || exists) return;
      ref.read(coverMissesProvider).report(key);
      setState(() => _missing = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    var file = _missing ? null : _file;
    final remote = widget.art.remote;
    final thumb = widget.thumbWhileLoading;
    File? preview;
    if (thumb && file != null) {
      preview = File(
        p.join(
          ref.read(appPathsProvider).cacheDir.path,
          coverRelativePath(widget.art.coverKey!, CoverSize.thumb),
        ),
      );
    }
    if (_file == null && remote != null) {
      if (thumb) {
        final small = ref.watch(
          remoteCoverProvider((ref: remote, urgent: false)),
        );
        if (small.value case RemoteCoverFiles(:final thumbPath)) {
          preview = File(thumbPath);
        }
      }
      final result = ref.watch(
        remoteCoverProvider((
          ref: remote,
          urgent: widget.size == CoverSize.full,
        )),
      );
      if (result.value case RemoteCoverFiles(
        :final thumbPath,
        :final fullPath,
      )) {
        file = File(widget.size == CoverSize.full ? fullPath : thumbPath);
      }
    }
    final sigma = widget.blurSigma;
    if (sigma != null) {
      return KBlurredPicture(
        image: file == null ? null : FileImage(file),
        size: widget.dimension,
        sigma: sigma,
        color: KCoverPlaceholderColors.of(
          widget.art.seed,
          Brightness.dark,
        ).fill,
      );
    }
    return KCover(
      image: file == null ? null : FileImage(file),
      size: widget.dimension,
      placeholderSeed: widget.art.seed,
      radius: widget.radius,
      circle: widget.circle,
      blankUntilImage: widget.blankUntilImage,
      decodeSize: widget.decodeSize,
      decodePixels: widget.decodePixels,
      filterQuality: widget.filterQuality,
      preview: preview == null ? null : FileImage(preview),
      previewSize: KMediaCard.coverSize,
    );
  }
}
