import 'package:flutter/widgets.dart' show Widget;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:logging/logging.dart';

import '../domain/cloud_source_block.dart';
import '../domain/license.dart';
import 'extension_registry.dart';
import 'registry_entries.dart' show CloudSourceEntry, LocalCopiesUi;

/// Overridden by `runHilody` with the filled registry.
final extensionRegistryProvider = Provider<ExtensionRegistry>(
  (ref) =>
      throw UnimplementedError('extensionRegistryProvider must be overridden'),
);

/// The UI of the local copies; null when no extension adds it. The app root
/// overrides it from the extension registry.
final localCopiesUiProvider = Provider<LocalCopiesUi?>((ref) => null);

final _uiLog = Logger('extension.local_copies');
final _failedDraws = <String>{};

/// Calls one drawing function of [LocalCopiesUi], named [name]. One that
/// throws draws nothing, and is logged once: rows call it on every build.
Widget? drawLocalCopies(String name, Widget Function() draw) {
  try {
    return draw();
  } on Object catch (e) {
    if (_failedDraws.add(name)) {
      _uiLog.warning('$name failed: ${e.runtimeType}');
    }
    return null;
  }
}

/// Whether the local copies have something to show: false without an
/// extension and while reading `available` fails, so a broken or disposed
/// value never breaks a page. Follows the value while the app runs.
final localCopiesAvailableProvider = Provider<bool>((ref) {
  final available = ref.watch(localCopiesUiProvider)?.available;
  if (available == null) return false;
  try {
    available.addListener(ref.invalidateSelf);
    ref.onDispose(() => available.removeListener(ref.invalidateSelf));
    return available.value;
  } on Object catch (e) {
    _uiLog.warning('available failed: ${e.runtimeType}');
    return false;
  }
});

/// What the registered source of [kind] can do; null when there is none.
CloudSourceTraits? cloudSourceTraitsOf(Ref ref, String kind) =>
    ref.read(extensionRegistryProvider).cloudSource(kind)?.source.traits;

/// Source kinds with `CloudSourceTraits.songsDirectlyInFolder`.
final songsDirectlyKindsProvider = Provider<Set<String>>(
  (ref) =>
      _kindsWhere(ref, (entry) => entry.source.traits.songsDirectlyInFolder),
);

/// Source kinds with [CloudSourceEntry.rootIsLibrary].
final rootIsLibraryKindsProvider = Provider<Set<String>>(
  (ref) => _kindsWhere(ref, (entry) => entry.rootIsLibrary),
);

/// The cloud kinds this build has and may use now.
final usableCloudKindsProvider = Provider.autoDispose<List<String>>(
  (ref) => [
    for (final kind in _kindsWhere(ref, (_) => true))
      if (ref.watch(cloudSourceBlockProvider(kind)) == null) kind,
  ],
);

/// Empty in a container without a registry, which has no such source.
Set<String> _kindsWhere(Ref ref, bool Function(CloudSourceEntry entry) test) {
  try {
    return {
      for (final entry in ref.watch(extensionRegistryProvider).cloudSources)
        if (test(entry)) entry.source.kind,
    };
  } on Object catch (e) {
    // Tests without a registry end up here, so not a warning.
    _uiLog.fine('source kinds failed: ${e.runtimeType}');
    return const {};
  }
}

final licenseServiceProvider = Provider<LicenseService>(
  (ref) => ref.watch(extensionRegistryProvider).licenseService,
);

final _startLog = Logger('extension.start');

/// Runs the app start hooks when called; later calls in the same container do
/// nothing. A function, so the hooks run outside any provider build and may
/// change other providers.
final appStartHooksProvider = Provider<void Function()>((ref) {
  final container = ref.container;
  var hooks = ref.watch(extensionRegistryProvider).appStartHooks;
  return () {
    final pending = hooks;
    hooks = const [];
    for (final hook in pending) {
      try {
        hook(container);
      } on Object catch (error, stack) {
        _startLog.warning('app start hook failed', error, stack);
      }
    }
  };
});

final _log = Logger('license');

/// Services whose closed `changes` stream was already logged, so a closed
/// stream is reported once, not once per feature.
final _closedReported = Expando<bool>('license changes closed');

/// The status of one Pro feature: the one way UI and state code read it.
///
/// It follows the license's `changes`: on every event (or stream error) it is
/// rebuilt and asks `statusOf` again, so watchers update while the app runs
/// and `ref.read` always gets the current answer. If `changes` closes, the
/// last answer stays.
final proFeatureStatusProvider = Provider.autoDispose
    .family<LicenseStatus, ProFeature>((ref, feature) {
      final service = ref.watch(licenseServiceProvider);
      final changes = service.changes;
      assert(
        changes.isBroadcast,
        'LicenseService.changes must be a broadcast stream: every Pro feature '
        'listens to it, and listeners come and go while the app runs.',
      );
      // Ask first, then listen: nothing runs between the two, so no change falls
      // in the gap, and the provider never invalidates itself while building.
      final status = service.statusOf(feature);
      final sub = changes.listen(
        (_) => ref.invalidateSelf(),
        onError: (Object error, StackTrace stack) {
          // The status may be unknown now: ask again rather than keep a stale one.
          _log.warning('License changes stream failed', error, stack);
          ref.invalidateSelf();
        },
        onDone: () {
          // The Free license closes at once by design: it never changes.
          if (service is FreeLicenseService ||
              _closedReported[service] == true) {
            return;
          }
          _closedReported[service] = true;
          _log.warning(
            'License stopped reporting changes; Pro features keep their last status',
          );
        },
      );
      ref.onDispose(sub.cancel);
      return status;
    });

/// The one answer to "can this build use sources of this kind now".
final cloudSourceBlockProvider = Provider.autoDispose
    .family<CloudSourceBlock?, String>((ref, kind) {
      final entry = ref.watch(extensionRegistryProvider).cloudSource(kind);
      if (entry == null) return CloudSourceBlock.notRegistered;
      final feature = entry.requiredFeature;
      if (feature == null) return null;
      return switch (ref.watch(proFeatureStatusProvider(feature))) {
        LicenseStatus.granted => null,
        LicenseStatus.locked => CloudSourceBlock.locked,
      };
    });

/// Whether sources of this kind are blocked only because the licence lapsed,
/// so the copies already kept still play. Rows and the player both ask here.
final cloudSourceLapsedProvider = Provider.autoDispose.family<bool, String>((
  ref,
  kind,
) {
  if (ref.watch(cloudSourceBlockProvider(kind)) != CloudSourceBlock.locked) {
    return false;
  }
  final feature = ref
      .watch(extensionRegistryProvider)
      .cloudSource(kind)
      ?.requiredFeature;
  return feature != null && ref.watch(featureLapsedProvider(feature));
});

/// Whether [feature] is locked only because the licence lapsed (see
/// [LicenseLapse]).
final featureLapsedProvider = Provider.autoDispose.family<bool, ProFeature>((
  ref,
  feature,
) {
  final service = ref.watch(licenseServiceProvider);
  if (service case final LicenseLapse license) {
    final lapsed = license.lapsed(feature);
    // Listened to here: a lapse that turns into a revocation leaves the
    // status locked, so the block does not change.
    final sub = service.changes.listen(
      (_) => ref.invalidateSelf(),
      onError: (Object _) => ref.invalidateSelf(),
    );
    ref.onDispose(sub.cancel);
    return lapsed;
  }
  return false;
});
