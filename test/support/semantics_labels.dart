import 'dart:ui' show Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every label in the live semantics tree (needs `tester.ensureSemantics()`).
/// `find.bySemanticsLabel` and `tester.getSemantics` can answer from a node
/// the tree no longer holds; this reads the tree itself.
List<String> semanticsLabels(WidgetTester tester) => [
  for (final node in _liveNodes(tester))
    if (node.label.isNotEmpty) node.label,
];

/// The nodes of the live semantics tree that say they have the focus.
List<SemanticsNode> focusedSemantics(WidgetTester tester) => [
  for (final node in _liveNodes(tester))
    if (node.getSemanticsData().flagsCollection.isFocused == Tristate.isTrue)
      node,
];

List<SemanticsNode> _liveNodes(WidgetTester tester) {
  final nodes = <SemanticsNode>[];
  void walk(SemanticsNode node) {
    nodes.add(node);
    node.visitChildren((child) {
      walk(child);
      return true;
    });
  }

  final root =
      tester.binding.renderViews.first.owner?.semanticsOwner?.rootSemanticsNode;
  if (root != null) walk(root);
  return nodes;
}
