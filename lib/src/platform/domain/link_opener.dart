/// Opens a web link in the system's default handler (a browser, or an app
/// that claims the link).
abstract interface class LinkOpener {
  /// Hands [link] to the system. True when something took it; false when
  /// the link is refused ([isOpenableLink]) or nothing could open it. Never
  /// throws and never logs the link.
  Future<bool> open(Uri link);

  /// Shows the system's share sheet for [link]. True when the sheet came up,
  /// whatever the user then does with it; false when the link is refused
  /// ([isOpenableLink]), no sheet could be shown, or the system has none.
  /// Never throws and never logs the link.
  Future<bool> share(Uri link);
}

/// The one rule every [LinkOpener] applies before it calls the system:
/// scheme `https`, a host, no user info.
bool isOpenableLink(Uri link) =>
    link.isScheme('https') &&
    link.host.isNotEmpty &&
    link.userInfo.isEmpty &&
    !link.authority.contains('@');
