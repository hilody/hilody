import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every label in the live semantics tree (needs `tester.ensureSemantics()`).
/// `find.bySemanticsLabel` and `tester.getSemantics` can answer from a node
/// the tree no longer holds; this reads the tree itself.
List<String> semanticsLabels(WidgetTester tester) {
  final labels = <String>[];
  void walk(SemanticsNode node) {
    if (node.label.isNotEmpty) labels.add(node.label);
    node.visitChildren((child) {
      walk(child);
      return true;
    });
  }

  final root =
      tester.binding.renderViews.first.owner?.semanticsOwner?.rootSemanticsNode;
  if (root != null) walk(root);
  return labels;
}
