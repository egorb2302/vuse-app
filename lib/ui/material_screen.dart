import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/links.dart';
import '../data/session_store.dart';
import '../data/share_inbox.dart';
import '../data/text_import.dart';
import '../data/topics.dart';
import '../domain/learning_session.dart';
import 'components.dart';
import 'design.dart';
import 'l10n.dart';
import 'text_limit.dart';

class TopicSourceScreen extends StatelessWidget {
  const TopicSourceScreen({super.key, required this.topic});
  final PreparedTopic topic;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(),
    body: SafeArea(
      bottom: false,
      child: PageBody(
        padding: const EdgeInsets.fromLTRB(
          VuseSpace.edge,
          4,
          VuseSpace.edge,
          24,
        ),
        children: [
          SourceHeader(
            title: topic.title,
            label: topic.sourceLabel,
            source: topic.source,
          ),
          const SizedBox(height: 26),
          SourceText(source: topic.source),
          if (topic.sourceUrl.isNotEmpty) ...[
            const SizedBox(height: 24),
            SourceLinkChip(topic.sourceUrl),
          ],
          const SizedBox(height: 28),
          QuietLine(context.l10n.topicCheckNotice),
        ],
      ),
    ),
    bottomNavigationBar: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: XLButton(
          label: context.l10n.readyToExplain,
          height: 88,
          onPressed: () => Navigator.pop(context, true),
        ),
      ),
    ),
  );
}

class MaterialScreen extends StatefulWidget {
  const MaterialScreen({
    super.key,
    required this.store,
    this.shared,
    this.textImport = const DeviceTextImport(),
    this.basedOn,
  });
  final SessionRepository store;
  final SharedText? shared;
  final TextImport textImport;
  final LearningSession? basedOn;
  @override
  State<MaterialScreen> createState() => _MaterialScreenState();
}

class _MaterialScreenState extends State<MaterialScreen> {
  final _form = GlobalKey<FormState>();
  static const _sourceLimit = 12000;
  static const _titleLimit = 80;
  late final String _sharedText = widget.basedOn != null
      ? ''
      : (widget.shared?.text ?? '').trim();
  late final bool _sharedIsLink = validWebLink(_sharedText) != null;
  late final _title = TextEditingController(
    text: widget.basedOn != null
        ? boundText(widget.basedOn!.title, _titleLimit)
        : boundText((widget.shared?.subject ?? '').trim(), _titleLimit),
  );
  late final _goal = TextEditingController(
    text: widget.basedOn == null ? '' : boundText(widget.basedOn!.goal, 300),
  );
  late final _source = TextEditingController(
    text: widget.basedOn != null
        ? boundText(widget.basedOn!.source, _sourceLimit)
        : _sharedIsLink
        ? ''
        : boundText(_sharedText, _sourceLimit),
  );
  late final _link = TextEditingController(
    text: widget.basedOn != null
        ? widget.basedOn!.sourceUrl
        : _sharedIsLink
        ? _sharedText
        : '',
  );
  late bool _trimmed = !_sharedIsLink && _sharedText.length > _sourceLimit;
  late final List<String> _initial;
  bool _saving = false;
  bool _failed = false;
  bool _importing = false;
  String _fileName = '';
  TextImportProblem? _importProblem;

  Future<void> _import() async {
    if (_importing || _saving) return;
    setState(() {
      _importing = true;
      _importProblem = null;
    });
    ImportedText? file;
    TextImportProblem? problem;
    try {
      file = await widget.textImport.pick();
    } on TextImportException catch (error) {
      problem = error.problem;
    } catch (_) {
      problem = TextImportProblem.unreadable;
    }
    if (!mounted) return;
    if (file == null) {
      setState(() {
        _importing = false;
        _importProblem = problem;
      });
      return;
    }
    final text = file.text.trim();
    if (text.isEmpty) {
      setState(() {
        _importing = false;
        _importProblem = TextImportProblem.notText;
      });
      return;
    }
    if (_source.text.trim().isNotEmpty && _source.text.trim() != text) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(context.l10n.materialReplaceTitle),
          content: Text(context.l10n.materialReplaceBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(context.l10n.materialReplaceKeep),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(context.l10n.materialReplaceConfirm),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (replace != true) {
        setState(() => _importing = false);
        return;
      }
    }
    _importedText = boundText(text, _sourceLimit);
    _source.value = TextEditingValue(
      text: _importedText,
      selection: const TextSelection.collapsed(offset: 0),
    );
    if (_title.text.trim().isEmpty) {
      _title.text = boundText(file.titleFromName, _titleLimit);
    }
    setState(() {
      _importing = false;
      _trimmed = text.length > _sourceLimit;
      _fileName = file?.name ?? '';
    });
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final pasted = data?.text;
    if (!mounted || pasted == null || pasted.isEmpty) return;
    final current = _source.text;
    final selection = _source.selection;
    final start = selection.isValid
        ? selection.start.clamp(0, current.length)
        : current.length;
    final end = selection.isValid
        ? selection.end.clamp(0, current.length)
        : current.length;
    final joined = current.replaceRange(start, end, pasted);
    final bounded = boundText(joined, _sourceLimit);
    final caret = (start + pasted.length).clamp(0, bounded.length);
    _source.value = TextEditingValue(
      text: bounded,
      selection: TextSelection.collapsed(offset: caret),
    );
    setState(() => _trimmed = joined.length > _sourceLimit);
  }

  @override
  void initState() {
    super.initState();
    _initial = _fields();
    _source.addListener(_sourceChanged);
  }

  List<String> _fields() => [
    _source.text.trim(),
    _title.text.trim(),
    _goal.text.trim(),
    _link.text.trim(),
  ];

  String _importedText = '';

  void _sourceChanged() {
    if (_fileName.isNotEmpty && _source.text != _importedText) {
      setState(() => _fileName = '');
    }
  }

  @override
  void dispose() {
    _source.removeListener(_sourceChanged);
    _title.dispose();
    _goal.dispose();
    _source.dispose();
    _link.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (!_form.currentState!.validate() || _saving) return;
    final l10n = context.l10n;
    setState(() {
      _saving = true;
      _failed = false;
    });
    final now = DateTime.now().toUtc();
    final session = LearningSession(
      id: now.microsecondsSinceEpoch.toString(),
      title: _title.text.trim(),
      goal: _goal.text.trim(),
      source: _source.text.trim(),
      sourceLabel: l10n.yourMaterial,
      sourceUrl: validWebLink(_link.text) ?? '',
      transferQuestion: l10n.ownTransferQuestion,
      createdAt: now,
      updatedAt: now,
      audience: widget.basedOn?.audience,
      basedOn: widget.basedOn?.id,
    );
    try {
      await widget.store.save(session);
      if (mounted) {
        _done = true;
        Navigator.pop(context, session);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _failed = true;
        });
      }
    }
  }

  bool _done = false;

  bool get _dirty {
    if (widget.basedOn != null) {
      final now = _fields();
      for (var i = 0; i < now.length; i++) {
        if (now[i] != _initial[i]) return true;
      }
      return false;
    }
    return _source.text.trim().isNotEmpty ||
        _title.text.trim().isNotEmpty ||
        _goal.text.trim().isNotEmpty ||
        _link.text.trim().isNotEmpty;
  }

  Future<void> _leave() async {
    final l10n = context.l10n;
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.materialDiscardTitle),
        content: Text(l10n.materialDiscardBody),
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
    setState(() => _done = true);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_source, _title, _goal, _link]),
      builder: (context, child) => PopScope(
        canPop: _done || (!_dirty && !_saving),
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop && !_saving) _leave();
        },
        child: child!,
      ),
      child: _scaffold(context),
    );
  }

  Widget _scaffold(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final label = TextStyle(
      fontFamily: VuseType.sans,
      fontSize: 15,
      fontWeight: FontWeight.w500,
      color: VuseColors.onSurfaceVariant,
    );
    final note = VuseType.meta.copyWith(
      fontSize: 13.5,
      color: VuseColors.onSurfaceVariant,
    );
    final error = note.copyWith(color: colors.error);
    final titleStyle = VuseType.materialTitle.copyWith(
      fontSize: 32,
      fontWeight: FontWeight.w700,
      height: 1.15,
      letterSpacing: -0.4,
      color: VuseColors.onSurface,
    );
    return Scaffold(
      appBar: AppBar(title: Text(l10n.yourMaterial)),
      body: SafeArea(
        child: Form(
          key: _form,
          child: PageBody(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              if (widget.basedOn != null) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                  child: QuietLine(
                    l10n.materialNewVersionNote,
                    icon: Icons.history_edu_outlined,
                  ),
                ),
              ] else if (widget.shared != null) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                  child: QuietLine(
                    l10n.materialFromOtherApp,
                    icon: Icons.input,
                  ),
                ),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 20),
                child: Text(
                  l10n.materialStepsIntro,
                  style: VuseType.contentRow.copyWith(
                    color: VuseColors.onSurfaceVariant,
                  ),
                ),
              ),
              _StepHeader(number: 1, text: l10n.materialStepSource),
              TextFormField(
                controller: _source,
                inputFormatters: const [BoundedTextFormatter(_sourceLimit)],
                maxLength: _sourceLimit,
                minLines: 9,
                maxLines: 16,
                style: VuseType.contentBody.copyWith(
                  fontSize: 19,
                  height: 1.55,
                  color: VuseColors.onSurface,
                ),
                decoration: vuseFieldDecoration(
                  context,
                  label: l10n.referenceLabel,
                  hint: l10n.referenceHint,
                  helper: l10n.materialIntro,
                  radius: VuseRadius.container,
                  padding: const EdgeInsets.fromLTRB(22, 16, 22, 22),
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  hintStyle: VuseType.contentBody.copyWith(
                    fontSize: 19,
                    height: 1.55,
                    color: VuseColors.onSurfaceVariant,
                  ),
                ),
                validator: (v) => (v?.trim().length ?? 0) < 30
                    ? l10n.referenceTooShort
                    : null,
              ),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ActionChip(
                      avatar: const Icon(Icons.content_paste, size: 18),
                      label: Text(l10n.materialPaste),
                      onPressed: _saving ? null : _paste,
                    ),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        tapTargetSize: MaterialTapTargetSize.padded,
                      ),
                      onPressed: _saving || _importing ? null : _import,
                      icon: const Icon(Icons.upload_file, size: 18),
                      label: Text(l10n.materialImportFile),
                    ),
                  ],
                ),
              ),
              if (_importProblem != null) ...[
                const SizedBox(height: 8),
                Semantics(
                  liveRegion: true,
                  container: true,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: QuietLine(switch (_importProblem!) {
                      TextImportProblem.tooLarge => l10n.materialImportTooLarge,
                      TextImportProblem.notText => l10n.materialImportNotText,
                      TextImportProblem.unreadable =>
                        l10n.materialImportUnreadable,
                    }),
                  ),
                ),
              ],
              if (_fileName.isNotEmpty) ...[
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: QuietLine(
                    l10n.materialFromFile(_fileName),
                    icon: Icons.description_outlined,
                  ),
                ),
              ],
              if (_trimmed) ...[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  container: true,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: QuietLine(
                      l10n.materialTrimmedNotice(_sourceLimit),
                      icon: Icons.content_cut,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 28),
              _StepHeader(number: 2, text: l10n.materialStepTitle),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: TextFormField(
                  controller: _title,
                  inputFormatters: const [BoundedTextFormatter(80)],
                  maxLength: 80,
                  minLines: 1,
                  maxLines: 3,
                  keyboardType: TextInputType.text,
                  textInputAction: TextInputAction.next,
                  textCapitalization: TextCapitalization.sentences,
                  style: titleStyle,
                  decoration: InputDecoration(
                    labelText: l10n.topicTitleLabel,
                    labelStyle: label,
                    floatingLabelStyle: label.copyWith(color: colors.primary),
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    hintText: l10n.topicTitleHint,
                    hintStyle: titleStyle.copyWith(
                      color: VuseColors.onSurfaceVariant.withValues(alpha: 0.6),
                    ),
                    errorStyle: error,
                    errorMaxLines: 2,
                    counterStyle: note,
                    contentPadding: const EdgeInsets.fromLTRB(0, 10, 0, 10),
                    border: UnderlineInputBorder(
                      borderSide: BorderSide(color: VuseColors.outlineVariant),
                    ),
                    enabledBorder: UnderlineInputBorder(
                      borderSide: BorderSide(color: VuseColors.outlineVariant),
                    ),
                    focusedBorder: UnderlineInputBorder(
                      borderSide: BorderSide(color: colors.primary, width: 2),
                    ),
                    errorBorder: UnderlineInputBorder(
                      borderSide: BorderSide(color: colors.error),
                    ),
                    focusedErrorBorder: UnderlineInputBorder(
                      borderSide: BorderSide(color: colors.error, width: 2),
                    ),
                  ),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? l10n.topicTitleMissing
                      : null,
                ),
              ),
              const SizedBox(height: 20),
              TextFormField(
                controller: _goal,
                inputFormatters: const [BoundedTextFormatter(300)],
                maxLength: 300,
                minLines: 2,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                style: vuseFieldText,
                decoration: vuseFieldDecoration(
                  context,
                  label: l10n.questionLabel,
                  hint: l10n.questionHint,
                  fill: VuseColors.surfaceContainerLow,
                ),
                validator: (v) =>
                    v == null || v.trim().isEmpty ? l10n.questionMissing : null,
              ),
              const SizedBox(height: 28),
              _StepHeader(
                number: 3,
                text: l10n.materialStepLink,
                tag: l10n.materialOptional,
              ),
              TextFormField(
                controller: _link,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.done,
                autocorrect: false,
                enableSuggestions: false,
                style: vuseFieldText,
                decoration: vuseFieldDecoration(
                  context,
                  label: l10n.materialLinkLabel,
                  hint: l10n.materialLinkHint,
                  helper: l10n.materialLinkHelper,
                  fill: VuseColors.surfaceContainerLow,
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                ),
                validator: (v) =>
                    (v ?? '').trim().isEmpty || validWebLink(v) != null
                    ? null
                    : l10n.materialLinkInvalid,
              ),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: QuietLine(
                  l10n.materialPrivacy,
                  icon: Icons.lock_outline,
                ),
              ),
              if (_failed) ...[
                const SizedBox(height: 16),
                Semantics(
                  liveRegion: true,
                  container: true,
                  child: Notice(l10n.materialSaveFailed, error: true),
                ),
              ],
              const SizedBox(height: 28),
              ListenableBuilder(
                listenable: Listenable.merge([_source, _title, _goal]),
                builder: (context, _) {
                  final missing = _missingHint(l10n);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      XLButton(
                        label: _saving ? l10n.saving : l10n.startExplaining,
                        height: 88,
                        onPressed: _saving || missing != null ? null : _start,
                      ),
                      if (missing != null)
                        Semantics(
                          liveRegion: true,
                          container: true,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
                            child: Text(
                              missing,
                              textAlign: TextAlign.center,
                              style: note,
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  String? _missingHint(AppLocalizations l10n) {
    if (_source.text.trim().length < 30) return l10n.materialNeedText;
    if (_title.text.trim().isEmpty) return l10n.materialNeedTitle;
    if (_goal.text.trim().isEmpty) return l10n.materialNeedQuestion;
    return null;
  }
}

class _StepHeader extends StatelessWidget {
  const _StepHeader({required this.number, required this.text, this.tag});
  final int number;
  final String text;
  final String? tag;

  @override
  Widget build(BuildContext context) {
    final tag = this.tag;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
      child: Semantics(
        header: true,
        child: Row(
          children: [
            ExcludeSemantics(
              child: Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: VuseColors.primaryContainer,
                ),
                child: Text(
                  '$number',
                  style: VuseType.meta.copyWith(
                    fontWeight: FontWeight.w700,
                    color: VuseColors.onPrimaryContainer,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                style: VuseType.contentRow.copyWith(
                  fontWeight: FontWeight.w600,
                  color: VuseColors.onSurface,
                ),
              ),
            ),
            if (tag != null) ...[
              const SizedBox(width: 12),
              Text(
                tag,
                style: VuseType.meta.copyWith(
                  color: VuseColors.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
