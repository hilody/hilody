import 'dart:ffi';
import 'dart:io';

import 'bench_db.dart';

typedef _ClockGettimeC = Int32 Function(Int32, Pointer<IntPtr>);
typedef _ClockGettime = int Function(int, Pointer<IntPtr>);
typedef _MallocC = Pointer<Void> Function(IntPtr);
typedef _Malloc = Pointer<Void> Function(int);
typedef _PthreadSelfC = IntPtr Function();
typedef _PthreadSelf = int Function();

/// `CLOCK_THREAD_CPUTIME_ID` of Linux and Android.
const int _clockThreadCpuTime = 3;

class _Native {
  _Native(this.gettime, this.self, this.buffer);

  final _ClockGettime gettime;
  final _PthreadSelf self;

  /// A `struct timespec` of two word-sized integers (32 or 64 bit time_t).
  final Pointer<IntPtr> buffer;

  static final _Native? instance = _load();

  static _Native? _load() {
    if (!Platform.isLinux && !Platform.isAndroid) return null;
    try {
      final lib = DynamicLibrary.process();
      final malloc = lib.lookupFunction<_MallocC, _Malloc>('malloc');
      return _Native(
        lib.lookupFunction<_ClockGettimeC, _ClockGettime>('clock_gettime'),
        lib.lookupFunction<_PthreadSelfC, _PthreadSelf>('pthread_self'),
        malloc(2 * sizeOf<IntPtr>()).cast<IntPtr>(),
      );
    } on Object {
      return null;
    }
  }

  int? cpuNs() {
    if (gettime(_clockThreadCpuTime, buffer) != 0) return null;
    return buffer[0] * 1000000000 + buffer[1];
  }
}

/// CPU time of the running thread (`clock_gettime(CLOCK_THREAD_CPUTIME_ID)`,
/// nanoseconds). Wall time on a shared machine includes waiting for a CPU,
/// which is not what a query costs; CPU time leaves that out. It also leaves
/// out disk waits (here the data is in the OS page cache, so on a quiet
/// machine wall is about CPU; a WAL fsync is not in it). The bench database
/// is in process, so the query runs on the isolate's thread. Not
/// `/proc/thread-self/schedstat`: it counts in scheduler ticks (1 ms steps),
/// too coarse for a 5 ms sample. Where the clock is missing (other OS), or
/// the isolate moved to another thread meanwhile, there is no CPU time, never
/// a wrong one.
class ThreadClock {
  const ThreadClock._(this.thread, this.ns);

  final int thread;
  final int ns;

  /// The reading now, or null when the platform has no such clock.
  static ThreadClock? now() {
    final native = _Native.instance;
    if (native == null) return null;
    final ns = native.cpuNs();
    return ns == null ? null : ThreadClock._(native.self(), ns);
  }

  /// Milliseconds on a CPU since [start], or null when there is no clock, the
  /// thread changed, or no time was counted.
  static double? since(ThreadClock? start) {
    if (start == null) return null;
    final end = now();
    if (end == null || end.thread != start.thread) return null;
    final delta = end.ns - start.ns;
    return delta > 0 ? delta / 1e6 : null;
  }
}

/// One timed sample: wall time and, when available, CPU time, in
/// milliseconds per execution.
class Sample {
  const Sample(this.ms, this.cpuMs);
  final double ms;
  final double? cpuMs;
}

/// Runs [body] [repeat] times and returns the time of one run.
Future<Sample> timed(Future<void> Function() body, {int repeat = 1}) async {
  final clock = ThreadClock.now();
  final watch = Stopwatch()..start();
  for (var r = 0; r < repeat; r++) {
    await body();
  }
  watch.stop();
  final cpu = ThreadClock.since(clock);
  return Sample(
    watch.elapsedMicroseconds / repeat / 1000,
    cpu == null ? null : cpu / repeat,
  );
}

/// Medians of [samples]; the CPU median only when at least three samples
/// have one.
({double ms, double? cpuMs}) medianOf(List<Sample> samples) {
  final cpu = [for (final s in samples) ?s.cpuMs];
  return (
    ms: median([for (final s in samples) s.ms]),
    cpuMs: cpu.length >= 3 && cpu.length == samples.length ? median(cpu) : null,
  );
}
