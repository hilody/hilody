import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../domain/contract/online_page.dart';
import '../../state/see_all/see_all_ref.dart';
import '../search/online_locations.dart';

/// Opens the page behind the `›` of the section at [index]; [drawn] is the
/// section as the owner page draws it (a lazy one with its loaded cards).
typedef SectionOpen = void Function(int index, PageSection drawn);

/// The opener of an owner page: [refOf] names the Xem tất cả ref of the
/// section at an index.
SectionOpen sectionOpener(
  BuildContext context,
  String installId,
  SeeAllRef Function(int index) refOf,
) =>
    (index, drawn) =>
        context.push<void>(OnlineLocations.seeAll(installId, refOf(index)));
