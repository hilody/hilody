import 'dart:io';

import '../domain/link_opener.dart';

/// Starts a process with inherited stdio (no pipes to drain); swapped out in
/// tests.
typedef LinkProcessStarter = Future<Process> Function(
  String executable,
  List<String> arguments,
);

const _openers = [
  ['gio', 'open'],
  ['xdg-open'],
];

/// How long to wait for an opener to hand the link over to an app. Both
/// openers return right away once they have; a timeout counts as success.
const linkOpenerTimeout = Duration(seconds: 2);

/// Starts [executable] with [arguments] through a constant `sh -c` script, so
/// the opener's output (which can name the link) goes to /dev/null. The link
/// stays a separate argument: the shell never parses it. A missing opener
/// exits with 127. Public for tests.
Future<Process> startLinkProcess(String executable, List<String> arguments) =>
    Process.start('/bin/sh', [
      '-c',
      'exec "\$@" >/dev/null 2>&1',
      'sh',
      executable,
      ...arguments,
    ], mode: ProcessStartMode.inheritStdio);

/// Linux: `gio open`, then `xdg-open`, through [startLinkProcess]. The link is
/// a plain argument (never part of a script) and starts with its allowed
/// scheme, so it cannot be read as an option. An opener that is missing, fails
/// to start or exits non-zero passes to the next one.
class LinuxLinkOpener implements LinkOpener, ExternalLinkOpener {
  LinuxLinkOpener({LinkProcessStarter? start, Duration? timeout})
    : _start = start ?? startLinkProcess,
      _timeout = timeout ?? linkOpenerTimeout;

  final LinkProcessStarter _start;
  final Duration _timeout;

  /// The desktop has no share sheet.
  @override
  Future<bool> share(Uri link) async => false;

  @override
  Future<bool> open(Uri link) async =>
      isOpenableLink(link) && await _handOver(link);

  @override
  Future<bool> openExternal(Uri link) async =>
      isExternalLink(link) && await _handOver(link);

  Future<bool> _handOver(Uri link) async {
    final target = link.toString();
    for (final [executable, ...arguments] in _openers) {
      try {
        final process = await _start(executable, [...arguments, target]);
        final code = await process.exitCode.timeout(
          _timeout,
          onTimeout: () => 0,
        );
        if (code == 0) return true;
      } catch (_) {
        // Not installed or not startable: try the next opener. The error
        // text can hold the link, so it is not logged.
      }
    }
    return false;
  }
}
