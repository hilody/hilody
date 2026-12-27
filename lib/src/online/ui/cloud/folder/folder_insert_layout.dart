import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// A row that fills a height this large did not size itself.
///
/// Below the 100000 an [ErrorWidget] takes, so that one inside a column of the
/// row still reaches it.
const double _probeHeight = 50000;

/// What a row that does not size itself gets.
const double _fallbackHeight = 800;

/// One row of a source in a list: as high as it wants to be, unless it takes
/// all the height there is (a failed build, a row that expands), which would
/// put the songs out of reach.
class FiniteRow extends SingleChildRenderObjectWidget {
  const FiniteRow({super.key, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderFiniteRow();
}

class _RenderFiniteRow extends RenderProxyBox {
  @override
  void performLayout() {
    final child = this.child!;
    child.layout(
      constraints.copyWith(maxHeight: _probeHeight),
      parentUsesSize: true,
    );
    if (child.size.height >= _probeHeight) {
      child.layout(
        constraints.copyWith(maxHeight: _fallbackHeight),
        parentUsesSize: true,
      );
    }
    size = constraints.constrain(child.size);
  }
}
