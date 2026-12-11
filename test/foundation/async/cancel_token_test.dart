import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/async/cancel_token.dart';

void main() {
  test('cancel calls each listener once, even when cancelled twice', () {
    final token = CancelToken();
    var calls = 0;
    token.listen(() => calls++);
    token.listen(() => calls++);
    token.cancel();
    token.cancel();
    expect(token.isCancelled, isTrue);
    expect(calls, 2);
    expect(token.listenerCount, 0);
  });

  test('a listener removed before cancel is not called', () {
    final token = CancelToken();
    var calls = 0;
    final remove = token.listen(() => calls++);
    expect(token.listenerCount, 1);
    remove();
    expect(token.listenerCount, 0);
    token.cancel();
    expect(calls, 0);
  });

  test('listening to a cancelled token calls at once and keeps nothing', () {
    final token = CancelToken()..cancel();
    var calls = 0;
    token.listen(() => calls++);
    expect(calls, 1);
    expect(token.listenerCount, 0);
  });
}
