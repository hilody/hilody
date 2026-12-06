import 'package:material_ui/material_ui.dart';

import '../../domain/contract/online_card.dart';
import 'detail_page.dart';

/// The playlist page of [id] on install [installId]. [ownerHint] is the owner
/// the tapped card named, shown when the plugin's answer names none.
class OnlinePlaylistPage extends StatelessWidget {
  const OnlinePlaylistPage({
    super.key,
    required this.installId,
    required this.id,
    this.nameHint,
    this.ownerHint,
  });

  final String installId;
  final String id;
  final String? nameHint;
  final String? ownerHint;

  @override
  Widget build(BuildContext context) => OnlineDetailPage(
    installId: installId,
    id: id,
    kind: OnlineCardKind.playlist,
    nameHint: nameHint,
    ownerHint: ownerHint,
  );
}
