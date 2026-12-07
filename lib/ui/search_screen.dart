import 'dart:async';

import 'package:flutter/material.dart';

import '../data/session_store.dart';
import '../domain/learning_session.dart';
import 'components.dart';
import 'design.dart';
import 'l10n.dart';

const searchDebounce = Duration(milliseconds: 200);
const _before = 30;
const _after = 70;

enum SearchField { title, answers, draft, summary, goal, source }

class SearchHit {
  const SearchHit({
    required this.session,
    required this.field,
    required this.before,
    required this.match,
    required this.after,
  });

  final LearningSession session;
  final SearchField field;
  final String before;
  final String match;
  final String after;

  String get snippet => '$before$match$after';
}

String _tidy(String value) => value.replaceAll(RegExp(r'\s+'), ' ').trim();

String normalizeQuery(String value) => _tidy(value).toLowerCase();

SearchHit? searchSession(LearningSession session, String query) {
  final needle = normalizeQuery(query);
  if (needle.isEmpty) return null;
  final fields = <(SearchField, String)>[
    (SearchField.title, session.title),
    for (final attempt in session.attempts) (SearchField.answers, attempt.text),
    (SearchField.draft, session.draft),
    for (final attempt in session.attempts)
      if (attempt.feedback?['summary'] case final String summary)
        (SearchField.summary, summary),
    (SearchField.goal, session.goal),
    (SearchField.source, session.source),
  ];
  for (final field in SearchField.values) {
    for (final (kind, raw) in fields) {
      if (kind != field) continue;
      final hit = _snippet(session, kind, raw, needle);
      if (hit != null) return hit;
    }
  }
  return null;
}

SearchHit? _snippet(
  LearningSession session,
  SearchField field,
  String raw,
  String needle,
) {
  var text = _tidy(raw);
  final lower = text.toLowerCase();
  final at = lower.indexOf(needle);
  if (at < 0) return null;
  if (lower.length != text.length) text = lower;
  final whole = field == SearchField.title;
  bool low(int i) {
    final unit = text.codeUnitAt(i);
    return unit >= 0xdc00 && unit <= 0xdfff;
  }

  var from = whole || at <= _before ? 0 : at - _before;
  if (from > 0 && low(from)) from--;
  var to = whole || at + needle.length + _after >= text.length
      ? text.length
      : at + needle.length + _after;
  if (to < text.length && low(to)) to++;
  return SearchHit(
    session: session,
    field: field,
    before: '${from > 0 ? '…' : ''}${text.substring(from, at)}',
    match: text.substring(at, at + needle.length),
    after:
        '${text.substring(at + needle.length, to)}${to < text.length ? '…' : ''}',
  );
}

class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    required this.store,
    required this.onOpen,
    required this.stateWords,
  });

  final SessionRepository store;
  final void Function(LearningSession session) onOpen;
  final String Function(BuildContext context, LearningSession session)
  stateWords;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  Timer? _timer;
  List<LearningSession>? _sessions;
  bool _failed = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final sessions = await widget.store.all();
      sessions.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      if (mounted) setState(() => _sessions = sessions);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _changed(String value) {
    _timer?.cancel();
    if (value.trim().isEmpty) {
      setState(() => _query = '');
      return;
    }
    _timer = Timer(searchDebounce, () {
      if (mounted) setState(() => _query = value);
    });
  }

  void _clear() {
    _timer?.cancel();
    _controller.clear();
    setState(() => _query = '');
  }

  void _open(LearningSession session) {
    Navigator.of(context).pop();
    widget.onOpen(session);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 64,
        titleSpacing: 0,
        title: TextField(
          controller: _controller,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onChanged: _changed,
          style: VuseType.contentRow.copyWith(color: VuseColors.onSurface),
          decoration: InputDecoration(
            hintText: l10n.searchFieldHint,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
          ),
        ),
        actions: [
          ListenableBuilder(
            listenable: _controller,
            builder: (context, _) => _controller.text.isEmpty
                ? const SizedBox(width: 12)
                : Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: IconButton(
                      tooltip: l10n.searchClear,
                      icon: const Icon(Icons.close),
                      onPressed: _clear,
                    ),
                  ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: _body(context),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final l10n = context.l10n;
    final sessions = _sessions;
    if (_failed) {
      return PageBody(
        children: [
          Notice(
            l10n.libraryLoadFailed,
            error: true,
            action: TextButton(onPressed: _load, child: Text(l10n.tryAgain)),
          ),
        ],
      );
    }
    if (sessions == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (normalizeQuery(_query).isEmpty) {
      return _message(l10n.searchPrompt);
    }
    final hits = [
      for (final session in sessions) ?searchSession(session, _query),
    ];
    if (hits.isEmpty) return _message(l10n.searchNoResults, live: true);
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: hits.length,
      separatorBuilder: (_, _) =>
          const Divider(indent: VuseSpace.edge, endIndent: VuseSpace.edge),
      itemBuilder: (context, index) => _ResultRow(
        hit: hits[index],
        state: widget.stateWords(context, hits[index].session),
        onTap: () => _open(hits[index].session),
      ),
    );
  }

  Widget _message(String text, {bool live = false}) => Padding(
    padding: const EdgeInsets.fromLTRB(VuseSpace.edge, 24, VuseSpace.edge, 0),
    child: Semantics(
      liveRegion: live,
      child: Text(
        text,
        style: VuseType.contentRow.copyWith(color: VuseColors.onSurfaceVariant),
      ),
    ),
  );
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({
    required this.hit,
    required this.state,
    required this.onTap,
  });

  final SearchHit hit;
  final String state;
  final VoidCallback onTap;

  String _where(AppLocalizations l10n) => switch (hit.field) {
    SearchField.title => l10n.searchInTitle,
    SearchField.answers => l10n.searchInAnswers,
    SearchField.draft => l10n.searchInDraft,
    SearchField.summary => l10n.searchInSummary,
    SearchField.goal => l10n.searchInGoal,
    SearchField.source => l10n.searchInSource,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final session = hit.session;
    final where = _where(l10n);
    final tag = session.isArchived ? l10n.searchWhereArchived(where) : where;
    final meta = VuseType.meta.copyWith(color: VuseColors.onSurfaceVariant);
    final titleStyle = VuseType.contentRow.copyWith(
      fontSize: 17,
      color: VuseColors.onSurface,
    );
    final inTitle = hit.field == SearchField.title;
    final label = inTitle
        ? l10n.searchTitleResultLabel(session.title, tag, state)
        : l10n.searchResultLabel(session.title, tag, hit.snippet, state);
    final emphasis = TextSpan(
      text: hit.match,
      style: TextStyle(
        fontWeight: FontWeight.w700,
        color: VuseColors.onSurface,
      ),
    );
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 72),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: VuseSpace.edge,
              vertical: 12,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (inTitle)
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: hit.before),
                        emphasis,
                        TextSpan(text: hit.after),
                      ],
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: titleStyle,
                  )
                else
                  Text(
                    session.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: titleStyle,
                  ),
                const SizedBox(height: 4),
                Text(tag, style: meta),
                if (!inTitle) ...[
                  const SizedBox(height: 4),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: hit.before),
                        emphasis,
                        TextSpan(text: hit.after),
                      ],
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: meta.copyWith(fontSize: 14),
                  ),
                ],
                const SizedBox(height: 4),
                Text(state, style: meta),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
