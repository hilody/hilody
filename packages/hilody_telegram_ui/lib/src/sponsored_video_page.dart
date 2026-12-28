import 'dart:async';

import 'package:hilody_telegram/hilody_telegram.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'sponsored_feed.dart';
import 'sponsored_row.dart';
import 'sponsored_strings.dart';

/// A video of a sponsored message in full screen, black in both themes. The
/// picture and the button open the link; opening this page does not.
class SponsoredVideoPage extends StatefulWidget {
  const SponsoredVideoPage({
    super.key,
    required this.feed,
    required this.entry,
  });

  final SponsoredFeed feed;
  final SponsoredEntry entry;

  @override
  State<SponsoredVideoPage> createState() => _SponsoredVideoPageState();
}

class _SponsoredVideoPageState extends State<SponsoredVideoPage> {
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    widget.feed.addListener(_changed);
    unawaited(
      widget.feed.closed.then((_) {
        if (mounted) _leave();
      }),
    );
  }

  @override
  void dispose() {
    if (!widget.feed.disposed) widget.feed.removeListener(_changed);
    super.dispose();
  }

  /// The message went with its connection: nothing here would be reported.
  void _changed() {
    if (!widget.feed.entries.contains(widget.entry)) _leave();
  }

  void _leave() {
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) {
      Navigator.of(context).removeRoute(route);
    }
  }

  void _open({required bool media}) => openSponsoredClick(
    context,
    widget.feed,
    widget.entry,
    media: media,
    fullscreen: true,
  );

  @override
  Widget build(BuildContext context) {
    final s = SponsoredStrings.of(context);
    final base = Theme.of(context);
    final post = widget.entry.card.post;
    final media = post.media;
    final theme = base.copyWith(
      colorScheme: ColorScheme.fromSeed(
        seedColor: base.colorScheme.primary,
        brightness: Brightness.dark,
      ),
      textTheme: base.textTheme.apply(
        bodyColor: Colors.white,
        displayColor: Colors.white,
      ),
    );
    final title = Text(post.title, style: theme.textTheme.titleMedium);
    final button = ListenableBuilder(
      listenable: widget.feed,
      builder: (context, _) => FilledButton(
        onPressed: widget.entry.busy ? null : () => _open(media: false),
        child: widget.entry.busy
            ? KSpinner(label: post.buttonText)
            : SponsoredButtonText(post),
      ),
    );
    return Theme(
      data: theme,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.all(KSpace.x2),
                child: Row(
                  spacing: KSpace.x2,
                  children: [
                    KIconButton(
                      tooltip: s.closeVideo,
                      icon: KIcons.close,
                      color: Colors.white,
                      padding: const EdgeInsets.all(KSpace.x3),
                      autofocus: true,
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    Expanded(
                      child: Text(
                        post.recommended ? s.recommended : s.sponsored,
                        style: theme.textTheme.labelMedium,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // Under the player: seen while it loads, and
                        // instead of it when it cannot play.
                        if (media != null)
                          SponsoredPicture(
                            feed: widget.feed,
                            file: media.file,
                            video: true,
                            // As the player shows it: an upright video would
                            // jump when it starts.
                            fit: BoxFit.contain,
                          ),
                        if (media != null && !_failed)
                          widget.feed.app.videoPlayer(
                            context,
                            widget.feed.video(
                              media.file,
                              sound: media.kind == TgAdMediaKind.video,
                              failed: () {
                                if (mounted) setState(() => _failed = true);
                              },
                            ),
                          ),
                        // Over the player: a tap is the link's.
                        Semantics(
                          button: true,
                          label: s.videoOpens(post.title),
                          child: Material(
                            type: MaterialType.transparency,
                            child: InkWell(onTap: () => _open(media: true)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: s.desktop ? KSpace.x6 : KSpace.x4,
                  vertical: KSpace.x4,
                ),
                child: s.desktop
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        spacing: KSpace.x3,
                        children: [
                          Flexible(child: title),
                          Flexible(child: button),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: KSpace.x3,
                        children: [title, button],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
