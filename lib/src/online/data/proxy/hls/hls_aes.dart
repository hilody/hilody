import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import 'flat_refusal.dart';

/// Decrypts one whole HLS media segment under [key] and [iv]. Pure function
/// of its arguments so it can run on a worker isolate or in an offline
/// downloader.
typedef SegmentDecryptor = Uint8List Function(
  Uint8List key,
  Uint8List iv,
  Uint8List data,
);

const _blockBytes = 16;

/// Decrypts [data] with AES-128-CBC and removes PKCS7 padding.
///
/// Requires 16-byte [key] and [iv], a non-empty [data] whose length is a
/// multiple of 16, and a valid PKCS7 pad of 1..16 identical trailing bytes;
/// throws [FlatRefusal] with [FlatRefusalKind.invalid] otherwise.
Uint8List decryptAes128Cbc(Uint8List key, Uint8List iv, Uint8List data) {
  if (key.length != _blockBytes ||
      iv.length != _blockBytes ||
      data.isEmpty ||
      data.length % _blockBytes != 0) {
    throw const FlatRefusal(FlatRefusalKind.invalid);
  }
  final cipher = CBCBlockCipher(AESEngine())
    ..init(false, ParametersWithIV(KeyParameter(key), iv));
  final out = Uint8List(data.length);
  for (var offset = 0; offset < data.length; offset += _blockBytes) {
    cipher.processBlock(data, offset, out, offset);
  }
  final pad = out[out.length - 1];
  if (pad < 1 || pad > _blockBytes) {
    throw const FlatRefusal(FlatRefusalKind.invalid);
  }
  for (var i = out.length - pad; i < out.length; i++) {
    if (out[i] != pad) {
      throw const FlatRefusal(FlatRefusalKind.invalid);
    }
  }
  return Uint8List.sublistView(out, 0, out.length - pad);
}

/// The 16-byte big-endian IV derived from a segment's media [sequence] number
/// when `EXT-X-KEY` carries no explicit `IV`.
Uint8List hlsIv(int sequence) {
  if (sequence < 0) throw const FlatRefusal(FlatRefusalKind.invalid);
  final iv = Uint8List(_blockBytes);
  var n = sequence;
  for (var i = _blockBytes - 1; i >= 8 && n > 0; i--) {
    iv[i] = n & 0xFF;
    n >>= 8;
  }
  return iv;
}
