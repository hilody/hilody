import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart' show KLottieThumb;
import 'package:logging/logging.dart';

import '../../plugins/domain/package/image_header.dart';
import '../../plugins/domain/package/seekbar_assets.dart';
import '../../plugins/domain/package/seekbar_spec.dart';
import '../../plugins/domain/skins/skin_limits.dart';
import '../../plugins/state/plugin_store_providers.dart';
import '../data/seek_skin_loader.dart';
import '../domain/plugin_seek_style.dart';
import '../domain/skin_seek_style.dart';
import 'installed_skin_seek_styles_provider.dart';
import 'seek_skin_queue.dart';

final _log = Logger('seek_skin');

/// The images of one plugin skin, decoded. Owns them: [dispose] releases each
/// exactly once; after it the images are gone and must not be painted.
///
/// A missing, refused or failed image is null (the skin is drawn without that
/// decor); [problems] says why, by asset name.
class DecodedSkin {
  DecodedSkin({
    this.thumb,
    this.lottie,
    this.emitter,
    this.problems = const {},
  });

  /// The sprite strip of the thumb; null when the skin has none or it failed.
  final ui.Image? thumb;

  /// The Lottie thumb (parsed, default settings); null when the skin has none
  /// or its file was refused.
  final KLottieThumb? lottie;

  /// The particle image.
  final ui.Image? emitter;

  /// Asset name to the reason it has no image.
  final Map<String, String> problems;

  bool _disposed = false;

  bool get isDisposed => _disposed;

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    thumb?.dispose();
    emitter?.dispose();
  }
}

/// The one decode path: the sprite thumb and the emitter image of [spec] from
/// [assets] (bare file names), at [dpr]. A Lottie thumb is checked against the
/// Lottie rules and parsed by the loader (the bytes go to hilody_ui). Stops and disposes what it decoded when
/// [isCancelled] turns true.
Future<DecodedSkin?> decodeSkin(
  SeekbarSpec spec,
  Map<String, Uint8List> assets,
  double dpr, {
  SeekSkinLoader loader = const SeekSkinLoader(),
  bool Function() isCancelled = _never,
}) async {
  final problems = <String, String>{};
  ui.Image? thumbImage;
  KLottieThumb? lottieThumb;
  ui.Image? emitterImage;

  void recordProblem(String key, String reason) {
    if (problems[key] != 'timeout') {
      problems[key] = reason;
    }
  }

  Future<ui.Image?> one(
    String path, {
    required double width,
    required double height,
    int frames = 1,
  }) async {
    final name = assetNameOf(path);
    final bytes = name == null ? null : assets[name];
    if (name == null || bytes == null) {
      recordProblem(name ?? path, 'missing');
      return null;
    }
    final result = await loader.decode(
      name,
      bytes,
      boxWidth: width,
      boxHeight: height,
      dpr: dpr,
      frames: frames,
    );
    return switch (result) {
      SkinImageDecoded(:final image) => image,
      SkinImageRefused(:final reason) => () {
        recordProblem(name, reason);
        return null;
      }(),
    };
  }

  try {
    final thumb = spec.thumb;
    if (thumb is SpriteThumb) {
      thumbImage = await one(
        thumb.image,
        width: thumb.width,
        height: thumb.height,
        frames: thumb.frames,
      );
      if (isCancelled()) {
        thumbImage?.dispose();
        return null;
      }
    }
    if (thumb is LottieThumb) {
      final name = assetNameOf(thumb.lottie);
      final bytes = name == null ? null : assets[name];
      if (name == null || bytes == null) {
        problems[name ?? thumb.lottie] = 'missing';
      } else {
        switch (await loader.decodeLottie(thumb, bytes)) {
          case SkinLottieDecoded(thumb: final parsed):
            lottieThumb = parsed;
          case SkinLottieRefused(:final reason):
            problems[name] = reason;
        }
      }
      if (isCancelled()) {
        return null;
      }
    }
    final emitter = spec.emitter;
    if (emitter != null) {
      emitterImage = await one(
        emitter.image,
        width: emitter.width,
        height: emitter.height,
      );
      if (isCancelled()) {
        thumbImage?.dispose();
        emitterImage?.dispose();
        return null;
      }
    }
  } on Object {
    thumbImage?.dispose();
    emitterImage?.dispose();
    rethrow;
  }
  return DecodedSkin(
    thumb: thumbImage,
    lottie: lottieThumb,
    emitter: emitterImage,
    problems: problems,
  );
}

bool _never() => false;

/// The decoder of skin images; tests replace it.
final seekSkinLoaderProvider = Provider<SeekSkinLoader>(
  (ref) => const SeekSkinLoader(),
);

/// What identifies one decoded skin: the installed style the resolver chose
/// (its equality covers the package folder and revision, so an update is a new
/// key) and the pixel density it is decoded for. A key can only be built from
/// a style that is already loaded, so the provider never reads the plugin list.
typedef SeekSkinKey = ({InstalledSeekStyle style, double dpr});

/// The key for [style] at the screen's [dpr], rounded to the nearest 0.25 and
/// clamped to 1..4, so a window dragged between screens or a fractional scale
/// does not decode the same skin again for every tiny difference. A value that
/// is not a finite number counts as 1. Callers build keys through this.
SeekSkinKey seekSkinKey(InstalledSeekStyle style, double dpr) =>
    (style: style, dpr: normalizeSkinDpr(dpr));

/// [dpr] rounded to 0.25 and clamped to 1..4 (see [seekSkinKey]).
double normalizeSkinDpr(double dpr) {
  if (!dpr.isFinite) return 1;
  return ((dpr * 4).round() / 4).clamp(1.0, 4.0);
}

Duration? _noRetry(int count, Object error) => null;

/// Runs [work] through the shared decode queue, retrying once immediately if
/// any asset timed out. Disposes discarded or post-dispose images.
Future<DecodedSkin> _decodeQueued(
  Ref ref,
  Future<DecodedSkin?> Function(bool Function() isCancelled) work,
) async {
  var disposed = false;
  DecodedSkin? held;
  ref.onDispose(() {
    disposed = true;
    held?.dispose();
  });
  final queue = ref.read(seekSkinQueueProvider);
  bool isCancelled() => disposed;
  for (var attempt = 0; attempt < 2; attempt++) {
    final skin = await queue.run(
      () => work(isCancelled),
      isCancelled: isCancelled,
    );
    if (skin == null) return DecodedSkin();
    if (disposed) {
      skin.dispose();
      return DecodedSkin();
    }
    if (attempt == 0 && skin.problems.containsValue('timeout')) {
      skin.dispose();
      continue;
    }
    held = skin;
    return skin;
  }
  return DecodedSkin();
}

/// The decoded images of an installed plugin's skin.
///
/// Never rebuilds: it reads only its key and the files, so an install or a
/// removal elsewhere cannot dispose images a painter still holds. Decodes wait
/// in the shared queue (two at a time) and a job whose
/// provider was disposed meanwhile never starts; images that arrive after the
/// dispose are disposed at once. Consumers use the value only while
/// `hasValue && !isLoading`. An unreadable plugin, a missing package or a
/// failed read (any exception) gives a skin without images, never an error. A
/// timed-out decode is retried once immediately through the shared queue (at
/// most two jobs at a time); the timed-out decode may still finish in the
/// background past its time box.
final seekSkinProvider = FutureProvider.autoDispose
    .family<DecodedSkin, SeekSkinKey>((ref, key) async {
      final style = key.style;
      final spec = style.spec;
      final packageDir = style.packageDir;
      if (spec == null || !style.isReadable || packageDir == null) {
        return DecodedSkin();
      }
      final files = ref.read(pluginFilesProvider);
      final loader = ref.read(seekSkinLoaderProvider);
      final dpr = normalizeSkinDpr(key.dpr);
      return _decodeQueued(ref, (isCancelled) async {
        final assets = <String, Uint8List>{};
        for (final path in referencedAssets(spec)) {
          final name = assetNameOf(path);
          if (name == null) continue;
          Uint8List? bytes;
          try {
            bytes = await files.readAssetAt(style.installId, packageDir, name);
          } on Object catch (e) {
            // Any read failure is a missing image, never an error state.
            _log.warning('A skin asset read failed: ${e.runtimeType}');
          }
          if (bytes == null) {
            _log.warning('A skin asset could not be read');
          } else {
            assets[name] = bytes;
          }
        }
        return decodeSkin(
          spec,
          assets,
          dpr,
          loader: loader,
          isCancelled: isCancelled,
        );
      });
    }, retry: _noRetry);

/// Whether [skin] still has a failure after the single timeout retry (decode,
/// parse, header, missing asset, or a final timeout).
bool hasSkinDecodeFailure(DecodedSkin skin) => skin.problems.isNotEmpty;

/// What identifies one decoded installed skin: the skin style (equality covers
/// installId, version, sha256 and revision, so an update or reinstall is a new
/// key) and the normalised pixel density.
typedef SeekSkinStyleKey = ({InstalledSkinSeekStyle style, double dpr});

/// The key for an installed skin [style] at screen [dpr] (rounded to 0.25 and
/// clamped to 1..4). Equality includes [style.installId], [style.version],
/// [style.sha256], [style.revision] and normalised [dpr].
SeekSkinStyleKey seekSkinStyleKey(InstalledSkinSeekStyle style, double dpr) =>
    (style: style, dpr: normalizeSkinDpr(dpr));

/// The decoded images of an installed seek bar skin, read through
/// [InstalledSkinSeekStyle.readAsset].
///
/// Uses the same concurrency queue (at most two decodes at once), single
/// timeout retry, and disposal contract as [seekSkinProvider]. Each asset read
/// is bounded by [SeekSkinLoader.timeBox], routing expiry or a reader
/// [TimeoutException] through the timeout retry path so hung reads cannot
/// starve the queue. Stamps already in [skinDecodeFailuresProvider] short-
/// circuit without re-decoding. Any failure remaining after the retry (decode,
/// missing asset, or a final timeout) is recorded in
/// [skinDecodeFailuresProvider] without modifying
/// [installedSkinSeekStylesProvider], so the resolver falls back without a
/// rebuild loop.
final seekSkinStyleProvider = FutureProvider.autoDispose
    .family<DecodedSkin, SeekSkinStyleKey>((ref, key) async {
      final style = key.style;
      final spec = style.spec;
      if (spec == null || !style.isReadable) {
        return DecodedSkin();
      }
      if (ref.read(skinDecodeFailuresProvider).isFailed(style)) {
        return DecodedSkin();
      }
      final loader = ref.read(seekSkinLoaderProvider);
      final dpr = normalizeSkinDpr(key.dpr);
      var disposed = false;
      ref.onDispose(() => disposed = true);
      final skin = await _decodeQueued(ref, (isCancelled) async {
        final assets = <String, Uint8List>{};
        final reader = style.readAsset;
        for (final path in referencedAssets(spec)) {
          if (isCancelled()) return null;
          final name = assetNameOf(path);
          if (name == null) continue;
          Uint8List? bytes;
          if (reader != null) {
            try {
              bytes = await Future.sync(() => reader(name))
                  .timeout(loader.timeBox);
            } on TimeoutException {
              _log.warning('A skin asset read timed out');
              if (isCancelled()) return null;
              return DecodedSkin(problems: {name: 'timeout'});
            } on Object catch (e) {
              // Any read failure is a missing asset, never an error state.
              _log.warning('A skin asset read failed: ${e.runtimeType}');
            }
          }
          if (isCancelled()) return null;
          if (bytes == null) {
            _log.warning('A skin asset could not be read');
          } else {
            assets[name] = bytes;
          }
        }
        return decodeSkin(
          spec,
          assets,
          dpr,
          loader: loader,
          isCancelled: isCancelled,
        );
      });
      if (!disposed && hasSkinDecodeFailure(skin)) {
        _log.warning(
          'A skin failed to decode and is marked unreadable: '
          '${skin.problems.values.toSet().join(', ')}',
        );
        ref.read(skinDecodeFailuresProvider.notifier).markFailed(style);
      }
      return skin;
    }, retry: _noRetry);

/// What identifies one skin preview image load: the installed skin and theme
/// brightness.
typedef SkinPreviewKey = ({InstalledSkinSeekStyle style, bool dark});

/// Header-validated `preview.seekbar` image of an installed skin: the encoded
/// PNG/WebP [bytes] and pixel [intrinsicSize] read from its header.
typedef SkinPreviewImage = ({Uint8List bytes, ui.Size intrinsicSize});

/// Reads and header-validates the `preview.seekbar` image of an installed skin
/// through [InstalledSkinSeekStyle.readPreview] (falling back to
/// [InstalledSkinSeekStyle.readAsset]) without drawing the skin.
///
/// Refuses files over [maxSkinPreviewBytes] or failing [readImageHeader] (non-
/// static, wrong extension, or side > 2048 px) before decoding, returning null so
/// the card shows an empty tile while remaining usable. Never enters
/// [skinDecodeFailuresProvider].
final skinPreviewImageProvider = FutureProvider.autoDispose
    .family<SkinPreviewImage?, SkinPreviewKey>((ref, key) async {
      final style = key.style;
      final path = style.previewAssetFor(dark: key.dark);
      final reader = style.readPreview ?? style.readAsset;
      if (path == null || path.isEmpty || reader == null) return null;
      final timeBox = ref.read(seekSkinLoaderProvider).timeBox;
      Uint8List? bytes;
      try {
        bytes = await Future.sync(() => reader(path)).timeout(timeBox);
      } on Object catch (e) {
        _log.warning('A skin preview read failed: ${e.runtimeType}');
        return null;
      }
      if (bytes == null ||
          bytes.isEmpty ||
          bytes.length > maxSkinPreviewBytes) {
        return null;
      }
      final fileName = path.split('/').last;
      final header = readImageHeader(fileName, bytes);
      if (header.problem != null) {
        return null;
      }
      return (
        bytes: bytes,
        intrinsicSize: ui.Size(
          header.width.toDouble(),
          header.height.toDouble(),
        ),
      );
    }, retry: _noRetry);

/// A package the user is about to install: its spec and checked assets
/// (bare names), held by the install screen. Compared by identity, so one
/// held package is one decode.
class HeldSkinPackage {
  HeldSkinPackage({
    required this.spec,
    required this.assets,
    required this.dpr,
  });

  final SeekbarSpec spec;
  final Map<String, Uint8List> assets;
  final double dpr;
}

/// The decoded skin of a package that is not installed yet, for the preview
/// on the install screen. Same queue and disposal contract as
/// [seekSkinProvider].
final packageSkinProvider = FutureProvider.autoDispose
    .family<DecodedSkin, HeldSkinPackage>((ref, package) async {
      final loader = ref.read(seekSkinLoaderProvider);
      final dpr = normalizeSkinDpr(package.dpr);
      return _decodeQueued(
        ref,
        (isCancelled) => decodeSkin(
          package.spec,
          package.assets,
          dpr,
          loader: loader,
          isCancelled: isCancelled,
        ),
      );
    }, retry: _noRetry);
