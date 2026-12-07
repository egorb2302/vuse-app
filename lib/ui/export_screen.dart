import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:share_plus/share_plus.dart';

import '../data/markdown_export.dart';
import '../domain/learning_session.dart';
import 'components.dart';
import 'design.dart';
import 'l10n.dart';
import 'self_check_screen.dart';
import 'session_sheets.dart';

typedef ShareText = Future<void> Function(
  String text,
  String subject,
  Rect? origin,
);

Future<void> shareTextWithSystem(
  String text,
  String subject,
  Rect? origin,
) async {
  await SharePlus.instance.share(
    ShareParams(text: text, subject: subject, sharePositionOrigin: origin),
  );
}

MarkdownLabels markdownLabelsFor(AppLocalizations l10n) => MarkdownLabels(
  goal: l10n.questionLabel,
  source: l10n.selfCheckSource,
  attempt: (kind) => attemptLabel(l10n, kind),
  heading: (label, date) => l10n.stageWithDate(label, date),
  checked: l10n.designFeedbackChecked,
  finding: (kind) => findingKindLabel(l10n, findingKindFor(kind)),
  youWrote: l10n.youWrote,
  sourceSays: l10n.designFeedbackSourceSays,
  quoted: l10n.quoted,
  dispute: (mark) => l10n.disputeMarked(disputeWord(l10n, mark)),
  savedWithoutCheck: l10n.stageSaved,
  notCheckedYet: l10n.designSessionNotChecked,
  comparison: l10n.sessionYourComparison,
  count: (mark, count) => switch (mark) {
    SelfMark.covered => l10n.sessionCoveredCount(count),
    SelfMark.missed => l10n.sessionMissedCount(count),
    SelfMark.different => l10n.sessionDifferentCount(count),
  },
  selfMark: (mark) => selfMarkWord(l10n, mark),
  note: l10n.markdownNote,
  review: l10n.revisitOn,
);

String markdownFor(BuildContext context, LearningSession session) {
  final locale = Localizations.localeOf(context).toString();
  return sessionMarkdown(
    session,
    markdownLabelsFor(context.l10n),
    date: (value) => DateFormat.yMMMd(locale).format(value.toLocal()),
  );
}

class ExportScreen extends StatefulWidget {
  const ExportScreen({
    super.key,
    required this.session,
    this.share = shareTextWithSystem,
  });

  final LearningSession session;
  final ShareText share;

  @override
  State<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends State<ExportScreen> {
  bool _sharing = false;
  bool _failed = false;

  Future<void> _share(String text) async {
    if (_sharing) return;
    final box = context.findRenderObject() as RenderBox?;
    final origin = box == null || !box.hasSize
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    setState(() {
      _sharing = true;
      _failed = false;
    });
    var failed = false;
    try {
      await widget.share(text, widget.session.title, origin);
    } catch (_) {
      failed = true;
    }
    if (!mounted) return;
    setState(() {
      _sharing = false;
      _failed = failed;
    });
  }

  Future<void> _copy(String text) async {
    final messenger = ScaffoldMessenger.of(context);
    final copied = context.l10n.exportCopied;
    await Clipboard.setData(ClipboardData(text: text));
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(copied)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    final markdown = markdownFor(context, widget.session);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 4,
        title: Text(
          l10n.sessionShareMarkdown,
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
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: VuseSpace.edge - VuseSpace.containerMargin,
              ),
              child: Text(
                l10n.exportMarkdownBody,
                style: text.bodyMedium!.copyWith(
                  color: VuseColors.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Material(
              color: VuseColors.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(VuseRadius.card),
              ),
              child: Padding(
                padding: const EdgeInsets.all(VuseSpace.containerPadding),
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: SelectableText(
                    markdown,
                    key: const Key('markdown-preview'),
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13.5,
                      height: 1.5,
                      color: VuseColors.onSurface,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            VuseSpace.containerMargin,
            8,
            VuseSpace.containerMargin,
            12,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_failed) ...[
                Semantics(
                  liveRegion: true,
                  container: true,
                  child: Notice(l10n.exportShareFailed, error: true),
                ),
                const SizedBox(height: 10),
              ],
              XLButton(
                key: const Key('markdown-share'),
                label: l10n.exportShare,
                icon: Icons.ios_share,
                height: keyboard ? 56 : 72,
                onPressed: _sharing ? null : () => _share(markdown),
              ),
              const SizedBox(height: 4),
              Center(
                child: TextButton.icon(
                  key: const Key('markdown-copy'),
                  onPressed: () => _copy(markdown),
                  icon: const Icon(Icons.content_copy, size: 20),
                  label: Text(l10n.exportCopy),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
