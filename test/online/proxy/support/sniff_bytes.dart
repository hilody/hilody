import 'dart:convert';
import 'dart:typed_data';

/// One valid MPEG-1 layer III frame header: 128 kbps, 44.1 kHz.
final mpegFrameHeader = Uint8List.fromList([0xFF, 0xFB, 0x90, 0x00]);

/// A 417-byte 128 kbps frame (header + zero payload).
Uint8List mpegFrame() {
  final frame = Uint8List(417);
  frame.setRange(0, 4, mpegFrameHeader);
  return frame;
}

/// [bytes] long, made of repeated valid frames.
Uint8List mp3Stream(int bytes) {
  final out = Uint8List(bytes);
  final frame = mpegFrame();
  for (var i = 0; i < bytes; i += frame.length) {
    final n = i + frame.length > bytes ? bytes - i : frame.length;
    out.setRange(i, i + n, frame);
  }
  return out;
}

/// An ID3v2 tag whose body is [size] bytes (header excluded), optionally
/// with the footer flag and footer bytes. [body] fills the start of it.
Uint8List id3Tag(int size, {bool footer = false, List<int> body = const []}) {
  final out = Uint8List(10 + size + (footer ? 10 : 0));
  out.setRange(0, 3, ascii.encode('ID3'));
  out[3] = 4;
  out[5] = footer ? 0x10 : 0;
  out[6] = (size >> 21) & 0x7F;
  out[7] = (size >> 14) & 0x7F;
  out[8] = (size >> 7) & 0x7F;
  out[9] = size & 0x7F;
  out.setRange(10, 10 + body.length, body);
  return out;
}

Uint8List concat(List<List<int>> parts) =>
    Uint8List.fromList([for (final p in parts) ...p]);

Uint8List zeros(int n) => Uint8List(n);

Uint8List text(String s) => Uint8List.fromList(ascii.encode(s));

/// `[0..4) = size`, `ftyp` at 4, then `isom` padded to [size].
Uint8List ftyp(int size) {
  final out = Uint8List(size < 12 ? 12 : size);
  out[0] = (size >> 24) & 0xFF;
  out[1] = (size >> 16) & 0xFF;
  out[2] = (size >> 8) & 0xFF;
  out[3] = size & 0xFF;
  out.setRange(4, 12, ascii.encode('ftypisom'));
  return out;
}

Uint8List ebml() => Uint8List.fromList([0x1A, 0x45, 0xDF, 0xA3, 0x9F, 0x42]);

Uint8List m3uText() => text('#EXTM3U\n#EXT-X-VERSION:3\n');
