import 'dart:async';
import 'dart:io';

import 'package:logging/logging.dart';

import '../../foundation/async/cancel_token.dart';
import '../../foundation/async/serial_chain.dart';
import '../../rust/api/error.dart';
import '../../rust/api/text.dart' as native;
import '../domain/romanizer.dart';
import 'dict_storage.dart';

final _log = Logger('hilody.text.dict_engine');

typedef LoadDictionary = Future<void> Function(String path);
typedef UnloadDictionary = Future<void> Function(ReadingLang lang);

/// The languages whose engine reads a downloaded dictionary.
final Map<ReadingLang, LoadDictionary> nativeDictLoaders = {
  ReadingLang.ja: (path) => native.loadJaDictionary(path: path),
  ReadingLang.zh: (path) => native.loadZhDictionary(path: path),
};

Future<void> nativeDictUnload(ReadingLang lang) =>
    native.unloadText(lang: native.TextLangDto.values.byName(lang.name));

/// Which dictionary the native engine holds, per language: loads it before
/// the first read, unloads it when unused, and lets nobody read it while its
/// files change.
class DictEngine {
  DictEngine({
    required this.storage,
    Map<ReadingLang, LoadDictionary>? loaders,
    this.unload = nativeDictUnload,
    this.idle = const Duration(seconds: 60),
  }) : _slots = {
         for (final entry in (loaders ?? nativeDictLoaders).entries)
           entry.key: _Slot(entry.value),
       };

  final DictStorage Function() storage;
  final UnloadDictionary unload;
  final Duration idle;
  final Map<ReadingLang, _Slot> _slots;

  /// Told when an installed dictionary cannot be loaded.
  void Function(ReadingLang)? onLoadFailed;

  /// Runs [batch] with [lang]'s installed dictionary loaded. Without a usable
  /// one the batch still runs: the engine then reads what needs none.
  Future<T> read<T>(
    ReadingLang lang,
    Future<T> Function() batch, {
    CancelToken? cancel,
  }) async {
    final slot = _slots[lang];
    if (slot == null) return batch();
    while (slot.held != null) {
      await slot.held!.future;
    }
    // Given up while it waited: nothing to load for it.
    if (cancel?.isCancelled ?? false) return batch();
    slot.readers++;
    slot.timer?.cancel();
    try {
      await _ensure(lang, slot);
      return await batch();
    } finally {
      if (--slot.readers == 0) {
        slot.drained?.complete();
        slot.drained = null;
        if (slot.path != null && !_disposed) {
          slot.timer = Timer(idle, () => unawaited(_drop(lang, slot)));
        }
      }
    }
  }

  /// [InstalledDict.cacheVersion] of the dictionary a read of [lang] would use
  /// now; null without a usable one.
  String? versionOf(ReadingLang lang) {
    final slot = _slots[lang];
    if (slot == null || slot.held != null) return null;
    final dict = _installed(lang);
    if (dict == null) return null;
    return _broken(slot, dict) ? null : dict.cacheVersion;
  }

  /// Whether the installed dictionary of [lang] cannot be used. A marker of a
  /// load that is running now does not count.
  bool isBroken(ReadingLang lang) {
    final slot = _slots[lang];
    final dict = slot == null ? null : _installed(lang);
    return dict != null && _broken(slot!, dict);
  }

  bool _broken(_Slot slot, InstalledDict dict) {
    final path = dict.dir.path;
    return slot.path != path &&
        (slot.failed == path || storage().marker(dict.dir).existsSync());
  }

  /// Unloads [lang] after its running reads and keeps later ones waiting until
  /// [resume]. Completes before the files may be touched.
  Future<void> release(ReadingLang lang) async {
    final slot = _slots[lang];
    if (slot == null) return;
    slot.held ??= Completer<void>();
    while (slot.readers > 0) {
      await (slot.drained ??= Completer<void>()).future;
    }
    slot.timer?.cancel();
    slot.path = null;
    slot.failed = null;
    await slot.native.run(() => unload(lang));
  }

  void resume(ReadingLang lang) {
    final slot = _slots[lang];
    slot?.held?.complete();
    slot?.held = null;
  }

  /// Frees what no read is using (memory pressure).
  Future<void> releaseUnused() async {
    for (final MapEntry(key: lang, value: slot) in _slots.entries) {
      await _drop(lang, slot);
    }
  }

  bool _disposed = false;

  void dispose() {
    _disposed = true;
    for (final slot in _slots.values) {
      slot.timer?.cancel();
    }
  }

  InstalledDict? _installed(ReadingLang lang) {
    try {
      return storage().current(lang);
    } on FileSystemException {
      return null;
    }
  }

  Future<void> _ensure(ReadingLang lang, _Slot slot) async {
    final dict = _installed(lang);
    if (dict == null) return;
    final path = dict.dir.path;
    // Loaded, or loading for another read: wait for the same load.
    if (slot.path == path) return slot.loading;
    if (slot.failed == path) return;
    // Left by a load that killed the process: loading again could repeat it.
    if (storage().marker(dict.dir).existsSync()) {
      slot.failed = path;
      onLoadFailed?.call(lang);
      return;
    }
    slot.path = path;
    return slot.loading = _load(lang, slot, path);
  }

  Future<void> _load(ReadingLang lang, _Slot slot, String path) async {
    try {
      await slot.native.run(() => slot.load(path));
    } on Object catch (e) {
      _log.warning(
        'dictionary load failed (${lang.name}): '
        '${e is NativeError ? e.kind.name : e.runtimeType}',
      );
      if (slot.path == path) slot.path = null;
      slot.failed = path;
      // A failed load leaves the engine's earlier version mapped, which
      // nothing here would count or unload any more.
      await _unload(lang, slot);
      onLoadFailed?.call(lang);
    }
  }

  Future<void> _drop(ReadingLang lang, _Slot slot) async {
    if (slot.readers > 0 || slot.held != null || slot.path == null) return;
    slot.timer?.cancel();
    slot.path = null;
    await _unload(lang, slot);
  }

  /// Queued before any later load, so it cannot undo that one.
  Future<void> _unload(ReadingLang lang, _Slot slot) async {
    try {
      await slot.native.run(() => unload(lang));
    } on Object catch (e) {
      _log.warning('dictionary unload failed (${lang.name}): ${e.runtimeType}');
    }
  }
}

class _Slot {
  _Slot(this.load);

  final LoadDictionary load;

  /// Native loads and unloads in call order.
  final native = SerialChain();

  /// Directory loaded or loading.
  String? path;
  Future<void>? loading;

  /// Directory that did not load; tried again after a [DictEngine.release].
  String? failed;
  int readers = 0;
  Completer<void>? drained;
  Completer<void>? held;
  Timer? timer;
}
