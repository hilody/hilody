import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../ai/state/chat_return.dart';
import '../../ai/ui/chat_return.dart';
import '../../library/state/browse/selection_providers.dart';

/// Back collapses the selection panel while it is expanded, so a swipe back
/// must not also leave the page.
bool selectionAllowsSwipeBack(WidgetRef ref) =>
    !ref.read(librarySelectionProvider).expanded;

/// Whether an edge swipe may leave the page on the phone: Back would pop it.
/// Not when the selection panel takes Back, nor when Back at the router's top
/// page returns to the chat (a pushed page keeps the base location, so the
/// top path is read from the router's configuration). The panel takes Back
/// only while the shell mounts it ([panelMounted]: not on Settings pages, where
/// the selection can stay expanded in state with no panel on screen).
bool mobileAllowsSwipeBack(
  WidgetRef ref,
  GoRouter router, {
  required bool panelMounted,
}) =>
    !(panelMounted && !selectionAllowsSwipeBack(ref)) &&
    !chatReturnAt(ref.read(chatReturnProvider), routerTopPath(router));
