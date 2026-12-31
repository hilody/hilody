// A second process for the store lock tests. Plain `dart:io`, run with the
// SDK's `dart`: locks `<dir>/.lock`, prints `locked` or `busy`, and keeps the
// lock until stdin closes.
import 'dart:io';

Future<void> main(List<String> args) async {
  final file = File('${args.single}/.lock').openSync(mode: FileMode.append);
  try {
    file.lockSync(FileLock.exclusive);
  } on FileSystemException {
    stdout.writeln('busy');
    return;
  }
  stdout.writeln('locked');
  await stdin.drain<void>();
}
