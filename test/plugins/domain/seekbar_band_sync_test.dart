import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/plugins/domain/package/seekbar_limits.dart';
import 'package:kanaru_ui/kanaru_ui.dart' show seekBandHeight;

void main() {
  test('plugin size limit follows the seek band height', () {
    expect(seekbarBandHeight, seekBandHeight);
    expect(seekbarSizeHeightRange.max, seekBandHeight);
  });
}
