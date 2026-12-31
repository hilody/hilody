import 'dart:io';

/// Whether [e] says the storage is full (`ENOSPC`) or over its quota
/// (`EDQUOT`, 122 on Linux and Android, 69 on Apple systems).
bool isDiskFull(FileSystemException e) =>
    const {28, 122, 69}.contains(e.osError?.errorCode);
