import 'package:flutter/material.dart';

import '../domain/learning_session.dart';
import 'design.dart';
import 'l10n.dart';

DateTime revisitDay(int days, [DateTime? from]) {
  final now = from ?? DateTime.now();
  return DateTime(now.year, now.month, now.day + days);
}

Future<DateTime?> showRevisitSheet(
  BuildContext context, {
  DateTime? current,
}) async {
  final choice = await showModalBottomSheet<int>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => const _RevisitSheet(),
  );
  if (choice == null || !context.mounted) return null;
  if (choice == 0) return DateTime.now();
  if (choice > 0) return revisitDay(choice);
  final first = revisitDay(1);
  final today = revisitDay(0);
  final last = DateTime(today.year + 1, today.month, today.day);
  final planned = current?.toLocal();
  var initial = planned == null
      ? first
      : DateTime(planned.year, planned.month, planned.day);
  if (initial.isBefore(first) || initial.isAfter(last)) initial = first;
  final picked = await showDatePicker(
    context: context,
    firstDate: first,
    lastDate: last,
    initialDate: initial,
  );
  if (picked == null) return null;
  return DateTime(picked.year, picked.month, picked.day);
}

class _RevisitSheet extends StatelessWidget {
  const _RevisitSheet();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    Widget option(int value, IconData icon, String label) => ListTile(
      leading: Icon(icon, color: VuseColors.primary),
      title: Text(label, style: text.titleMedium),
      subtitle: value >= 0
          ? Text(
              shortDate(context, revisitDay(value)),
              style: VuseType.meta.copyWith(color: VuseColors.onSurfaceVariant),
            )
          : null,
      contentPadding: const EdgeInsetsDirectional.fromSTEB(24, 0, 20, 0),
      minTileHeight: 56,
      onTap: () => Navigator.pop(context, value),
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
              child: Text(l10n.revisitSheetTitle, style: text.titleLarge),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Text(
              l10n.revisitSheetBody,
              style: text.bodyMedium!.copyWith(
                color: VuseColors.onSurfaceVariant,
              ),
            ),
          ),
          option(0, Icons.today_outlined, l10n.revisitToday),
          option(1, Icons.event_outlined, l10n.revisitTomorrow),
          option(2, Icons.date_range_outlined, l10n.revisitInTwoDays),
          option(7, Icons.calendar_month_outlined, l10n.revisitInAWeek),
          option(-1, Icons.edit_calendar_outlined, l10n.revisitPickDate),
        ],
      ),
    );
  }
}

String nextStepLabel(AppLocalizations l10n, SessionStage stage) =>
    switch (stage) {
      SessionStage.explaining => l10n.nextExplainAgain,
      SessionStage.followUp => l10n.nextFollowUp,
      SessionStage.revision => l10n.nextRevise,
      SessionStage.transfer => l10n.continueNewExample,
      _ => l10n.stageComplete,
    };

String nextStepBody(AppLocalizations l10n, SessionStage stage) =>
    switch (stage) {
      SessionStage.explaining => l10n.nextExplainAgainBody,
      SessionStage.followUp => l10n.nextFollowUpBody,
      SessionStage.revision => l10n.nextReviseBody,
      SessionStage.transfer => l10n.nextTransferBody,
      _ => l10n.nextDoneBody,
    };

IconData nextStepIcon(SessionStage stage) => switch (stage) {
  SessionStage.explaining => Icons.restart_alt,
  SessionStage.followUp => Icons.question_answer_outlined,
  SessionStage.revision => Icons.edit_outlined,
  SessionStage.transfer => Icons.alt_route,
  _ => Icons.done,
};

Future<SessionStage?> showNextStepSheet(
  BuildContext context, {
  required List<SessionStage> choices,
}) => showModalBottomSheet<SessionStage>(
  context: context,
  useSafeArea: true,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (context) => _NextStepSheet(choices: choices),
);

class _NextStepSheet extends StatelessWidget {
  const _NextStepSheet({required this.choices});

  final List<SessionStage> choices;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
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
              child: Text(l10n.sessionChooseStep, style: text.titleLarge),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Text(
              l10n.sessionChooseStepBody,
              style: text.bodyMedium!.copyWith(
                color: VuseColors.onSurfaceVariant,
              ),
            ),
          ),
          for (final stage in choices)
            ListTile(
              key: Key('next-${stage.name}'),
              leading: Icon(nextStepIcon(stage), color: VuseColors.primary),
              title: Text(nextStepLabel(l10n, stage), style: text.titleMedium),
              subtitle: Text(
                nextStepBody(l10n, stage),
                style: VuseType.meta.copyWith(
                  color: VuseColors.onSurfaceVariant,
                ),
              ),
              contentPadding: const EdgeInsetsDirectional.fromSTEB(
                24,
                0,
                20,
                0,
              ),
              minTileHeight: 56,
              onTap: () => Navigator.pop(context, stage),
            ),
        ],
      ),
    );
  }
}

String disputeWord(AppLocalizations l10n, DisputeMark mark) => switch (mark) {
  DisputeMark.disagree => l10n.disputeDisagree,
  DisputeMark.unclear => l10n.disputeUnclear,
};

enum DisputeChoice { disagree, unclear, clear }

Future<DisputeChoice?> showDisputeSheet(
  BuildContext context, {
  required String quote,
  DisputeMark? current,
}) => showModalBottomSheet<DisputeChoice>(
  context: context,
  useSafeArea: true,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (context) => _DisputeSheet(quote: quote, current: current),
);

class _DisputeSheet extends StatelessWidget {
  const _DisputeSheet({required this.quote, required this.current});

  final String quote;
  final DisputeMark? current;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    Widget option(
      DisputeChoice choice,
      IconData icon,
      String label,
      bool selected,
    ) => ListTile(
      leading: Icon(icon, color: VuseColors.primary),
      title: Text(label, style: text.titleMedium),
      trailing: selected ? Icon(Icons.check, color: VuseColors.primary) : null,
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
              child: Text(l10n.disputeSheetTitle, style: text.titleLarge),
            ),
          ),
          if (quote.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                l10n.quoted(quote),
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
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Text(
              l10n.disputePrivate,
              style: VuseType.meta.copyWith(color: VuseColors.onSurfaceVariant),
            ),
          ),
          option(
            DisputeChoice.disagree,
            Icons.thumb_down_off_alt_outlined,
            l10n.disputeDisagree,
            current == DisputeMark.disagree,
          ),
          option(
            DisputeChoice.unclear,
            Icons.help_outline,
            l10n.disputeUnclear,
            current == DisputeMark.unclear,
          ),
          if (current != null)
            option(DisputeChoice.clear, Icons.clear, l10n.disputeClear, false),
        ],
      ),
    );
  }
}

Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required List<String> body,
  required String action,
  bool destructive = false,
}) async {
  final l10n = context.l10n;
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < body.length; i++) ...[
              if (i > 0) const SizedBox(height: 12),
              Text(body[i]),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n.cancel),
        ),
        TextButton(
          style: destructive
              ? TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                )
              : null,
          onPressed: () => Navigator.pop(context, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return result ?? false;
}

Future<bool> confirmDeleteSession(BuildContext context) {
  final l10n = context.l10n;
  return _confirm(
    context,
    title: l10n.deleteSessionTitle,
    body: [l10n.deleteSessionBody],
    action: l10n.deleteAction,
    destructive: true,
  );
}

Future<bool> confirmStopRevisiting(
  BuildContext context, {
  required bool draft,
}) {
  final l10n = context.l10n;
  return _confirm(
    context,
    title: l10n.stopRevisitingTitle,
    body: [l10n.stopRevisitingBody, if (draft) l10n.stopRevisitingDraft],
    action: l10n.sessionStopRevisiting,
  );
}
