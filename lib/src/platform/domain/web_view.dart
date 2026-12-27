/// Rules and state of the in-app web page, in plain Dart.
library;

/// Schemes a sub-frame may load besides `https`.
const _frameSchemes = {'https', 'data', 'blob', 'about'};

/// Whether the page may navigate to [url]: the main frame opens `https` only,
/// a sub-frame also `data:`, `blob:` and `about:`.
bool isAllowedWebNavigation(Uri url, {required bool mainFrame}) =>
    mainFrame ? url.scheme == 'https' : _frameSchemes.contains(url.scheme);

/// The host of [url] as shown to the user, with the port when it is not the
/// scheme's own.
String webHostLabel(Uri url) {
  if (!url.hasPort) return url.host;
  final host = url.host.contains(':') ? '[${url.host}]' : url.host;
  return '$host:${url.port}';
}

/// What the user typed in the address field.
sealed class TypedAddress {
  const TypedAddress();
}

/// An address the page can open.
final class TypedWebAddress extends TypedAddress {
  const TypedWebAddress(this.url);

  final Uri url;
}

/// Not an address.
final class TypedInvalidAddress extends TypedAddress {
  const TypedInvalidAddress();
}

/// An address with another scheme than `https`.
final class TypedOtherScheme extends TypedAddress {
  const TypedOtherScheme();
}

const _maxAddressLength = 2000;
final _control = RegExp(r'[\x00-\x1f\x7f-\x9f]');
final _scheme = RegExp(r'^([a-zA-Z][a-zA-Z0-9+.\-]*):');
// `nas.vn:8443`: only digits after the first colon make it a port.
final _hostAndPort = RegExp(r'^[^:/?#]+:[0-9]+($|[/?#])');
final _host = RegExp(r'^([a-z0-9\-_]+(\.[a-z0-9\-_]+)*\.?|\[[0-9a-f:.]+\])$');
final _port = RegExp(r':([0-9]*)$');
final _authorityEnd = RegExp(r'[/?#]');

/// Reads a typed address. A missing scheme becomes `https://`, a port is kept,
/// user info and non-ASCII host names are refused.
TypedAddress parseTypedAddress(String input) {
  var text = input.trim().replaceAll(r'\', '/');
  if (text.isEmpty ||
      text.length > _maxAddressLength ||
      _control.hasMatch(text)) {
    return const TypedInvalidAddress();
  }
  final scheme = _hostAndPort.hasMatch(text) ? null : _scheme.firstMatch(text);
  if (scheme == null) {
    text = 'https://$text';
  } else if (scheme[1]!.toLowerCase() != 'https') {
    return const TypedOtherScheme();
  }

  // The authority is checked as typed: Uri would escape or drop parts of it.
  final slashes = text.indexOf('//');
  if (slashes != text.indexOf(':') + 1) return const TypedInvalidAddress();
  final rest = text.substring(slashes + 2);
  final end = rest.indexOf(_authorityEnd);
  var host = (end < 0 ? rest : rest.substring(0, end)).toLowerCase();
  final port = _port.firstMatch(host);
  if (port != null) {
    final number = int.tryParse(port[1]!);
    if (number == null || number < 1 || number > 65535) {
      return const TypedInvalidAddress();
    }
    host = host.substring(0, port.start);
  }
  if (!_host.hasMatch(host)) return const TypedInvalidAddress();
  final url = Uri.tryParse(text);
  return url == null ? const TypedInvalidAddress() : TypedWebAddress(url);
}

/// Why the main frame did not load.
enum WebErrorKind {
  hostLookup,
  connection,
  timeout,
  offline,
  certificate,

  /// The device has no usable WebView: missing, turned off, or one that cannot
  /// be kept out of full screen.
  unavailable,
  other,
}

/// What the screen shows around the page.
class WebViewState {
  const WebViewState({
    this.url,
    this.canGoBack = false,
    this.canGoForward = false,
    this.loading = false,
    this.progress = 0,
    this.error,
    this.errorUrl,
    this.errorPage = false,
    this.processGone = false,
    this.title,
  });

  /// The committed address: what is on screen, not what is being fetched.
  final Uri? url;

  /// Back does something: there is a page before this one, or an error of a
  /// load that never got on screen to leave.
  final bool canGoBack;

  /// There is a page after this one, and no error of a load that never got on
  /// screen is shown over it.
  final bool canGoForward;
  final bool loading;

  /// Load progress, 0 to 100.
  final int progress;
  final WebErrorKind? error;

  /// The address [error] is about; it can differ from [url].
  final Uri? errorUrl;

  /// What the engine draws is its own error page. It stays so after [error] is
  /// gone, until a real page is on screen: keep the view covered.
  final bool errorPage;

  /// The render process died: the view is unusable, the screen must leave.
  final bool processGone;

  /// The title the page gave itself; null until it gives one.
  final String? title;

  WebViewState copyWith({
    Uri? url,
    bool? canGoBack,
    bool? canGoForward,
    bool? loading,
    int? progress,
    ({WebErrorKind kind, Uri url})? Function()? failure,
    bool? errorPage,
    bool? processGone,
    String? Function()? title,
  }) {
    final failed = failure?.call();
    return WebViewState(
      url: url ?? this.url,
      canGoBack: canGoBack ?? this.canGoBack,
      canGoForward: canGoForward ?? this.canGoForward,
      loading: loading ?? this.loading,
      progress: progress ?? this.progress,
      error: failure == null ? error : failed?.kind,
      errorUrl: failure == null ? errorUrl : failed?.url,
      errorPage: errorPage ?? this.errorPage,
      processGone: processGone ?? this.processGone,
      title: title == null ? this.title : title(),
    );
  }
}

enum WebDialogKind { alert, confirm, prompt }

/// A `alert` / `confirm` / `prompt` call of the page.
class WebDialog {
  const WebDialog({
    required this.kind,
    required this.host,
    required this.message,
    this.defaultValue,
  });

  final WebDialogKind kind;

  /// [webHostLabel] of the frame that asks, for the title of the dialog.
  final String host;
  final String message;
  final String? defaultValue;
}

/// The user's answer to a [WebDialog]. [value] is the text of a prompt.
typedef WebDialogAnswer = ({bool confirmed, String? value});
