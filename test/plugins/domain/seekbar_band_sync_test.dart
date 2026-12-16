import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_limits.dart';
import 'package:hilody_ui/hilody_ui.dart' show seekBandHeight;

void main() {
  test('plugin size limit follows the seek band height', () {
    expect(seekbarBandHeight, seekBandHeight);
    expect(seekbarSizeHeightRange.max, seekBandHeight);
  });
}
