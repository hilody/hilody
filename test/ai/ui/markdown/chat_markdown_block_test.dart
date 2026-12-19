import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/ui/markdown/chat_markdown_block.dart';

void main() {
  ChatLine classify(String s) => classifyLine(s, prev: null, afterBlank: false);

  test('a citation after text is dropped, the text stays', () {
    final l = classify('- Foo de Bar [[t:925]]');
    expect(l.kind, ChatLineKind.bullet);
    expect([for (final s in l.spans) s.text].join(), 'Foo de Bar');
    final t = classify('Foo de Bar [[t:925]]');
    expect(t.kind, ChatLineKind.text);
    expect([for (final s in t.spans) s.text].join(), isNot(contains('[[t:')));
  });

  test('a citation alone on its line is still a track row', () {
    final l = classify('[[t:925]]');
    expect(l.kind, ChatLineKind.track);
    expect(l.id, '925');
  });
}
