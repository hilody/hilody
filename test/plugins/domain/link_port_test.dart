import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/domain/net/link_port.dart';

void main() {
  test('a written port is seen, the default one too', () {
    expect(writesPort('https://a.com:443/x'), isTrue);
    expect(writesPort(r'https:\\a.com:443/'), isTrue);
    expect(writesPort(r'https:/\a.com:443/'), isTrue);
    expect(writesPort('https://[::1]/x'), isFalse);
    expect(writesPort('https://a.com/x:1'), isFalse);
  });

  test('text without // writes no port', () {
    expect(writesPort(''), isFalse);
    expect(writesPort('/abc'), isFalse);
    expect(writesPort('a'), isFalse);
  });
}
