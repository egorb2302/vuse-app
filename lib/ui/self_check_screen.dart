import 'package:flutter/material.dart';

import '../domain/learning_session.dart';
import 'components.dart';
import 'design.dart';
import 'l10n.dart';
import 'text_limit.dart';

final _lines = RegExp(r'[^\r\n]+');
final _stops = RegExp(r'[.!?…؟۔।]+["”’»)\]]*(?=\s)|[。！？]+["”’»」』)\]]*');
final _codeLine = RegExp(r'^[ \t]|^\s*(//|#|\$ |>>>|[}\])])|[{};]\s*$');
final _codeToken = RegExp(r'[{}\[\]]|=>|:=|[=!<>]=|\w\(|`');
final _proseBreak = RegExp(r'\.\s+\p{Lu}', unicode: true);
final _quoted = RegExp(r'"[^"]*"|`[^`]*`|“[^”]*”');

bool _isCode(String line) =>
    _codeLine.hasMatch(line) ||
    (_codeToken.hasMatch(line) &&
        !_proseBreak.hasMatch(line.replaceAll(_quoted, '')));
final _space = RegExp(r'\s');

List<TextRange> selfCheckPassages(String source) {
  final passages = <TextRange>[];
  void push(int start, int end) {
    final text = source.substring(start, end);
    final left = text.length - text.trimLeft().length;
    if (left == text.length) return;
    var from = start + left;
    final to = end - (text.length - text.trimRight().length);
    while (to - from > selfCheckMaxQuote) {
      var cut = source.lastIndexOf(_space, from + selfCheckMaxQuote);
      if (cut <= from) {
        cut = from + selfCheckMaxQuote;
        final unit = source.codeUnitAt(cut - 1);
        if (unit >= 0xd800 && unit <= 0xdbff) cut--;
      }
      final piece = source.substring(from, cut).trimRight();
      passages.add(TextRange(start: from, end: from + piece.length));
      from = cut;
      while (from < to && _space.hasMatch(source[from])) {
        from++;
      }
    }
    if (from < to) passages.add(TextRange(start: from, end: to));
  }

  for (final line in _lines.allMatches(source)) {
    final text = line.group(0)!;
    if (text.trim().isEmpty) continue;
    if (_isCode(text)) {
      push(line.start, line.end);
      continue;
    }
    var from = 0;
    for (final stop in _stops.allMatches(text)) {
      push(line.start + from, line.start + stop.end);
      from = stop.end;
    }
    push(line.start + from, line.end);
  }
  return passages;
}

String selfMarkWord(AppLocalizations l10n, SelfMark mark) => switch (mark) {
  SelfMark.covered => l10n.selfCheckCovered,
  SelfMark.missed => l10n.selfCheckMissedWord,
  SelfMark.different => l10n.selfCheckDifferentWord,
};

class LearnerChip extends StatelessWidget {
  const LearnerChip(this.label, {super.key, this.icon = Icons.edit_note});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(
      shape: StadiumBorder(side: BorderSide(color: VuseColors.outline)),
    ),
    child: Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(10, 6, 14, 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: VuseColors.onSurfaceVariant),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: VuseType.meta.copyWith(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: VuseColors.onSurface,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

enum _Choice { covered, missed, different, clear }

class SelfCheckScreen extends StatefulWidget {
  const SelfCheckScreen({
    super.key,
    required this.source,
    required this.answer,
    required this.onSave,
    this.initial,
  });

  final String source;
  final String answer;
  final SelfCheck? initial;
  final Future<bool> Function(SelfCheck check) onSave;

  @override
  State<SelfCheckScreen> createState() => _SelfCheckScreenState();
}

class _SelfCheckScreenState extends State<SelfCheckScreen> {
  late final List<TextRange> _passages = selfCheckPassages(widget.source);
  final Map<int, SelfCheckMark> _marks = {};
  final List<SelfCheckMark> _kept = [];
  late final Map<int, SelfCheckMark> _initialMarks;
  late final TextEditingController _note = TextEditingController(
    text: widget.initial?.note ?? '',
  );
  bool _saving = false;
  bool _failed = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    for (final mark in widget.initial?.marks ?? const <SelfCheckMark>[]) {
      final at = widget.source.indexOf(mark.quote);
      final index = at < 0
          ? -1
          : _passages.indexWhere(
              (passage) =>
                  passage.start <= at && at + mark.quote.length <= passage.end,
            );
      if (index >= 0 && !_marks.containsKey(index)) {
        _marks[index] = mark;
      } else {
        _kept.add(mark);
      }
    }
    _initialMarks = Map.of(_marks);
    _note.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  bool get _dirty {
    if (_note.text.trim() != (widget.initial?.note ?? '').trim()) return true;
    if (_marks.length != _initialMarks.length) return true;
    for (final entry in _marks.entries) {
      final before = _initialMarks[entry.key];
      if (before == null ||
          before.mark != entry.value.mark ||
          before.quote != entry.value.quote) {
        return true;
      }
    }
    return false;
  }

  bool get _canSave =>
      !_saving &&
      _dirty &&
      (_marks.isNotEmpty ||
          _kept.isNotEmpty ||
          _note.text.trim().isNotEmpty ||
          widget.initial != null);

  Future<void> _mark(int index) async {
    final passage = _passages[index].textInside(widget.source);
    final current = _marks[index]?.mark;
    final choice = await showModalBottomSheet<_Choice>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => _MarkSheet(passage: passage, current: current),
    );
    if (choice == null || !mounted) return;
    setState(() {
      if (choice == _Choice.clear) {
        _marks.remove(index);
        return;
      }
      final mark = switch (choice) {
        _Choice.covered => SelfMark.covered,
        _Choice.missed => SelfMark.missed,
        _ => SelfMark.different,
      };
      _marks[index] = SelfCheckMark(
        quote: _marks[index]?.quote ?? passage,
        mark: mark,
      );
    });
  }

  Future<void> _save() async {
    if (!_canSave) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _failed = false;
    });
    final order = _marks.keys.toList()..sort();
    final check = SelfCheck(
      marks: [for (final index in order) _marks[index]!, ..._kept],
      note: _note.text.trim(),
      at: DateTime.now().toUtc(),
    );
    final saved = await widget.onSave(check);
    if (!mounted) return;
    if (saved) {
      _done = true;
      Navigator.pop(context);
    } else {
      setState(() {
        _saving = false;
        _failed = true;
      });
    }
  }

  Future<void> _leave() async {
    final l10n = context.l10n;
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.selfCheckDiscardTitle),
        content: Text(l10n.selfCheckDiscardBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.selfCheckKeepEditing),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.selfCheckDiscard),
          ),
        ],
      ),
    );
    if (discard != true || !mounted) return;
    _done = true;
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final length = _note.text.length;
    return PopScope(
      canPop: _done || !_dirty,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 4,
          title: Text(
            l10n.sessionCompare,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.titleMedium!.copyWith(color: VuseColors.onSurface),
          ),
        ),
        body: SafeArea(
          top: false,
          bottom: false,
          child: PageBody(
            padding: const EdgeInsets.fromLTRB(
              VuseSpace.containerMargin,
              4,
              VuseSpace.containerMargin,
              32,
            ),
            children: [
              _answerTile(context),
              const SizedBox(height: 24),
              _inset(
                Semantics(
                  header: true,
                  child: SectionLabel(l10n.selfCheckSource),
                ),
              ),
              const SizedBox(height: 8),
              _inset(
                Text(
                  l10n.selfCheckIntro,
                  style: text.bodyMedium!.copyWith(
                    color: VuseColors.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              for (var i = 0; i < _passages.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                _PassageTile(
                  key: Key('passage-$i'),
                  text: _passages[i].textInside(widget.source),
                  mark: _marks[i]?.mark,
                  onTap: _saving ? null : () => _mark(i),
                ),
              ],
              const SizedBox(height: 28),
              TextField(
                key: const Key('self-check-note'),
                controller: _note,
                minLines: 2,
                maxLines: null,
                maxLength: selfCheckMaxNote,
                inputFormatters: const [BoundedTextFormatter(selfCheckMaxNote)],
                buildCounter: (
                  context, {
                  required currentLength,
                  required isFocused,
                  maxLength,
                }) => null,
                textCapitalization: TextCapitalization.sentences,
                style: vuseFieldText,
                decoration: vuseFieldDecoration(
                  context,
                  label: l10n.selfCheckNoteLabel,
                  helper: length >= selfCheckMaxNote - 100
                      ? l10n.designSessionCounter(length, selfCheckMaxNote)
                      : null,
                ),
              ),
              if (_failed) ...[
                const SizedBox(height: 16),
                Semantics(
                  liveRegion: true,
                  container: true,
                  child: Notice(l10n.selfCheckSaveFailed, error: true),
                ),
              ],
            ],
          ),
        ),
        bottomNavigationBar: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                VuseSpace.containerMargin,
                8,
                VuseSpace.containerMargin,
                12,
              ),
              child: XLButton(
                key: const Key('self-check-save'),
                label: _saving ? l10n.saving : l10n.selfCheckSave,
                height: keyboard ? 56 : 72,
                onPressed: _canSave ? _save : null,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _answerTile(BuildContext context) => Material(
    color: VuseColors.surfaceContainerLow,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(VuseRadius.card),
    ),
    clipBehavior: Clip.antiAlias,
    child: ExpansionTile(
      initiallyExpanded: true,
      shape: const Border(),
      collapsedShape: const Border(),
      tilePadding: const EdgeInsetsDirectional.fromSTEB(16, 2, 12, 2),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      iconColor: VuseColors.onSurfaceVariant,
      collapsedIconColor: VuseColors.onSurfaceVariant,
      title: Text(
        context.l10n.yourAnswer,
        style: Theme.of(context).textTheme.titleSmall,
      ),
      children: [
        SelectableText(
          widget.answer,
          style: VuseType.contentBody.copyWith(color: VuseColors.onSurface),
        ),
      ],
    ),
  );
}

Widget _inset(Widget child) => Padding(
  padding: const EdgeInsets.symmetric(
    horizontal: VuseSpace.edge - VuseSpace.containerMargin,
  ),
  child: child,
);

class _PassageTile extends StatelessWidget {
  const _PassageTile({
    super.key,
    required this.text,
    required this.mark,
    required this.onTap,
  });

  final String text;
  final SelfMark? mark;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final mark = this.mark;
    final word = mark == null ? null : selfMarkWord(l10n, mark);
    return Semantics(
      container: true,
      button: true,
      enabled: onTap != null,
      label: word == null ? text : l10n.selfCheckPassageMarked(text, word),
      hint: l10n.selfCheckPassageHint,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: mark == null
            ? VuseColors.surfaceContainerLow
            : VuseColors.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(VuseRadius.card),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    text,
                    style: sourceTextStyle().copyWith(
                      fontSize: 18,
                      height: 1.5,
                    ),
                  ),
                  if (word != null) ...[
                    const SizedBox(height: 10),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: LearnerChip(word),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MarkSheet extends StatelessWidget {
  const _MarkSheet({required this.passage, required this.current});

  final String passage;
  final SelfMark? current;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    Widget option(_Choice choice, IconData icon, String label, bool selected) =>
        ListTile(
          leading: Icon(icon, color: VuseColors.primary),
          title: Text(label, style: text.titleMedium),
          trailing: selected
              ? Icon(Icons.check, color: VuseColors.primary)
              : null,
          selected: selected,
          selectedColor: VuseColors.onSurface,
          contentPadding: const EdgeInsetsDirectional.fromSTEB(24, 0, 20, 0),
          minTileHeight: 56,
          onTap: () => Navigator.pop(context, choice),
        );
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Semantics(
              header: true,
              child: Text(l10n.selfCheckSheetTitle, style: text.titleLarge),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Text(
              passage,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: VuseType.content.copyWith(
                fontSize: 16,
                height: 1.4,
                fontStyle: FontStyle.italic,
                color: VuseColors.onSurfaceVariant,
              ),
            ),
          ),
          option(
            _Choice.covered,
            Icons.task_alt,
            l10n.selfCheckCovered,
            current == SelfMark.covered,
          ),
          option(
            _Choice.missed,
            Icons.do_not_disturb_on_outlined,
            l10n.selfCheckMissed,
            current == SelfMark.missed,
          ),
          option(
            _Choice.different,
            Icons.swap_horiz,
            l10n.selfCheckDifferent,
            current == SelfMark.different,
          ),
          if (current != null)
            option(_Choice.clear, Icons.clear, l10n.selfCheckClear, false),
        ],
      ),
    );
  }
}
