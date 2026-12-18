import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../../../foundation/async/cancel_token.dart';
import '../../../../foundation/result.dart';
import '../../../../storage/domain/cloud/remote_entry.dart';
import '../../../../storage/domain/cloud/source_error.dart';
import '../../../../storage/domain/cloud/storage_provider.dart';
import '../../../../storage/domain/net/source_priority.dart';
import '../../../domain/cloud/range_tags/range_planner.dart';
import '../../../domain/cloud/range_tags/tag_budget.dart';
import 'folder_cover_pass.dart';
import 'range_mirror.dart';

bool _serverError(SourceError error) {
  final status = error.statusCode;
  return status != null && status >= 500 && status < 600;
}

bool fileScoped(SourceError error) =>
    error.kind == SourceErrorKind.notFound ||
    error.kind == SourceErrorKind.protocol ||
    error.statusCode == 403 ||
    _serverError(error);

enum RangeTagFailure implements Exception {
  budget,
  malformed,
  unknownSize,
  noRange,
  notFound,
  source,
}

typedef RangeTags<T> = ({
  Map<String, T> tags,
  Map<String, RangeTagFailure> failures,
});
typedef DecodeTags<T> = Future<Map<String, T>> Function(List<String> paths);

final class RangeTagReader<T> {
  const RangeTagReader(
    this.source,
    this.cache,
    this.uid,
    this.decode, {
    this.covers,
  });
  final StorageProvider source;
  final Directory cache;
  final String uid;
  final DecodeTags<T> decode;
  final FolderCoverPass? covers;

  Future<Uint8List> _read(
    RemoteEntry entry,
    TagRange range,
    CancelToken cancel,
  ) async {
    final end = range.start + range.length - 1;
    final result = await source.openRange(
      entry.locator,
      start: range.start,
      endInclusive: end,
      priority: SourcePriority.scan,
      cancel: cancel,
    );
    if (result case Err(:final error)) throw error;
    if (result case Ok(:final value)) {
      try {
        if (value.status == 200) throw RangeTagFailure.noRange;
        final contentRange = value.headers['content-range'];
        if (value.status != 206 ||
            contentRange != 'bytes ${range.start}-$end/${entry.size}') {
          throw const SourceError(SourceErrorKind.protocol);
        }
        final data = BytesBuilder(copy: false);
        await for (final chunk in value.body) {
          if (data.length + chunk.length > range.length) {
            throw const SourceError(SourceErrorKind.protocol);
          }
          data.add(chunk);
        }
        if (data.length != range.length) {
          throw const SourceError(SourceErrorKind.protocol);
        }
        return data.takeBytes();
      } finally {
        value.close();
      }
    }
    throw const SourceError(SourceErrorKind.protocol);
  }

  Future<({File file, EmbeddedPicture? picture})> _prepare(
    RemoteEntry entry,
    RangeMirror mirror,
    CancelToken cancel,
  ) async {
    final size = entry.size;
    if (size == null || size <= 0) throw RangeTagFailure.unknownSize;
    final chunks = <RangeChunk>[];
    const planner = RangePlanner();
    while (true) {
      final step = planner.plan(entry.locator, size, chunks);
      final range = step.next;
      if (range == null) {
        final file = await mirror.write(entry.locator, size, chunks);
        return (file: file, picture: _embeddedPicture(step.pictures, chunks));
      }
      final bytes = await _read(entry, range, cancel);
      chunks.add((start: range.start, bytes: bytes));
    }
  }

  static const _signaturePrefixBytes = 4096;

  static EmbeddedPicture? _embeddedPicture(
    List<TagRange> pictures,
    List<RangeChunk> chunks,
  ) {
    if (pictures.isEmpty) return null;
    var totalLength = 0;
    final gaps = <TagRange>[];
    final sigData = BytesBuilder(copy: false);
    for (final pic in pictures) {
      totalLength += pic.length;
      final picEnd = pic.start + pic.length;
      var offset = pic.start;
      for (final c in chunks) {
        if (c.start <= offset) offset = max(offset, c.start + c.bytes.length);
      }
      final remaining = picEnd - offset;
      if (remaining > 0) {
        gaps.add((start: offset, length: remaining));
      }
      sigData.add(utf8.encode('${pic.length}:'));
      final prefixEnd = min(
        min(offset, picEnd),
        pic.start + _signaturePrefixBytes,
      );
      var pos = pic.start;
      while (pos < prefixEnd) {
        RangeChunk? found;
        for (final c in chunks) {
          if (pos >= c.start && pos < c.start + c.bytes.length) {
            found = c;
            break;
          }
        }
        if (found == null) break;
        final takeEnd = min(prefixEnd, found.start + found.bytes.length);
        sigData.add(
          found.bytes.sublist(pos - found.start, takeEnd - found.start),
        );
        pos = takeEnd;
      }
      sigData.addByte(0);
    }
    return (
      totalLength: totalLength,
      gaps: List.unmodifiable(gaps),
      signature: sha256.convert(sigData.takeBytes()).toString(),
    );
  }

  Future<RangeTags<T>> read(
    List<RemoteEntry> entries, {
    required CancelToken cancel,
    bool isolateSingleFailure = false,
  }) async {
    final tags = <String, T>{}, failures = <String, RangeTagFailure>{};
    void check() {
      if (cancel.isCancelled) {
        throw const SourceError(SourceErrorKind.cancelled);
      }
    }

    const batchSize = 16;
    for (var i = 0; i < entries.length; i += batchSize) {
      check();
      final mirror = await RangeMirror.create(cache, uid);
      try {
        final batch = entries.skip(i).take(batchSize);
        var serverFailures = 0;
        void recordFailure(String path, SourceError error) {
          failures[path] = error.kind == SourceErrorKind.notFound
              ? RangeTagFailure.notFound
              : RangeTagFailure.source;
          if (_serverError(error)) {
            serverFailures++;
            // A whole batch failed. Use the controller's source backoff.
            if (serverFailures == batchSize) {
              throw SourceError(
                SourceErrorKind.rateLimited,
                statusCode: error.statusCode,
              );
            }
          }
        }

        final prepared = await Future.wait(
          batch.map((entry) async {
            try {
              final result = await _prepare(entry, mirror, cancel);
              return (entry: entry, file: result.file, picture: result.picture);
            } on SourceError catch (e) {
              // Keep the strict single-file API for direct range validation.
              if (!fileScoped(e) ||
                  (entries.length == 1 && !isolateSingleFailure)) {
                rethrow;
              }
              recordFailure(entry.locator, e);
            } on TagBudgetExceeded {
              failures[entry.locator] = RangeTagFailure.budget;
            } on FormatException {
              failures[entry.locator] = RangeTagFailure.malformed;
            } on RangeTagFailure catch (e) {
              failures[entry.locator] = e;
            }
            return null;
          }),
        );
        check();
        final ready = prepared.nonNulls;
        if (ready.isEmpty) continue;
        final decoded = await decode([
          for (final item in ready) item.file.path,
        ]);
        check();
        for (final item in ready) {
          final key = item.entry.locator;
          if (decoded.containsKey(item.file.path)) {
            tags[key] = decoded[item.file.path] as T;
          } else {
            failures[key] = RangeTagFailure.malformed;
          }
          try {
            await covers?.visit(
              source,
              item.entry,
              item.file,
              item.picture,
              (r) => _read(item.entry, r, cancel),
              cancel,
            );
          } on FolderCoverSkipped {
            failures[key] = RangeTagFailure.source;
          } on SourceError catch (e) {
            if (!fileScoped(e)) rethrow;
            recordFailure(key, e);
          } on FormatException {
            failures[key] = RangeTagFailure.malformed;
          } on RangeTagFailure catch (e) {
            failures[key] = e;
          }
          check();
        }
      } finally {
        await mirror.close();
      }
    }
    return (tags: tags, failures: failures);
  }
}
