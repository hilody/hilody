import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../domain/contract/online_card.dart' show OnlineCardKind;
import '../../domain/contract/online_page.dart';
import '../../state/paged/more_route.dart';
import '../../state/paged/paged_key.dart';
import '../../state/see_all/see_all_ref.dart';
import '../search/online_locations.dart';
import '../source/flat_tab.dart' show isCardGrid;
import 'more_location.dart';

/// Opens the page behind the `›` of the section at [index]; [drawn] is the
/// section as the owner page draws it (a lazy one with its loaded cards and
/// `moreCall`).
typedef SectionOpen = void Function(int index, PageSection drawn);

/// The opener of an owner page. A section whose plugin gave a `more` script
/// opens the paged "Trang có more" page; any other opens Xem tất cả, named
/// by [refOf] (the owner's ref of the section at an index). [ownArtist] is
/// the artist id when the owner is that artist's page; [owner] names the
/// owner page (kind and title) for the queue the opened page plays.
SectionOpen sectionOpener(
  BuildContext context,
  String installId,
  SeeAllRef Function(int index) refOf, {
  String? ownArtist,
  ({OnlineCardKind kind, String name})? owner,
}) => (index, drawn) {
  final call = drawn.moreCall;
  final title = drawn.title;
  if (call != null && title != null && title.trim().isNotEmpty) {
    context.push<void>(
      moreLocation(
        installId,
        MoreRoute(
          script: DeclaredScript(call.script),
          input: call.input,
          title: title.trim(),
          grid: isCardGrid(drawn.cards),
          artists: drawn.cards.every((c) => c.kind == OnlineCardKind.artist),
          ownArtist: ownArtist,
          owner: owner,
        ),
      ),
    );
    return;
  }
  context.push<void>(OnlineLocations.seeAll(installId, refOf(index)));
};
