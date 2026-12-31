import 'dart:convert';
import 'dart:io';

/// Another process trying to lock the store folder [dir]; see
/// `lock_holder.dart`.
class OtherProcess {
  OtherProcess._(this._process, this.gotLock);

  final Process _process;
  final bool gotLock;

  static Future<OtherProcess> tryLock(Directory dir) async {
    final sdk = Platform.environment['FLUTTER_ROOT']!;
    final process = await Process.start('$sdk/bin/cache/dart-sdk/bin/dart', [
      File('test/playback/stream_cache/lock_holder.dart').absolute.path,
      dir.path,
    ]);
    final errors = process.stderr.transform(utf8.decoder).join();
    final answer = await process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .firstWhere((l) => l == 'locked' || l == 'busy', orElse: () => '');
    if (answer.isEmpty) {
      throw StateError('lock holder failed: ${await errors}');
    }
    return OtherProcess._(process, answer == 'locked');
  }

  Future<void> stop() async {
    await _process.stdin.close();
    await _process.exitCode;
  }
}
