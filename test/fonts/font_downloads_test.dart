import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/fonts/data/font_downloader.dart';
import 'package:hilody/src/fonts/data/font_registrar.dart';
import 'package:hilody/src/fonts/data/font_storage.dart';
import 'package:hilody/src/fonts/domain/font_catalog.dart';
import 'package:hilody/src/fonts/state/font_downloads.dart';
import 'package:hilody/src/fonts/state/font_providers.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/async/download_progress.dart';
import 'package:hilody/src/plugins/data/net/fetcher.dart';

import '../support/test_app_paths.dart';

/// Ends when the test says so; a cancel ends it too, unless [deaf].
class _Downloader extends FontDownloader {
  _Downloader(FontStorage storage)
    : super(
        fetcher: HttpFetcher(),
        storage: storage,
        registrar: FontRegistrar(registrar: (_, _) async {}),
      );

  late Completer<void> gate;
  late CancelToken token;
  late void Function(DownloadProgress) report;
  bool deaf = false;

  @override
  Future<void> download(
    CatalogFont font, {
    CancelToken? cancel,
    void Function(DownloadProgress)? onProgress,
  }) {
    final done = gate = Completer<void>();
    token = cancel!;
    report = onProgress!;
    cancel.listen(() {
      if (!deaf) done.completeError(const FontDownloadException('cancelled'));
    });
    return done.future;
  }
}

void main() {
  late Directory tmp;
  late _Downloader downloader;
  late ProviderContainer container;
  final font = catalogFontById('lora')!;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('font_downloads');
    final storage = FontStorage(TestAppPaths.single(tmp));
    downloader = _Downloader(storage);
    container = ProviderContainer(
      overrides: [
        fontStorageProvider.overrideWithValue(storage),
        fontDownloaderProvider.overrideWithValue(downloader),
      ],
    );
  });
  tearDown(() {
    container.dispose();
    tmp.deleteSync(recursive: true);
  });

  FontDownloads notifier() => container.read(fontDownloadsProvider.notifier);
  FontDownloadState state() => container.read(fontDownloadsProvider);

  test('a cancel is no failure and it can start again at once', () async {
    final first = notifier().download(font);
    expect(state().running, {'lora': const DownloadProgress.waiting()});
    notifier().cancel('lora');
    expect(await first, FontDownloadResult.cancelled);
    expect(state().running, isEmpty);
    expect(state().failed, isEmpty);
    final second = notifier().download(font);
    expect(state().running.keys, ['lora']);
    downloader.gate.complete();
    expect(await second, FontDownloadResult.done);
  });

  test('a failure is kept until the next try', () async {
    final first = notifier().download(font);
    downloader.gate.completeError(const FontDownloadException('network'));
    expect(await first, FontDownloadResult.failed);
    expect(state().failed, {'lora'});
    final second = notifier().download(font);
    expect(state().failed, isEmpty);
    downloader.gate.complete();
    await second;
  });

  test('a cancel while installing changes nothing', () async {
    final result = notifier().download(font);
    downloader.report(const DownloadProgress.installing());
    notifier().cancel('lora');
    notifier().cancel('lexend');
    expect(downloader.token.isCancelled, isFalse);
    expect(state().running, {'lora': const DownloadProgress.installing()});
    downloader.gate.complete();
    expect(await result, FontDownloadResult.done);
  });

  test('a closed container cancels, and a late end throws nothing', () async {
    downloader.deaf = true;
    final result = notifier().download(font);
    container.dispose();
    expect(downloader.token.isCancelled, isTrue);
    downloader.report(const DownloadProgress.downloading(1, 2));
    downloader.gate.complete();
    expect(await result, FontDownloadResult.done);
  });
}
