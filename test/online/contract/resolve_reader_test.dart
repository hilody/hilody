import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/contract/resolve_reader.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/domain/contract/online_output_exception.dart';

OnlineCard read(Object? v) => readResolveOutput(jsonEncode(v));

void main() {
  test('each card kind reads', () {
    for (final k in OnlineCardKind.values) {
      expect(read({'kind': k.name, 'id': '1', 'title': 'T'}).kind, k);
    }
  });

  test('refused outputs throw one fixed reason', () {
    for (final (v, reason) in [
      ({'kind': 'genre', 'id': '1', 'title': 'T'}, 'resolve card is not valid'),
      (
        {'id': 'https://x.example/a', 'title': 'T'},
        'resolve card is not valid',
      ),
      (<String, Object>{}, 'resolve card is not valid'),
      (<Object>[], 'resolve output must be an object'),
    ]) {
      expect(
        () => read(v),
        throwsA(
          isA<OnlineOutputException>().having((e) => e.reason, 'r', reason),
        ),
      );
    }
  });
}
