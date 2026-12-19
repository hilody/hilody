import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../domain/conversation/ai_message.dart';
import '../domain/conversation/parts.dart';
import '../domain/conversation/track_ref_snapshot.dart';
import '../domain/loop/loop_state.dart';
import '../state/chat_session.dart';
import 'cards/track_rows_preview.dart';
import 'cards/unknown_result_card.dart';
import 'chat_row_extent.dart';
import 'markdown/chat_markdown_model.dart' show chatListMaxRows;
import 'tool_result_rows.dart';
import 'tool_text.dart';

/// A tool the assistant called: folded to a header (icon, name, one-line
/// result, chevron) and opened to the arguments and the result. While the tool
/// runs (and the turn is actively executing tools) the name reads "Đang chạy:
/// …" and a spinner takes the chevron's place; a row left `running` after an
/// interruption renders immediately as an unknown-result card with no spinner.
class ToolCard extends ConsumerStatefulWidget {
  const ToolCard({super.key, required this.message});

  final AiMessage message;

  @override
  ConsumerState<ToolCard> createState() => _ToolCardState();
}

class _ToolCardState extends ConsumerState<ToolCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final isRunningRow = widget.message.state == AiMessageState.running;
    final running =
        isRunningRow &&
        ref.watch(
          chatSessionProvider.select(
            (s) =>
                s.conversationId == widget.message.conversationId &&
                s.turnState == TurnState.runningTools,
          ),
        );
    if (isRunningRow && !running) {
      return Padding(
        padding: const EdgeInsets.only(top: KSpace.x3),
        child: UnknownResultCard(message: widget.message),
      );
    }

    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final call = widget.message.parts.whereType<ToolCallPart>().firstOrNull;
    final result = widget.message.parts.whereType<ToolResultPart>().firstOrNull;
    final name = toolDisplayName(l10n, call?.name ?? result?.name ?? '');
    final resultText = result == null
        ? ''
        : result.content.whereType<TextPart>().map((p) => p.text).join();
    final toolName = result?.name ?? call?.name ?? '';
    final summary = running ? '' : toolSummary(l10n, toolName, resultText);
    final instant = MediaQuery.disableAnimationsOf(context);
    final mobile = FormFactor.of(context) == FormFactor.mobile;

    final args = call == null ? '' : toolArgsPreview(call.args, call.rawArgs);
    final view = toolResultView(toolName, resultText);

    return Padding(
      padding: const EdgeInsets.only(top: KSpace.x2 + 2),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: KRadius.sm,
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: ClipRRect(
          borderRadius: KRadius.sm,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                button: true,
                expanded: _open,
                child: InkWell(
                  onTap: () => setState(() => _open = !_open),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: mobile ? 48 : 44),
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(
                        start: KSpace.x2 + 2,
                        end: KSpace.x2,
                        top: KSpace.x1 + 2,
                        bottom: KSpace.x1 + 2,
                      ),
                      child: Row(
                        children: [
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHighest,
                              borderRadius: KRadius.xs,
                            ),
                            child: SizedBox.square(
                              dimension: 28,
                              child: Icon(
                                toolIcon(call?.name ?? ''),
                                size: KIconSize.xs,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          const SizedBox(width: KSpace.x3 - 2),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  running ? l10n.aiChatToolRunning(name) : name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: text.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: scheme.onSurface,
                                  ),
                                ),
                                if (summary.isNotEmpty)
                                  Text(
                                    summary,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: text.labelSmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (running)
                            Padding(
                              padding: const EdgeInsets.all(KSpace.x2),
                              child: SizedBox.square(
                                dimension: 18,
                                // With animations off a still arc stands for
                                // "working"; the title says it too.
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  value: instant ? 0.3 : null,
                                ),
                              ),
                            )
                          else
                            AnimatedRotation(
                              turns: _open ? 0.5 : 0,
                              duration: instant ? Duration.zero : KMotion.fast,
                              child: Icon(
                                KIcons.collapse,
                                size: KIconSize.xs + 2,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (_open)
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    start: 48,
                    end: KSpace.x3,
                    bottom: KSpace.x3,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (args.isNotEmpty) _Block(l10n.aiChatToolParams, args),
                      switch (view) {
                        ToolSongs(:final tracks) when tracks.isNotEmpty =>
                          _ResultSongs(l10n.aiChatToolResult, tracks),
                        ToolLines(:final lines) when lines.isNotEmpty =>
                          _ResultLines(l10n.aiChatToolResult, lines),
                        ToolText(:final text) when text.isNotEmpty => _Block(
                          l10n.aiChatToolResult,
                          text,
                        ),
                        _ => const SizedBox.shrink(),
                      },
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Block extends StatelessWidget {
  const _Block(this.title, this.body);

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: KSpace.x1 + 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: text.labelSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: KSpace.x1 / 2),
          DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              borderRadius: KRadius.xs,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: KSpace.x2 + 2,
                vertical: KSpace.x2,
              ),
              child: Text(
                body,
                style: text.labelSmall?.copyWith(
                  fontFamily: KFont.mono,
                  fontFamilyFallback: KFont.monoFallback,
                  color: scheme.onSurface,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The result heading of an open card.
class _ResultTitle extends StatelessWidget {
  const _ResultTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Text(
      title,
      style: Theme.of(context).textTheme.labelSmall
          ?.copyWith(fontWeight: FontWeight.w700, color: scheme.onSurface),
    );
  }
}

/// A result of songs: compact song rows, every row of the call; more than
/// eight sit in a box eight rows tall with its own scroll.
class _ResultSongs extends StatelessWidget {
  const _ResultSongs(this.title, this.tracks);

  final String title;
  final List<TrackRefSnapshot> tracks;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: KSpace.x1 + 2),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ResultTitle(title),
        TrackRowsPreview(tracks: tracks, indent: false, showAll: true),
      ],
    ),
  );
}

/// A result that is a list of something else: one short line per row, the
/// same eight-row cap.
class _ResultLines extends StatelessWidget {
  const _ResultLines(this.title, this.lines);

  final String title;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(
      fontFamily: KFont.mono,
      fontFamilyFallback: KFont.monoFallback,
      color: scheme.onSurface,
    );
    return Padding(
      padding: const EdgeInsets.only(top: KSpace.x1 + 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ResultTitle(title),
          const SizedBox(height: KSpace.x1 / 2),
          DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              borderRadius: KRadius.xs,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: KSpace.x2 + 2,
                vertical: KSpace.x1,
              ),
              child: KCappedList(
                itemCount: lines.length,
                maxVisible: chatListMaxRows,
                gap: 0,
                rowExtent: chatTextRowExtent(context, style),
                itemBuilder: (context, i) => Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    lines[i],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
