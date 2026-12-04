import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:kanaru/src/playback/data/seek_skin_loader.dart';

/// A 2 x 2 image that tests can count and check for disposal.
Future<ui.Image> makeTestImage() {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    const ui.Rect.fromLTWH(0, 0, 2, 2),
    ui.Paint()..color = const ui.Color(0xFF00AA00),
  );
  return recorder.endRecording().toImage(2, 2);
}

class FakeCodec implements ui.Codec {
  FakeCodec(this._owner, {this.frames = 1});

  final FakeCodecFactory _owner;
  final int frames;
  bool disposed = false;

  @override
  int get frameCount => frames;

  @override
  int get repetitionCount => 0;

  @override
  Future<ui.FrameInfo> getNextFrame() async {
    final image = await makeTestImage();
    _owner.created.add(image);
    return _Frame(image);
  }

  @override
  void dispose() => disposed = true;
}

class _Frame implements ui.FrameInfo {
  _Frame(this.image);

  @override
  final ui.Image image;

  @override
  Duration get duration => Duration.zero;
}

/// A codec factory that records its calls and the images it handed out, and
/// can hold every call until [release] (to test cancellation and queueing).
class FakeCodecFactory {
  final created = <ui.Image>[];
  final codecs = <FakeCodec>[];
  final sizes = <(int?, int?)>[];
  int calls = 0;
  int inFlight = 0;
  int maxInFlight = 0;
  bool hold = false;
  int frames = 1;
  Object? failWith;
  final _gates = <Completer<void>>[];

  Future<ui.Codec> call(
    Uint8List bytes, {
    int? targetWidth,
    int? targetHeight,
  }) async {
    calls++;
    sizes.add((targetWidth, targetHeight));
    inFlight++;
    if (inFlight > maxInFlight) maxInFlight = inFlight;
    try {
      if (hold) {
        final gate = Completer<void>();
        _gates.add(gate);
        await gate.future;
      }
      final error = failWith;
      if (error != null) throw error;
      final codec = FakeCodec(this, frames: frames);
      codecs.add(codec);
      return codec;
    } finally {
      inFlight--;
    }
  }

  /// Lets every held call finish.
  void release() {
    hold = false;
    for (final g in _gates) {
      if (!g.isCompleted) g.complete();
    }
    _gates.clear();
  }

  int get heldCount => _gates.where((g) => !g.isCompleted).length;

  SeekSkinLoader loader({Duration? timeBox}) => SeekSkinLoader(
    codecFactory: call,
    timeBox: timeBox ?? const Duration(seconds: 5),
  );

  /// Created images not yet disposed.
  int get live => created.where((i) => !i.debugDisposed).length;
}
