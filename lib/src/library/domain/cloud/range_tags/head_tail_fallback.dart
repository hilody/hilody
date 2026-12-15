import 'dart:math';

import 'tag_budget.dart';

void headTailFallback(TagBudget b) {
  final length = min(b.size, 65536);
  b.ensure(b.size - length, length);
}
