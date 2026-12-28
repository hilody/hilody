import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import 'chat_host.dart';
import 'ai_settings_link.dart';

/// The body of a conversation with no message yet: the greeting. [chips] is
/// the place of the prompt chips under it, filled by the composer part.
class ChatEmptyGreeting extends StatelessWidget {
  const ChatEmptyGreeting({super.key, this.chips});

  final Widget? chips;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return _EmptyFrame(
      header: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: KSpace.x2,
        children: [
          Icon(KIcons.ai, size: KIconSize.xl, color: scheme.primary),
          Text(
            l10n.aiChatEmptyTitle,
            textAlign: TextAlign.center,
            style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 300),
            child: Text(
              l10n.aiChatEmptyBody,
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
      below: chips,
      // The notice card lies over the end.
      bottomInset: MediaQuery.paddingOf(context).bottom,
    );
  }
}

/// The body while no `ai-chat` plugin is installed: how to get one. There is
/// no composer in this state.
class ChatNoPluginGuide extends ConsumerWidget {
  const ChatNoPluginGuide({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return _EmptyFrame(
      header: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: KSpace.x2,
        children: [
          Icon(KIcons.ai, size: KIconSize.xl, color: scheme.primary),
          Text(
            l10n.aiChatGuideTitle,
            textAlign: TextAlign.center,
            style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 300),
            child: Text(
              l10n.aiChatGuideBody,
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
      below: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: KSpace.x2,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: KRadius.lg,
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: KSpace.x3,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    // The store's puzzle icon: no cloud icon in KIcons yet.
                    child: Icon(KIcons.extension, color: scheme.primary),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          l10n.aiChatGuideCloudTitle,
                          style: text.titleSmall,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          l10n.aiChatGuideCloudBody,
                          style: text.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: KSpace.x2),
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: FilledButton.tonalIcon(
                            onPressed: () => ref
                                .read(chatHostProvider)
                                .openSettings(aiPluginStoreLocation),
                            icon: const Icon(
                              KIcons.extension,
                              size: KIconSize.sm,
                            ),
                            label: Text(
                              l10n.aiChatGuideCloudActionShort,
                              semanticsLabel: l10n.aiChatGuideCloudAction,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: KSpace.x2,
              vertical: KSpace.x1,
            ),
            child: Text(
              l10n.aiChatGuideFoot,
              textAlign: TextAlign.center,
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

/// The [header] is centred vertically in the whole body; [below] (the guide
/// card, the prompt chips) stays pinned to the bottom, right above the
/// composer. When [below] is taller than half the body the header moves up
/// just enough to stay [_gap] clear of it. When the panel is too short for
/// both (200 % text, keyboard up) the whole column scrolls.
///
/// This is the mockup's grid `1fr auto 1fr` (see [_EmptyLayout]). The column
/// is at least as tall as the viewport (a sliver layout builder, not a
/// width-based layout switch).
class _EmptyFrame extends StatelessWidget {
  const _EmptyFrame({required this.header, this.below, this.bottomInset = 0});

  /// Between the header and [below] (mockup `_chat.css`: 16 top margin, no
  /// grid gap).
  static const _gap = KSpace.x4;

  final Widget header;
  final Widget? below;
  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    final below = this.below;
    return CustomScrollView(
      slivers: [
        SliverLayoutBuilder(
          builder: (context, constraints) => SliverToBoxAdapter(
            child: _EmptyLayout(
              minHeight: constraints.viewportMainAxisExtent,
              gap: _gap,
              // Same side padding as the composer under it; the bottom
              // padding is the composer's, the top one keeps the header off
              // the panel edge.
              padding: EdgeInsets.fromLTRB(
                KSpace.x3,
                KSpace.x6,
                KSpace.x3,
                KSpace.x2 + bottomInset,
              ),
              children: [header, ?below],
            ),
          ),
        ),
      ],
    );
  }
}

/// Lays out `[header, below?]` in a column of at least [minHeight].
///
/// The header is centred in that height and `below` sits at the bottom. When
/// `below` is taller than half the height the header moves up just enough to
/// keep [gap] clear of it (the `1fr auto 1fr` rows of the mockup). If both do
/// not fit in [minHeight] the column grows past it and the parent scrolls.
class _EmptyLayout extends MultiChildRenderObjectWidget {
  const _EmptyLayout({
    required this.minHeight,
    required this.gap,
    required this.padding,
    required super.children,
  });

  final double minHeight;
  final double gap;
  final EdgeInsets padding;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderEmptyLayout(minHeight: minHeight, gap: gap, padding: padding);

  @override
  void updateRenderObject(BuildContext context, _RenderEmptyLayout r) {
    r
      ..minHeight = minHeight
      ..gap = gap
      ..padding = padding;
  }
}

class _EmptyParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderEmptyLayout extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _EmptyParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _EmptyParentData> {
  _RenderEmptyLayout({
    required double minHeight,
    required double gap,
    required EdgeInsets padding,
  }) {
    _minHeight = minHeight;
    _gap = gap;
    _padding = padding;
  }

  late double _minHeight;
  late double _gap;
  late EdgeInsets _padding;

  set minHeight(double v) {
    if (v == _minHeight) return;
    _minHeight = v;
    markNeedsLayout();
  }

  set gap(double v) {
    if (v == _gap) return;
    _gap = v;
    markNeedsLayout();
  }

  set padding(EdgeInsets v) {
    if (v == _padding) return;
    _padding = v;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _EmptyParentData) {
      child.parentData = _EmptyParentData();
    }
  }

  RenderBox get _header => firstChild!;
  RenderBox? get _below => childAfter(firstChild!);

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final inner = BoxConstraints.tightFor(width: width - _padding.horizontal);
    final loose = inner.loosen();
    // Tight width: the header's column fills the body and centres its items.
    _header.layout(inner, parentUsesSize: true);
    final below = _below?..layout(loose, parentUsesSize: true);
    final headerH = _header.size.height;
    final belowH = below?.size.height ?? 0;

    // Smallest column that holds everything without overlap.
    final stacked =
        _padding.top +
        headerH +
        _padding.bottom +
        (below == null ? 0.0 : belowH + _gap);
    final height = constraints.constrainHeight(
      stacked > _minHeight ? stacked : _minHeight,
    );
    size = Size(width, height);

    final left = _padding.left;
    // Centred in the whole body, but never lower than the point where it
    // would come within [_gap] of `below` (it moves up instead), and never
    // above the top padding.
    final belowTop = height - _padding.bottom - belowH;
    final lowest = below == null ? height - headerH : belowTop - _gap - headerH;
    final headerTop = ((height - headerH) / 2).clamp(
      _padding.top,
      lowest < _padding.top ? _padding.top : lowest,
    );
    (_header.parentData! as _EmptyParentData).offset = Offset(left, headerTop);
    if (below != null) {
      (below.parentData! as _EmptyParentData).offset = Offset(left, belowTop);
    }
  }

  @override
  double computeMinIntrinsicHeight(double width) => _minHeight;

  @override
  double computeMaxIntrinsicHeight(double width) => _minHeight;

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      Size(constraints.maxWidth, constraints.constrainHeight(_minHeight));

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
