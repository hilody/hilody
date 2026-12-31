import 'dart:io';

import '../../foundation/domain/stored_data.dart';
import '../domain/dict_status.dart';
import '../domain/romanizer.dart';
import 'dict_storage.dart';

/// The downloaded dictionaries, as a category of the storage page. A broken
/// one still takes its space, so disk decides what is installed.
class DictionaryFiles implements StoredData {
  DictionaryFiles(this._storage, this._catalog);

  final DictStorage _storage;
  final DictCatalog _catalog;

  Map<ReadingLang, InstalledDict> get _installed => {
    for (final lang in ReadingLang.values.where((l) => l.needsDictionary))
      lang: ?_storage.current(lang),
  };

  bool get isEmpty => _installed.isEmpty;

  @override
  String get id => 'text.dictionaries';

  @override
  Future<int> sizeBytes() async =>
      _installed.values.fold<int>(0, (sum, dict) => sum + dict.size);

  /// Removes through the catalog, as the dictionary rows of the reading page
  /// do. It reports no error itself and does nothing while one downloads.
  @override
  Future<void> clear() async {
    for (final lang in _installed.keys) {
      await _catalog.remove(lang);
    }
    if (!isEmpty) throw const FileSystemException('dictionaries not removed');
  }
}
