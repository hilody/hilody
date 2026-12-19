import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/conversation/parts.dart';
import '../../domain/conversation/track_ref_snapshot.dart';
import '../chat_row_extent.dart';
import '../markdown/chat_markdown_model.dart' show chatListMaxRows;
import '../tool_result_rows.dart';
import '../tool_text.dart';
import 'source_collection_rows.dart';
import 'track_rows_preview.dart';

/// Expanded body of a [ToolCard]: built only while the card is open (audit
/// 09-18). Source cards omit the JSON parameters block and render structured
/// sections (info, tabs, genres, songs, collections) or formatted source lines.
class ToolCardBody extends StatelessWidget {
  const ToolCardBody({
    super.key,
    required this.toolName,
    required this.isSource,
    required this.isError,
    required this.page,
    required this.call,
    required this.resultText,
    required this.decoded,
  });

  final String toolName;
  final bool isSource;
  final bool isError;
  final String? page;
  final ToolCallPart? call;
  final String resultText;
  final Map<String, Object?>? decoded;

  @override
  Widget build(BuildContext context) {
    if (isSource && isError) return const SizedBox.shrink();

    final l10n = AppLocalizations.of(context);
    final args = isSource || call == null
        ? ''
        : toolArgsPreview(call!.args, call!.rawArgs);
    final view = toolResultViewFromDecoded(toolName, resultText, decoded);

    final children = <Widget>[
      if (args.isNotEmpty) _Block(l10n.aiChatToolParams, args),
      ...switch (view) {
        ToolSongs(:final tracks) when tracks.isNotEmpty => [
          _ResultSongs(l10n.aiChatToolResult, tracks),
        ],
        ToolLines(:final lines) when lines.isNotEmpty => [
          _ResultLines(l10n.aiChatToolResult, lines),
        ],
        ToolSourcesList(:final entries) => [
          _ResultLines(
            l10n.aiChatToolResult,
            entries.isEmpty
                ? [l10n.aiChatSourceNoSources]
                : [for (final e in entries) formatSourceListLine(l10n, e)],
          ),
        ],
        ToolSourceResult() => _sourceSections(context, l10n, view),
        ToolText(:final text) when text.isNotEmpty => [
          _Block(l10n.aiChatToolResult, text),
        ],
        _ => const <Widget>[],
      },
    ];
    if (children.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsetsDirectional.only(
        start: 48,
        end: KSpace.x3,
        bottom: KSpace.x3,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }

  List<Widget> _sourceSections(
    BuildContext context,
    AppLocalizations l10n,
    ToolSourceResult view,
  ) {
    if (view.isEmpty) {
      return [
        _ResultLines(l10n.aiChatToolResult, [l10n.aiChatSourceNoResults]),
      ];
    }
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return [
      if (view.info != null)
        Padding(
          padding: const EdgeInsets.only(top: KSpace.x1 + 2),
          child: Text(
            formatSourceInfoLine(l10n, view.info!),
            style: text.labelSmall?.copyWith(
              fontWeight: FontWeight.w500,
              color: scheme.onSurface,
            ),
          ),
        ),
      if (view.tabs.isNotEmpty)
        _ResultLines(l10n.aiChatSourceHeadingSections, view.tabs),
      if (view.genres.isNotEmpty)
        _ResultLines(l10n.aiChatSourceHeadingGenres, view.genres),
      if (view.songs.isNotEmpty)
        _ResultSongs(l10n.aiChatSourceHeadingSongs, view.songs),
      if (view.collections.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: KSpace.x1 + 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ResultTitle(
                collectionSectionHeading(l10n, view.collections, page: page),
              ),
              SourceCollectionRows(collections: view.collections),
            ],
          ),
        ),
    ];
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

class _ResultTitle extends StatelessWidget {
  const _ResultTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Text(
    title,
    style: Theme.of(context).textTheme.labelSmall?.copyWith(
      fontWeight: FontWeight.w700,
      color: Theme.of(context).colorScheme.onSurface,
    ),
  );
}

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
