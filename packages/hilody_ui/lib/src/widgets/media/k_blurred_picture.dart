import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// [image] blurred over a square of [size], or a plain [color] without one.
///
/// The blur is drawn into an image once for a picture and a size; every frame
/// after only shows that image. A live filter would run again each frame on a
/// renderer that does not cache it.
class KBlurredPicture extends StatefulWidget {
  const KBlurredPicture({
    super.key,
    required this.image,
    required this.size,
    required this.sigma,
    required this.color,
  });

  final ImageProvider? image;
  final double size;
  final double sigma;

  /// Shown without a picture, and until it is drawn.
  final Color color;

  @override
  State<KBlurredPicture> createState() => _KBlurredPictureState();
}

class _KBlurredPictureState extends State<KBlurredPicture> {
  ImageStream? _stream;
  late final _listener = ImageStreamListener(_draw, onError: (_, _) {});
  ui.Image? _blurred;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(KBlurredPicture old) {
    super.didUpdateWidget(old);
    if (old.image == widget.image &&
        old.size == widget.size &&
        old.sigma == widget.sigma) {
      return;
    }
    // Never the picture of another song under these lines.
    if (old.image != widget.image) _show(null);
    _resolve(force: true);
  }

  void _resolve({bool force = false}) {
    final image = widget.image;
    final stream = image == null
        ? null
        // The blur loses the detail: no need for the screen's pixel density.
        : ResizeImage(
            image,
            width: widget.size.ceil(),
            height: widget.size.ceil(),
            policy: ResizeImagePolicy.fit,
          ).resolve(createLocalImageConfiguration(context));
    if (!force && stream?.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream?..addListener(_listener);
  }

  void _draw(ImageInfo info, bool synchronous) {
    final source = info.image;
    final side = widget.size.ceil();
    final crop = source.width < source.height ? source.width : source.height;
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
      source,
      Rect.fromCenter(
        center: Offset(source.width / 2, source.height / 2),
        width: crop.toDouble(),
        height: crop.toDouble(),
      ),
      Rect.fromLTWH(0, 0, side.toDouble(), side.toDouble()),
      Paint()
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: widget.sigma,
          sigmaY: widget.sigma,
          tileMode: TileMode.clamp,
        ),
    );
    final picture = recorder.endRecording();
    final blurred = picture.toImageSync(side, side);
    picture.dispose();
    info.dispose();
    _show(blurred);
  }

  void _show(ui.Image? image) {
    final old = _blurred;
    if (old == null && image == null) return;
    setState(() => _blurred = image);
    old?.dispose();
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _blurred?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final blurred = _blurred;
    return SizedBox.square(
      dimension: widget.size,
      child: blurred == null
          ? ColoredBox(color: widget.color)
          : RawImage(image: blurred, fit: BoxFit.fill),
    );
  }
}
