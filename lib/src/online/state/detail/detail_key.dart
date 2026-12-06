import '../../domain/contract/online_card.dart';
import '../browse/browse_key.dart';

/// One album, playlist or artist page of one install generation. [id] is the
/// plugin's own id, handed back to it as it came. Value equality (a record).
typedef DetailKey = ({BrowseKey browse, OnlineCardKind kind, String id});
