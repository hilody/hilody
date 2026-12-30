import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/menus/menu_header.dart';
import '../../../library/ui/menus/menu_model.dart';
import '../../../platform/state/web_view_provider.dart';
import '../../../plugins/domain/plugin_page_location.dart';
import '../../domain/source/source_list.dart';

/// Opens a plugin's web page over the app. The app supplies it: this module
/// cannot import the screens.
final onlineWebPageProvider =
    Provider<
      void Function(
        BuildContext context, {
        required String installId,
        required Uri url,
      })?
    >((ref) => null);

/// What holding a source's header icon does; [label] names it for a screen
/// reader.
typedef SourceHold = ({String label, VoidCallback run});

/// The web page [row] can show in the app; null without one or a web view.
Uri? sourceWebPage(WidgetRef ref, SourceRowData row) =>
    ref.watch(webViewSupportedProvider) &&
        ref.watch(onlineWebPageProvider) != null
    ? row.webPage
    : null;

/// Holding the icon of [row]: its web page, else its plugin page. [context]
/// is the page under the icon.
SourceHold sourceHold(BuildContext context, WidgetRef ref, SourceRowData row) {
  final l10n = AppLocalizations.of(context);
  final id = row.installId;
  final url = sourceWebPage(ref, row);
  if (url != null) {
    final open = ref.watch(onlineWebPageProvider)!;
    return (
      label: l10n.onlineSourcesWebOf(row.name),
      run: () => open(context, installId: id, url: url),
    );
  }
  return (
    label: l10n.onlineSourcesSettings(row.name),
    run: () => context.push<void>(
      pluginPageLocation(id, section: pluginPageConfigSection),
    ),
  );
}

/// Gives a header icon its [hold]: a long press and the Menu key on the phone
/// layout, and a screen reader action on both.
class SourceHoldRegion extends StatelessWidget {
  const SourceHoldRegion({
    super.key,
    required this.hold,
    required this.builder,
  });

  final SourceHold? hold;
  final Widget Function(
    VoidCallback? onLongPress,
    Map<CustomSemanticsAction, VoidCallback>? actions,
  )
  builder;

  @override
  Widget build(BuildContext context) {
    final hold = this.hold;
    final run = FormFactor.of(context) == FormFactor.mobile ? hold?.run : null;
    // Always there, so the button keeps its state when a hold appears.
    return KContextRegion(
      longPressOpens: false,
      // A position means a right click, which does nothing on the icon.
      onOpen: (at) {
        if (at == null) run?.call();
      },
      child: builder(
        run,
        hold == null
            ? null
            : {CustomSemanticsAction(label: hold.label): hold.run},
      ),
    );
  }
}

/// Pin or unpin, in the menu of a sheet row.
KMenuRow pinMenuRow(
  AppLocalizations l10n, {
  required bool pinned,
  required VoidCallback onTap,
}) => KMenuRow(
  icon: pinned ? KIcons.pinOff : KIcons.pin,
  title: pinned ? l10n.onlineSourcesUnpin : l10n.onlineSourcesMenuPin,
  onTap: onTap,
);

/// A sheet row with a menu of [items] under [header]: hold, right click, the
/// Menu key and a screen reader action open it. With no items a hold does
/// nothing, and letting go is not a tap.
class HoldMenuRow extends StatelessWidget {
  const HoldMenuRow({
    super.key,
    required this.header,
    required this.items,
    required this.builder,
  });

  final MenuHeader header;
  final List<KMenuRow> items;
  final Widget Function(
    VoidCallback? onLongPress,
    Map<CustomSemanticsAction, VoidCallback>? actions,
  )
  builder;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return GestureDetector(
        excludeFromSemantics: true,
        supportedDevices: kHoldDevices,
        onLongPress: () {},
        child: builder(null, null),
      );
    }
    void open({bool viaKeyboard = false}) => unawaited(
      showKLayeredMenu(
        context,
        viaKeyboard: viaKeyboard,
        root: KMenuPage(
          header: MenuHeaderView(header: header),
          groups: [items],
        ),
      ),
    );
    return KContextRegion(
      longPressOpens: false,
      onOpen: (at) => open(viaKeyboard: at == null),
      child: builder(open, {
        CustomSemanticsAction(
          label: AppLocalizations.of(context).libraryMenuMore,
        ): open,
      }),
    );
  }
}
