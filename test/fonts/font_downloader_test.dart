import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/fonts/data/font_downloader.dart';
import 'package:hilody/src/fonts/data/font_registrar.dart';
import 'package:hilody/src/fonts/data/font_storage.dart';
import 'package:hilody/src/fonts/data/zip_font_extractor.dart';
import 'package:hilody/src/fonts/domain/font_catalog.dart';
import 'package:hilody/src/foundation/format/size_text.dart';
import 'package:hilody/src/foundation/async/download_progress.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/data/net/fetcher.dart';
import 'package:hilody/src/plugins/domain/net/address_rules.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/plugins/domain/net/fetch_failure.dart';
import 'package:hilody/src/plugins/domain/net/net_policy.dart';

import '../plugins/fixtures/zip_builders.dart';
import '../plugins/net/net_test_support.dart';
import '../support/test_app_paths.dart';

/// Serves [bytes] (or [failure]) and remembers what was asked.
class _FakeFetcher extends HttpFetcher {
  _FakeFetcher(this.bytes);
  Uint8List bytes;
  FetchFailure? failure;
  final calls = <(Uri, NetPolicy, int?)>[];

  @override
  Future<Result<FetchResult, FetchFailure>> get(
    Uri uri,
    NetPolicy policy, {
    AddressKind? catalogKind,
    int? maxBytes,
    int? expectedSize,
    CancelToken? cancel,
    void Function(int received, int? total)? onProgress,
  }) async {
    calls.add((uri, policy, maxBytes));
    final f = failure;
    if (f != null) return Err(f);
    return Ok(
      FetchResult(
        bytes: bytes,
        finalUrl: uri,
        kind: catalogKind ?? AddressKind.public,
      ),
    );
  }
}

/// [_FakeFetcher]'s font, served by a loopback server.
class _ServedFont extends CatalogFont {
  _ServedFont(CatalogFont of, this.downloadUri)
    : super(
        id: of.id,
        label: of.label,
        family: of.family,
        designer: of.designer,
        license: of.license,
        filename: of.filename,
        sizeBytes: of.sizeBytes,
        sha256: of.sha256,
      );

  @override
  final Uri downloadUri;
}

void main() {
  late Directory tmp;
  late FontStorage storage;
  late _FakeFetcher fetcher;
  late List<String> loaded;
  late FontRegistrar registrar;
  late CatalogFont font;

  FontDownloader downloader({DirectoryMover? mover}) => FontDownloader(
    fetcher: fetcher,
    storage: storage,
    registrar: registrar,
    extractor: (zip) async => extractFontZip(zip),
    mover: mover ?? (from, to) => from.renameSync(to),
  );

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('font_downloader');
    storage = FontStorage(TestAppPaths.single(tmp));
    loaded = [];
    registrar = FontRegistrar(registrar: (f, _) async => loaded.add(f));
    final zip = buildZip({
      'Lato/Lato-Regular.ttf': Uint8List.fromList([1, 2, 3]),
      'Lato/OFL.txt': 'licence',
    });
    fetcher = _FakeFetcher(zip);
    font = CatalogFont(
      id: 'lato',
      label: 'Lato',
      family: 'Lato',
      designer: 'x',
      license: 'OFL-1.1',
      filename: 'lato.zip',
      sizeBytes: zip.length,
      sha256: sha256.convert(zip).toString(),
    );
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  List<String> leftovers() => storage.catalogDir.existsSync()
      ? [for (final e in storage.catalogDir.listSync()) e.path.split('/').last]
      : [];

  test(
    'installs: fetched under the public policy, capped at twice the size',
    () async {
      await downloader().download(font);
      expect(storage.installedCatalogIds(), {'lato'});
      expect(leftovers(), ['lato']);
      expect(loaded, ['Lato']);
      final (uri, policy, cap) = fetcher.calls.single;
      expect(uri, font.downloadUri);
      expect(policy, NetPolicy.dictionary);
      expect(cap, font.sizeBytes * 2);
      expect(storage.licenseFiles(font.asAppFont), hasLength(1));
    },
  );

  test('a checksum mismatch leaves nothing', () async {
    fetcher.bytes = Uint8List.fromList([...fetcher.bytes]..[10] ^= 0xff);
    await expectLater(
      downloader().download(font),
      throwsA(isA<FontDownloadException>()),
    );
    expect(leftovers(), isEmpty);
    expect(loaded, isEmpty);
  });

  test('a failed fetch leaves nothing', () async {
    fetcher.failure = const FetchFailure(FetchFailureKind.network);
    await expectLater(
      downloader().download(font),
      throwsA(isA<FontDownloadException>()),
    );
    expect(leftovers(), isEmpty);
  });

  test('a rename failure leaves nothing', () async {
    await expectLater(
      downloader(mover: (_, _) => throw const FileSystemException('no space'))
          .download(font),
      throwsA(isA<FontDownloadException>()),
    );
    expect(leftovers(), isEmpty);
    expect(storage.installedCatalogIds(), isEmpty);
  });

  test('an engine load failure removes the installed folder', () async {
    registrar = FontRegistrar(
      registrar: (_, _) async => throw StateError('bad font'),
    );
    await expectLater(
      downloader().download(font),
      throwsA(isA<FontDownloadException>()),
    );
    expect(leftovers(), isEmpty);
  });

  test('a zip without a font leaves nothing', () async {
    final zip = buildZip({'OFL.txt': 'x'});
    fetcher.bytes = zip;
    font = CatalogFont(
      id: 'lato',
      label: 'Lato',
      family: 'Lato',
      designer: 'x',
      license: 'OFL-1.1',
      filename: 'lato.zip',
      sizeBytes: zip.length,
      sha256: sha256.convert(zip).toString(),
    );
    await expectLater(
      downloader().download(font),
      throwsA(isA<FontDownloadException>()),
    );
    expect(leftovers(), isEmpty);
  });

  test(
    'an installed font is never overwritten or removed by a failure',
    () async {
      await downloader().download(font);
      fetcher.failure = const FetchFailure(FetchFailureKind.network);
      await expectLater(
        downloader().download(font),
        throwsA(isA<FontDownloadException>()),
      );
      expect(storage.installedCatalogIds(), {'lato'});
    },
  );

  group('over a real connection', () {
    late TestServer server;
    setUp(() async => server = await TestServer.start(secure: true));
    tearDown(() => server.close());

    FontDownloader served({Duration total = const Duration(seconds: 10)}) =>
        FontDownloader(
          fetcher: HttpFetcher(
            resolver: FakeResolver({
              'repo.example.test': [fakePublicIp],
            }).call,
            dialer: RecordingDialer((_, port) => port).call,
            context: trustingTestCert(),
            totalLimit: total,
          ),
          storage: storage,
          registrar: registrar,
          extractor: (zip) async => extractFontZip(zip),
        );

    CatalogFont servedFont() => _ServedFont(
      font,
      Uri.parse('https://repo.example.test:${server.port}/lato.zip'),
    );

    /// Sends the zip in four pieces, [gap] apart.
    void trickle(Duration gap) {
      final zip = fetcher.bytes;
      final step = (zip.length / 4).ceil();
      server.handler = (r) async {
        r.response.bufferOutput = false;
        for (var i = 0; i < zip.length; i += step) {
          r.response.add(zip.sublist(i, (i + step).clamp(0, zip.length)));
          await r.response.flush();
          // reuse-ok: test-real-sleep: clock-under-test: a slow link on real sockets.
          await Future<void>.delayed(gap);
        }
        await r.response.close();
      };
    }

    test('a cancel while fetching stops it and leaves nothing', () async {
      server.handler = (r) async {
        r.response.bufferOutput = false;
        r.response.add(fetcher.bytes.sublist(0, 10));
        await r.response.flush();
      };
      final token = CancelToken();
      await expectLater(
        served()
            .download(
              servedFont(),
              cancel: token,
              onProgress: (_) => token.cancel(),
            )
            .timeout(const Duration(seconds: 3)),
        throwsA(isA<FontDownloadException>()),
      );
      expect(leftovers(), isEmpty);
    });

    test('progress grows, then says installing', () async {
      trickle(const Duration(milliseconds: 20));
      final seen = <DownloadProgress>[];
      await served().download(servedFont(), onProgress: seen.add);
      expect(seen.last, const DownloadProgress.installing());
      final got = [for (final p in seen.take(seen.length - 1)) p.received];
      expect(got.length, greaterThan(1));
      expect(got, orderedEquals([...got]..sort()));
      expect(got.last, font.sizeBytes);
      expect(seen.first.total, font.sizeBytes);
    });

    test('a link slower than the total limit still installs', () async {
      trickle(const Duration(milliseconds: 150));
      await served(total: const Duration(milliseconds: 250))
          .download(servedFont());
      expect(storage.installedCatalogIds(), {'lato'});
    });
  });

  test('a cancel after the last byte still installs nothing', () async {
    final token = CancelToken()..cancel();
    await expectLater(
      downloader().download(font, cancel: token),
      throwsA(isA<FontDownloadException>()),
    );
    expect(leftovers(), isEmpty);
  });

  test('installedCatalogIds ignores staging and empty folders', () {
    Directory('${storage.catalogDir.path}/lora.tmp')
        .createSync(recursive: true);
    Directory('${storage.catalogDir.path}/empty').createSync(recursive: true);
    expect(storage.installedCatalogIds(), isEmpty);
  });

  test('catalog entries are well formed', () {
    for (final f in catalogFonts) {
      expect(f.downloadUri.toString(), startsWith('https://github.com/'));
      expect(f.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
    }
    final size = catalogFontById('be-vietnam-pro')!.sizeBytes;
    expect(formatBytes(size, 'en'), '160 KB');
  });
}
