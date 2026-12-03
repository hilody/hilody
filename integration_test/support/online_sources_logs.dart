import 'package:flutter/foundation.dart' show debugPrint;
import 'package:logging/logging.dart';

/// Removes what must never reach a report: URLs and long id-like runs
/// (tokens, locators).
String redact(String s, {String token = ''}) {
  var out = s;
  if (token.isNotEmpty) out = out.replaceAll(token, '<token>');
  return out
      .replaceAll(
        RegExp(r'[a-z][a-z0-9+.-]*://\S+', caseSensitive: false),
        '<url>',
      )
      .replaceAll(RegExp(r'[A-Za-z0-9_\-]{24,}'), '<id>');
}

/// One report line of the all-sources test.
void say(String line, {String token = ''}) =>
    debugPrint('[online-sources-it] ${redact(line, token: token)}');

/// The `online.proxy` WARNING / SEVERE records of the source being played.
class ProxyLogs {
  final lines = <String>[];
  int warn = 0;
  int severe = 0;
  String? firstSevere;

  void reset() {
    lines.clear();
    warn = 0;
    severe = 0;
    firstSevere = null;
  }

  void add(LogRecord r) {
    if (!r.loggerName.startsWith('online.proxy')) return;
    if (r.level < Level.WARNING) return;
    final text = '${r.level.name} ${r.message} ${r.error ?? ''}'.trim();
    lines.add(text);
    if (r.level >= Level.SEVERE) {
      severe++;
      firstSevere ??= text;
    } else {
      warn++;
    }
  }
}
