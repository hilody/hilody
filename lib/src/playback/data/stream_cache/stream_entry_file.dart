import 'dart:convert';
import 'dart:io';

import 'byte_ranges.dart';

/// What a stored copy is a copy of. Never holds a URL, header, token, locator
/// or title.
class StreamEntryInfo {
  const StreamEntryInfo({
    required this.trackUid,
    required this.total,
    required this.format,
    this.etag,
    this.revision,
    this.sizeBytes,
    this.configSignature,
  });

  /// `tracks.uid`, to find the track row again.
  final String trackUid;

  /// Size of the whole file.
  final int total;
  final String format;
  final String? etag;

  /// `tracks.revision` and `tracks.size_bytes` when the copy was made.
  final String? revision;
  final int? sizeBytes;

  /// Signature of the plugin config that produced the stream.
  final String? configSignature;
}

/// The `<item>.json` of a copy: which data file it describes and which bytes
/// of it are good.
class StreamEntryFile {
  const StreamEntryFile({
    required this.code,
    required this.info,
    required this.ranges,
  });

  /// Names the data file, so an old JSON never describes a newer copy.
  final String code;
  final StreamEntryInfo info;
  final ByteRanges ranges;

  static const _version = 1;
  static final codePattern = RegExp(r'^[0-9a-f]{32}$');

  Future<void> write(File file) => file.writeAsString(
    jsonEncode({
      'v': _version,
      'code': code,
      'track': info.trackUid,
      'total': info.total,
      'format': info.format,
      'etag': info.etag,
      'revision': info.revision,
      'size': info.sizeBytes,
      'config': info.configSignature,
      'ranges': [
        for (final (start, end) in ranges.ranges) [start, end],
      ],
    }),
    flush: true,
  );

  /// Null when the content cannot be trusted. The code goes into a file name,
  /// so it is checked like any outside input.
  static StreamEntryFile? decode(List<int> bytes) {
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      return null;
    }
    if (json
        case {
          'v': _version,
          'code': final String code,
          'track': final String track,
          'total': final int total,
          'format': final String format,
          'etag': final String? etag,
          'revision': final String? revision,
          'size': final int? size,
          'config': final String? config,
          'ranges': final List<Object?> spans,
        }
        when codePattern.hasMatch(code) && total > 0 && spans.isNotEmpty) {
      final ranges = ByteRanges();
      for (final span in spans) {
        if (span case [final int start, final int end]
            when start >= 0 && start < end && end <= total) {
          ranges.add(start, end);
        } else {
          return null;
        }
      }
      return StreamEntryFile(
        code: code,
        info: StreamEntryInfo(
          trackUid: track,
          total: total,
          format: format,
          etag: etag,
          revision: revision,
          sizeBytes: size,
          configSignature: config,
        ),
        ranges: ranges,
      );
    }
    return null;
  }
}
