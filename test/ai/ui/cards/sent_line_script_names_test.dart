import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/ui/cards/sent_line.dart';

String _line(String script) => sentLineText(
  AppLocalizationsEn(),
  SentPart(
    callId: 'c',
    state: SentState.finished,
    source: 'S',
    runs: [SentRun(script: script)],
  ),
);

void main() {
  test('names stored by older chats read like role.verb names', () {
    for (final name in ['home', 'album', 'artist', 'playlist', 'related']) {
      expect(_line('music.$name'), _line(name), reason: name);
      expect(_line(name), isNot(_line('music.search')), reason: name);
    }
  });
}
