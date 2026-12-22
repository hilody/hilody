import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../foundation/async/cancel_token.dart';
import '../../foundation/async/download_progress.dart';
import '../../plugins/state/plugin_services_provider.dart';
import '../data/font_downloader.dart';
import '../domain/font_catalog.dart';
import 'font_providers.dart';
import 'installed_catalog_fonts.dart';

final _log = Logger('font_downloads');

final fontDownloaderProvider = Provider<FontDownloader>(
  (ref) => FontDownloader(
    fetcher: ref.watch(pluginFetcherProvider),
    storage: ref.watch(fontStorageProvider),
    registrar: ref.watch(fontLoaderProvider),
  ),
);

/// How a [FontDownloads.download] request ended.
enum FontDownloadResult {
  /// The font is installed.
  done,

  /// Nothing was installed; the user may try again.
  failed,

  /// The user cancelled; nothing was installed.
  cancelled,

  /// The font is already downloading or installed; nothing was started.
  ignored,
}

/// The catalog fonts being downloaded, and those whose last try failed.
typedef FontDownloadState = ({
  Map<String, DownloadProgress> running,
  Set<String> failed,
});

/// Kept alive, so a download goes on when the page is closed.
class FontDownloads extends Notifier<FontDownloadState> {
  final _tokens = <String, CancelToken>{};

  @override
  FontDownloadState build() {
    ref.onDispose(() {
      for (final token in _tokens.values.toList()) {
        token.cancel();
      }
    });
    return (running: const {}, failed: const {});
  }

  Future<FontDownloadResult> download(CatalogFont font) async {
    final id = font.id;
    if (state.running.containsKey(id) ||
        ref.read(installedCatalogFontsProvider).contains(id)) {
      return FontDownloadResult.ignored;
    }
    final token = _tokens[id] = CancelToken();
    state = (
      running: {...state.running, id: const DownloadProgress.waiting()},
      failed: {...state.failed}..remove(id),
    );
    var failed = false;
    try {
      await ref
          .read(fontDownloaderProvider)
          .download(
            font,
            cancel: token,
            onProgress: (progress) {
              if (!ref.mounted) return;
              state = (
                running: {...state.running, id: progress},
                failed: state.failed,
              );
            },
          );
      return FontDownloadResult.done;
    } on FontDownloadException catch (e) {
      if (token.isCancelled) return FontDownloadResult.cancelled;
      _log.warning('Download of "$id" failed: ${e.message}');
      failed = true;
      return FontDownloadResult.failed;
    } finally {
      _tokens.remove(id);
      // The container may be gone by now.
      if (ref.mounted) {
        state = (
          running: {...state.running}..remove(id),
          failed: {...state.failed, if (failed) id},
        );
        ref.read(installedCatalogFontsProvider.notifier).refresh();
      }
    }
  }

  /// Stops the download of [id]. Does nothing when it is not running or is
  /// already installing.
  void cancel(String id) {
    if (state.running[id]?.canCancel ?? false) _tokens[id]?.cancel();
  }
}

final fontDownloadsProvider =
    NotifierProvider<FontDownloads, FontDownloadState>(FontDownloads.new);
