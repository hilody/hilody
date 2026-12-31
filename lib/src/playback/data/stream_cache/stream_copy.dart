part of 'stream_store.dart';

/// Which store folder prefix a source's songs live under.
enum StreamRoute { cloud, plugin }

/// A cached song: `(sources.uid, locator)`. Only hashes reach the disk.
class StreamKey {
  StreamKey(StreamRoute route, String uid, String locator)
    : group = _groupName(route, uid),
      item = _hash(jsonEncode([uid, locator]));

  final String group;
  final String item;

  String get _id => '$group/$item';
}

String _hash(String text) => sha256.convert(utf8.encode(text)).toString();

String _groupName(StreamRoute route, String uid) =>
    '${route.name}-${_hash(uid)}';

/// One stored copy of a song, with its own data file. Once dropped it takes no
/// more bytes; a reader that already has the file open can finish.
class StreamCopy {
  StreamCopy._(
    this._slot,
    this.code,
    this.info,
    this.ranges,
    this._lastUsed, {
    this._padding = 0,
  });

  final _Slot _slot;
  final String code;
  final StreamEntryInfo info;

  /// The bytes present: those on disk and the padding. Read it, do not change
  /// it.
  final ByteRanges ranges;

  /// Bytes inside [ranges] never written: holes of the file, read as zeros.
  int get padding => _padding;
  int _padding;

  /// Bytes on disk, what the limits count.
  int get bytes => ranges.length - _padding;

  bool get complete => ranges.covers(info.total);

  bool get dead => _dead;
  var _dead = false;

  /// Its data file exists.
  var _live = false;

  /// A write failed: nothing more goes in during this run.
  var _failed = false;
  var _headTaken = false;
  var _uncommitted = 0;
  DateTime _lastUsed;
  RandomAccessFile? _writer;

  Future<void> _closeWriter() async {
    final writer = _writer;
    _writer = null;
    try {
      await writer?.close();
    } on FileSystemException catch (e) {
      _log.warning('stream cache close failed: ${e.osError?.errorCode}');
    }
  }
}

/// The state of one song across its copies. All disk work of the song runs on
/// [chain], in order.
class _Slot {
  _Slot(this.group, this.item);

  final String group;
  final String item;
  final chain = SerialChain();
  StreamCopy? current;
  var holds = 0;

  /// Its JSON could not be deleted, so no new copy may sit beside it.
  var blocked = false;
}

/// The read handle of one playback. Reads queue up: a `RandomAccessFile` takes
/// one operation at a time.
class StreamReader {
  StreamReader._(this._copy, this._file);

  final StreamCopy _copy;
  final RandomAccessFile _file;
  final _chain = SerialChain();
  var _closed = false;

  /// Up to [max] stored bytes from [offset]; null when that byte is not stored
  /// or cannot be read.
  Future<Uint8List?> read(int offset, int max) => _chain.run(() async {
    final end = _copy.ranges.availableEnd(offset);
    if (_closed || end == null || max <= 0) return null;
    final length = min(max, end - offset);
    try {
      await _file.setPosition(offset);
      final bytes = await _file.read(length);
      return bytes.length == length ? bytes : null;
    } on FileSystemException catch (e) {
      _log.warning('stream cache read failed: ${e.osError?.errorCode}');
      return null;
    }
  });

  Future<void> close() => _chain.run(() async {
    if (_closed) return;
    _closed = true;
    try {
      await _file.close();
    } on FileSystemException catch (e) {
      _log.warning('stream cache close failed: ${e.osError?.errorCode}');
    }
  });
}
