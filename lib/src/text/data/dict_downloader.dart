import 'dart:async';
import 'dart:io';

import '../../foundation/async/cancel_token.dart';
import '../../foundation/async/download_progress.dart';
import '../../foundation/async/serial_chain.dart';
import '../../foundation/result.dart';
import '../../plugins/domain/net/fetch_failure.dart';
import '../../rust/api/dictionary.dart' as native;
import '../../rust/api/error.dart';
import '../domain/dict_status.dart';
import '../domain/romanizer.dart';
import 'dict_catalog_client.dart';
import 'dict_storage.dart';

typedef InstallDictionary = Future<int> Function(
  File,
  Directory,
  DictEntry,
  CancelToken,
);

Future<int> _install(
  File archive,
  Directory dir,
  DictEntry entry,
  CancelToken token,
) async {
  final job = native.DictionaryJob();
  final detach = token.listen(job.cancel);
  try {
    return await native.installDictionary(
      archive: archive.path,
      destination: dir.path,
      sha256: entry.sha256,
      unpackedBytes: entry.unpackedBytes,
      job: job,
    );
  } finally {
    detach();
    job.dispose();
  }
}

/// One writer for the shared catalog, staging area and version pointers. Only
/// the ZIP transfer runs outside the queue, so languages do not wait for each
/// other's network.
class DictDownloader implements DictCatalog {
  DictDownloader(
    this.client,
    this.storage, {
    this.install = _install,
    this.broken,
  }) : _entries = client.cached() {
    for (final lang in ReadingLang.values) {
      _states[lang] = _read(lang);
    }
    unawaited(_sweepLeftovers());
  }
  final DictCatalogClient client;
  final DictStorage storage;
  final InstallDictionary install;

  /// Asked instead of looking for a load marker: a marker also exists while a
  /// load is running.
  final bool Function(ReadingLang)? broken;
  Map<ReadingLang, DictEntry> _entries;
  final _states = <ReadingLang, DictStatus>{};
  final _events = StreamController<(ReadingLang, DictStatus)>.broadcast();
  final _jobs = <ReadingLang, CancelToken>{};
  final _waiting = <CancelToken>{};
  final _queue = SerialChain();

  /// Removes what a killed process left behind, without waiting for a download.
  Future<void> _sweepLeftovers() async {
    try {
      await _queue.run(() async {
        if (!_events.isClosed && await storage.root.exists()) {
          await storage.sweep();
        }
      });
    } on Object {
      // Housekeeping only: the next download sweeps again and reports errors.
    }
  }

  /// Runs [action] alone; a job cancelled while it waits does nothing.
  Future<void> _exclusive(CancelToken token, Future<void> Function() action) {
    _waiting.add(token);
    return _queue.run(() async {
      _waiting.remove(token);
      if (token.isCancelled) return;
      try {
        await action();
      } finally {
        await storage.cleanTemps();
      }
    });
  }

  DictStatus _read(ReadingLang lang) {
    try {
      final current = storage.current(lang);
      if (current != null) {
        if (broken?.call(lang) ?? storage.marker(current.dir).existsSync()) {
          return const DictError(DictErrorKind.loadFailed);
        }
        return DictDownloaded(
          sizeBytes: current.size,
          version: current.version,
        );
      }
      return DictNotDownloaded(
        estimatedSizeBytes:
            _entries[lang]?.sizeBytes ??
            switch (lang) {
              ReadingLang.ja => 10000000,
              ReadingLang.zh => 5000000,
              ReadingLang.ko => null,
            },
      );
    } on FileSystemException {
      return const DictError(DictErrorKind.storage);
    }
  }

  @override
  DictStatus statusOf(ReadingLang lang) => _states[lang]!;
  @override
  Stream<DictStatus> watch(ReadingLang lang) => Stream.multi((controller) {
    controller.add(statusOf(lang));
    final sub = _events.stream
        .where((event) => event.$1 == lang)
        .listen((event) => controller.add(event.$2), onDone: controller.close);
    controller.onCancel = sub.cancel;
  });
  void _emit(ReadingLang lang, DictStatus state) {
    if (_events.isClosed) return;
    _states[lang] = state;
    _events.add((lang, state));
  }

  /// The engine could not load the installed dictionary; downloading it again
  /// replaces it.
  void loadFailed(ReadingLang lang) {
    if (_jobs.containsKey(lang)) return;
    _emit(lang, const DictError(DictErrorKind.loadFailed));
  }

  void dispose() {
    for (final job in _jobs.values) {
      job.cancel();
    }
    unawaited(_events.close());
  }

  @override
  Future<void> cancel(ReadingLang lang) async {
    final token = _jobs[lang];
    if (token == null || statusOf(lang) is! DictDownloading) return;
    token.cancel();
    // A waiting job owns nothing on the final paths, so the language is free
    // now. A running one stops by itself and then reports the disk state.
    if (_waiting.contains(token)) {
      _jobs.remove(lang);
      _emit(lang, _read(lang));
    }
  }

  @override
  Future<bool> download(ReadingLang lang) => _run(lang, false);
  @override
  Future<void> remove(ReadingLang lang) => _run(lang, true);

  Future<bool> _run(ReadingLang lang, bool removing) async {
    if (!lang.needsDictionary || _events.isClosed || _jobs.containsKey(lang)) {
      return false;
    }
    final token = _jobs[lang] = CancelToken();
    if (!removing) _emit(lang, const DictDownloading());
    try {
      if (removing) {
        await _exclusive(token, () => storage.remove(lang));
      } else {
        await _download(lang, token);
      }
      if (_owns(lang, token)) _emit(lang, _read(lang));
    } on Object catch (e) {
      if (!_owns(lang, token)) return token.isCancelled;
      final kind = switch (e) {
        DictErrorKind k => k,
        FileSystemException() => DictErrorKind.storage,
        SocketException() => DictErrorKind.network,
        NativeError(detail: 'checksum') => DictErrorKind.checksum,
        NativeError(
          kind: NativeErrorKind.io ||
              NativeErrorKind.permissionDenied ||
              NativeErrorKind.notFound,
        ) =>
          DictErrorKind.storage,
        NativeError(kind: NativeErrorKind.cancelled) => DictErrorKind.cancelled,
        FormatException() || NativeError() => DictErrorKind.corrupt,
        _ => DictErrorKind.unknown,
      };
      _emit(
        lang,
        token.isCancelled || kind == DictErrorKind.cancelled
            ? _read(lang)
            : DictError(kind),
      );
    } finally {
      if (identical(_jobs[lang], token)) _jobs.remove(lang);
    }
    return token.isCancelled;
  }

  /// False once disposed, or once a cancelled job gave up its language.
  bool _owns(ReadingLang lang, CancelToken token) =>
      !_events.isClosed && identical(_jobs[lang], token);

  Future<void> _download(ReadingLang lang, CancelToken token) async {
    late DictEntry entry;
    await _exclusive(token, () async {
      await storage.sweep();
      final refreshed = await client.refresh(token);
      if (token.isCancelled) return;
      _entries = refreshed;
      for (final other in ReadingLang.values) {
        if (statusOf(other) is DictNotDownloaded) _emit(other, _read(other));
      }
      entry = _entries[lang] ?? (throw DictErrorKind.corrupt);
    });
    if (token.isCancelled) return;
    final archive = storage.newArchive(lang);
    try {
      final result = await client.fetcher.getToFile(
        entry.url,
        archive,
        expectedSize: entry.sizeBytes,
        maxBytes: entry.sizeBytes,
        cancel: token,
        onProgress: (n, _) => _emit(
          lang,
          DictDownloading(DownloadProgress.downloading(n, entry.sizeBytes)),
        ),
      );
      if (token.isCancelled) return;
      if (result case Err(:final error)) {
        throw error.kind == FetchFailureKind.tooLarge
            ? DictErrorKind.corrupt
            : DictErrorKind.network;
      }
      await _exclusive(token, () => _installArchive(entry, archive, token));
    } finally {
      await storage.discard(archive);
    }
  }

  Future<void> _installArchive(
    DictEntry entry,
    File archive,
    CancelToken token,
  ) async {
    final dir = storage.destination(entry);
    for (final other in ReadingLang.values) {
      if (other != entry.language &&
          storage.current(other)?.dir.parent.path == dir.parent.path) {
        throw DictErrorKind.corrupt;
      }
    }
    await dir.parent.create(recursive: true);
    if (token.isCancelled) return;
    final staged = Directory('${dir.path}.new');
    try {
      if (_owns(entry.language, token)) {
        _emit(
          entry.language,
          const DictDownloading(DownloadProgress.installing()),
        );
      }
      final size = await install(archive, staged, entry, token);
      if (token.isCancelled) return;
      await storage.publish(entry, staged, size, token);
    } finally {
      if (await staged.exists()) await staged.delete(recursive: true);
    }
  }
}
