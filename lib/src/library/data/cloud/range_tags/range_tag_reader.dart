import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'package:hilody_source_api/hilody_source_api.dart';

import '../../../domain/cloud/range_tags/range_planner.dart';
import '../../../domain/cloud/range_tags/tag_budget.dart';
import 'folder_cover_pass.dart';
import 'range_mirror.dart';

/// The server failed, on one file or on all: it says nothing about the file.
bool serverError(SourceError error) {
  final status = error.statusCode;
  return status != null && status >= 500 && status < 600;
}

bool fileScoped(SourceError error) =>
    error.kind == SourceErrorKind.notFound ||
    error.kind == SourceErrorKind.protocol ||
    error.statusCode == 403 ||
    serverError(error);

/// A request that got no answer: one is bad luck, several in a row are the
/// connection.
bool unanswered(SourceError error) =>
    error.kind == SourceErrorKind.timeout ||
    (error.kind == SourceErrorKind.unreachable && error.statusCode == null);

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
  Map<String, SourceError> errors,
});
typedef DecodeTags<T> = Future<Map<String, T>> Function(List<String> paths);

final class RangeTagReader<T> {
  RangeTagReader(this.source, this.cache, this.uid, this.decode, {this.covers});
  final StorageProvider source;
  final Directory cache;
  final String uid;
  final DecodeTags<T> decode;
  final FolderCoverPass? covers;

  static const _unansweredLimit = 3;
  int _unanswered = 0;

  /// What ended the pass: nothing more is sent after it.
  SourceError? _fatal;

  Future<R> _send<R>(Future<R> Function() request) async {
    if (_fatal case final error?) throw error;
    try {
      final result = await request();
      _unanswered = 0;
      return result;
    } on SourceError catch (e) {
      if (_fatal case final first?) throw first;
      if (unanswered(e)) {
        if (++_unanswered >= _unansweredLimit) _fatal = e;
      } else if (!fileScoped(e)) {
        _fatal = e;
      }
      rethrow;
    }
  }

  /// Whether [error] costs one file and leaves the pass running.
  bool _perFile(SourceError error) =>
      _fatal == null && (fileScoped(error) || unanswered(error));

  Future<Uint8List> _read(
    RemoteEntry entry,
    TagRange range,
    CancelToken cancel,
  ) => _send(() => _openAndRead(entry, range, cancel));

  Future<Uint8List> _openAndRead(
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

  static const _pictureWorkers = 4;

  /// Bigger pictures are fetched one at a time, to bound the memory held.
  static const _aheadLimit = 8 * 1024 * 1024;

  /// Fetches a few at once the pictures [FolderCoverPass.visit] would fetch one
  /// by one. A key without a value is filled; a value is that file's failure,
  /// for its turn. A failure of the source is thrown once every read has ended.
  Future<Map<String, (Object, StackTrace)?>> _fetchPictures(
    Iterable<({RemoteEntry entry, File file, EmbeddedPicture? picture})> ready,
    CancelToken cancel,
  ) async {
    final pass = covers;
    if (pass == null) return const {};
    // One of each picture in a folder: the others reuse its cover.
    final seen = <(String, String)>{};
    final queue = [
      for (final (:entry, :file, :picture) in ready)
        if (picture != null &&
            picture.gaps.isNotEmpty &&
            picture.totalLength <= _aheadLimit &&
            pass.fetches(entry.locator, picture) &&
            seen.add((folderKeyOf(entry.locator), picture.signature)))
          (entry: entry, file: file, picture: picture),
    ];
    final fetched = <String, (Object, StackTrace)?>{};
    (Object, StackTrace)? fatal;
    var next = 0;
    Future<void> worker() async {
      while (fatal == null && !cancel.isCancelled && next < queue.length) {
        final (:entry, :file, :picture) = queue[next++];
        try {
          await fillPictureGaps(file, picture, (r) => _read(entry, r, cancel));
          fetched[entry.locator] = null;
        } catch (e, st) {
          if (e is RangeTagFailure ||
              e is FormatException ||
              (e is SourceError && _perFile(e))) {
            fetched[entry.locator] = (e, st);
          } else {
            fatal ??= (e, st);
          }
        }
      }
    }

    await Future.wait(List.generate(_pictureWorkers, (_) => worker()));
    if (_fatal case final error?) throw error;
    if (fatal case (final error, final trace)?) {
      Error.throwWithStackTrace(error, trace);
    }
    return fetched;
  }

  Future<RangeTags<T>> read(
    List<RemoteEntry> entries, {
    required CancelToken cancel,
    bool isolateSingleFailure = false,
  }) async {
    final tags = <String, T>{}, failures = <String, RangeTagFailure>{};
    final errors = <String, SourceError>{};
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
          errors[path] = error;
          failures[path] = error.kind == SourceErrorKind.notFound
              ? RangeTagFailure.notFound
              : RangeTagFailure.source;
          if (serverError(error)) {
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
              if (!_perFile(e) ||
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
        final fetched = await _fetchPictures(ready, cancel);
        check();
        for (final item in ready) {
          final key = item.entry.locator;
          if (decoded.containsKey(item.file.path)) {
            tags[key] = decoded[item.file.path] as T;
          } else {
            failures[key] = RangeTagFailure.malformed;
          }
          try {
            var picture = item.picture;
            if (fetched.containsKey(key)) {
              if (fetched[key] case (final error, final trace)?) {
                Error.throwWithStackTrace(error, trace);
              }
              picture = (
                totalLength: picture!.totalLength,
                gaps: const [],
                signature: picture.signature,
              );
            }
            await covers?.visit(
              (locator) => _send(() async {
                final result = await source.fetchCover(locator, cancel: cancel);
                return switch (result) {
                  Ok(:final value) => value,
                  Err(:final error) => throw error,
                };
              }),
              item.entry,
              item.file,
              picture,
              (r) => _read(item.entry, r, cancel),
              cancel,
            );
          } on FolderCoverSkipped {
            failures[key] = RangeTagFailure.source;
          } on SourceError catch (e) {
            if (!_perFile(e)) rethrow;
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
    return (tags: tags, failures: failures, errors: errors);
  }
}
