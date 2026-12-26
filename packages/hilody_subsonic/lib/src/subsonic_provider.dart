import 'dart:typed_data';

import 'package:hilody_source_api/hilody_source_api.dart';

import 'subsonic_client.dart';
import 'subsonic_mapping.dart';

Future<Result<T, SourceError>> _result<T>(Future<T> Function() run) async {
  try {
    return Ok(await run());
  } on SourceError catch (e) {
    return Err(e);
  }
}

final class SubsonicProvider
    implements StorageProvider, SongRefreshProvider, LyricsCertainty {
  const SubsonicProvider(this.client);
  final SubsonicClient client;

  @override
  bool get lyricsUncertain => client.extensionsPending;

  @override
  Future<Result<CloudSongItem, SourceError>> fetchSong(
    String locator, {
    required CancelToken cancel,
  }) => _result(
    () async =>
        subsonicSongItem(await client.getSong(locator, cancel), detail: true),
  );

  @override
  Future<Result<ConnectionResult, SourceError>> connect({
    required CancelToken cancel,
  }) => _result(() => client.connect(cancel));

  @override
  Future<Result<CloudFolderPage, SourceError>> browseFolders(
    String? folderId, {
    String? pageToken,
    required CancelToken cancel,
  }) async => const Err(SourceError(SourceErrorKind.protocol));

  @override
  Future<Result<SourceStreamResponse, SourceError>> openRange(
    String locator, {
    required int start,
    int? endInclusive,
    SourcePriority priority = SourcePriority.playback,
    required CancelToken cancel,
  }) => _result(
    () => client.stream(locator, start, endInclusive, priority, cancel),
  );

  @override
  Future<Result<Uint8List?, SourceError>> fetchCover(
    String locator, {
    required CancelToken cancel,
  }) => _result(() => client.cover(locator, cancel));

  @override
  Future<Result<String?, SourceError>> fetchLyrics(
    String locator, {
    required CancelToken cancel,
  }) => _result(() async {
    await client.ensureExtensions(cancel);
    if (client.songLyrics) {
      try {
        final data = await client.api(
          'getLyricsBySongId',
          args: {'id': locator},
          cancel: cancel,
        );
        if (data['lyricsList'] case {'structuredLyrics': List entries}) {
          final text = _structured(entries);
          if (text != null) {
            return text;
          }
        }
      } on SourceError catch (e) {
        if (e.kind != SourceErrorKind.notFound &&
            e.kind != SourceErrorKind.protocol) {
          rethrow;
        }
      }
    }
    final song = await client.getSong(locator, cancel);
    if (song case {'artist': String artist, 'title': String title}) {
      final data = await client.api(
        'getLyrics',
        args: {'artist': artist, 'title': title},
        cancel: cancel,
      );
      if (data['lyrics'] case {'value': String text}
          when text.trim().isNotEmpty) {
        return text;
      }
    }
    return null;
  });
}

String? _structured(List<dynamic> entries) {
  String? best;
  var score = -1;
  for (final entry in entries.whereType<SubsonicJson>()) {
    final synced = entry['synced'] == true;
    final rank = (synced ? 2 : 0) + (entry['kind'] == 'main' ? 1 : 0);
    if (rank <= score) continue;
    final lines = entry['line'];
    if (lines is! List) continue;
    final out = <String>[];
    for (final line in lines) {
      if (line case {'value': String text}) {
        if (synced) {
          if (line case {'start': int ms} when ms >= 0) {
            out.add('${_stamp(ms)}$text');
          }
        } else {
          out.add(text);
        }
      }
    }
    if (out.isEmpty) continue;
    if (synced && entry['offset'] is int) {
      out.insert(0, '[offset:${entry['offset']}]');
    }
    score = rank;
    best = out.join('\n');
  }
  return best;
}

String _stamp(int ms) {
  String digits(int n, int width) => n.toString().padLeft(width, '0');
  return '[${digits(ms ~/ 60000, 2)}:${digits(ms ~/ 1000 % 60, 2)}.${digits(ms % 1000, 3)}]';
}
