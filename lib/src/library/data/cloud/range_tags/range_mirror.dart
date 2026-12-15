import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../../../domain/cloud/range_tags/tag_budget.dart';

String _hash(String value) => sha256.convert(utf8.encode(value)).toString();

String _base(String key) {
  final base = key.split('/').last;
  if (base.isEmpty ||
      base == '.' ||
      base == '..' ||
      base.contains(RegExp(r'[\\:\x00]'))) {
    throw const FormatException();
  }
  return base;
}

final class RangeMirror {
  RangeMirror._(this.directory);
  final Directory directory;
  static Future<RangeMirror> create(Directory cache, String uid) async {
    final root = await Directory('${cache.path}/cloud-scan/${_hash(uid)}')
        .create(recursive: true);
    return RangeMirror._(await root.createTemp('batch-'));
  }

  Future<File> write(String key, int size, List<RangeChunk> chunks) async {
    final base = _base(key);
    final parent = await Directory('${directory.path}/${_hash(key)}').create();
    final file = File('${parent.path}/$base');
    final handle = await file.open(mode: FileMode.write);
    try {
      await handle.truncate(size);
      for (final chunk in chunks) {
        if (chunk.start < 0 || chunk.start + chunk.bytes.length > size) {
          throw const FormatException();
        }
        await handle.setPosition(chunk.start);
        await handle.writeFrom(chunk.bytes);
      }
    } finally {
      await handle.close();
    }
    return file;
  }

  Future<void> close() async {
    await directory.delete(recursive: true);
  }
}
