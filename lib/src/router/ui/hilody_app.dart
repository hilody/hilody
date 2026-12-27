import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart'
    show SystemNavigator, SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart'
    show KButtonStyleScope, KRowNumberStyleScope;
import 'package:logging/logging.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../extension/state/extension_providers.dart';
import '../../platform/state/edge_to_edge_provider.dart';
import '../../platform/state/system_accent_provider.dart';
import '../../platform/state/window_close_provider.dart';
import '../../screens/settings/state/appearance_settings.dart';
import '../../screens/settings/state/display_settings.dart';
import '../state/app_flush.dart';
import '../../screens/first_run/ui/setup_handoff_guard.dart';
import 'app_theme_provider.dart';
import 'bubble_layer.dart';
import 'modal_focus_policy.dart';
import '../state/router_provider.dart';

final _log = Logger('app.flush');

/// Gives every numbered list below it the row number style of the setting.
/// Always present at the app root, so a style change never alters the tree
/// shape; only the rows that show a number read it.
class AppNumberStyleScope extends ConsumerWidget {
  const AppNumberStyleScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      KRowNumberStyleScope(style: ref.watch(numberStyleProvider), child: child);
}

/// Root widget: theme, localization and the router. Also flushes pending state
/// when the app goes to the background and when it is asked to exit.
class HilodyApp extends ConsumerStatefulWidget {
  const HilodyApp({super.key});

  @override
  ConsumerState<HilodyApp> createState() => _HilodyAppState();
}

class _HilodyAppState extends ConsumerState<HilodyApp>
    with WidgetsBindingObserver {
  late final AppLifecycleListener _lifecycle;
  final _flusher = FlushCoordinator();
  late Brightness _platformBrightness;

  /// What the navigators last said: the app, not the system, answers Back.
  bool _handlesBack = false;

  @override
  void initState() {
    super.initState();
    _platformBrightness =
        WidgetsBinding.instance.platformDispatcher.platformBrightness;
    WidgetsBinding.instance.addObserver(this);
    _lifecycle = AppLifecycleListener(
      onStateChange: _onState,
      onExitRequested: _onExitRequested,
    );
    // After the first frame, so a crash before it cannot leave a prevented
    // close that nothing answers.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final container = ProviderScope.containerOf(context, listen: false);
      container.read(appStartHooksProvider)();
      unawaited(
        ref
            .read(windowCloseGuardProvider)
            .install(() => _flusher.flushForExit(container))
            .catchError((Object error, StackTrace stack) {
              _log.warning('window close guard failed', error, stack);
            }),
      );
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _lifecycle.dispose();
    _flusher.dispose();
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() {
    final next = WidgetsBinding.instance.platformDispatcher.platformBrightness;
    if (next != _platformBrightness) setState(() => _platformBrightness = next);
  }

  void _onState(AppLifecycleState state) {
    // A new Activity (a wallpaper colour change makes one) starts without
    // edge-to-edge and with the system's own Back, which leaves the app: set
    // both again.
    if (state == AppLifecycleState.resumed) {
      unawaited(ref.read(edgeToEdgeProvider.notifier).reapply());
      unawaited(SystemNavigator.setFrameworkHandlesBack(_handlesBack));
      // Recovers from a transient error of the last probe. A source nothing
      // opened yet stays closed: the shell opens it after its first frame.
      if (ref.read(systemAccentSourceProvider.exists)) {
        unawaited(ref.read(systemAccentSourceProvider).refresh());
      }
    }
    final container = ProviderScope.containerOf(context, listen: false);
    final Future<void> work;
    switch (lifecycleFlush(
      state,
      phone:
          defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS,
    )) {
      case LifecycleFlush.none:
        return;
      case LifecycleFlush.live:
        work = flushLive(container);
      case LifecycleFlush.all:
        work = _flusher.flush(container);
    }
    unawaited(
      work.catchError((Object error, StackTrace stack) {
        _log.warning('flush on pause failed', error, stack);
      }),
    );
  }

  Future<AppExitResponse> _onExitRequested() async {
    final container = ProviderScope.containerOf(context, listen: false);
    await _flusher.flushForExit(container);
    return AppExitResponse.exit;
  }

  @override
  Widget build(BuildContext context) {
    final registry = ref.watch(extensionRegistryProvider);
    final mode = ref.watch(themeChoiceProvider).mode;
    // The brightness in use is resolved here (setting, else the platform) so
    // only that theme is built. The same data goes to both slots, and
    // `themeMode` names the matching one.
    final brightness = switch (mode) {
      ThemeMode.light => Brightness.light,
      ThemeMode.dark => Brightness.dark,
      ThemeMode.system => _platformBrightness,
    };
    final theme = ref.watch(appThemeProvider(brightness));
    final textFactor = ref.watch(appTextScaleProvider) / 100;
    final motion = ref.watch(appMotionProvider);
    final edgeToEdge = ref.watch(edgeToEdgeProvider);
    return MaterialApp.router(
      title: 'Hilody',
      theme: theme,
      darkTheme: theme,
      // A cover change re-themes at once; tweening the whole app's colours
      // on every skip is costly and not wanted.
      themeAnimationDuration: Duration.zero,
      themeMode: brightness == Brightness.dark
          ? ThemeMode.dark
          : ThemeMode.light,
      locale: Locale(ref.watch(appLanguageProvider).name),
      routerConfig: ref.watch(routerProvider),
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...registry.l10nDelegates,
        ...GlobalMaterialLocalizations.delegates,
      ],
      // Always wraps a MediaQuery (even at 100 % with motion on), so a toggle
      // changes values and never the widget structure above the router.
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return AnnotatedRegion<SystemUiOverlayStyle>(
          // Follows the resolved theme (cover-driven included), so icons stay
          // readable on every page that sits on the app background.
          value: hilodyOverlayStyle(
            Theme.of(context).brightness,
            edgeToEdge: edgeToEdge,
          ),
          child: MediaQuery(
            data: media.copyWith(
              textScaler: _CappedTextScaler(media.textScaler, textFactor),
              disableAnimations: media.disableAnimations || !motion,
            ),
            // Button corners and height follow the shell, decided once here.
            child: KButtonStyleScope(
              child: SetupHandoffGuard(
                child: AppNumberStyleScope(
                  child: ModalFocusPolicy(
                    child: NotificationListener<NavigationNotification>(
                      onNotification: (notification) {
                        _handlesBack = notification.canHandlePop;
                        return false;
                      },
                      child: BubbleLayer(
                        child: child ?? const SizedBox.shrink(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      supportedLocales: AppLocalizations.supportedLocales,
    );
  }
}

/// The system text scaler times [factor], never above [maxScale] overall.
///
/// Dependents of the text scaler rebuild only when both checks differ:
/// `MediaQueryData ==` compares [textScaleFactor], and the `textScalerOf`
/// aspect then compares the scalers with `!=`. So [textScaleFactor] and `==`
/// must both use values captured at creation, and [textScaleFactor] must not
/// be capped: Android scales fonts non-linearly, so the 14 sp sample can sit
/// at the cap in two states while larger sizes do not, and a capped getter
/// would make those states equal and hide the change from every dependent.
/// The system scaler's own `textScaleFactor` is a stored field; what is live
/// is its `scale()`, which [scale] keeps calling, and [scale] applies the cap.
class _CappedTextScaler extends TextScaler {
  _CappedTextScaler(this.system, this.factor)
    : _systemFactor = system.scale(14) / 14;

  static const double maxScale = 2.0;

  final TextScaler system;
  final double factor;
  final double _systemFactor;

  @override
  double scale(double fontSize) {
    final scaled = system.scale(fontSize) * factor;
    final cap = fontSize * maxScale;
    return scaled > cap ? cap : scaled;
  }

  @override
  double get textScaleFactor => _systemFactor * factor;

  @override
  bool operator ==(Object other) =>
      other is _CappedTextScaler &&
      other.factor == factor &&
      other._systemFactor == _systemFactor;

  @override
  int get hashCode => Object.hash(_systemFactor, factor);
}
