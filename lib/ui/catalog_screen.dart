part of 'app.dart';

const _filterAll = 'all';
const _filterYours = 'yours';
const _filterStarter = 'starter';

String _wikiCategoryLabel(AppLocalizations l10n, String key) => switch (key) {
  'people' => l10n.catalogCatPeople,
  'history' => l10n.catalogCatHistory,
  'geography' => l10n.catalogCatGeography,
  'arts' => l10n.catalogCatArts,
  'life' => l10n.catalogCatLife,
  'philosophy' => l10n.catalogCatPhilosophy,
  'society' => l10n.catalogCatSociety,
  'health' => l10n.catalogCatHealth,
  'science' => l10n.catalogCatScience,
  'technology' => l10n.catalogCatTechnology,
  'mathematics' => l10n.catalogCatMathematics,
  _ => key,
};

sealed class _CatalogEntry {
  const _CatalogEntry();
}

class _HeaderEntry extends _CatalogEntry {
  const _HeaderEntry(this.text);
  final String text;
}

class _NoticeEntry extends _CatalogEntry {
  const _NoticeEntry(this.text);
  final String text;
}

class _RemoveEntry extends _CatalogEntry {
  const _RemoveEntry();
}

class _RowEntry extends _CatalogEntry {
  const _RowEntry({
    required this.key,
    required this.title,
    required this.subtitle,
    required this.shape,
    required this.started,
    required this.first,
    this.prepared,
    this.imported,
    this.wiki,
  });
  final String key;
  final String title;
  final String subtitle;
  final int shape;
  final bool started;
  final bool first;
  final PreparedTopic? prepared;
  final ImportedTopic? imported;
  final WikiTopic? wiki;
}

class _CatalogScreen extends StatefulWidget {
  const _CatalogScreen({required this.home});
  final _VuseHomeState home;

  @override
  State<_CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<_CatalogScreen> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  String _query = '';
  String _filter = _filterAll;
  String? _language;
  List<WikiTopic> _wiki = const [];
  bool _wikiLoaded = false;
  List<ImportedTopic> _imported = const [];
  String? _loadingKey;

  VuseHome get _widget => widget.home.widget;

  @override
  void initState() {
    super.initState();
    _loadImported();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final language = context.languageCode;
    if (language == _language) return;
    _language = language;
    loadWikiCatalog(language).then(
      (topics) {
        if (mounted && _language == language) {
          setState(() {
            _wiki = topics;
            _wikiLoaded = true;
          });
        }
      },
      onError: (_) {
        if (mounted) setState(() => _wikiLoaded = true);
      },
    );
  }

  Future<void> _loadImported() async {
    try {
      final topics = await loadImportedTopics(widget.home._store);
      if (mounted) setState(() => _imported = topics);
    } catch (_) {}
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _setFilter(String filter) {
    if (_filter == filter) return;
    setState(() => _filter = filter);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  bool _startedWith(bool Function(LearningSession s) test) =>
      [...?widget.home._sessions].any(test);

  Future<void> _pick(PreparedTopic topic) async {
    await widget.home._start(topic);
    if (mounted) setState(() {});
  }

  PreparedTopic _fromImported(AppLocalizations l10n, ImportedTopic topic) =>
      PreparedTopic(
        id: 'own',
        title: topic.title,
        category: topic.category,
        question: topic.question.isEmpty
            ? l10n.catalogTopicQuestion(topic.title)
            : topic.question,
        source: topic.text,
        sourceLabel: l10n.yourMaterial,
        sourceUrl: topic.url,
        transferQuestion: l10n.ownTransferQuestion,
      );

  Future<void> _openWiki(WikiTopic topic) async {
    if (!mounted || _loadingKey != null) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _loadingKey = topic.id);
    WikiArticle? article;
    WikiProblem? problem;
    try {
      article = await _widget.wikiSource.fetch(topic);
    } on WikiException catch (error) {
      problem = error.problem;
    } catch (_) {
      problem = WikiProblem.unavailable;
    }
    if (!mounted) return;
    setState(() => _loadingKey = null);
    final l10n = context.l10n;
    if (article == null) {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text(switch (problem) {
            WikiProblem.offline => l10n.catalogWikiOffline,
            WikiProblem.busy => l10n.catalogWikiBusy,
            WikiProblem.tooShort => l10n.catalogWikiTooShort,
            _ => l10n.catalogWikiUnavailable,
          }),
          action: problem == WikiProblem.tooShort
              ? null
              : SnackBarAction(
                  label: l10n.catalogRetry,
                  onPressed: () {
                    if (mounted) _openWiki(topic);
                  },
                ),
        ),
      );
      return;
    }
    await _pick(
      PreparedTopic(
        id: 'wiki-${topic.id}',
        title: topic.displayTitle,
        category: _wikiCategoryLabel(l10n, topic.category),
        question: l10n.catalogTopicQuestion(topic.displayTitle),
        source: article.text,
        sourceLabel: l10n.catalogWikiLabel(topic.title),
        sourceUrl: topic.url,
        transferQuestion: l10n.ownTransferQuestion,
      ),
    );
  }

  Future<void> _import() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final go = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => const _ImportSheet(),
    );
    if (go != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    void say(String text) {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(content: Text(text)));
    }

    final ImportedText? file;
    try {
      file = await _widget.topicImport.pick();
    } on TextImportException catch (error) {
      say(switch (error.problem) {
        TextImportProblem.tooLarge => l10n.materialImportTooLarge,
        TextImportProblem.notText => l10n.materialImportNotText,
        TextImportProblem.unreadable => l10n.materialImportUnreadable,
      });
      return;
    }
    if (file == null || !mounted) return;
    final result = parseTopicFile(
      file,
      questionKeys: [l10n.catalogImportKeyQuestion],
      linkKeys: [l10n.catalogImportKeySource],
    );
    if (result.topics.isEmpty) {
      say(l10n.catalogImportNone);
      return;
    }
    final merged = mergeImportedTopics(_imported, result.topics);
    if (merged.length == _imported.length) {
      say(
        _imported.length >= importedTopicsMax
            ? l10n.catalogImportFull(importedTopicsMax)
            : l10n.catalogImportDuplicates,
      );
      return;
    }
    try {
      await saveImportedTopics(widget.home._store, merged);
    } catch (_) {
      say(l10n.sessionSaveFailed);
      return;
    }
    if (!mounted) return;
    final added = merged.length - _imported.length;
    setState(() {
      _imported = merged;
      _filter = _filterYours;
      _query = '';
      _search.clear();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    say(
      [
        l10n.catalogImported(added),
        if (result.skipped > 0) l10n.catalogImportSkipped(result.skipped),
      ].join(' '),
    );
  }

  Future<void> _removeImported() async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.catalogRemoveTitle),
        content: Text(l10n.catalogRemoveBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.catalogRemove),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await saveImportedTopics(widget.home._store, const []);
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.sessionSaveFailed)));
      return;
    }
    if (mounted) setState(() => _imported = const []);
  }

  List<_CatalogEntry> _entries(AppLocalizations l10n) {
    final needle = _query.trim().toLowerCase();
    bool matches(String title, String category) =>
        needle.isEmpty ||
        title.toLowerCase().contains(needle) ||
        category.toLowerCase().contains(needle);
    final entries = <_CatalogEntry>[];
    var shape = 0;

    void group(String header, List<_RowEntry Function(bool first)> rows) {
      if (rows.isEmpty) return;
      entries.add(_HeaderEntry(header));
      for (final (i, row) in rows.indexed) {
        entries.add(row(i == 0));
      }
    }

    if (_filter == _filterAll || _filter == _filterYours) {
      final byCategory = <String, List<ImportedTopic>>{};
      for (final topic in _imported) {
        final category = topic.category.isEmpty
            ? l10n.catalogYours
            : topic.category;
        if (matches(topic.title, category)) {
          byCategory.putIfAbsent(category, () => []).add(topic);
        }
      }
      for (final MapEntry(key: category, value: topics) in byCategory.entries) {
        group(category, [
          for (final topic in topics)
            (first) {
              final started = _startedWith(
                (s) => s.title == topic.title && s.source == topic.text,
              );
              return _RowEntry(
                key: 'own-${topic.key.hashCode}',
                title: topic.title,
                subtitle: started ? l10n.catalogStarted : l10n.yourMaterial,
                shape: shape++,
                started: started,
                first: first,
                imported: topic,
              );
            },
        ]);
      }
      if (_filter == _filterYours && _imported.isNotEmpty) {
        entries.add(const _RemoveEntry());
      }
    }

    if (_filter == _filterAll || _filter == _filterStarter) {
      final topics = preparedTopicsFor(context.languageCode);
      group(l10n.catalogStarter, [
        for (final topic in topics)
          if (matches(topic.title, topic.category))
            (first) {
              final started = _startedWith(
                (s) => s.title == topic.title && s.source == topic.source,
              );
              return _RowEntry(
                key: 'starter-${topic.id}',
                title: topic.title,
                subtitle: started ? l10n.catalogStarted : topic.sourceLabel,
                shape: shape++,
                started: started,
                first: first,
                prepared: topic,
              );
            },
      ]);
    }

    final categories = _filter == _filterAll
        ? wikiCategories
        : wikiCategories.contains(_filter)
        ? [_filter]
        : const <String>[];
    var noticed = false;
    for (final category in categories) {
      final label = _wikiCategoryLabel(l10n, category);
      final rows = [
        for (final topic in _wiki)
          if (topic.category == category && matches(topic.displayTitle, label))
            topic,
      ];
      if (rows.isEmpty) continue;
      if (!noticed) {
        entries.add(
          _NoticeEntry(
            '${l10n.catalogWikiNotice}\n'
            'creativecommons.org/licenses/by-sa/4.0',
          ),
        );
        noticed = true;
      }
      group(label, [
        for (final topic in rows)
          (first) {
            final started = _startedWith(
              (s) => s.sourceUrl == topic.url && s.title == topic.displayTitle,
            );
            return _RowEntry(
              key: 'wiki-${topic.id}',
              title: topic.displayTitle,
              subtitle: started ? l10n.catalogStarted : l10n.catalogWikiRow,
              shape: shape++,
              started: started,
              first: first,
              wiki: topic,
            );
          },
      ]);
    }
    return entries;
  }

  Widget _filters(AppLocalizations l10n) {
    final filters = [
      (_filterAll, l10n.catalogAll),
      (_filterYours, l10n.catalogYours),
      (_filterStarter, l10n.catalogStarter),
      for (final category in wikiCategories)
        (category, _wikiCategoryLabel(l10n, category)),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: VuseSpace.edge),
      child: Row(
        children: [
          for (final (i, (key, label)) in filters.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            FilterChip(
              label: Text(label),
              selected: _filter == key,
              showCheckmark: false,
              onSelected: (_) => _setFilter(key),
            ),
          ],
        ],
      ),
    );
  }

  InputBorder _pill([Color? color]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(24),
    borderSide: color == null
        ? BorderSide.none
        : BorderSide(color: color, width: 1.5),
  );

  Widget _searchField(BuildContext context, AppLocalizations l10n) => Padding(
    padding: const EdgeInsets.fromLTRB(VuseSpace.edge, 4, VuseSpace.edge, 8),
    child: TextField(
      controller: _search,
      textInputAction: TextInputAction.search,
      style: vuseFieldText,
      onChanged: (value) => setState(() => _query = value),
      textAlignVertical: TextAlignVertical.center,
      decoration: InputDecoration(
        hintText: l10n.catalogSearchHint,
        hintStyle: vuseFieldText.copyWith(color: VuseColors.onSurfaceVariant),
        isDense: true,
        filled: true,
        fillColor: VuseColors.surfaceContainer,
        contentPadding: const EdgeInsetsDirectional.fromSTEB(0, 12, 16, 12),
        prefixIcon: const Icon(Icons.search),
        prefixIconConstraints: const BoxConstraints(
          minWidth: 52,
          minHeight: 48,
        ),
        suffixIconConstraints: const BoxConstraints(
          minWidth: 48,
          minHeight: 48,
        ),
        border: _pill(),
        enabledBorder: _pill(),
        focusedBorder: _pill(Theme.of(context).colorScheme.primary),
        suffixIcon: _query.isEmpty
            ? null
            : IconButton(
                tooltip: MaterialLocalizations.of(context).clearButtonTooltip,
                icon: const Icon(Icons.close),
                onPressed: () {
                  _search.clear();
                  setState(() => _query = '');
                },
              ),
      ),
    ),
  );

  Widget _quiet(String text, {bool live = false}) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: VuseSpace.edge,
      vertical: 24,
    ),
    child: Semantics(
      liveRegion: live,
      child: Text(
        text,
        style: VuseType.contentRow.copyWith(color: VuseColors.onSurfaceVariant),
      ),
    ),
  );

  Widget _entry(BuildContext context, _CatalogEntry entry) {
    final l10n = context.l10n;
    return switch (entry) {
      _HeaderEntry(:final text) => _Section(text, top: 16),
      _NoticeEntry(:final text) => Padding(
        padding: const EdgeInsets.fromLTRB(
          VuseSpace.edge,
          16,
          VuseSpace.edge,
          0,
        ),
        child: Text(
          text,
          style: VuseType.meta.copyWith(color: VuseColors.onSurfaceVariant),
        ),
      ),
      _RemoveEntry() => Padding(
        padding: const EdgeInsets.fromLTRB(
          VuseSpace.edge,
          16,
          VuseSpace.edge,
          0,
        ),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: _removeImported,
            icon: const Icon(Icons.delete_outline),
            label: Text(l10n.catalogRemoveImported),
          ),
        ),
      ),
      _RowEntry() => _row(entry, l10n),
    };
  }

  Widget _row(_RowEntry entry, AppLocalizations l10n) {
    final loading = _loadingKey != null && entry.wiki?.id == _loadingKey;
    final row = _ListRow(
      onTap: () {
        FocusManager.instance.primaryFocus?.unfocus();
        if (entry.wiki case final wiki?) {
          _openWiki(wiki);
        } else if (entry.prepared case final prepared?) {
          _pick(prepared);
        } else if (entry.imported case final imported?) {
          _pick(_fromImported(l10n, imported));
        }
      },
      leading: ExcludeSemantics(
        child: MaterialGlyph(
          shape:
              GlyphShape.values[(entry.shape + 4) % GlyphShape.values.length],
          size: _rowGlyph,
        ),
      ),
      trailing: loading
          ? Semantics(
              label: l10n.catalogLoading,
              liveRegion: true,
              child: const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : entry.started
          ? Icon(Icons.check_circle, size: 20, color: VuseColors.primary)
          : null,
      child: _MaterialText(title: entry.title, when: entry.subtitle),
    );
    return entry.first
        ? row
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [const _InsetDivider(), row],
          );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final entries = _entries(l10n);
    final hasRows = entries.any((e) => e is _RowEntry);
    final Widget empty = _filter == _filterYours && _imported.isEmpty
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _quiet(l10n.catalogYoursEmpty),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: VuseSpace.edge),
                child: FilledButton.tonalIcon(
                  onPressed: _import,
                  icon: const Icon(Icons.upload_file_outlined),
                  label: Text(l10n.catalogImport),
                ),
              ),
            ],
          )
        : !_wikiLoaded && _filter != _filterYours && _filter != _filterStarter
        ? Padding(
            padding: const EdgeInsets.all(32),
            child: Center(
              child: Semantics(
                label: l10n.catalogLoading,
                child: const CircularProgressIndicator(),
              ),
            ),
          )
        : _quiet(l10n.catalogNoMatch, live: true);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.libraryCatalog),
        actions: [
          IconButton(
            tooltip: l10n.catalogImport,
            icon: const Icon(Icons.upload_file_outlined),
            onPressed: _import,
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: _page(
          Column(
            children: [
              _searchField(context, l10n),
              _filters(l10n),
              const SizedBox(height: 4),
              Expanded(
                child: hasRows
                    ? ListView.builder(
                        controller: _scroll,
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.only(bottom: 32),
                        itemCount: entries.length,
                        itemBuilder: (context, i) =>
                            _entry(context, entries[i]),
                      )
                    : ListView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        children: [empty],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ImportSheet extends StatelessWidget {
  const _ImportSheet();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(VuseSpace.edge, 0, VuseSpace.edge, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            header: true,
            child: Text(
              l10n.catalogImport,
              style: VuseType.materialTitle.copyWith(
                fontSize: 22,
                color: VuseColors.onSurface,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            l10n.catalogImportBody,
            style: VuseType.contentRow.copyWith(color: VuseColors.onSurface),
          ),
          const SizedBox(height: 16),
          DecoratedBox(
            decoration: BoxDecoration(
              color: VuseColors.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                l10n.catalogImportExample,
                style: VuseType.meta.copyWith(
                  fontFamily: 'monospace',
                  height: 1.5,
                  color: VuseColors.onSurface,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            l10n.catalogImportHint,
            style: VuseType.meta.copyWith(color: VuseColors.onSurfaceVariant),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 56)),
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.folder_open_outlined),
            label: Text(l10n.catalogImportChoose),
          ),
        ],
      ),
    );
  }
}
