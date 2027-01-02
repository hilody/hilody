import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/conversation/parts_codec.dart';

void main() {
  test('the asked tools of a message round-trip', () {
    const part = AskedToolsPart(['web_search']);
    expect(partToJson(part)['t'], 'asked_tools');
    final back = decodeParts(encodeParts([part])).single;
    expect(back, part);
    expect(askedTools([back, const TextPart('x')]), {'web_search'});
    expect(askedTools(const [TextPart('x')]), isEmpty);
  });

  test('the sources of a search round-trip without snippets', () {
    const part = WebSourcesPart(
      callId: 'c1',
      provider: 'Tavily',
      sources: [WebSource(id: 'w1', title: 'A', url: 'https://example.com/')],
    );
    expect(partToJson(part), {
      't': 'web_sources',
      'callId': 'c1',
      'provider': 'Tavily',
      'sources': [
        {'id': 'w1', 'title': 'A', 'url': 'https://example.com/'},
      ],
    });
    final back = decodeParts(encodeParts([part])).single;
    expect(back, part);
    expect(back.hashCode, part.hashCode);
  });

  test('a damaged sources part is kept as unknown', () {
    const damaged =
        '{"v":1,"parts":[{"t":"web_sources","callId":"c1","provider":"p",'
        '"sources":[{"id":"w1"}]}]}';
    expect(decodeParts(damaged).single, isA<UnknownPart>());
  });
}
