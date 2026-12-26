// reuse-ok: ui-no-data: calls idProblem to reject a bad route id
import '../../data/contract/card_reader.dart';

/// The plugin id of an album / artist route, or null when the page cannot be
/// opened for it (leave). [raw] is `state.pathParameters['id']` exactly as
/// go_router hands it over: the router already decoded the path part once,
/// so decoding it again would break ids that contain `%`. The id is checked
/// as the plugin contract demands and is never trimmed.
String? detailRouteId(String? raw) =>
    raw != null && idProblem(raw) == null ? raw : null;
