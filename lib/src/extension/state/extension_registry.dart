import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:go_router/go_router.dart';

import '../domain/license.dart';
import '../domain/local_copies.dart';
import '../hilody_extension.dart';
import 'registry_entries.dart';

/// Collects contributions from every [HilodyExtension]. Only list-like
/// extension points live here; each list keeps registration order.
class ExtensionRegistry {
  ExtensionRegistry();

  final _extensionIds = <String>{};
  final _routes = <RouteBase>[];
  final _navItems = <NavItem>[];
  final _settingsSections = <SettingsSection>[];
  final _topBarActions = <TopBarAction>[];
  final _panelSurfaces = <PanelSurface>[];
  final _songDetailSections = <SongDetailSection>[];
  final _cloudSources = <CloudSourceEntry>[];
  final _startupHooks = <StartupHook>[];
  final _appStartHooks = <AppStartHook>[];
  final _flushHooks = <FlushHook>[];
  final _liveFlushHooks = <FlushHook>[];
  final _beforeExitHooks = <FlushHook>[];
  final _l10nDelegates = <LocalizationsDelegate<Object?>>[];
  final _overrides = <Override>[];
  LicenseService _licenseService = const FreeLicenseService();
  bool _licenseServiceSet = false;
  LocalCopies? _localCopies;
  LocalCopiesUi? _localCopiesUi;

  /// All routes, including those of nav items.
  List<RouteBase> get routes => List.unmodifiable(_routes);

  /// Nav items by ascending `order`; ties keep registration order.
  List<NavItem> get navItems => _byOrder(_navItems, (n) => n.order);

  /// Nav items that are shell tabs ([NavItem.isBranch]: not pushed, not a child
  /// of another item, not coming soon, no `onSelect`), in nav order. One shell
  /// branch each.
  List<NavItem> get branchNavItems =>
      List.unmodifiable(navItems.where((n) => n.isBranch));

  List<SettingsSection> get settingsSections =>
      _byOrder(_settingsSections, (s) => s.order);

  List<TopBarAction> get topBarActions =>
      _byOrder(_topBarActions, (a) => a.order);

  List<PanelSurface> get panelSurfaces =>
      _byOrder(_panelSurfaces, (p) => p.order);

  /// Sections of the song info page by ascending `order`; ties keep
  /// registration order.
  List<SongDetailSection> get songDetailSections =>
      _byOrder(_songDetailSections, (s) => s.order);

  /// Cloud sources in registration order.
  List<CloudSourceEntry> get cloudSources => List.unmodifiable(_cloudSources);

  CloudSourceEntry? cloudSource(String kind) {
    for (final entry in _cloudSources) {
      if (entry.source.kind == kind) return entry;
    }
    return null;
  }

  /// The surface registered under [id], or null.
  PanelSurface? panelSurface(String id) {
    for (final p in _panelSurfaces) {
      if (p.id == id) return p;
    }
    return null;
  }

  List<StartupHook> get startupHooks => List.unmodifiable(_startupHooks);
  List<AppStartHook> get appStartHooks => List.unmodifiable(_appStartHooks);
  List<FlushHook> get flushHooks => List.unmodifiable(_flushHooks);
  List<FlushHook> get liveFlushHooks => List.unmodifiable(_liveFlushHooks);
  List<FlushHook> get beforeExitHooks => List.unmodifiable(_beforeExitHooks);
  List<LocalizationsDelegate<Object?>> get l10nDelegates =>
      List.unmodifiable(_l10nDelegates);

  /// Provider overrides for the root scope, in registration order.
  List<Override> get overrides => List.unmodifiable(_overrides);

  /// The one license service; only one extension may set it.
  LicenseService get licenseService => _licenseService;

  /// Local copies of remote tracks and their UI; only one extension may set
  /// each.
  LocalCopies? get localCopies => _localCopies;
  LocalCopiesUi? get localCopiesUi => _localCopiesUi;

  /// Stable sort (ties keep registration order) into an unmodifiable list.
  static List<T> _byOrder<T>(List<T> items, int Function(T) order) {
    final indexed = [for (var i = 0; i < items.length; i++) (i, items[i])];
    indexed.sort((a, b) {
      final byOrder = order(a.$2).compareTo(order(b.$2));
      return byOrder != 0 ? byOrder : a.$1.compareTo(b.$1);
    });
    return List.unmodifiable([for (final e in indexed) e.$2]);
  }

  /// Throws [StateError] when a [GoRoute] with the same path exists: go_router
  /// would silently match the first one, so a later extension could not
  /// replace a route, only be hidden by it.
  void addRoute(RouteBase route) {
    if (route is GoRoute &&
        _routes.any((r) => r is GoRoute && r.path == route.path)) {
      throw StateError('Duplicate route path "${route.path}"');
    }
    _routes.add(route);
  }

  /// Adds [route] below the registered top-level route at [parent], so it
  /// opens inside the same tab. The path of [route] is one segment relative to
  /// [parent]; deeper pages go into its own `routes`.
  /// Throws [StateError] when nothing is registered at [parent] (register it
  /// first) or it already has a child with this path. The parent must have
  /// been made with its own `routes` list.
  void addChildRoute(String parent, GoRoute route) {
    if (route.path.contains('/')) {
      throw StateError('Child route "${route.path}" must be one segment');
    }
    final host = _routes
        .whereType<GoRoute>()
        .where((r) => r.path == parent)
        .firstOrNull;
    if (host == null) {
      throw StateError('No route at "$parent" to add "${route.path}" to');
    }
    if (host.routes.any((r) => r is GoRoute && r.path == route.path)) {
      throw StateError('Duplicate route path "$parent/${route.path}"');
    }
    host.routes.add(route);
  }

  void addNavItem(NavItem item) {
    if (_navItems.any((n) => n.id == item.id)) {
      throw StateError('Duplicate nav item id "${item.id}"');
    }
    if (_navItems.any((n) => n.path == item.path)) {
      throw StateError('Duplicate nav item path "${item.path}"');
    }
    final parentId = item.parentId;
    if (parentId != null) {
      final parent = _navItems.where((n) => n.id == parentId).firstOrNull;
      if (parent == null) {
        throw StateError(
          'Nav item "${item.id}" names parent "$parentId", which is not registered '
          '(register the parent first)',
        );
      }
      if (parent.pushed || parent.parentId != null || !parent.isBranch) {
        throw StateError(
          'Nav item "${item.id}": parent "$parentId" must be a tab item',
        );
      }
      if (item.mobileTab) {
        throw StateError(
          'Child nav item "${item.id}" must have mobileTab: false',
        );
      }
      if (item.pushed) {
        throw StateError('Child nav item "${item.id}" cannot be pushed');
      }
    }
    if ((item.comingSoon || item.onSelect != null) && item.pushed) {
      throw StateError(
        'Nav item "${item.id}": comingSoon/onSelect cannot be pushed',
      );
    }
    _navItems.add(item);
  }

  void addSettingsSection(SettingsSection section) {
    if (_settingsSections.any((s) => s.id == section.id)) {
      throw StateError('Duplicate settings section id "${section.id}"');
    }
    _settingsSections.add(section);
  }

  void addTopBarAction(TopBarAction action) {
    if (_topBarActions.any((a) => a.id == action.id)) {
      throw StateError('Duplicate top bar action id "${action.id}"');
    }
    _topBarActions.add(action);
  }

  /// Throws [StateError] for a second surface with the same id.
  void addPanelSurface(PanelSurface surface) {
    if (_panelSurfaces.any((p) => p.id == surface.id)) {
      throw StateError('Duplicate panel surface id "${surface.id}"');
    }
    _panelSurfaces.add(surface);
  }

  /// Throws [StateError] for a second section with the same id.
  void addSongDetailSection(SongDetailSection section) {
    if (_songDetailSections.any((s) => s.id == section.id)) {
      throw StateError('Duplicate song detail section id "${section.id}"');
    }
    _songDetailSections.add(section);
  }

  /// Throws [StateError] for a repeated kind, and for `local` and `plugin`:
  /// `sources.kind` uses those two for sources that are not in the cloud.
  void addCloudSource(CloudSourceEntry entry) {
    final kind = entry.source.kind;
    if (kind == 'local' || kind == 'plugin') {
      throw StateError('Cloud source kind "$kind" is reserved');
    }
    if (cloudSource(kind) != null) {
      throw StateError('Duplicate cloud source kind "$kind"');
    }
    _cloudSources.add(entry);
  }

  void addStartupHook(StartupHook hook) => _startupHooks.add(hook);
  void addAppStartHook(AppStartHook hook) => _appStartHooks.add(hook);

  /// Adds work to run when the app goes to the background or exits (after the
  /// settings store is flushed). Hooks run in registration order; one that
  /// throws does not stop the others.
  void addFlushHook(FlushHook hook) => _flushHooks.add(hook);

  /// Adds a light flush hook: it runs alone, without the settings store or the
  /// other hooks, when the app only loses focus (`inactive` on Android: the
  /// recents screen can precede a kill). Keep it cheap and idempotent; the
  /// same work is normally also a flush hook, which runs at `hidden` / `paused`.
  void addLiveFlushHook(FlushHook hook) => _liveFlushHooks.add(hook);

  /// Adds work that runs only on exit, before the normal flush (for example
  /// pausing playback so nothing advances during the flush). Same shape as a
  /// flush hook; one that throws or hangs is logged and does not block. All
  /// before-exit hooks share half of the exit cap; a hook cut by that limit
  /// keeps running in the background, so it must be safe to leave running.
  void addBeforeExitHook(FlushHook hook) => _beforeExitHooks.add(hook);
  void addL10nDelegate(LocalizationsDelegate<Object?> delegate) =>
      _l10nDelegates.add(delegate);

  /// Replaces a provider of the app. A container refuses two overrides of one
  /// provider, so a second one for the same provider throws at start.
  void addOverride(Override override) => _overrides.add(override);

  void setLicenseService(LicenseService service) {
    if (_licenseServiceSet) throw StateError('License service already set');
    _licenseServiceSet = true;
    _licenseService = service;
  }

  void setLocalCopies(LocalCopies copies) {
    if (_localCopies != null) throw StateError('Local copies already set');
    _localCopies = copies;
  }

  void setLocalCopiesUi(LocalCopiesUi ui) {
    if (_localCopiesUi != null) throw StateError('Local copies UI already set');
    _localCopiesUi = ui;
  }

  /// Registers [extensions] in order. Throws [StateError] on a repeated id.
  void install(Iterable<HilodyExtension> extensions) {
    for (final extension in extensions) {
      if (!_extensionIds.add(extension.id)) {
        throw StateError('Duplicate extension id "${extension.id}"');
      }
      extension.register(this);
    }
  }
}
