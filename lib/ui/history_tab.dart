part of 'app.dart';

class _HistoryTab extends StatelessWidget {
  const _HistoryTab({required this.home, required this.sessions});
  final _VuseHomeState home;
  final List<LearningSession> sessions;

  @override
  Widget build(BuildContext context) {
    final entries = _historyEntries(sessions);
    final all = home._historyAll;
    final month = _shownMonth(entries);
    return Scaffold(
      appBar: _historyBar(context, month, all),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Column(
          children: [
            _viewSwitch(context, all),
            Expanded(
              child: all
                  ? _allHistory(context, sessions, entries)
                  : _history(context, sessions, entries, month),
            ),
          ],
        ),
      ),
    );
  }

  Widget _viewSwitch(BuildContext context, bool all) {
    final l10n = context.l10n;
    return _page(
      Padding(
        padding: const EdgeInsets.fromLTRB(
          VuseSpace.edge,
          4,
          VuseSpace.edge,
          8,
        ),
        child: SizedBox(
          width: double.infinity,
          child: SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: false,
                icon: const Icon(Icons.calendar_month_outlined),
                label: Text(l10n.historyViewCalendar),
              ),
              ButtonSegment(
                value: true,
                icon: const Icon(Icons.list),
                label: Text(l10n.historyViewAll),
              ),
            ],
            selected: {all},
            onSelectionChanged: (value) => home._showHistoryAll(value.first),
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _historyBar(
    BuildContext context,
    DateTime month,
    bool all,
  ) {
    final l10n = context.l10n;
    return AppBar(
      toolbarHeight: 64,
      titleSpacing: VuseSpace.edge,
      title: Semantics(
        header: true,
        liveRegion: true,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            all ? l10n.navHistory : _monthTitle(context, month),
            maxLines: 1,
            textScaler: MediaQuery.textScalerOf(context)
                .clamp(maxScaleFactor: 1.4),
            style: VuseType.materialTitle.copyWith(color: VuseColors.onSurface),
          ),
        ),
      ),
      actions: [
        if (!all) ...[
          IconButton(
            tooltip: l10n.designHistoryPreviousMonth,
            icon: const Icon(Icons.chevron_left),
            onPressed: () =>
                home._showMonth(DateTime(month.year, month.month - 1)),
          ),
          IconButton(
            tooltip: l10n.designHistoryNextMonth,
            icon: const Icon(Icons.chevron_right),
            onPressed: () =>
                home._showMonth(DateTime(month.year, month.month + 1)),
          ),
        ],
        home._settingsButton(context),
        const SizedBox(width: 4),
      ],
    );
  }

  DateTime _shownMonth(List<_Entry> entries) {
    if (home._month case final month?) return month;
    final current = _monthOf(DateTime.now());
    if (entries.isEmpty || entries.any((e) => _monthOf(e.at) == current)) {
      return current;
    }
    return _monthOf(entries.first.at);
  }

  Widget _history(
    BuildContext context,
    List<LearningSession> sessions,
    List<_Entry> entries,
    DateTime month,
  ) {
    final l10n = context.l10n;
    final inMonth = entries.where((e) => _monthOf(e.at) == month).toList();
    final activity = <int, List<LearningSession>>{};
    for (final entry in inMonth) {
      final worked = activity.putIfAbsent(entry.at.day, () => []);
      if (!worked.contains(entry.session)) worked.add(entry.session);
    }
    final groups = _groupsOf(inMonth);
    final children = _groupWidgets(context, groups, <LearningSession>{});
    return _page(
      ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          _MonthGrid(month: month, activity: activity),
          const SizedBox(height: 12),
          if (sessions.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: VuseSpace.edge),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Notice(l10n.historyEmpty),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => home._select(1),
                    child: Text(l10n.exploreTopics),
                  ),
                ],
              ),
            )
          else if (groups.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: VuseSpace.edge,
                vertical: 12,
              ),
              child: Text(
                l10n.designHistoryMonthEmpty(_monthTitle(context, month)),
                style: VuseType.contentRow.copyWith(
                  color: VuseColors.onSurfaceVariant,
                ),
              ),
            )
          else
            ...children,
        ],
      ),
    );
  }

  List<_Group> _groupsOf(List<_Entry> entries) {
    final groups = <_Group>[];
    for (final entry in entries) {
      final day = DateUtils.dateOnly(entry.at);
      final group = groups
          .where((g) => g.day == day && g.session == entry.session)
          .firstOrNull;
      if (group == null) {
        groups.add(_Group(day, entry.session, [entry]));
      } else {
        group.entries.add(entry);
      }
    }
    return groups;
  }

  List<Widget> _groupWidgets(
    BuildContext context,
    List<_Group> groups,
    Set<LearningSession> offered,
  ) {
    final l10n = context.l10n;
    final children = <Widget>[];
    DateTime? previous;
    for (final group in groups) {
      final revisit =
          group.session.isActive &&
          group.session.reviewIsDue &&
          offered.add(group.session);
      children.add(
        _HistoryGroup(
          date: group.day == previous ? null : _dayTitle(context, group.day),
          session: group.session,
          sentences: [for (final e in group.entries) _sentence(l10n, e)],
          words: [for (final e in group.entries) e.words],
          notes: [for (final e in group.entries) _attemptNote(l10n, e)],
          revisit: revisit,
          onOpen: () => home._open(group.session),
        ),
      );
      previous = group.day;
    }
    return children;
  }

  Widget _allHistory(
    BuildContext context,
    List<LearningSession> sessions,
    List<_Entry> entries,
  ) {
    final l10n = context.l10n;
    if (entries.isEmpty) {
      return _page(
        ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: VuseSpace.edge),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Notice(l10n.historyEmpty),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => home._select(1),
                    child: Text(l10n.exploreTopics),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    final months = <DateTime>[];
    for (final entry in entries) {
      final month = _monthOf(entry.at);
      if (!months.contains(month)) months.add(month);
    }
    final offered = <LearningSession>{};
    final children = <Widget>[];
    for (final month in months) {
      children.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(
            VuseSpace.edge,
            24,
            VuseSpace.edge,
            4,
          ),
          child: Semantics(
            header: true,
            child: Text(
              _monthTitle(context, month),
              style: VuseType.materialTitle.copyWith(
                fontSize: 20,
                color: VuseColors.onSurface,
              ),
            ),
          ),
        ),
      );
      children.addAll(
        _groupWidgets(
          context,
          _groupsOf([
            for (final e in entries)
              if (_monthOf(e.at) == month) e,
          ]),
          offered,
        ),
      );
    }
    return _page(
      ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          _HistorySummary(entries: entries),
          ...children,
        ],
      ),
    );
  }
}

class _HistorySummary extends StatelessWidget {
  const _HistorySummary({required this.entries});
  final List<_Entry> entries;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    int count(AttemptKind kind) => entries.where((e) => e.kind == kind).length;
    final formatter = DateFormat.yMMMd(_locale(context));
    final rows = <(String, String)>[
      (
        l10n.historySummaryMaterials,
        '${{for (final e in entries) e.session.id}.length}',
      ),
      for (final (label, kind) in [
        (l10n.historySummaryExplanations, AttemptKind.explanation),
        (l10n.historySummaryFollowUps, AttemptKind.followUp),
        (l10n.historySummaryRevisions, AttemptKind.revision),
        (l10n.historySummaryTransfers, AttemptKind.transfer),
        (l10n.historySummaryReviews, AttemptKind.delayedReview),
      ])
        if (count(kind) > 0) (label, '${count(kind)}'),
      (l10n.historySummaryFirst, formatter.format(entries.last.at)),
      (l10n.historySummaryLast, formatter.format(entries.first.at)),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(VuseSpace.edge, 4, VuseSpace.edge, 0),
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
        decoration: BoxDecoration(
          color: VuseColors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(VuseRadius.container),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                l10n.historySummaryTitle,
                style: VuseType.materialTitle.copyWith(
                  fontSize: 20,
                  color: VuseColors.onSurface,
                ),
              ),
            ),
            const SizedBox(height: 8),
            for (final (label, value) in rows)
              MergeSemantics(
                key: ValueKey('summary-$label'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          label,
                          style: VuseType.contentRow.copyWith(
                            color: VuseColors.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        value,
                        style: VuseType.contentRow.copyWith(
                          fontWeight: FontWeight.w600,
                          color: VuseColors.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

String _monthTitle(BuildContext context, DateTime month) =>
    month.year == DateTime.now().year
    ? DateFormat.MMMM(_locale(context)).format(month)
    : DateFormat.yMMMM(_locale(context)).format(month);

String _dayTitle(BuildContext context, DateTime day) =>
    DateFormat.MMMMEEEEd(_locale(context)).format(day);

class _Entry {
  const _Entry(this.session, this.at, this.kind, this.words, [this.attempt]);
  final LearningSession session;
  final DateTime at;
  final AttemptKind? kind;
  final String words;
  final LearningAttempt? attempt;
}

String? _attemptNote(AppLocalizations l10n, _Entry entry) {
  final attempt = entry.attempt;
  if (attempt == null) return null;
  final session = entry.session;
  final pending =
      session.stage == SessionStage.awaitingFeedback &&
      identical(attempt, session.attempts.last);
  final notes = [
    if (!attempt.checkedByAi && !pending) l10n.stageSaved,
    if (attempt.checkedBySelf) l10n.historyComparedWithSource,
  ];
  return switch (notes.length) {
    0 => null,
    1 => notes.first,
    _ => l10n.stageWithDate(notes[0], notes[1]),
  };
}

class _Group {
  _Group(this.day, this.session, this.entries);
  final DateTime day;
  final LearningSession session;
  final List<_Entry> entries;
}

List<_Entry> _historyEntries(List<LearningSession> sessions) => [
  for (final session in sessions) ...[
    for (final attempt in session.attempts)
      _Entry(
        session,
        attempt.at.toLocal(),
        attempt.kind,
        attempt.text,
        attempt,
      ),
    if (session.attempts.isEmpty && session.draft.trim().isNotEmpty)
      _Entry(session, session.updatedAt.toLocal(), null, session.draft),
  ],
]..sort((a, b) => b.at.compareTo(a.at));

String _sentence(AppLocalizations l10n, _Entry entry) {
  final title = entry.session.title;
  return switch (entry.kind) {
    null => l10n.designHistoryStarted(title),
    AttemptKind.explanation => l10n.designHistoryExplained(title),
    AttemptKind.followUp => l10n.designHistoryAnswered(title),
    AttemptKind.revision => l10n.designHistoryRevised(title),
    AttemptKind.transfer => l10n.designHistoryApplied(title),
    AttemptKind.delayedReview => l10n.designHistoryRevisited(title),
  };
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({required this.month, required this.activity});

  final DateTime month;
  final Map<int, List<LearningSession>> activity;

  @override
  Widget build(BuildContext context) {
    final material = MaterialLocalizations.of(context);
    final narrow = material.narrowWeekdays;
    final first = material.firstDayOfWeekIndex;
    final scaler = MediaQuery.textScalerOf(context);
    final offset = (DateTime(month.year, month.month).weekday % 7 - first) % 7;
    final days = DateUtils.getDaysInMonth(month.year, month.month);
    final rows = ((offset + days) / 7).ceil();
    final numberHeight = scaler.scale(13) * 1.25;
    final rowHeight = 28 + 4 + numberHeight + 16;
    final today = DateUtils.dateOnly(DateTime.now());
    final formats = (
      number: DateFormat.d(_locale(context)),
      name: DateFormat.MMMMd(_locale(context)),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: VuseSpace.containerMargin,
      ),
      child: CustomPaint(
        painter: _ColumnRules(VuseColors.outlineVariant),
        child: Column(
          children: [
            ExcludeSemantics(
              child: SizedBox(
                height: scaler.scale(13) * 1.4 + 8,
                child: Row(
                  children: [
                    for (var i = 0; i < 7; i++)
                      Expanded(
                        child: Center(
                          child: Text(
                            narrow[(first + i) % 7],
                            style: VuseType.meta.copyWith(
                              color: VuseColors.onSurfaceVariant,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 4),
            for (var row = 0; row < rows; row++)
              SizedBox(
                height: rowHeight,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var column = 0; column < 7; column++)
                      Expanded(
                        child: _dayCell(
                          context,
                          row * 7 + column - offset + 1,
                          days,
                          today,
                          numberHeight,
                          formats,
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _dayCell(
    BuildContext context,
    int day,
    int days,
    DateTime today,
    double numberHeight,
    ({DateFormat number, DateFormat name}) formats,
  ) {
    if (day < 1 || day > days) return const SizedBox.shrink();
    final l10n = context.l10n;
    final date = DateTime(month.year, month.month, day);
    final isToday = date == today;
    final isFuture = date.isAfter(today);
    final accents = VuseAccents.of(context);
    final ink = isToday ? accents.onLit : VuseColors.primary;
    final track = isToday ? null : VuseColors.outline;
    final worked = activity[day] ?? const <LearningSession>[];
    final shown = worked.take(2).toList();
    final Widget? mark;
    if (isFuture && worked.isEmpty) {
      mark = null;
    } else if (worked.isEmpty) {
      mark = Container(
        width: 15,
        height: 15,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: VuseColors.surfaceContainerLow,
        ),
      );
    } else if (shown.length == 1) {
      mark = MaterialGlyph(
        shape: materialShapeFor(shown.first),
        progress: loopProgressFor(shown.first),
        size: 28,
        color: ink,
        trackColor: track,
      );
    } else {
      mark = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < shown.length; i++) ...[
            if (i > 0) const SizedBox(height: 2),
            MaterialGlyph(
              shape: materialShapeFor(shown[i]),
              progress: loopProgressFor(shown[i]),
              size: 13,
              strokeWidth: 1.6,
              color: ink,
              trackColor: track,
            ),
          ],
        ],
      );
    }
    final dayText = formats.name.format(date);
    return Semantics(
      label: l10n.designHistoryDay(
        worked.length,
        isToday ? '${l10n.navToday}, $dayText' : dayText,
      ),
      selected: isToday,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: isToday ? accents.lit : null,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Column(
              children: [
                SizedBox(height: 28, child: Center(child: mark)),
                const SizedBox(height: 4),
                SizedBox(
                  height: numberHeight,
                  child: Center(
                    child: Text(
                      formats.number.format(date),
                      style: VuseType.meta.copyWith(
                        fontSize: 13,
                        height: 1.2,
                        fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
                        color: isToday
                            ? accents.onLit
                            : isFuture
                            ? VuseColors.onSurfaceVariant.withValues(
                                alpha: 0.55,
                              )
                            : VuseColors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ColumnRules extends CustomPainter {
  _ColumnRules(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: 0.5)
      ..strokeWidth = 1;
    for (var i = 1; i < 7; i++) {
      final x = size.width * i / 7;
      canvas.drawLine(Offset(x, 4), Offset(x, size.height - 8), paint);
    }
  }

  @override
  bool shouldRepaint(_ColumnRules oldDelegate) => oldDelegate.color != color;
}

class _HistoryGroup extends StatelessWidget {
  const _HistoryGroup({
    required this.date,
    required this.session,
    required this.sentences,
    required this.words,
    required this.notes,
    required this.revisit,
    required this.onOpen,
  });

  final String? date;
  final LearningSession session;
  final List<String> sentences;
  final List<String> words;
  final List<String?> notes;
  final bool revisit;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final date = this.date;
    final quote = VuseType.content.copyWith(
      fontSize: 15.5,
      height: 1.4,
      color: VuseColors.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (date != null || revisit)
          Padding(
            padding: EdgeInsetsDirectional.only(
              start: VuseSpace.edge,
              end: revisit ? 16 : VuseSpace.edge,
              top: date == null ? 0 : 10,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40),
              child: Row(
                children: [
                  Expanded(
                    child: date == null
                        ? const SizedBox.shrink()
                        : Semantics(
                            header: true,
                            child: Text(
                              date,
                              style: VuseType.content.copyWith(
                                fontSize: 18,
                                height: 1.3,
                                color: VuseColors.onSurfaceVariant,
                              ),
                            ),
                          ),
                  ),
                  if (revisit)
                    TextButton(
                      onPressed: onOpen,
                      child: Text(
                        l10n.designStepRevisit,
                        semanticsLabel: l10n.designHistoryRevisitLabel(
                          session.title,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        MergeSemantics(
          child: Semantics(
            button: true,
            child: InkWell(
              onTap: onOpen,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  VuseSpace.edge,
                  2,
                  VuseSpace.edge,
                  14,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < sentences.length; i++) ...[
                      if (i > 0) const SizedBox(height: 12),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: ContentSentence(
                              sentenceParts(sentences[i], session.title),
                            ),
                          ),
                          if (i == 0) ...[
                            const SizedBox(width: 16),
                            _SessionGlyph(
                              session,
                              size: 32,
                              trackColor: VuseColors.outline,
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l10n.quoted(
                          words[i].trim().replaceAll(RegExp(r'\s+'), ' '),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: quote,
                      ),
                      if (notes[i] case final note?)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Row(
                            children: [
                              Icon(
                                Icons.edit_note,
                                size: 16,
                                color: VuseColors.onSurfaceVariant,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  note,
                                  style: VuseType.meta.copyWith(
                                    color: VuseColors.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
