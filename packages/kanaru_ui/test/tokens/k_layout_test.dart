import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

void main() {
  test('a shelf card is 128 wide on the mobile shell, 150 on desktop', () {
    // The sizes are written here on purpose (design decision), not read back
    // from the token.
    expect(KLayout.shelfCard(FormFactor.mobile), 128);
    expect(KLayout.shelfCard(FormFactor.desktop), 150);
  });
}
