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

/// Opens a link the user was asked about first, under the wider rule
/// [isExternalLink]. Apart from [LinkOpener] so that only the callers that
/// ask get the wider rule.
abstract interface class ExternalLinkOpener {
  /// Like [LinkOpener.open], for links that pass [isExternalLink].
  Future<bool> openExternal(Uri link);
}

/// The one rule every [LinkOpener] applies before it calls the system:
/// scheme `https`, a host, no user info.
bool isOpenableLink(Uri link) => link.isScheme('https') && _hasPlainHost(link);

/// The rule of [ExternalLinkOpener]: `https` or `http` with a host and no user
/// info, or any `tg:` link.
bool isExternalLink(Uri link) =>
    link.isScheme('tg') ||
    ((link.isScheme('https') || link.isScheme('http')) && _hasPlainHost(link));

bool _hasPlainHost(Uri link) =>
    link.host.isNotEmpty &&
    link.userInfo.isEmpty &&
    !link.authority.contains('@');
