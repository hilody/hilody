import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/domain/web_view.dart';

void main() {
  test('a host is shown with a port of its own only', () {
    String label(String url) => webHostLabel(Uri.parse(url));
    expect(label('https://nas.vn/a'), 'nas.vn');
    expect(label('https://nas.vn:443/a'), 'nas.vn');
    expect(label('https://nas.vn:8443/a'), 'nas.vn:8443');
    expect(label('https://[::1]:8443/'), '[::1]:8443');
  });

  test('main frame opens https only, sub-frames also data, blob, about', () {
    for (final scheme in [
      'https',
      'http',
      'data',
      'blob',
      'about',
      'intent',
      'file',
      'content',
      'javascript',
      'market',
    ]) {
      final url = Uri(scheme: scheme, path: 'x');
      expect(
        isAllowedWebNavigation(url, mainFrame: true),
        scheme == 'https',
        reason: 'main $scheme',
      );
      expect(
        isAllowedWebNavigation(url, mainFrame: false),
        const ['https', 'data', 'blob', 'about'].contains(scheme),
        reason: 'sub $scheme',
      );
    }
  });

  String? address(String typed) => switch (parseTypedAddress(typed)) {
    TypedWebAddress(:final url) => url.toString(),
    TypedInvalidAddress() => 'invalid',
    TypedOtherScheme() => 'scheme',
  };

  test('typed addresses', () {
    final cases = {
      'nhaccuatui.com': 'https://nhaccuatui.com',
      '  HTTPS://Example.com/a  ': 'https://example.com/a',
      'nas.vn:8443': 'https://nas.vn:8443',
      'nas.vn:8443/music': 'https://nas.vn:8443/music',
      'nas.vn:65535?x': 'https://nas.vn:65535?x',
      'localhost:8080#a': 'https://localhost:8080#a',
      '[::1]:8443': 'https://[::1]:8443',
      'zingmp3.vn/#/album': 'https://zingmp3.vn/#/album',
      r'https:\\example.com\a': 'https://example.com/a',
      'example.com/a?to=http://b': 'https://example.com/a?to=http://b',
      'nas.vn:0': 'invalid',
      'nas.vn:99999': 'invalid',
      'nas.vn:': 'scheme',
      'http:': 'scheme',
      'http://example.com': 'scheme',
      'intent://x': 'scheme',
      'javascript:alert(1)': 'scheme',
      'mailto:a@b.vn': 'scheme',
      'https:example.com': 'invalid',
      'https://': 'invalid',
      'user@example.com': 'invalid',
      'https://user:pw@example.com': 'invalid',
      '@example.com': 'invalid',
      'two words': 'invalid',
      'exa mple.com': 'invalid',
      'nhạc.vn': 'invalid',
      'a\nb.com': 'invalid',
      '   ': 'invalid',
    };
    for (final MapEntry(key: typed, value: expected) in cases.entries) {
      expect(address(typed), expected, reason: typed);
    }
  });

  test('longer than 2000 characters is refused', () {
    final fits = 'a.vn/${'x' * (2000 - 5)}';
    expect(address(fits), 'https://$fits');
    expect(address('${fits}x'), 'invalid');
  });
}
