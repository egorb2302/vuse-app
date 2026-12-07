import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../data/links.dart';
import '../data/read_aloud.dart';
import 'design.dart';
import 'l10n.dart';

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 28, bottom: 10),
    child: Semantics(
      header: true,
      child: SectionLabel(text, trailing: trailing),
    ),
  );
}

class Notice extends StatelessWidget {
  const Notice(this.text, {super.key, this.error = false, this.action});
  final String text;
  final bool error;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(VuseSpace.containerPadding),
      decoration: BoxDecoration(
        color: error ? colors.errorContainer : VuseColors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(VuseRadius.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            text,
            style: Theme.of(context).textTheme.bodyMedium!.copyWith(
              color: error ? colors.onErrorContainer : VuseColors.onSurface,
            ),
          ),
          if (action != null)
            Padding(padding: const EdgeInsets.only(top: 8), child: action),
        ],
      ),
    );
  }
}

class PageBody extends StatelessWidget {
  const PageBody({
    super.key,
    required this.children,
    this.controller,
    this.padding = const EdgeInsets.fromLTRB(
      VuseSpace.edge,
      16,
      VuseSpace.edge,
      32,
    ),
  });
  final List<Widget> children;
  final ScrollController? controller;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720),
      child: ListView(
        controller: controller,
        padding: padding,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: children,
      ),
    ),
  );
}

final vuseFieldText = TextStyle(
  fontFamily: VuseType.sans,
  fontSize: 16,
  height: 1.4,
  color: VuseColors.onSurface,
);

InputDecoration vuseFieldDecoration(
  BuildContext context, {
  required String label,
  String? hint,
  String? helper,
  TextStyle? hintStyle,
  double radius = VuseRadius.card,
  Color? fill,
  EdgeInsetsGeometry padding = const EdgeInsets.fromLTRB(18, 12, 18, 14),
  FloatingLabelBehavior? floatingLabelBehavior,
}) {
  final colors = Theme.of(context).colorScheme;
  InputBorder edge([Color? color, double width = 2]) => UnderlineInputBorder(
    borderRadius: BorderRadius.circular(radius),
    borderSide: color == null
        ? BorderSide.none
        : BorderSide(color: color, width: width),
  );
  final labelStyle = TextStyle(
    fontFamily: VuseType.sans,
    fontSize: 15,
    fontWeight: FontWeight.w500,
    color: VuseColors.onSurfaceVariant,
  );
  final note = VuseType.meta.copyWith(
    fontSize: 13.5,
    color: VuseColors.onSurfaceVariant,
  );
  return InputDecoration(
    labelText: label,
    hintText: hint,
    helperText: helper,
    helperMaxLines: 4,
    errorMaxLines: 3,
    labelStyle: labelStyle,
    floatingLabelStyle: labelStyle.copyWith(color: colors.primary),
    floatingLabelBehavior: floatingLabelBehavior,
    hintStyle:
        hintStyle ?? vuseFieldText.copyWith(color: VuseColors.onSurfaceVariant),
    helperStyle: note,
    counterStyle: note,
    errorStyle: note.copyWith(color: colors.error),
    filled: true,
    fillColor: WidgetStateColor.resolveWith(
      (states) => states.contains(WidgetState.focused)
          ? VuseColors.surfaceContainerHigh
          : fill ?? VuseColors.surfaceContainer,
    ),
    contentPadding: padding,
    border: edge(),
    enabledBorder: edge(),
    disabledBorder: edge(),
    focusedBorder: edge(colors.primary),
    errorBorder: edge(colors.error, 1.5),
    focusedErrorBorder: edge(colors.error),
  );
}

class QuietLine extends StatelessWidget {
  const QuietLine(this.text, {super.key, this.icon = Icons.info_outline});
  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 1),
        child: Icon(icon, size: 18, color: VuseColors.onSurfaceVariant),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Text(
          text,
          style: VuseType.meta.copyWith(
            fontSize: 13.5,
            color: VuseColors.onSurfaceVariant,
          ),
        ),
      ),
    ],
  );
}

class VuseListGroup extends StatelessWidget {
  const VuseListGroup({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    const outer = Radius.circular(VuseRadius.card);
    const inner = Radius.circular(4);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < children.length; i++)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 2),
            child: Material(
              color: VuseColors.surfaceContainer,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(
                  top: i == 0 ? outer : inner,
                  bottom: i == children.length - 1 ? outer : inner,
                ),
              ),
              child: children[i],
            ),
          ),
      ],
    );
  }
}

class VuseListRow extends StatelessWidget {
  const VuseListRow({
    super.key,
    required this.title,
    this.icon,
    this.leading,
    this.subtitle,
    this.status,
    Color? statusColor,
    this.trailing,
    this.onTap,
    this.tappable = false,
    this.titleStyle,
  }) : _statusColorSet = statusColor;

  final String title;
  final IconData? icon;
  final Widget? leading;
  final String? subtitle;
  final String? status;
  final Color? _statusColorSet;
  Color get statusColor => _statusColorSet ?? VuseColors.primary;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool tappable;
  final TextStyle? titleStyle;

  @override
  Widget build(BuildContext context) {
    final enabled = !tappable || onTap != null;
    final content = ConstrainedBox(
      constraints: BoxConstraints(minHeight: subtitle == null ? 56 : 68),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 16, 10),
        child: Row(
          children: [
            if (leading != null)
              leading!
            else if (icon != null)
              Icon(icon, size: 24, color: VuseColors.primary),
            if (leading != null || icon != null) const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style:
                        titleStyle ??
                        TextStyle(
                          fontFamily: VuseType.sans,
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          height: 1.35,
                          color: VuseColors.onSurface,
                        ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: VuseType.meta.copyWith(
                        fontSize: 13.5,
                        color: VuseColors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (status != null) ...[
              const SizedBox(width: 12),
              Text(
                status!,
                style: VuseType.meta.copyWith(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: statusColor,
                ),
              ),
            ],
            if (trailing != null) ...[const SizedBox(width: 12), trailing!],
          ],
        ),
      ),
    );
    final shown = enabled ? content : Opacity(opacity: 0.45, child: content);
    if (!tappable) return MergeSemantics(child: shown);
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        padding: EdgeInsets.zero,
        alignment: AlignmentDirectional.centerStart,
        foregroundColor: VuseColors.onSurface,
        minimumSize: const Size(48, 56),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: const RoundedRectangleBorder(),
      ),
      child: shown,
    );
  }
}

const _phraseInk = Color(0xFF241800);
final _lineBreaks = RegExp(r'[^\r\n]+');
final _words = RegExp(r'\S+');
final _wideScript = RegExp(r'[぀-ヿ㐀-鿿가-힯]');
final _sentenceEnd = RegExp('([.!?…]+["”’»)\\]]*)\\s+|([。！？]+)');

List<TextRange> sourcePassages(String source) => [
  for (final line in _lineBreaks.allMatches(source))
    if (line.group(0)!.trim().isNotEmpty)
      TextRange(
        start: line.start,
        end: line.start + line.group(0)!.trimRight().length,
      ),
];

int readingMinutes(String source) {
  final wide = _wideScript.allMatches(source).length;
  final words = _words.allMatches(source.replaceAll(_wideScript, ' ')).length;
  return math.max(1, ((words + wide / 2) / 200).ceil());
}

String sourceMeta(AppLocalizations l10n, String label, String source) {
  final time = l10n.designSourceMinutes(readingMinutes(source));
  final passages = l10n.designSourcePassages(sourcePassages(source).length);
  return label.trim().isEmpty
      ? l10n.designSourceStats(time, passages)
      : l10n.designSourceMeta(label.trim(), time, passages);
}

typedef _SourceMarks = ({TextRange band, TextRange phrase});

_SourceMarks? _marksFor(
  String source,
  String highlight,
  List<TextRange> passages,
) {
  if (highlight.isEmpty || passages.isEmpty) return null;
  final start = source.indexOf(highlight);
  if (start < 0) return null;
  final end = start + highlight.length;
  final first = passages.lastWhere(
    (passage) => passage.start <= start,
    orElse: () => passages.first,
  );
  final last = passages.lastWhere(
    (passage) => passage.start < end,
    orElse: () => first,
  );
  var bandStart = first.start;
  for (final stop in _sentenceEnd.allMatches(first.textInside(source))) {
    if (first.start + stop.end <= start) bandStart = first.start + stop.end;
  }
  var bandEnd = last.end;
  for (final stop in _sentenceEnd.allMatches(last.textInside(source))) {
    final at =
        last.start + stop.start + (stop.group(1) ?? stop.group(2))!.length;
    if (at >= end) {
      bandEnd = at;
      break;
    }
  }
  return (
    band: TextRange(
      start: math.min(bandStart, start),
      end: math.max(bandEnd, end),
    ),
    phrase: TextRange(start: start, end: end),
  );
}

TextRange? _within(TextRange? range, TextRange passage) {
  if (range == null) return null;
  final start = math.max(range.start, passage.start);
  final end = math.min(range.end, passage.end);
  if (start >= end) return null;
  return TextRange(start: start - passage.start, end: end - passage.start);
}

RenderParagraph? _paragraphOf(GlobalKey key) {
  var node = key.currentContext?.findRenderObject();
  while (node != null && node is! RenderParagraph) {
    RenderObject? child;
    node.visitChildren((each) => child ??= each);
    node = child;
  }
  return node is RenderParagraph && node.hasSize ? node : null;
}

TextStyle sourceTextStyle() => VuseType.contentBody.copyWith(
  fontSize: 19,
  height: 1.6,
  color: VuseColors.onSurface,
);

class SourceHeader extends StatelessWidget {
  const SourceHeader({
    super.key,
    required this.title,
    required this.label,
    required this.source,
  });

  final String title;
  final String label;
  final String source;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(
        header: true,
        child: Text(
          title,
          style: VuseType.materialTitle.copyWith(
            fontSize: 33,
            fontWeight: FontWeight.w700,
            height: 1.12,
            letterSpacing: -0.4,
            color: VuseColors.onSurface,
          ),
        ),
      ),
      const SizedBox(height: 12),
      Text(
        sourceMeta(context.l10n, label, source),
        style: VuseType.meta.copyWith(
          fontSize: 13.5,
          color: VuseColors.onSurfaceVariant,
        ),
      ),
    ],
  );
}

class SourceText extends StatefulWidget {
  const SourceText({super.key, required this.source, this.highlight = ''});

  final String source;
  final String highlight;

  @override
  State<SourceText> createState() => SourceTextState();
}

class SourceTextState extends State<SourceText> {
  final _keys = <int, GlobalKey>{};
  List<TextRange> _passages = const [];
  _SourceMarks? _marks;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  @override
  void didUpdateWidget(SourceText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source ||
        oldWidget.highlight != widget.highlight) {
      _measure();
    }
  }

  void _measure() {
    _passages = sourcePassages(widget.source);
    _marks = _marksFor(widget.source, widget.highlight, _passages);
  }

  (RenderBox, Rect)? phraseTarget() {
    final marks = _marks;
    if (marks == null) return null;
    for (var i = 0; i < _passages.length; i++) {
      final local = _within(marks.phrase, _passages[i]);
      if (local == null) continue;
      final key = _keys[i];
      final paragraph = key == null ? null : _paragraphOf(key);
      if (paragraph == null) return null;
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: local.start, extentOffset: local.end),
      );
      if (boxes.isEmpty) return null;
      var rect = boxes.first.toRect();
      for (final box in boxes) {
        rect = rect.expandToInclude(box.toRect());
      }
      return (paragraph, rect);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final style = sourceTextStyle();
    final amber = FindingKinds.from(context).revisit.color;
    final marks = _marks;
    final children = <Widget>[];
    for (var i = 0; i < _passages.length; i++) {
      final passage = _passages[i];
      if (children.isNotEmpty) children.add(const SizedBox(height: 14));
      final band = _within(marks?.band, passage);
      final phrase = _within(marks?.phrase, passage);
      children.add(
        _SourceParagraph(
          text: passage.textInside(widget.source),
          style: style,
          band: band,
          phrase: phrase,
          bandColor: amber.withValues(alpha: 0.16),
          phraseColor: amber,
          textKey: band == null && phrase == null
              ? null
              : _keys.putIfAbsent(i, GlobalKey.new),
        ),
      );
    }
    return SelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

class _SourceParagraph extends StatelessWidget {
  const _SourceParagraph({
    required this.text,
    required this.style,
    required this.band,
    required this.phrase,
    required this.bandColor,
    required this.phraseColor,
    required this.textKey,
  });

  final String text;
  final TextStyle style;
  final TextRange? band;
  final TextRange? phrase;
  final Color bandColor;
  final Color phraseColor;
  final GlobalKey? textKey;

  @override
  Widget build(BuildContext context) {
    final phrase = this.phrase;
    final key = textKey;
    final paragraph = Text.rich(
      key: key,
      TextSpan(
        children: phrase == null
            ? [TextSpan(text: text)]
            : [
                TextSpan(text: text.substring(0, phrase.start)),
                TextSpan(
                  text: phrase.textInside(text),
                  style: const TextStyle(color: _phraseInk),
                ),
                TextSpan(text: text.substring(phrase.end)),
              ],
      ),
      style: style,
      textAlign: TextAlign.start,
    );
    if (key == null) return paragraph;
    return CustomPaint(
      painter: _BandPainter(
        textKey: key,
        text: text,
        band: band,
        phrase: phrase,
        bandColor: bandColor,
        phraseColor: phraseColor,
      ),
      child: SizedBox(width: double.infinity, child: paragraph),
    );
  }
}

class _BandPainter extends CustomPainter {
  _BandPainter({
    required this.textKey,
    required this.text,
    required this.band,
    required this.phrase,
    required this.bandColor,
    required this.phraseColor,
  });

  final GlobalKey textKey;
  final String text;
  final TextRange? band;
  final TextRange? phrase;
  final Color bandColor;
  final Color phraseColor;

  List<Rect> _lines(
    RenderParagraph paragraph,
    TextRange range,
    ui.BoxHeightStyle height,
  ) {
    final lines = <Rect>[];
    for (final word in _words.allMatches(range.textInside(text))) {
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(
          baseOffset: range.start + word.start,
          extentOffset: range.start + word.end,
        ),
        boxHeightStyle: height,
      );
      for (final box in boxes) {
        final rect = box.toRect();
        final index = lines.indexWhere(
          (line) => (line.center.dy - rect.center.dy).abs() < 6,
        );
        if (index == -1) {
          lines.add(rect);
        } else {
          lines[index] = lines[index].expandToInclude(rect);
        }
      }
    }
    return lines;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final paragraph = _paragraphOf(textKey);
    if (paragraph == null) return;
    if (band case final band?) {
      final paint = Paint()..color = bandColor;
      for (final line in _lines(
        paragraph,
        band,
        ui.BoxHeightStyle.includeLineSpacingMiddle,
      )) {
        canvas.drawRect(
          Rect.fromLTRB(line.left - 4, line.top, line.right + 4, line.bottom),
          paint,
        );
      }
    }
    if (phrase case final phrase?) {
      final paint = Paint()..color = phraseColor;
      for (final line in _lines(paragraph, phrase, ui.BoxHeightStyle.tight)) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(
              line.left - 3,
              line.top - 2,
              line.right + 3,
              line.bottom + 3,
            ),
            const Radius.circular(5),
          ),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_BandPainter old) => true;
}

class SourceLinkChip extends StatefulWidget {
  const SourceLinkChip(this.url, {super.key});
  final String url;

  @override
  State<SourceLinkChip> createState() => _SourceLinkChipState();
}

class _SourceLinkChipState extends State<SourceLinkChip> {
  bool _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.url));
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final uri = Uri.tryParse(widget.url);
    final host = uri == null || uri.host.isEmpty
        ? widget.url
        : uri.host.replaceFirst(RegExp(r'^www\.'), '');
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Tooltip(
        message: l10n.designSourceCopyLink,
        child: Semantics(
          button: true,
          liveRegion: _copied,
          label: _copied ? l10n.designSourceLinkCopied : widget.url,
          hint: l10n.designSourceCopyLink,
          onTap: _copy,
          excludeSemantics: true,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Center(
              widthFactor: 1,
              child: Material(
                color: VuseColors.surfaceContainerHigh,
                shape: const StadiumBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: _copy,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(14, 9, 18, 9),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _copied ? Icons.check : Icons.link,
                          size: 18,
                          color: VuseColors.primary,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            _copied ? l10n.designSourceLinkCopied : host,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleSmall!
                                .copyWith(color: VuseColors.primary),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showSource(
  BuildContext context, {
  required String title,
  required String source,
  required String label,
  String url = '',
  String highlight = '',
  Links links = const DeviceLinks(),
  ReadAloud? readAloud,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (context) => DraggableScrollableSheet(
    initialChildSize: .85,
    minChildSize: .4,
    maxChildSize: .95,
    expand: false,
    builder: (context, controller) => _SourceSheet(
      controller: controller,
      title: title,
      source: source,
      label: label,
      url: url,
      highlight: highlight,
      links: links,
      readAloud: readAloud,
    ),
  ),
);

class _SourceSheet extends StatefulWidget {
  const _SourceSheet({
    required this.controller,
    required this.title,
    required this.source,
    required this.label,
    required this.url,
    required this.highlight,
    required this.links,
    required this.readAloud,
  });

  final Links links;
  final ReadAloud? readAloud;
  final ScrollController controller;
  final String title;
  final String source;
  final String label;
  final String url;
  final String highlight;

  @override
  State<_SourceSheet> createState() => _SourceSheetState();
}

class _SourceSheetState extends State<_SourceSheet>
    with WidgetsBindingObserver {
  final _text = GlobalKey<SourceTextState>();
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  bool _speaking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.highlight.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_speaking) widget.readAloud?.stop().catchError((_) {});
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && _speaking) {
      widget.readAloud?.stop().catchError((_) {});
    }
  }

  Future<void> _listen() async {
    final reader = widget.readAloud;
    if (reader == null) return;
    if (_speaking) {
      await reader.stop();
      return;
    }
    final l10n = context.l10n;
    final language = guessSpeechLanguage(widget.source, context.languageCode);
    setState(() => _speaking = true);
    ReadAloudOutcome outcome;
    try {
      outcome = await reader.speak(widget.source, language);
    } catch (_) {
      outcome = ReadAloudOutcome.unavailable;
    }
    if (!mounted) return;
    setState(() => _speaking = false);
    final message = switch (outcome) {
      ReadAloudOutcome.noVoice => l10n.readAloudNoVoice,
      ReadAloudOutcome.unavailable => l10n.readAloudUnavailable,
      _ => null,
    };
    if (message != null) {
      _messenger.currentState?.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  void _reveal() {
    if (!mounted || !widget.controller.hasClients) return;
    final target = _text.currentState?.phraseTarget();
    if (target == null) return;
    final viewport = RenderAbstractViewport.maybeOf(target.$1);
    if (viewport == null) return;
    final position = widget.controller.position;
    double reveal(double alignment) => viewport
        .getOffsetToReveal(target.$1, alignment, rect: target.$2)
        .offset;
    if (position.pixels >= reveal(0.7) && position.pixels <= reveal(0)) {
      return;
    }
    final offset = reveal(0.25);
    position.jumpTo(
      offset.clamp(position.minScrollExtent, position.maxScrollExtent),
    );
  }

  Future<void> _openOriginal() async {
    final message = context.l10n.openOriginalFailed;
    final opened = await widget.links.open(widget.url.trim());
    if (opened) return;
    _messenger.currentState?.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => ScaffoldMessenger(
    key: _messenger,
    child: Scaffold(backgroundColor: Colors.transparent, body: _body(context)),
  );

  Widget _body(BuildContext context) => PageBody(
    controller: widget.controller,
    padding: const EdgeInsets.fromLTRB(VuseSpace.edge, 4, VuseSpace.edge, 24),
    children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: SourceHeader(
              title: widget.title,
              label: widget.label,
              source: widget.source,
            ),
          ),
          if (widget.readAloud != null)
            IconButton(
              key: const Key('read-aloud'),
              tooltip: _speaking
                  ? context.l10n.readAloudStop
                  : context.l10n.readAloudListen,
              onPressed: _listen,
              icon: Icon(
                _speaking
                    ? Icons.stop_circle_outlined
                    : Icons.volume_up_outlined,
              ),
            ),
        ],
      ),
      const SizedBox(height: 26),
      SourceText(
        key: _text,
        source: widget.source,
        highlight: widget.highlight,
      ),
      if (widget.url.isNotEmpty) ...[
        const SizedBox(height: 24),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SourceLinkChip(widget.url),
            if (validWebLink(widget.url) != null)
              TextButton.icon(
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                onPressed: _openOriginal,
                icon: const Icon(Icons.open_in_new, size: 18),
                label: Text(context.l10n.openOriginal),
              ),
          ],
        ),
      ],
      const SizedBox(height: 32),
      LButton(
        label: context.l10n.backToLearning,
        height: 64,
        onPressed: () => Navigator.pop(context),
      ),
      if (widget.highlight.isNotEmpty)
        SizedBox(height: MediaQuery.sizeOf(context).height * 0.3),
    ],
  );
}
