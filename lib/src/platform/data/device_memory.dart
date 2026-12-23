import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:logging/logging.dart';

final _total = RegExp(r'^MemTotal:\s+(\d+) kB', multiLine: true);

/// Total RAM in MiB from the text of `/proc/meminfo`; null when not listed.
int? parseTotalMemoryMb(String meminfo) {
  final kb = int.tryParse(_total.firstMatch(meminfo)?.group(1) ?? '');
  return kb == null ? null : kb ~/ 1024;
}

/// Total RAM of this device in MiB; null when the system does not tell.
int? readTotalMemoryMb() {
  try {
    if (Platform.isIOS) return _readSysctlMemoryMb();
    return parseTotalMemoryMb(File('/proc/meminfo').readAsStringSync());
  } on FileSystemException catch (error) {
    Logger('platform.memory').fine('No readable /proc/meminfo: $error');
    return null;
  } on ArgumentError catch (error) {
    // The function was not found: unknown memory, not a dead plugin runner.
    Logger('platform.memory').warning('No sysctlbyname', error);
    return null;
  }
}

typedef _SysctlByName = int Function(
  Pointer<Utf8>,
  Pointer<Void>,
  Pointer<Size>,
  Pointer<Void>,
  int,
);

/// iOS has no `/proc`; `hw.memsize` is the RAM in bytes, a 64-bit number.
int? _readSysctlMemoryMb() {
  final sysctl = DynamicLibrary.process()
      .lookupFunction<
        Int Function(
          Pointer<Utf8>,
          Pointer<Void>,
          Pointer<Size>,
          Pointer<Void>,
          Size,
        ),
        _SysctlByName
      >('sysctlbyname');
  return using((arena) {
    final bytes = arena<Uint64>();
    final size = arena<Size>()..value = sizeOf<Uint64>();
    final failed = sysctl(
      'hw.memsize'.toNativeUtf8(allocator: arena),
      bytes.cast(),
      size,
      nullptr,
      0,
    );
    return failed == 0 ? bytes.value ~/ (1024 * 1024) : null;
  });
}
