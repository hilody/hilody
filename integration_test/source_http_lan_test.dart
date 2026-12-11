import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/storage/data/net/source_http_client.dart';
import 'package:kanaru/src/storage/domain/net/source_http_types.dart';

/// An address on the local network, given at build time:
/// `--dart-define=LAN_URL=http://192.168.1.20:4533/ping`. Plain http to a
/// private address is what an Android build can refuse from `dart:io`; this
/// run shows whether it does. Without the define the test is skipped.
const _lanUrl = String.fromEnvironment('LAN_URL');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test(
    'the source client reaches a server on the local network',
    () async {
      final client = SourceHttpClient();
      addTearDown(client.close);
      final result = await client.send(
        SourceRequest(url: Uri.parse(_lanUrl)),
        deadline: const Duration(seconds: 15),
      );
      switch (result) {
        case Ok(:final value):
          // Any HTTP status proves the connection; it is the cleartext
          // connection that is under test.
          expect(value.status, inInclusiveRange(100, 599));
        case Err(:final error):
          fail('no answer from the server: ${error.kind.name}');
      }
    },
    skip: _lanUrl.isEmpty
        ? 'LAN_URL is not set (--dart-define=LAN_URL=http://host:port/path)'
        : false,
  );
}
