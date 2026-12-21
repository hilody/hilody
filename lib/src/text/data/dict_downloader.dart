import 'dart:async';
import 'dart:io';

import '../../foundation/async/cancel_token.dart';
import '../../foundation/async/serial_chain.dart';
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

/// One writer for the shared catalog, staging area and version pointers.
class DictDownloader implements DictCatalog {
  DictDownloader(this.client, this.storage, {this.install = _install})
    : _entries = client.cached() {
    for (final lang in ReadingLang.values) {
      _states[lang] = _read(lang);
    }
  }
  final DictCatalogClient client;
  final DictStorage storage;
  final InstallDictionary install;
  Map<ReadingLang, DictEntry> _entries;
  final _states = <ReadingLang, DictStatus>{};
  final _events = StreamController<(ReadingLang, DictStatus)>.broadcast();
  final _jobs = <ReadingLang, CancelToken>{};
  final _queue = SerialChain();

  DictStatus _read(ReadingLang lang) {
    try {
      final current = storage.current(lang);
      if (current != null) {
        if (storage.marker(current.dir).existsSync()) {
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

  void dispose() {
    for (final job in _jobs.values) {
      job.cancel();
    }
    unawaited(_events.close());
  }

  @override
  Future<void> cancel(ReadingLang lang) async {
    _jobs[lang]?.cancel();
  }

  @override
  Future<void> download(ReadingLang lang) => _run(lang, false);
  @override
  Future<void> remove(ReadingLang lang) => _run(lang, true);

  Future<void> _run(ReadingLang lang, bool removing) async {
    if (!lang.needsDictionary || _events.isClosed || _jobs.containsKey(lang)) {
      return;
    }
    final token = _jobs[lang] = CancelToken();
    if (!removing) _emit(lang, const DictDownloading());
    try {
      await _queue.run(() async {
        if (token.isCancelled) return;
        if (removing) {
          await storage.remove(lang);
          return;
        }
        try {
          await storage.sweep();
          final refreshed = await client.refresh(token);
          if (token.isCancelled) return;
          _entries = refreshed;
          for (final other in ReadingLang.values) {
            if (statusOf(other) is DictNotDownloaded) {
              _emit(other, _read(other));
            }
          }
          final entry = _entries[lang];
          if (entry == null) throw DictErrorKind.corrupt;
          await _download(entry, token);
        } finally {
          await storage.cleanTemps();
        }
      });
      if (!_events.isClosed) _emit(lang, _read(lang));
    } on Object catch (e) {
      if (_events.isClosed) return;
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
      _jobs.remove(lang);
    }
  }

  Future<void> _download(DictEntry entry, CancelToken token) async {
    final dir = storage.destination(entry);
    for (final other in ReadingLang.values) {
      if (other != entry.language &&
          storage.current(other)?.dir.parent.path == dir.parent.path) {
        throw DictErrorKind.corrupt;
      }
    }
    if (token.isCancelled) return;
    final result = await client.fetcher.getToFile(
      entry.url,
      storage.archive,
      expectedSize: entry.sizeBytes,
      maxBytes: entry.sizeBytes,
      cancel: token,
      onProgress: (n, _) => _emit(
        entry.language,
        DictDownloading(progress: (n / entry.sizeBytes).clamp(0, 1)),
      ),
    );
    if (token.isCancelled) return;
    if (!result.isOk) throw DictErrorKind.network;
    await dir.parent.create(recursive: true);
    if (token.isCancelled) return;
    final staged = Directory('${dir.path}.new');
    try {
      final size = await install(storage.archive, staged, entry, token);
      if (token.isCancelled) return;
      await storage.publish(entry, staged, size, token);
    } finally {
      if (await staged.exists()) await staged.delete(recursive: true);
    }
  }
}
