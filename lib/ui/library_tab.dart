part of 'app.dart';

enum _LibraryFilter { all, inProgress, finished, archived }

const _fabHeight = 56.0;

class _LibraryTab extends StatelessWidget {
  const _LibraryTab({required this.home, required this.sessions});
  final _VuseHomeState home;
  final List<LearningSession> sessions;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: home._homeBar(context, false),
      body: SafeArea(
        top: false,
        bottom: false,
        child: sessions.isEmpty
            ? _empty(context)
            : Column(
                children: [
                  _filters(context),
                  Expanded(child: _library(context)),
                ],
              ),
      ),
      floatingActionButton: _CalmEntrance(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: _fabHeight,
              child: FloatingActionButton(
                heroTag: null,
                tooltip: l10n.libraryCatalog,
                onPressed: home._openCatalog,
                backgroundColor: VuseColors.secondaryContainer,
                foregroundColor: VuseColors.onSecondaryContainer,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(Icons.grid_view_rounded, size: 24),
              ),
            ),
            const SizedBox(width: 12),
            if (_addFitsExtended(context, l10n.designHomeAddMaterial))
              LargeExtendedFab(
                label: l10n.designHomeAddMaterial,
                onPressed: home._addMaterial,
              )
            else
              FloatingActionButton(
                heroTag: null,
                tooltip: l10n.designHomeAddMaterial,
                onPressed: home._addMaterial,
                child: const Icon(Icons.add, size: 24),
              ),
          ],
        ),
      ),
      floatingActionButtonLocation: const InsetEndFloatFabLocation(),
      floatingActionButtonAnimator: FloatingActionButtonAnimator.noAnimation,
    );
  }

  bool _addFitsExtended(BuildContext context, String label) {
    final style = Theme.of(context).floatingActionButtonTheme.extendedTextStyle;
    final painter = TextPainter(
      text: TextSpan(text: label, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final needed = 16 + 24 + 12 + painter.width + 20;
    final room = MediaQuery.sizeOf(context).width - 24 - _fabHeight - 12;
    return needed <= room;
  }

  List<LearningSession> _of(_LibraryFilter filter) => switch (filter) {
    _LibraryFilter.all => [
      for (final s in sessions)
        if (!s.isArchived) s,
    ],
    _LibraryFilter.inProgress => [
      for (final s in sessions)
        if (s.isActive) s,
    ],
    _LibraryFilter.finished => [
      for (final s in sessions)
        if (s.isFinished) s,
    ],
    _LibraryFilter.archived => [
      for (final s in sessions)
        if (s.isArchived) s,
    ],
  };

  Widget _filters(BuildContext context) {
    final l10n = context.l10n;
    String label(_LibraryFilter filter) {
      final count = _of(filter).length;
      return switch (filter) {
        _LibraryFilter.all => '${l10n.libraryFilterAll} ($count)',
        _LibraryFilter.inProgress => '${l10n.libraryInProgress} ($count)',
        _LibraryFilter.finished => '${l10n.libraryFinished} ($count)',
        _LibraryFilter.archived => l10n.libraryArchivedGroup(count),
      };
    }

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: VuseSpace.edge,
        vertical: 8,
      ),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final filter in _LibraryFilter.values)
              FilterChip(
                label: Text(label(filter)),
                selected: home._libraryFilter == filter,
                showCheckmark: false,
                onSelected: (_) => home._setLibraryFilter(filter),
              ),
          ],
        ),
      ),
    );
  }

  Widget _empty(BuildContext context) {
    final l10n = context.l10n;
    return _page(
      SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          VuseSpace.edge,
          48,
          VuseSpace.edge,
          _fabClearance,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ExcludeSemantics(
              child: Center(
                child: MaterialGlyph(shape: GlyphShape.values[1], size: 72),
              ),
            ),
            const SizedBox(height: 24),
            Semantics(
              header: true,
              child: Text(
                l10n.libraryEmptyTitle,
                textAlign: TextAlign.center,
                style: VuseType.materialTitle.copyWith(
                  fontSize: 22,
                  color: VuseColors.onSurface,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              l10n.libraryEmptyBody,
              textAlign: TextAlign.center,
              style: VuseType.contentRow.copyWith(
                color: VuseColors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            Center(
              child: FilledButton.tonal(
                onPressed: home._openCatalog,
                child: Text(l10n.libraryBrowseCatalog),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _libraryRows(
    BuildContext context,
    List<LearningSession> sessions,
    DateTime now,
  ) {
    final l10n = context.l10n;
    return [
      for (var i = 0; i < sessions.length; i++) ...[
        if (i > 0) const _InsetDivider(),
        Row(
          children: [
            Expanded(
              child: _ListRow(
                onTap: () => home._open(sessions[i]),
                onLongPress: () => home._openActions(sessions[i]),
                leading: _SessionGlyph(sessions[i]),
                trailing: home._pinMark(context, sessions[i]),
                child: _MaterialText(
                  title: sessions[i].title,
                  state: _stateWords(context, sessions[i]),
                  when: _when(context, sessions[i].updatedAt, now),
                ),
              ),
            ),
            IconButton(
              tooltip: l10n.libraryMoreFor(sessions[i].title),
              icon: const Icon(Icons.more_vert),
              onPressed: () => home._openActions(sessions[i]),
            ),
            const SizedBox(width: 4),
          ],
        ),
      ],
    ];
  }

  Widget _library(BuildContext context) {
    final l10n = context.l10n;
    final now = DateTime.now();
    final filter = home._libraryFilter;
    final shown = _of(filter);
    final progress = shown.where((s) => s.isActive).toList();
    final finished = shown.where((s) => s.isFinished).toList();
    return _page(
      ListView(
        padding: const EdgeInsets.only(top: 4, bottom: _fabClearance),
        children: [
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: VuseSpace.edge,
                vertical: 24,
              ),
              child: Text(
                l10n.libraryFilterEmpty,
                style: VuseType.contentRow.copyWith(
                  color: VuseColors.onSurfaceVariant,
                ),
              ),
            )
          else if (filter == _LibraryFilter.all) ...[
            if (progress.isNotEmpty) ...[
              _Section(l10n.libraryInProgress, top: 8),
              ..._libraryRows(context, progress, now),
            ],
            if (finished.isNotEmpty) ...[
              _Section(l10n.libraryFinished, top: progress.isEmpty ? 8 : 32),
              ..._libraryRows(context, finished, now),
            ],
          ] else
            ..._libraryRows(context, shown, now),
        ],
      ),
    );
  }
}

class _CalmEntrance extends StatefulWidget {
  const _CalmEntrance({required this.child});
  final Widget child;

  @override
  State<_CalmEntrance> createState() => _CalmEntranceState();
}

class _CalmEntranceState extends State<_CalmEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _curve,
    child: widget.child,
    builder: (context, child) => Opacity(
      opacity: _curve.value,
      child: Transform.translate(
        offset: Offset(0, 8 * (1 - _curve.value)),
        child: child,
      ),
    ),
  );
}
