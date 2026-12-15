import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/hls/flat_refusal.dart';
import 'package:kanaru/src/online/data/proxy/hls/hls_aes.dart';
import 'package:pointycastle/export.dart';

import 'support/hls_rig.dart' show segmentBytes;

Uint8List _hex(String hex) {
  final clean = hex.replaceAll(RegExp(r'\s+'), '');
  final out = Uint8List(clean.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(clean.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

Uint8List _encryptRaw(Uint8List key, Uint8List iv, Uint8List padded) {
  final cipher = CBCBlockCipher(AESEngine())
    ..init(true, ParametersWithIV(KeyParameter(key), iv));
  final out = Uint8List(padded.length);
  for (var offset = 0; offset < padded.length; offset += 16) {
    cipher.processBlock(padded, offset, out, offset);
  }
  return out;
}

Uint8List _encryptPkcs7(Uint8List key, Uint8List iv, Uint8List plain) {
  final pad = 16 - (plain.length % 16);
  final padded = Uint8List(plain.length + pad)
    ..setRange(0, plain.length, plain)
    ..fillRange(plain.length, plain.length + pad, pad);
  return _encryptRaw(key, iv, padded);
}

Matcher _refusedInvalid() => throwsA(
  isA<FlatRefusal>().having((e) => e.kind, 'kind', FlatRefusalKind.invalid),
);

void main() {
  test('RFC 3602 case 1 known vector decrypts to plaintext', () {
    final key = _hex('06a9214036b8a15b512e03d534120006');
    final iv = _hex('3dafba429d9eb430b422da802c9fac41');
    final plain = Uint8List.fromList(utf8.encode('Single block msg'));
    final rfcCipher = _hex('e353779c1079aeb82708942dbe77181a');

    final ciphertext = _encryptPkcs7(key, iv, plain);
    expect(ciphertext.sublist(0, 16), rfcCipher);
    expect(decryptAes128Cbc(key, iv, ciphertext), plain);
  });

  test('RFC 3602 case 2 known vector decrypts to plaintext', () {
    final key = _hex('c286696d887c9aa0611bbb3e2025a45a');
    final iv = _hex('562e17996d093d28ddb3ba695a2e6f58');
    final plain = _hex(
      '000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f',
    );
    final rfcCipher = _hex(
      'd296cd94c2cccf8a3a863028b5e1dc0a7586602d253cfff91b8266bea6d61ab1',
    );

    final ciphertext = _encryptPkcs7(key, iv, plain);
    expect(ciphertext.sublist(0, 32), rfcCipher);
    expect(decryptAes128Cbc(key, iv, ciphertext), plain);
  });

  test('built fMP4 segment round-trips through AES-128-CBC', () {
    final key = Uint8List.fromList(List.generate(16, (i) => i + 1));
    final iv = hlsIv(42);
    final plain = Uint8List.fromList(segmentBytes(0));
    final encrypted = _encryptPkcs7(key, iv, plain);
    expect(encrypted, isNot(plain));
    expect(decryptAes128Cbc(key, iv, encrypted), plain);
  });

  test('ciphertext lengths 0, 15 and 17 are refused', () {
    final key = Uint8List(16);
    final iv = Uint8List(16);
    expect(() => decryptAes128Cbc(key, iv, Uint8List(0)), _refusedInvalid());
    expect(() => decryptAes128Cbc(key, iv, Uint8List(15)), _refusedInvalid());
    expect(() => decryptAes128Cbc(key, iv, Uint8List(17)), _refusedInvalid());
  });

  test('key or IV length other than 16 is refused', () {
    final key = Uint8List(16);
    final iv = Uint8List(16);
    final ct = _encryptPkcs7(key, iv, Uint8List.fromList([1, 2, 3]));
    expect(() => decryptAes128Cbc(Uint8List(15), iv, ct), _refusedInvalid());
    expect(() => decryptAes128Cbc(Uint8List(17), iv, ct), _refusedInvalid());
    expect(() => decryptAes128Cbc(key, Uint8List(15), ct), _refusedInvalid());
    expect(() => decryptAes128Cbc(key, Uint8List(17), ct), _refusedInvalid());
  });

  test('invalid PKCS7 padding (0, 17, mixed bytes) is refused', () {
    final key = _hex('06a9214036b8a15b512e03d534120006');
    final iv = _hex('3dafba429d9eb430b422da802c9fac41');

    // Pad byte 0.
    final padZero = Uint8List(16);
    expect(
      () => decryptAes128Cbc(key, iv, _encryptRaw(key, iv, padZero)),
      _refusedInvalid(),
    );

    // Pad byte 17 (> block size).
    final pad17 = Uint8List(16)..fillRange(0, 16, 17);
    expect(
      () => decryptAes128Cbc(key, iv, _encryptRaw(key, iv, pad17)),
      _refusedInvalid(),
    );

    // Mixed pad bytes: last byte claims 4, preceding byte is 3.
    final mixed = Uint8List(16)
      ..[12] = 4
      ..[13] = 4
      ..[14] = 3
      ..[15] = 4;
    expect(
      () => decryptAes128Cbc(key, iv, _encryptRaw(key, iv, mixed)),
      _refusedInvalid(),
    );
  });

  test('hlsIv encodes media sequence as 16-byte big-endian', () {
    expect(hlsIv(0), Uint8List(16));
    expect(
      hlsIv(1),
      Uint8List.fromList([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1]),
    );
    expect(
      hlsIv((1 << 40) + 5),
      Uint8List.fromList([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 5]),
    );
    expect(() => hlsIv(-1), _refusedInvalid());
  });

  test(
    'benchmark: decrypt 168 x 200 KB segments',
    () {
      final key = _hex('06a9214036b8a15b512e03d534120006');
      final iv = _hex('3dafba429d9eb430b422da802c9fac41');
      final plain = Uint8List(200 * 1024);
      for (var i = 0; i < plain.length; i++) {
        plain[i] = i & 0xFF;
      }
      final encrypted = _encryptPkcs7(key, iv, plain);
      final watch = Stopwatch()..start();
      for (var i = 0; i < 168; i++) {
        decryptAes128Cbc(key, iv, encrypted);
      }
      watch.stop();
      // ignore: avoid_print
      print(
        'hls_aes benchmark: 168 x 200 KB in ${watch.elapsedMilliseconds} ms',
      );
    },
    skip: Platform.environment['HLS_AES_BENCH'] == null
        ? 'HLS_AES_BENCH not set'
        : null,
  );
}
