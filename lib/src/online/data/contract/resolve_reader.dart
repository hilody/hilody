import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_output_exception.dart';
import 'card_reader.dart';
import 'output_json.dart';

/// Reads the output of `resolve`: one card. The reason a card is refused is
/// not kept: it can hold only fixed text, but the caller needs one answer.
OnlineCard readResolveOutput(String json) {
  final data = decodeOutput(json);
  if (data is! Map) {
    throw const OnlineOutputException('resolve output must be an object');
  }
  final (card, _) = readCard(data);
  if (card == null) {
    throw const OnlineOutputException('resolve card is not valid');
  }
  return card;
}
