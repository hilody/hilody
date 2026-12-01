import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/read_notes.dart';

void main() {
  test('keeps 20 texts and counts the rest', () {
    final n = ReadNotes();
    for (var i = 0; i < 25; i++) {
      n.add('n$i');
    }
    expect(n.texts, hasLength(20));
    expect(n.dropped, 5);
    expect(n.summary(), '25 dropped: n0; n1; n2; n3; n4');
  });

  test('no notes, no summary', () {
    expect(ReadNotes().summary(), isNull);
  });
}
