import '../../state/paged/more_route.dart';
import '../search/online_locations.dart';

/// Route pattern of the "Trang có more" page under `/online`. Named `paged`
/// so it does not read as the opposite of Xem tất cả (`more`).
const pagedPattern = 'source/:installId/paged';

/// The page of [route] on one install. The plugin's input travels in the
/// query like a genre's: history is in memory only, never log the URI.
String moreLocation(String installId, MoreRoute route) =>
    '${OnlineLocations.root}/source/${Uri.encodeComponent(installId)}/paged?'
    '${Uri(queryParameters: route.toQuery()).query}';
