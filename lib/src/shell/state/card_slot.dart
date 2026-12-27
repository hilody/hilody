import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether the dock's card, were it the small player's style now, would be on
/// screen. The phone shell fills it in.
class CardSlot {
  bool Function()? shows;
}

final cardSlotProvider = Provider<CardSlot>((ref) => CardSlot());
