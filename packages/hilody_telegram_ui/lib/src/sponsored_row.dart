/// The card of one sponsored message. Everything in it is somebody else's:
/// only text, and links that were checked, are ever drawn from it.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/gestures.dart' show HitTestResult;
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_telegram/hilody_telegram.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'sponsored_feed.dart';
import 'sponsored_strings.dart';
import 'sponsored_video_page.dart';

const _maxWidth = 600.0;
const _photo = 40.0;
const _mediaRatio = 16 / 9;

/// The accent colours of Telegram's palette, by the number a message gives.
const _accents = [
  Color(0xFFCC5049),
  Color(0xFFD67722),
  Color(0xFF955CDB),
  Color(0xFF40A920),
  Color(0xFF309EBA),
  Color(0xFF368AD1),
  Color(0xFFC7508B),
];

/// What a tap asked to open.
typedef _Click = ({bool media, bool fullscreen, String? link});

/// Whether [url] is a web link the app refuses to open, as it has a name before
/// the host: the app's `isExternalLink`, which this package cannot import.
bool _refused(String url) {
  final uri = sponsoredUri(url);
  return uri != null &&
      uri.scheme != 'tg' &&
      (uri.userInfo.isNotEmpty || uri.authority.contains('@'));
}

/// Reports the click of [entry], asks when the link wants it, opens it. One at
/// a time. Also used by the full screen page.
Future<void> openSponsoredClick(
  BuildContext context,
  SponsoredFeed feed,
  SponsoredEntry entry, {
  bool media = false,
  bool fullscreen = false,
  String? link,
}) async {
  if (entry.busy) return;
  final strings = SponsoredStrings.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = ModalRoute.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  bool left() => feed.disposed || route?.isActive == false;
  // Before the report: no click is counted for what will not open.
  if (_refused(link ?? entry.card.post.url)) {
    showAppSnackBarOn(messenger, strings.openFailed);
    return;
  }
  entry.busy = true;
  feed.changed();
  try {
    final target = await entry.card.clicked(
      media: media,
      fullscreen: fullscreen,
      link: link,
    );
    if (target == null || left()) return;
    if (target.confirm) {
      if (!navigator.mounted) return;
      final yes = await confirmAction(
        navigator.context,
        title: strings.openTitle,
        message: '${strings.openBody}\n${target.uri}',
        confirmLabel: strings.open,
        cancelLabel: strings.cancel,
      );
      if (!yes || left()) return;
    }
    try {
      await feed.app.openLink(target.uri);
    } catch (_) {
      showAppSnackBarOn(messenger, strings.openFailed);
    }
  } finally {
    entry.busy = false;
    feed.changed();
  }
}

/// Telegram's question and answers: rows that act, with no mark of a choice.
Future<int?> _pickReason(BuildContext context, TgReportChoose step) =>
    showKSheet<int>(
      context,
      maxWidth: KLayout.dialog,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(KSpace.x4),
            child: Semantics(
              header: true,
              child: Text(
                step.title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final (i, choice) in step.options.indexed)
                  SelectionRow.action(
                    title: Text(choice.text),
                    onTap: () => Navigator.of(context).pop(i),
                  ),
              ],
            ),
          ),
        ],
      ),
    );

/// The colour Telegram asks for, by the theme; the palette when it gave only a
/// number.
Color _border(TgSponsored post, ColorScheme scheme) {
  final rgb = scheme.brightness == Brightness.dark
      ? post.accentDark
      : post.accent;
  if (rgb != null) return Color(0xFF000000 | rgb);
  final color = post.color;
  return color != null && color >= 0 && color < _accents.length
      ? _accents[color]
      : scheme.outline;
}

class SponsoredRow extends StatefulWidget {
  const SponsoredRow({super.key, required this.feed, required this.entry});

  final SponsoredFeed feed;
  final SponsoredEntry entry;

  @override
  State<SponsoredRow> createState() => _SponsoredRowState();
}

class _SponsoredRowState extends State<SponsoredRow>
    with WidgetsBindingObserver {
  final _text = GlobalKey();
  final _more = GlobalKey();
  bool _viewed = false;

  /// What of a text taller than the view was already on screen, laid out as
  /// [_seenSize].
  final _seen = <(double, double)>[];
  Size? _seenSize;

  SponsoredEntry get entry => widget.entry;
  SponsoredFeed get feed => widget.feed;
  TgSponsored get post => entry.card.post;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _look();
  }

  /// Coming back may draw no frame of its own.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_viewed) WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Looks after every frame until the view counts: a page that slid in, a
  /// sheet that closed or a row above that shrank tells this row nothing. It
  /// asks for no frame itself.
  void _look() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    _check();
    if (!_viewed) _look();
  });

  void _check() {
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return;
    final box = _text.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    final view = _view();
    if (view == null ||
        rect.left < view.left - 1 ||
        rect.right > view.right + 1) {
      return;
    }
    if (rect.height <= view.height) {
      if (rect.top < view.top - 1 || rect.bottom > view.bottom + 1) return;
    }
    if (!_onTop(rect.intersect(view))) return;
    if (rect.height > view.height && !_coveredBy(box.size, rect, view)) return;
    _viewed = true;
    unawaited(entry.card.viewed());
  }

  /// Whether nothing lies over [shown]. The route of the row cannot tell: the
  /// page may be in a navigator below the one of the dialogs, and the player
  /// slides over it without a route.
  bool _onTop(Rect shown) {
    // The list, not the row: a list that moves lets no pointer through.
    final target = (Scrollable.maybeOf(context)?.context ?? context)
        .findRenderObject();
    final view = View.of(context).viewId;
    // Every part, not only the ends: a snack bar leaves a gap under it that the
    // last line can show in. Less apart than a bar or a bubble is tall.
    final steps = (shown.height / KSpace.x6).ceil();
    return [
      for (var i = 0; i <= steps; i++)
        for (final x in [shown.left + 1, shown.center.dx, shown.right - 1])
          Offset(x, shown.top + 1 + (shown.height - 2) * i / steps),
    ].every((point) {
      final hit = HitTestResult();
      WidgetsBinding.instance.hitTestInView(hit, point, view);
      return hit.path.any((entry) => entry.target == target);
    });
  }

  /// The part of the screen the list shows and nothing covers: what a floating
  /// player or bar takes is in the padding around the list.
  Rect? _view() {
    final screen = View.of(context);
    final size = screen.physicalSize / screen.devicePixelRatio;
    var view = Offset.zero & size;
    var around = context;
    final scrollable = Scrollable.maybeOf(context);
    if (scrollable != null) {
      around = scrollable.context;
      final box = around.findRenderObject();
      if (box is! RenderBox || !box.hasSize) return null;
      view = view.intersect(
        MatrixUtils.transformRect(
          box.getTransformTo(null),
          Offset.zero & box.size,
        ),
      );
    }
    final covered = MediaQuery.paddingOf(around);
    view = Rect.fromLTRB(
      view.left,
      view.top > covered.top ? view.top : covered.top,
      view.right,
      view.bottom < size.height - covered.bottom
          ? view.bottom
          : size.height - covered.bottom,
    );
    return view.height > 0 && view.width > 0 ? view : null;
  }

  /// Telegram counts a view once the entire text was shown. A text taller than
  /// the screen never is at once, so it counts when every part of it has been.
  bool _coveredBy(Size size, Rect rect, Rect view) {
    // Turned, or with larger letters, other words are at those heights.
    if (size != _seenSize) _seen.clear();
    _seenSize = size;
    final from = (view.top - rect.top).clamp(0.0, rect.height);
    final to = (view.bottom - rect.top).clamp(0.0, rect.height);
    if (to <= from) return false;
    var merged = (from, to);
    _seen.removeWhere((part) {
      if (part.$2 < merged.$1 - 1 || part.$1 > merged.$2 + 1) return false;
      merged = (
        part.$1 < merged.$1 ? part.$1 : merged.$1,
        part.$2 > merged.$2 ? part.$2 : merged.$2,
      );
      return true;
    });
    _seen.add(merged);
    return merged.$1 <= 1 && merged.$2 >= rect.height - 1;
  }

  _Click get _plain => (media: false, fullscreen: false, link: null);

  void _open(_Click click) => unawaited(
    openSponsoredClick(
      context,
      feed,
      entry,
      media: click.media,
      fullscreen: click.fullscreen,
      link: click.link,
    ),
  );

  void _fullScreen() {
    // A second tap before the page is up opens no second one.
    if (ModalRoute.of(context)?.isCurrent == false) return;
    unawaited(
      showKFullPage<void>(
        context,
        fullscreenDialog: true,
        builder: (_) => SponsoredVideoPage(feed: feed, entry: entry),
      ),
    );
  }

  /// A video with sound plays first; its click opens nothing yet.
  void _soundTap() {
    if (entry.busy) return;
    unawaited(entry.card.clicked(media: true));
    _fullScreen();
  }

  Future<void> _menu(SponsoredStrings s, String label) async {
    final chosen = await showSelectionPicker<bool>(
      context,
      anchor: _more,
      // Its own context: the theme may change while the menu is open.
      title: Builder(builder: (context) => _menuHead(context, label)),
      selected: null,
      options: [
        if (post.sponsorInfo != null || post.additionalInfo != null)
          SelectionOption(
            value: false,
            leading: const Icon(KIcons.info),
            title: Text(s.sponsorInfo),
          ),
        if (post.canReport)
          SelectionOption(
            value: true,
            leading: const Icon(KIcons.report),
            enabled: !entry.reported,
            title: Text(entry.reported ? s.reportDoneRow : s.report),
          ),
      ],
    );
    if (chosen == null || !mounted || feed.disposed) return;
    if (chosen) {
      await _report(s);
    } else {
      await showNotice(
        context,
        title: s.sponsorInfo,
        message: [?post.sponsorInfo, ?post.additionalInfo].join('\n\n'),
      );
    }
  }

  /// The message the menu is about: its small picture, or the first letter of
  /// its title.
  Widget _menuHead(BuildContext context, String label) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final letter = ExcludeSemantics(
      child: Text(
        post.title.characters.take(1).toString().toUpperCase(),
        // The disc does not grow with the text.
        textScaler: TextScaler.noScaling,
        style: theme.textTheme.titleMedium?.copyWith(color: muted),
      ),
    );
    return Row(
      spacing: KSpace.x3,
      children: [
        if (post.photo case final photo?)
          SponsoredPicture(
            feed: feed,
            file: photo,
            size: const Size.square(_photo),
            round: true,
            fallback: letter,
          )
        else
          SizedBox.square(
            dimension: _photo,
            child: SponsoredStill(round: true, child: letter),
          ),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(post.title),
              Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// The steps and their words are Telegram's.
  Future<void> _report(SponsoredStrings s) async {
    if (entry.reporting) return;
    entry.reporting = true;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context, rootNavigator: true);
    final route = ModalRoute.of(context);
    bool left() => feed.disposed || route?.isActive == false;
    try {
      var option = const <int>[];
      while (true) {
        final answer = await entry.card.report(option);
        if (left()) return;
        switch (answer) {
          case Ok(value: final TgReportChoose step):
            if (!navigator.mounted) return;
            final picked = await _pickReason(navigator.context, step);
            if (picked == null || left()) return;
            option = step.options[picked].option;
          case Ok(value: TgReportDone(:final outcome)):
            showAppSnackBarOn(messenger, switch (outcome) {
              TgReportOutcome.reported => s.reported,
              TgReportOutcome.adsHidden => s.adsHidden,
              TgReportOutcome.expired => s.expired,
              TgReportOutcome.needsPremium => s.needsPremium,
            });
            if (outcome == TgReportOutcome.reported) entry.reported = true;
            if (outcome == TgReportOutcome.adsHidden) feed.hide();
            feed.changed();
            return;
          case Err():
            showAppSnackBarOn(messenger, s.reportFailed);
            return;
        }
      }
    } finally {
      entry.reporting = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = SponsoredStrings.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final label = post.recommended ? s.recommended : s.sponsored;
    final menu =
        post.sponsorInfo != null ||
        post.additionalInfo != null ||
        post.canReport;
    final photo = post.photo;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _maxWidth),
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          label: '$label: ${post.title}',
          child: Container(
            // On the desktop the list already keeps a gutter.
            margin: EdgeInsets.fromLTRB(
              s.desktop ? 0 : KSpace.x4,
              KSpace.x2,
              s.desktop ? 0 : KSpace.x4,
              KSpace.x4,
            ),
            padding: const EdgeInsets.fromLTRB(
              KSpace.x4,
              KSpace.x1,
              KSpace.x4,
              KSpace.x4,
            ),
            decoration: BoxDecoration(
              borderRadius: KRadius.md,
              border: Border.all(color: _border(post, scheme)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    if (menu)
                      KeyedSubtree(
                        key: _more,
                        child: KMoreButton(
                          tooltip: s.options(label, post.title),
                          onPressed: ({required viaKeyboard}) =>
                              unawaited(_menu(s, label)),
                        ),
                      )
                    else
                      const SizedBox(height: KSpace.x8 + KSpace.x2),
                  ],
                ),
                Column(
                  key: _text,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InkWell(
                      borderRadius: KRadius.xs,
                      onTap: () => _open(_plain),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: KLayout.minTarget,
                        ),
                        child: Row(
                          spacing: KSpace.x3,
                          children: [
                            if (photo != null)
                              SponsoredPicture(
                                feed: feed,
                                file: photo,
                                size: const Size.square(_photo),
                                round: true,
                              ),
                            Expanded(
                              child: Text(
                                post.title,
                                style: theme.textTheme.titleMedium,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const KGap(KSpace.x1),
                    _Message(
                      post: post,
                      onLink: (url) =>
                          _open((media: false, fullscreen: false, link: url)),
                    ),
                  ],
                ),
                if (post.media case final media?) _media(s, media),
                const KGap(KSpace.x3),
                ListenableBuilder(
                  listenable: feed,
                  builder: (context, _) => FilledButton.tonal(
                    onPressed: entry.busy ? null : () => _open(_plain),
                    child: entry.busy
                        ? KSpinner(label: post.buttonText)
                        : SponsoredButtonText(post),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _media(SponsoredStrings s, TgAdMedia media) {
    final sound = media.kind == TgAdMediaKind.video;
    final photo = media.kind == TgAdMediaKind.photo;
    final scrim = Colors.black.withValues(alpha: 0.6);
    final tag = Theme.of(context).textTheme.labelMedium
        ?.copyWith(color: Colors.white);
    return Padding(
      padding: const EdgeInsets.only(top: KSpace.x3),
      child: AspectRatio(
        aspectRatio: _mediaRatio,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Semantics(
              button: true,
              label: photo
                  ? s.photoOpens(post.title)
                  : sound
                  ? s.soundVideoOpens(post.title)
                  : s.videoOpens(post.title),
              child: InkWell(
                borderRadius: KRadius.sm,
                onTap: sound
                    ? _soundTap
                    : () => _open((media: true, fullscreen: false, link: null)),
                child: ExcludeSemantics(
                  child: photo
                      ? SponsoredPicture(feed: feed, file: media.file)
                      : SponsoredPicture(
                          feed: feed,
                          file: media.file,
                          video: true,
                          mark: sound
                              ? const Icon(KIcons.playCircle, size: _photo)
                              : null,
                        ),
                ),
              ),
            ),
            if (!photo) ...[
              PositionedDirectional(
                start: KSpace.x2,
                bottom: KSpace.x2,
                child: IgnorePointer(
                  child: ExcludeSemantics(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: scrim,
                        borderRadius: KRadius.xs,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(KSpace.x1),
                        child: Text(
                          sound ? s.videoWithSound : s.video,
                          style: tag,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              PositionedDirectional(
                end: KSpace.x1,
                bottom: KSpace.x1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scrim,
                    shape: BoxShape.circle,
                  ),
                  child: KIconButton(
                    tooltip: s.fullScreenOf(post.title),
                    icon: KIcons.openFull,
                    color: Colors.white,
                    padding: const EdgeInsets.all(KSpace.x2),
                    onPressed: _fullScreen,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The words of the button, with the mark of the browser when it leads there.
class SponsoredButtonText extends StatelessWidget {
  const SponsoredButtonText(this.post, {super.key});
  final TgSponsored post;

  @override
  Widget build(BuildContext context) {
    final url = sponsoredUri(post.url);
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: KSpace.x2,
      children: [
        Flexible(child: Text(post.buttonText, textAlign: TextAlign.center)),
        if (url != null &&
            url.scheme != 'tg' &&
            !const {'t.me', 'telegram.me', 'telegram.dog'}.contains(url.host))
          const Icon(KIcons.openInNew, size: KIconSize.sm),
      ],
    );
  }
}

/// The words of a sponsored message. A link inside is a link only when it may
/// be opened; anything odd stays plain text.
class _Message extends StatelessWidget {
  const _Message({required this.post, required this.onLink});
  final TgSponsored post;
  final ValueChanged<String> onLink;

  /// An offset inside a surrogate pair would break the text.
  static bool _boundary(String text, int at) =>
      at == 0 ||
      at == text.length ||
      text.codeUnitAt(at) < 0xDC00 ||
      text.codeUnitAt(at) > 0xDFFF;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium;
    final text = post.message;
    final spans = <InlineSpan>[];
    var at = 0;
    for (final link in [
      ...post.links,
    ]..sort((a, b) => a.offset.compareTo(b.offset))) {
      final end = link.offset + link.length;
      if (link.offset < at ||
          link.length <= 0 ||
          end > text.length ||
          !_boundary(text, link.offset) ||
          !_boundary(text, end) ||
          sponsoredUri(link.url) == null) {
        continue;
      }
      spans
        ..add(TextSpan(text: text.substring(at, link.offset)))
        ..add(
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: Semantics(
              link: true,
              child: InkWell(
                onTap: () => onLink(link.url),
                // The paragraph scales its widgets already.
                child: Text(
                  text.substring(link.offset, end),
                  textScaler: TextScaler.noScaling,
                  style: style?.copyWith(
                    color: theme.colorScheme.primary,
                    decoration: TextDecoration.underline,
                    decorationColor: theme.colorScheme.primary,
                  ),
                ),
              ),
            ),
          ),
        );
      at = end;
    }
    spans.add(TextSpan(text: text.substring(at)));
    return Text.rich(TextSpan(children: spans), style: style);
  }
}

/// The place of a video, and of a picture until it is here: the same size, so
/// the list does not move.
class SponsoredStill extends StatelessWidget {
  const SponsoredStill({super.key, this.child, this.round = false});
  final Widget? child;
  final bool round;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: round ? null : KRadius.sm,
        shape: round ? BoxShape.circle : BoxShape.rectangle,
      ),
      child: Center(
        child: IconTheme.merge(
          data: IconThemeData(color: scheme.onSurfaceVariant),
          child: child ?? const Icon(KIcons.image, size: KIconSize.md),
        ),
      ),
    );
  }
}

/// A picture of a message, or the still of its video.
class SponsoredPicture extends StatelessWidget {
  const SponsoredPicture({
    super.key,
    required this.feed,
    required this.file,
    this.size,
    this.round = false,
    this.video = false,
    this.fit = BoxFit.cover,
    this.mark,
    this.fallback,
  });

  /// [file] is a video: its still picture is read, with [mark] on it.
  final bool video;
  final Widget? mark;

  /// Shown while there is nothing to show.
  final Widget? fallback;

  final SponsoredFeed feed;
  final TgFile file;
  final Size? size;
  final bool round;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final empty = SponsoredStill(
      round: round,
      child:
          mark ??
          fallback ??
          (video ? const Icon(KIcons.video, size: KIconSize.md) : null),
    );
    final picture = FutureBuilder<Uint8List?>(
      future: video ? feed.still(file) : feed.picture(file),
      builder: (context, read) {
        final bytes = read.data;
        if (bytes == null) return empty;
        final image = Image.memory(
          bytes,
          fit: fit,
          excludeFromSemantics: true,
          // [mark] is drawn over it already.
          errorBuilder: (_, _, _) =>
              mark == null ? empty : const SponsoredStill(child: SizedBox()),
        );
        return ClipRRect(
          borderRadius: round ? BorderRadius.circular(_photo) : KRadius.sm,
          child: switch (mark) {
            null => image,
            // White on a dark disc: the picture under it may be any colour.
            final mark => Stack(
              fit: StackFit.expand,
              children: [
                image,
                Center(
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      color: Colors.black54,
                      shape: BoxShape.circle,
                    ),
                    child: IconTheme.merge(
                      data: const IconThemeData(color: Colors.white),
                      child: mark,
                    ),
                  ),
                ),
              ],
            ),
          },
        );
      },
    );
    return size == null
        ? picture
        : SizedBox.fromSize(size: size, child: picture);
  }
}
