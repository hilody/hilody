import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:hilody/src/library/data/song_lookup/song_lookup_client.dart';
import 'package:hilody/src/library/domain/song_lookup/song_match.dart';
import 'package:hilody/src/platform/data/native_library.dart';
import 'package:hilody/src/plugins/data/logs/plugin_log_reader.dart';
import 'package:hilody/src/plugins/data/net/plugin_http.dart';
import 'package:hilody/src/plugins/data/run/fetch_handler.dart';
import 'package:hilody/src/plugins/data/run/plugin_limiter.dart';
import 'package:hilody/src/plugins/data/run/plugin_pauses.dart';
import 'package:hilody/src/plugins/data/run/plugin_runner.dart';
import 'package:hilody/src/plugins/data/run/run_admission.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/plugins/data/run/run_log_recorder.dart';
import 'package:hilody/src/plugins/data/run/rust_plugin_engine.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:logging/logging.dart';

import '../test/plugins/data/install_test_support.dart';
import '../test/plugins/fixtures/zip_builders.dart';

/// Song lookup on the real plugin runtime (Linux): the client, the runner, the
/// app's fetch handler and, when its folder is given, the MusicBrainz plugin's
/// own `song.js`.
///
/// Only the connection is replaced: `musicbrainz.org` resolves to a public
/// address, is dialled on a loopback server and trusted through a test-only
/// certificate. Every other host fails to resolve.
///
/// Run (through the main checkout's `it-prepare.sh` and `it-run.sh`):
/// `--dart-define=HILODY_PLUGINS_DIR=<hilody-plugins checkout>` adds the real
/// script and its fixtures.
const _pluginsDir = String.fromEnvironment('HILODY_PLUGINS_DIR');

const _host = 'musicbrainz.org';

/// A small `song`: retries a 503, answers the body as it is.
const _script = """
function execute(input) {
  var tries = 0;
  for (;;) {
    var res = fetch('https://musicbrainz.org/ws/2/recording', {
      queries: { query: input.title }
    });
    if (res.ok) {
      try { return Response.success(res.json()); }
      // A kind of its own, to tell this from any other error of the script.
      catch (e) { return Response.error('not JSON', { kind: 'unsupported' }); }
    }
    if (res.status !== 503 || tries++ >= 3) {
      return Response.error('busy', { kind: 'rateLimited', retryAfterSec: 5 });
    }
    sleep(100);
  }
}
""";

/// Writes its input everywhere a script can.
const _loudScript = """
function execute(input) {
  console.log('searching ' + input.title);
  try { fetch('https://musicbrainz.org/search/' + input.title); } catch (e) {}
  try { fetch('https://hello.example/' + input.title); }
  catch (e) { console.log(String(e)); }
  throw new Error('no ' + input.title);
}
""";

/// A self-signed, test-only certificate and key for `musicbrainz.org`.
const _certPem = """-----BEGIN CERTIFICATE-----
MIIDMzCCAhugAwIBAgIUdu2v0WUmvs0pd37BLsNHVW5SvkQwDQYJKoZIhvcNAQEL
BQAwGjEYMBYGA1UEAwwPbXVzaWNicmFpbnoub3JnMCAXDTI2MTIyMzA0MDkzMloY
DzIxMjYxMTI5MDQwOTMyWjAaMRgwFgYDVQQDDA9tdXNpY2JyYWluei5vcmcwggEi
MA0GCSqGSIb3DQEBAQUAA4IBDwAwggEKAoIBAQCoJHJMryO9XO2Vc16G9mNcHt8i
hDU6b0P49AtqSe1Rc8Ic3N8PXJezl9vAPdXWoLfHHk1WOcySs9uweWyGpS3uq9Av
IK+pDsLB8tUoeefAsAkuzHpq4oUz6kwS5oUrKKZqxboZZitRIfh/q5dc9Fp66ERx
k50FNMVrGr1T3ggxzH7y7KLKfdmzby9BovIiM7qkLFCelfkA8zx8a0z3K9/wQpKJ
Dig1rWnRMQxSbHQbZ/3VsXS+vcfHz4Vbq80Koy6Qz8m6ez1GrxN/pZqY5tVYV0rP
b4nIBZwKU4vbAXvu4o4pms51J6mqlfYEWPqoJ8m5HanYcJkgZ1xJ4sbyWbe5AgMB
AAGjbzBtMB0GA1UdDgQWBBRQWL/vaZvPTX4+UlRZdXFRCQn+izAfBgNVHSMEGDAW
gBRQWL/vaZvPTX4+UlRZdXFRCQn+izAPBgNVHRMBAf8EBTADAQH/MBoGA1UdEQQT
MBGCD211c2ljYnJhaW56Lm9yZzANBgkqhkiG9w0BAQsFAAOCAQEABWzlrvZ4EXg2
FBr8hIB895/vgUfdCbbju8QD3vNaBbguY3qTtXmnmkTc0nf1CShR0WmrZqOL99C3
NrpGJ479JNO95D+H1P4z1K3GaEL0Qe0IQWZqNDnkOTYAIKO2zKc312vRfOppAIEz
iJewjOu2S7b0aH+8K5/DTXQCqKGMG4QAvDrmHPSTu5XB5+D7/deTybN4coSjnoud
9OxJ/P9NM79JvpjH93KrhsjIxUcEiUQ/YdmK9NWL4XW+IOnDonnKY7o78qRZlBq7
HQZ+TbM+KyF5n70oqxe8Jf64d/nRoW9YnHYL4ea+7f5eVEAHuvBNd3RCGsFbZrxe
BaW4YHw+qA==
-----END CERTIFICATE-----""";
const _keyPem = """-----BEGIN PRIVATE KEY-----
MIIEvAIBADANBgkqhkiG9w0BAQEFAASCBKYwggSiAgEAAoIBAQCoJHJMryO9XO2V
c16G9mNcHt8ihDU6b0P49AtqSe1Rc8Ic3N8PXJezl9vAPdXWoLfHHk1WOcySs9uw
eWyGpS3uq9AvIK+pDsLB8tUoeefAsAkuzHpq4oUz6kwS5oUrKKZqxboZZitRIfh/
q5dc9Fp66ERxk50FNMVrGr1T3ggxzH7y7KLKfdmzby9BovIiM7qkLFCelfkA8zx8
a0z3K9/wQpKJDig1rWnRMQxSbHQbZ/3VsXS+vcfHz4Vbq80Koy6Qz8m6ez1GrxN/
pZqY5tVYV0rPb4nIBZwKU4vbAXvu4o4pms51J6mqlfYEWPqoJ8m5HanYcJkgZ1xJ
4sbyWbe5AgMBAAECggEACfBtmT7ZG/58RNNXCR9TbESe6AlspBGjsPmsGxJXpvLy
zIX54YyVoxYc9VYyZ8eEVY7i/2/XOezL1bi3w5XMC0m4urBx8cpflNtn4kaifm9p
e4y2x86wFQuKh6t8v7pda/5YK9wwP1GEwPdBsUr4dj94nEYfiAlAij5AZs6/KUJW
lqQeuF6qO17O3tm0fcTOtCda/hc6j0+udO4Eoy5FYQnAstaE1e1vEQDlqeTdL0Bs
U/SRBlw0bknX6ZaOeWsztDGVjVA33wKK2FH5V9wTdpu5tcT4NyMT7uFQ4cTuJfgQ
uoAC8Pv4qqctEsBpmu7mH+pfQ0nSQ+4KKESYNLu7IQKBgQDtVV8ZVj2bWBHnFIIN
Vn49Qh3MaIUc+m4gYwRqPxJMtyiZsfDEtiVRzAORnumozWMPdWaS3L2E9X/0xOBE
cneZR8dvm39dYxXY29gsOAXjBfbMrDu11pSzPMIvwinSnFQSINMvmvvU1R3gYm/m
glTUh1XBNqN9iOHHPAwfJCz1hQKBgQC1Xe+DE/HUwZcFdNrkCZuN+NnW+17sxkXR
pqclQAkmXcScrv0plMrFQdfLIuO7CoKDkDVoO0MVUybYZCVEqgieLh5O0+4u+T74
oimSNKR16TqKdknEmuvAGXqktw3aj1Zmt/qsIolLNfVkq7l59OPv2qcN7KqCshEC
M1K5sRplpQKBgCPB4wwcNDf9cuUP7/A2gdqU5Yxwiu2sxX7XrEidrBIm3lUZvB7H
GqRSSo9cE/Q8zZn8pDGoVF1954NnTirB3EcZy3CDSxM05IvBw7YV0r07ns2DfZON
+uVuWAt+A3MZ3ojErUzU2vBcE55E9nsSU9mZclAj/Unin7G22FSwzJ1JAoGADlzg
CNtdfWHPWelFJGX2YanhZnsFq26QPOgbuIF3uAgY9+eLuO1FmZV7R2T97+QHLfAP
qq92wouROfXEVcm5YP15/Pgflqy6ZepBrIhqtcPAlRKFCQLTxKS/56dve216hCvx
uAwMH16ojk5jI9tW6bnBHQMvBaagXjI+TOJPmtkCgYBq7U8ao4onqT/TsWpf4nSd
F8vsxWGkjDlTGPsL79R3VlOk+NooUPFMPtjZY9OdoJl25flGOSSiFV233J5WYKxW
knY0eapsNY5rr62HDZqCYe+lLHQLUUJ8m2u9y1B3hltAgugOmTVyO7kPGRWFdLwE
CG0tONWnq8qSjl+rzl+N8w==
-----END PRIVATE KEY-----""";

/// One answer of the server: a status and a body, or a dropped connection.
typedef _Answer = ({int status, String body});

const _drop = (status: 0, body: '');
const _busy = (status: 503, body: 'busy');
// Never answered; the server's close drops it.
const _hold = (status: -1, body: '');
_Answer _ok(String body) => (status: 200, body: body);

class _Server {
  _Server._(this.server);

  final HttpServer server;
  final paths = <String>[];
  var answers = <_Answer>[];

  /// Completes when a request is being held.
  final held = Completer<void>();

  static Future<_Server> start() async {
    final context = SecurityContext()
      ..useCertificateChainBytes(utf8.encode(_certPem))
      ..usePrivateKeyBytes(utf8.encode(_keyPem));
    final server = _Server._(
      await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0, context),
    );
    server.server.listen(server._answer, onError: (_) {});
    return server;
  }

  Future<void> _answer(HttpRequest request) async {
    paths.add(request.uri.path);
    final response = request.response;
    // More requests than the case planned is its failure, seen in [paths].
    final answer = answers.isEmpty
        ? (status: 500, body: 'unplanned')
        : answers.removeAt(0);
    if (answer == _hold) {
      held.complete();
      return;
    }
    if (answer == _drop) {
      (await response.detachSocket(writeHeaders: false)).destroy();
      return;
    }
    response.statusCode = answer.status;
    response.headers.contentType = ContentType('application', 'json');
    // `write` would use Latin-1, which cannot hold Vietnamese.
    response.add(utf8.encode(answer.body));
    await response.close();
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late _Server server;
  late InstallHarness h;
  late PluginPauses pauses;
  late SongLookupClient client;
  late String installId;

  setUpAll(() async {
    await loadNativeLibrary();
  });

  Future<void> build(String script) async {
    server = await _Server.start();
    final context = SecurityContext(withTrustedRoots: false)
      ..setTrustedCertificatesBytes(utf8.encode(_certPem));
    final http = PluginHttpClient(
      resolver: (name) async => name == _host
          ? [InternetAddress('93.184.216.34')]
          : throw const SocketException('blocked by the test'),
      dialer: (_, _) =>
          Socket.startConnect(InternetAddress.loopbackIPv4, server.server.port),
      context: context,
    );
    h = InstallHarness();
    pauses = PluginPauses();
    final runner = PluginRunner(
      engine: const RustPluginEngine(),
      handler: HttpPluginFetchHandler(http: http, limiter: PluginLimiter()),
      gate: h.runGate,
      pauses: pauses,
      rows: h.rows,
      files: h.files,
      config: h.config,
      storage: h.storage,
      admission: RunAdmission(reserved: 1),
      recorder: RunLogRecorder(
        log: h.logs,
        rows: h.rows,
        config: h.config,
        storage: h.storage,
      ),
    );
    final manifest = {
      'metadata': {
        'apiVersion': 1,
        'type': 'metadata',
        'name': 'MusicBrainz',
        'version': 1,
        'hosts': [_host],
        'author': 'test',
      },
      'script': {'song': 'song.js'},
    };
    final held = await h.prepareFile(
      validZip(manifest: manifest, extra: {'src/song.js': script}),
    );
    final result = await h.actions.installer.install(held.token);
    if (result is! Installed) fail('install failed: $result');
    installId = (await h.rows.live()).single.installId;
    client = SongLookupClient(
      runner: runner,
      pacer: SongLookupPacer(),
      plugins: h.rows.live,
      manifestOf: h.rows.manifestOf,
      watch: (_) => () {},
    );
  }

  tearDown(() async {
    pauses.dispose();
    await server.server.close(force: true);
    await h.dispose();
  });

  /// How the round of the one installed plugin ends. [cancel] closes it, as
  /// the sheet does.
  Future<SongLookupResult> look1(SongQuery query, {RunCancel? cancel}) async {
    final done = Completer<SongLookupResult>();
    final round = client.ask(query, [installId]);
    void look() {
      final state = round.states.value[installId];
      if (state is SongSourceDone && !done.isCompleted) {
        done.complete(state.result);
      }
    }

    round.states.addListener(look);
    cancel?.listen(() {
      round.cancel();
      done.complete(const SongLookupCancelled());
    });
    return done.future;
  }

  /// The cases every `song` script has to end the same way.
  void cases({
    required String Function() script,
    required String Function() found,
    required String foundTitle,
    required String empty,
    required int emptyAnswers,
    required SongQuery query,
  }) {
    Future<SongLookupResult> look(List<_Answer> answers) async {
      await build(script());
      server.answers = [...answers];
      final result = await look1(query);
      expect(server.answers, isEmpty, reason: 'answers not asked for');
      expect(server.paths, hasLength(answers.length));
      return result;
    }

    List<_Answer> none() => List.filled(emptyAnswers, _ok(empty));

    test('results', () async {
      final result = await look([_ok(found())]);
      expect((result as SongLookupFound).candidates.first.title, foundTitle);
    });

    test('a 503, then results', () async {
      expect(await look([_busy, _ok(found())]), isA<SongLookupFound>());
    });

    test('a 503, then nothing: no such song', () async {
      expect(await look([_busy, ...none()]), isA<SongLookupNotFound>());
    });

    test('a 503, then the wrong shape: a plugin fault', () async {
      expect(
        await look([_busy, _ok('{"error":1}')]),
        isA<SongLookupPluginFailed>(),
      );
    });

    test('503 four times: the source is busy', () async {
      expect(await look(List.filled(4, _busy)), isA<SongLookupServerBusy>());
    });

    test('a dropped connection', () async {
      expect(await look([_drop]), isA<SongLookupNoConnection>());
    });

    test('cancelled mid-run: back at once, nothing more is asked', () async {
      await build(script());
      server.answers = [_hold, _ok(found())];
      final cancel = RunCancel();
      final result = look1(query, cancel: cancel);
      await server.held.future.timeout(const Duration(seconds: 10));
      cancel.cancel();
      expect(
        await result.timeout(const Duration(seconds: 3)),
        isA<SongLookupCancelled>(),
      );
      await Future<void>.delayed(const Duration(seconds: 2));
      expect(server.paths, hasLength(1));
    });

    test('a body that is not JSON: a plugin fault', () async {
      expect(await look([_ok('<html>')]), isA<SongLookupPluginFailed>());
    });
  }

  group('a script written here', () {
    cases(
      script: () => _script,
      found: () => '[{"id":"1","title":"Hello","artists":["Band"]}]',
      foundTitle: 'Hello',
      empty: '[]',
      emptyAnswers: 1,
      query: const SongQuery(title: 'Hello', artist: 'Band'),
    );

    test('a body that is not JSON is what failed', () async {
      await build(_script);
      server.answers = [_ok('<html>')];
      await look1(const SongQuery(title: 'Hello'));
      final events = await PluginLogReader(h.logs).readLog(installId);
      expect(events.single.kind, 'unsupported');
    });

    test('neither log holds what the script wrote or asked', () async {
      final lines = <String>[];
      final level = Logger.root.level;
      Logger.root.level = Level.ALL;
      final sub = Logger.root.onRecord.listen((r) => lines.add('$r'));
      addTearDown(() async {
        Logger.root.level = level;
        await sub.cancel();
      });
      await build(_loudScript);
      server.answers = [_ok('[]')];

      await look1(const SongQuery(title: 'Hello'));

      expect(server.paths, ['/search/Hello']);
      final events = await PluginLogReader(h.logs).readLog(installId);
      final event = events.single;
      expect(event.console, isEmpty);
      expect(event.message, isNull);
      expect(event.stack, isNull);
      // The host outside the manifest is noted without its name.
      expect([for (final r in event.requests) r.host], [_host, '']);
      expect(
        jsonEncode(event.toJson()).toLowerCase(),
        isNot(contains('hello')),
      );
      expect(lines.join('\n').toLowerCase(), isNot(contains('hello')));
    });
  });

  if (_pluginsDir.isEmpty) {
    test(
      'the MusicBrainz script',
      () {},
      skip: 'SKIPPED: no HILODY_PLUGINS_DIR',
    );
    // ignore: avoid_print
    print('SKIPPED: the real song.js was not run (no HILODY_PLUGINS_DIR)');
    return;
  }
  String read(String path) => File('$_pluginsDir/$path').readAsStringSync();
  group('the MusicBrainz script', () {
    cases(
      script: () => read('src/metadata/musicbrainz/src/song.js'),
      found: () => read('tools/fixtures/musicbrainz/vietnamese.json'),
      foundTitle: 'Muộn Màng Là Từ Lúc',
      empty: '{"recordings":[]}',
      // It asks once more, without leaving live takes out.
      emptyAnswers: 2,
      query: const SongQuery(title: 'Muộn màng là từ lúc', artist: 'Mỹ Tâm'),
    );
  });
}
