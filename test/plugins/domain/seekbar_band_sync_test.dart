import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_limits.dart';
import 'package:hilody_ui/hilody_ui.dart'
    show seekBandHeight, skinSizeMaxWidth, skinThumbMaxSize;

void main() {
  test('plugin size limits match hilody_ui caps', () {
    expect(seekbarBandHeight, seekBandHeight);
    expect(seekbarThumbSizeRange.max, skinThumbMaxSize);
    expect(seekbarEmitterSizeWidthRange.max, skinSizeMaxWidth);
    expect(seekbarEmitterSizeHeightRange.max, seekBandHeight);
  });
}
