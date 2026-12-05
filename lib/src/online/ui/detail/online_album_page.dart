import 'package:material_ui/material_ui.dart';

import '../../domain/contract/online_card.dart';
import 'detail_page.dart';

/// The album page of [id] on install [installId].
class OnlineAlbumPage extends StatelessWidget {
  const OnlineAlbumPage({
    super.key,
    required this.installId,
    required this.id,
    this.nameHint,
  });

  final String installId;
  final String id;
  final String? nameHint;

  @override
  Widget build(BuildContext context) => OnlineDetailPage(
    installId: installId,
    id: id,
    kind: OnlineCardKind.album,
    nameHint: nameHint,
  );
}
