import '../../data/contract/output_json.dart' show tokenBytes;
import '../../domain/contract/contract_limits.dart';
import '../browse/browse_key.dart';
import '../paged/paged_key.dart';

/// The key of the page of one genre of one install generation. [input] is the
/// genre's own input, handed back to the plugin's `music.genre` script as it came.
/// The only place a [GenreScript] key is built.
PagedKey genrePageKey(BrowseKey browse, String input) =>
    (browse: browse, script: const GenreScript(), input: input);

/// Whether [input] is one the plugin contract allows for a genre: not empty,
/// at most [maxTokenBytes] bytes. A route query that fails it opens nothing.
bool validGenreInput(String? input) =>
    input != null && input.isNotEmpty && tokenBytes(input) <= maxTokenBytes;
