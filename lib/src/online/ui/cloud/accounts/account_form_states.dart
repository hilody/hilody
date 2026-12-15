import 'dart:io';

import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/state/cloud/cloud_account_states_impl.dart';

SourceAddress? parseServer(String input) {
  final text = input.trim();
  return SourceAddress.parse(text.contains('://') ? text : 'http://$text')
      .fold((a) => a, (_) => null);
}

bool warnHttp(SourceAddress? address) {
  if (address == null || address.isHttps) return false;
  final host = address.host;
  if (host == 'localhost' || host.endsWith('.local')) return false;
  final ip = InternetAddress.tryParse(host);
  if (ip == null) return true;
  if (ip.isLoopback || ip.isLinkLocal) return false;
  final bytes = ip.rawAddress;
  if (bytes.length == 16) return bytes.first & 0xfe != 0xfc;
  final a = bytes.first, b = bytes[1];
  return !(a == 10 ||
      a == 192 && b == 168 ||
      a == 172 && b >= 16 && b <= 31 ||
      a == 100 && b >= 64 && b <= 127);
}

class FormNotice extends StatelessWidget {
  const FormNotice({
    super.key,
    required this.error,
    required this.dav,
    required this.host,
    this.addNew,
  });
  final SourceErrorKind? error;
  final bool dav;
  final String host;
  final VoidCallback? addNew;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    if (addNew != null) {
      return KInlineNotice(
        icon: KIcons.folderOff,
        message: l.cloudDifferent,
        tone: KInlineNoticeTone.error,
        actionLabel: l.cloudAsNew,
        onAction: addNew,
        prominentAction: true,
      );
    }
    final (title, body) = switch (error) {
      SourceErrorKind.authUnsupported => (l.cloudDigest, l.cloudDigestDetail),
      SourceErrorKind.notThisProtocol ||
      SourceErrorKind.protocol ||
      SourceErrorKind.notFound =>
        dav
            ? (l.cloudNotDav, l.cloudDavDetail)
            : (l.cloudNotSub, l.cloudSubDetail),
      SourceErrorKind.cancelled => (null, l.libraryActionFailed),
      SourceErrorKind.rateLimited => (l.libraryActionFailed, l.cloudBusy),
      _ => (l.cloudFailed(host), l.cloudCheckNetwork),
    };
    return KInlineNotice(
      icon: KIcons.serverUnreachable,
      title: title,
      message: body,
      tone: KInlineNoticeTone.error,
    );
  }
}
