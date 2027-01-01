import '../../domain/failure/online_failure.dart';

/// How a failed search is shown, after the plan's failure mapping.
enum OnlineFailureStyle {
  /// The device has no network.
  offline,

  /// The source's server does not answer.
  serverDown,

  /// The app gave the source other work first: nothing is wrong with it.
  busy,

  /// The source's certificate or TLS setup was refused.
  insecure,

  /// 429 or a pause.
  rateLimited,

  /// A required setting is missing or the credentials are refused.
  needsConfig,

  /// The plugin or the package cannot read the source: an update may fix it.
  invalid,

  /// The plugin is gone: leave the page.
  pluginMissing,
}

/// [installId] when [failure] is one an extension's words may describe: the
/// source itself failed or did not answer. Null for the rest (a lost network
/// above all), which keep the app's words.
String? problemInstallId(OnlineFailure failure, String installId) =>
    switch (failure.kind) {
      OnlineFailureKind.server || OnlineFailureKind.timeout => installId,
      _ => null,
    };

OnlineFailureStyle failureStyleOf(OnlineFailureKind kind) => switch (kind) {
  OnlineFailureKind.network => OnlineFailureStyle.offline,
  OnlineFailureKind.server ||
  OnlineFailureKind.timeout ||
  OnlineFailureKind.gone ||
  OnlineFailureKind.unsupported ||
  OnlineFailureKind.restricted ||
  OnlineFailureKind.live ||
  OnlineFailureKind.pluginChanged => OnlineFailureStyle.serverDown,
  OnlineFailureKind.busy => OnlineFailureStyle.busy,
  OnlineFailureKind.insecure => OnlineFailureStyle.insecure,
  OnlineFailureKind.rateLimited ||
  OnlineFailureKind.paused => OnlineFailureStyle.rateLimited,
  OnlineFailureKind.needsConfig ||
  OnlineFailureKind.authRequired ||
  OnlineFailureKind.authFailed => OnlineFailureStyle.needsConfig,
  OnlineFailureKind.invalidOutput ||
  OnlineFailureKind.blockedHost ||
  OnlineFailureKind.noScript ||
  OnlineFailureKind.internal => OnlineFailureStyle.invalid,
  OnlineFailureKind.pluginMissing => OnlineFailureStyle.pluginMissing,
};
