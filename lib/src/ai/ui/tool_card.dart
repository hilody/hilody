import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../domain/conversation/ai_message.dart';
import '../domain/conversation/parts.dart';
import '../domain/loop/loop_state.dart';
import '../state/chat_session.dart';
import 'cards/sent_line.dart';
import 'cards/tool_card_body.dart';
import 'cards/unknown_result_card.dart';
import 'tool_result_rows.dart';
import 'tool_text.dart';

/// A tool the assistant called: folded to a header (icon, name, one-line
/// result, chevron) and opened to the arguments and the result. Source tool
/// cards drop the JSON arguments block and show their always-visible [SentLine]
/// right under the header. While the tool runs (and the turn is actively
/// executing tools) a spinner takes the chevron's place; a row left `running`
/// after an interruption renders immediately as an unknown-result card with no
/// spinner.
class ToolCard extends ConsumerStatefulWidget {
  const ToolCard({super.key, required this.message, this.decodeResult});

  final AiMessage message;

  /// Optional decoder seam for tests (audit 09-18: result JSON is decoded once
  /// per card input, memoised on `message.parts` identity).
  final Map<String, Object?>? Function(String text)? decodeResult;

  @override
  ConsumerState<ToolCard> createState() => _ToolCardState();
}

class _ToolCardState extends ConsumerState<ToolCard> {
  bool _open = false;

  List<AiPart>? _cachedParts;
  Map<String, Object?>? Function(String)? _cachedDecoder;
  Map<String, Object?>? _cachedDecoded;

  Map<String, Object?>? _decodeOnce(String resultText) {
    final decoder = widget.decodeResult ?? decodeToolResult;
    if (!identical(_cachedParts, widget.message.parts) ||
        !identical(_cachedDecoder, decoder)) {
      _cachedParts = widget.message.parts;
      _cachedDecoder = decoder;
      _cachedDecoded = resultText.isEmpty ? null : decoder(resultText);
    }
    return _cachedDecoded;
  }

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
    final sent = widget.message.parts.whereType<SentPart>().firstOrNull;
    final toolName = result?.name ?? call?.name ?? '';
    final isSource = isSourceTool(toolName);
    final page = call?.args?['page'] is String
        ? call!.args!['page'] as String
        : null;
    final resultText = result == null
        ? ''
        : result.content.whereType<TextPart>().map((p) => p.text).join();
    final isError =
        widget.message.state == AiMessageState.error ||
        (result?.isError ?? false);

    // Audit 09-18: decode once per card input; reuse for title, summary, sent
    // line fallback, and (only when open) expanded details.
    final decoded = running ? null : _decodeOnce(resultText);
    final sourceName = isSource ? resolvedSourceName(sent, decoded) : null;
    final genreTitle = page == 'genre' ? sentItemTitle(sent) : null;

    final title = isSource
        ? (running
              ? sourceToolRunningTitle(
                  l10n,
                  tool: toolName,
                  source: sourceName,
                  page: page,
                  genreTitle: genreTitle,
                )
              : sourceToolCardTitle(
                  l10n,
                  tool: toolName,
                  source: sourceName,
                  page: page,
                  genreTitle: genreTitle,
                ))
        : (running
              ? l10n.aiChatToolRunning(toolDisplayName(l10n, toolName))
              : toolDisplayName(l10n, toolName));

    final summary = running
        ? _runningSubtitle(toolName, call)
        : toolSummaryFromDecoded(
            l10n,
            toolName,
            resultText,
            decoded,
            call: call,
            sent: sent,
            isError: isError,
          );
    final summaryError =
        !running &&
        isSource &&
        isSourceErrorColour(
          resultText: resultText,
          sent: sent,
          isError: isError,
        );
    final wrapSummary = !running && isSource && isError;
    final showSentLine = sent != null && toolName != 'list_sources';

    final instant = MediaQuery.disableAnimationsOf(context);
    final mobile = FormFactor.of(context) == FormFactor.mobile;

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
                                toolIcon(toolName, page: page),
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
                                  title,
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
                                    maxLines: wrapSummary ? null : 1,
                                    overflow: wrapSummary
                                        ? TextOverflow.visible
                                        : TextOverflow.ellipsis,
                                    style: text.labelSmall?.copyWith(
                                      color: summaryError
                                          ? scheme.error
                                          : scheme.onSurfaceVariant,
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
              if (showSentLine)
                SentLine(
                  sent: sent,
                  call: call,
                  fallbackSource: sourceName,
                  running: running,
                  maybeOverride:
                      !running && isError && isSourceMaybeOutcome(resultText),
                  cardOpen: _open,
                ),
              if (_open)
                ToolCardBody(
                  toolName: toolName,
                  isSource: isSource,
                  isError: isError,
                  page: page,
                  call: call,
                  resultText: resultText,
                  decoded: decoded,
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _runningSubtitle(String toolName, ToolCallPart? call) {
    if (toolName != 'search_source') return '';
    final q = call?.args?['query'];
    return q is String ? q.trim() : '';
  }
}
