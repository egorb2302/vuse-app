import 'package:flutter/material.dart';

import '../data/backup.dart';
import '../data/session_store.dart';
import '../data/topic_import.dart';
import '../domain/learning_session.dart';
import 'components.dart';
import 'design.dart';
import 'l10n.dart';

class RestoreScreen extends StatefulWidget {
  const RestoreScreen({
    super.key,
    required this.store,
    required this.backup,
    required this.preview,
  });
  final SessionRepository store;
  final Backup backup;
  final RestoreReport preview;

  @override
  State<RestoreScreen> createState() => _RestoreScreenState();
}

class _RestoreScreenState extends State<RestoreScreen> {
  bool _applying = false;
  bool _failed = false;
  int _newTopics = 0;

  @override
  void initState() {
    super.initState();
    if (widget.backup.topics.isNotEmpty) _countTopics();
  }

  Future<void> _countTopics() async {
    try {
      final existing = await loadImportedTopics(widget.store);
      final count = newImportedTopics(existing, widget.backup.topics);
      if (mounted) setState(() => _newTopics = count);
    } catch (_) {}
  }

  Future<int> _restoreTopics() async {
    if (widget.backup.topics.isEmpty) return 0;
    final existing = await loadImportedTopics(widget.store);
    final merged = mergeImportedTopics(existing, widget.backup.topics);
    final added = merged.length - existing.length;
    if (added > 0) await saveImportedTopics(widget.store, merged);
    return added;
  }

  Future<void> _apply() async {
    if (_applying) return;
    setState(() {
      _applying = true;
      _failed = false;
    });
    try {
      final report = await widget.store.restore(widget.backup.sessions);
      final topics = await _restoreTopics();
      if (mounted) {
        Navigator.pop(
          context,
          RestoreReport(
            added: report.added,
            identical: report.identical,
            conflicts: report.conflicts,
            topicsAdded: topics,
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _applying = false;
          _failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final preview = widget.preview;
    final total = widget.backup.sessions.length;
    final canAdd = preview.added.isNotEmpty || _newTopics > 0;
    final muted = VuseType.meta.copyWith(
      fontSize: 13.5,
      height: 1.45,
      color: VuseColors.onSurfaceVariant,
    );
    Widget inset(Widget child, [double top = 0]) =>
        Padding(padding: EdgeInsets.fromLTRB(8, top, 8, 0), child: child);
    return PopScope(
      canPop: !_applying,
      child: Scaffold(
        appBar: AppBar(title: Text(l10n.restoreTitle)),
        body: SafeArea(
          child: PageBody(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
            children: [
              inset(
                Semantics(
                  header: true,
                  child: Text(
                    l10n.restoreHeadline,
                    style: VuseType.materialTitle.copyWith(
                      fontSize: 32,
                      fontWeight: FontWeight.w700,
                      height: 1.12,
                      letterSpacing: -0.4,
                      color: VuseColors.onSurface,
                    ),
                  ),
                ),
              ),
              inset(
                Text(
                  l10n.restoreExported(
                    shortDate(context, widget.backup.exportedAt),
                    total,
                  ),
                  style: Theme.of(context).textTheme.bodyMedium!
                      .copyWith(color: VuseColors.onSurfaceVariant),
                ),
                14,
              ),
              const SizedBox(height: 24),
              VuseListGroup(
                children: [
                  _count(
                    Icons.add_circle_outline,
                    l10n.restoreToAdd(preview.added.length),
                  ),
                  if (_newTopics > 0)
                    _count(
                      Icons.topic_outlined,
                      l10n.restoreTopicsToAdd(_newTopics),
                    ),
                  if (preview.identical.isNotEmpty)
                    _count(
                      Icons.check_circle_outline,
                      l10n.restoreIdentical(preview.identical.length),
                    ),
                  if (preview.conflicts.isNotEmpty)
                    _count(
                      Icons.shield_outlined,
                      l10n.restoreConflicts(preview.conflicts.length),
                    ),
                ],
              ),
              if (preview.conflicts.isNotEmpty)
                inset(Text(l10n.restoreConflictNotice, style: muted), 10),
              if (preview.added.isNotEmpty) ...[
                inset(SectionTitle(l10n.restoreWillAdd)),
                ..._titles(context, preview.added),
              ],
              if (preview.conflicts.isNotEmpty) ...[
                inset(SectionTitle(l10n.restoreNotRestored)),
                ..._titles(context, preview.conflicts),
              ],
              const SizedBox(height: 24),
              inset(
                QuietLine(
                  l10n.restoreFeedbackNote,
                  icon: Icons.history_toggle_off,
                ),
              ),
              if (_failed) ...[
                const SizedBox(height: 16),
                Semantics(
                  liveRegion: true,
                  container: true,
                  child: Notice(l10n.restoreFailed, error: true),
                ),
              ],
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                XLButton(
                  height: 80,
                  onPressed: _applying || !canAdd ? null : _apply,
                  label: _applying
                      ? l10n.restoring
                      : preview.added.isNotEmpty
                      ? l10n.restoreAdd(preview.added.length)
                      : canAdd
                      ? l10n.restoreAddTopics(_newTopics)
                      : l10n.restoreNothingNew,
                ),
                const SizedBox(height: 4),
                TextButton(
                  onPressed: _applying ? null : () => Navigator.pop(context),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  child: Text(canAdd ? l10n.cancel : l10n.close),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _count(IconData icon, String text) =>
      VuseListRow(icon: icon, title: text);

  List<Widget> _titles(BuildContext context, List<LearningSession> sessions) {
    final l10n = context.l10n;
    return [
      VuseListGroup(
        children: [
          for (final session in sessions.take(20))
            VuseListRow(
              leading: MaterialGlyph(
                shape: materialShapeFor(session),
                progress: loopProgressFor(session),
                size: 32,
              ),
              title: session.title,
              titleStyle: VuseType.contentRow.copyWith(
                color: VuseColors.onSurface,
              ),
              subtitle:
                  session.stage == SessionStage.reviewDue &&
                      session.reviewAt != null
                  ? l10n.revisitOn(shortDate(context, session.reviewAt!))
                  : l10n.stageWithDate(
                      stageLabel(l10n, session.stage),
                      shortDate(context, session.updatedAt),
                    ),
            ),
        ],
      ),
      if (sessions.length > 20)
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 0),
          child: Text(
            l10n.restoreMore(sessions.length - 20),
            style: VuseType.meta.copyWith(
              fontSize: 13.5,
              color: VuseColors.onSurfaceVariant,
            ),
          ),
        ),
    ];
  }
}
