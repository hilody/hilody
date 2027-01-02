import 'package:flutter/widgets.dart' show BuildContext;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/track_info.dart';

/// What the menu of an online song shows about other places to hear it.
class OtherSourceOffer {
  const OtherSourceOffer({required this.open, this.playingFrom});

  /// Opens the sheet of versions over [BuildContext].
  final Future<void> Function(BuildContext context) open;

  /// The place the song plays from instead of its source, as said to the user;
  /// null while it plays from its own.
  final String? playingFrom;
}

/// `library` cannot import `online`, so it owns this interface and the app
/// supplies the implementation through [otherSourceEntryProvider].
abstract interface class OtherSourceEntry {
  /// Null when the song's menu has no such row. Makes no request. Never
  /// throws. [queueEntryId] is the queue entry the menu was opened on; after
  /// [limit] the menu opens without the row.
  Future<OtherSourceOffer?> offer(
    ProviderContainer container,
    AppLocalizations l10n,
    TrackInfo info, {
    int? queueEntryId,
    Duration? limit,
  });
}

/// Null (no row) until the app overrides it.
final otherSourceEntryProvider = Provider<OtherSourceEntry?>((_) => null);
