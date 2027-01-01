/// Why a music file on this device is listed as not fully read.
enum UnreadableReason {
  /// Its tags could not be read.
  broken,

  /// Only its cover could not be read.
  cover,

  /// Never read so far; the next scan tries again.
  transient,
}

/// One file the last read of failed, by its full path.
typedef UnreadableFile = ({String path, UnreadableReason reason});
