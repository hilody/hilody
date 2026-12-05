import '../../data/contract/output_json.dart' show tokenBytes;
import '../../domain/contract/contract_limits.dart';
import '../browse/browse_key.dart';

/// One genre page of one install generation. [input] is the genre's own
/// input, handed back to the plugin's `genre` script as it came. Value
/// equality (a record).
typedef GenreKey = ({BrowseKey browse, String input});

/// Whether [input] is one the plugin contract allows for a genre: not empty,
/// at most [maxTokenBytes] bytes. A route query that fails it opens nothing.
bool validGenreInput(String? input) =>
    input != null && input.isNotEmpty && tokenBytes(input) <= maxTokenBytes;
