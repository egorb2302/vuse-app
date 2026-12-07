import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:vuse/data/markdown_export.dart';
import 'package:vuse/domain/learning_session.dart';
import 'package:vuse/ui/app.dart';
import 'package:vuse/ui/export_screen.dart';
import 'package:vuse/ui/l10n.dart';
import 'package:vuse/ui/session_screen.dart';

import 'backup_fixtures.dart';
import 'memory_store.dart';

final en = lookupAppLocalizations(const Locale('en'));

String day(DateTime value) => value.toUtc().toIso8601String().substring(0, 10);

String md(LearningSession session, [AppLocalizations? l10n]) =>
    sessionMarkdown(session, markdownLabelsFor(l10n ?? en), date: day);

LearningSession own({
  String title = 'My notes',
  String source = 'A nil error means no error was returned.',
  String label = 'Your material',
  String url = '',
  String goal = 'Explain what a nil error tells you.',
}) => LearningSession(
  id: 'own',
  title: title,
  goal: goal,
  source: source,
  sourceLabel: label,
  sourceUrl: url,
  transferQuestion: 'Give a new example.',
  createdAt: fixtureStart,
  updatedAt: fixtureStart,
);

Widget app(Widget home, {String language = 'en'}) => VuseApp(
  language: ValueNotifier(Locale(language)),
  theme: vuseTheme(Brightness.dark),
  home: home,
);

void expectInOrder(String text, List<String> parts) {
  var from = 0;
  for (final part in parts) {
    final at = text.indexOf(part, from);
    expect(at, greaterThanOrEqualTo(0), reason: 'missing in order: $part');
    from = at + part.length;
  }
}

void main() {
  test('a compared session reads as a complete note', () {
    expect(
      md(fixtureSelfChecked()),
      '# Saved and compared\n'
      '\n'
      '[vuse test passage](https://go.dev/ref/spec)\n'
      '\n'
      'Your learning question: Explain what a nil error tells you.\n'
      '\n'
      '## Your source\n'
      '\n'
      '> $fixtureSource\n'
      '\n'
      '## First explanation · 2026-11-01\n'
      '\n'
      'Explain what a nil error tells you.\n'
      '\n'
      '> nil means nothing went wrong\n'
      '\n'
      'Saved without a check\n'
      '\n'
      '### Your comparison\n'
      '\n'
      '- 1 passage covered\n'
      '- 1 passage missed\n'
      '- Covered: “A nil error means no error was returned.”\n'
      '- Missed: “the caller decides what to do next”\n'
      '\n'
      'Your note: I skipped the caller part.\n',
    );
  });

  test('AI findings carry the source excerpt and the learner mark', () {
    final text = md(fixtureDisputedAgain());
    expectInOrder(text, [
      '## First explanation · 2026-11-01',
      '> nil means no error',
      '### Checked against your source',
      '**Matches your source**',
      'You wrote: “nil means no error”',
      'The passage states this directly.',
      '> Your source says: “A nil error means no error was returned.”',
      '**Not verified by this source**',
      'You wrote: “nil means no error”',
      'The passage does not cover every detail here.',
      'You marked this: Unclear to me',
      '## First explanation · 2026-11-01',
      '> A nil error says the call worked',
      'Saved without a check',
    ]);
    expect('You marked this'.allMatches(text), hasLength(1));
    expect(
      text.indexOf('You marked this'),
      greaterThan(text.indexOf('**Not verified by this source**')),
    );
  });

  test('every stage and outcome from the fixtures exports', () {
    final sessions = [...representativeSessions(), ...ownPaceSessions()];
    for (final session in sessions) {
      final text = md(session);
      expect(text, startsWith('# ${session.title}\n'), reason: session.title);
      expect(text, endsWith('\n'));
      expect(text, contains('> $fixtureSource'));
      expect(text, contains('[vuse test passage](https://go.dev/ref/spec)'));
      expectInOrder(text, [
        for (final attempt in session.attempts) ...[
          '## ${en.stageWithDate(attemptLabel(en, attempt.kind), day(attempt.at))}',
          '> ${attempt.text}',
        ],
      ]);
      final checked = session.attempts.where((a) => a.checkedByAi).length;
      expect(
        '### Checked against your source'.allMatches(text),
        hasLength(checked),
        reason: session.title,
      );
      expect(
        text,
        isNot(contains(session.draft.isEmpty ? '\u0000' : session.draft)),
      );
      for (final secret in [
        'apiBase',
        'accessCode',
        'schemaVersion',
        'usedHelp',
        'https://vuse',
      ]) {
        expect(
          text,
          isNot(contains(secret)),
          reason: '${session.title} $secret',
        );
      }
    }
    expect(md(fixtureExplaining()), isNot(contains('## First explanation')));
    expect(md(fixturePending()), contains('\n\nSaved, not checked yet\n'));
    expect(md(fixturePending()), isNot(contains('Saved without a check')));
    expect(md(fixtureReview()), endsWith('\n\n## Revisit on 2026-11-03\n'));
    expect(
      [
        for (final s in sessions)
          if (md(s).contains('## Revisit on')) s.id,
      ],
      [fixtureReview().id],
    );
    expect(md(fixtureArchived()), isNot(contains('Revisit on')));
    expect(md(fixturePendingFollowUp()), contains('## Follow-up answer · '));
    expect(
      md(fixturePendingFollowUp()),
      contains('What does a non-nil error tell you?\n\n> A non-nil error'),
    );
  });

  test('learner text cannot break the note structure', () {
    const hostile =
        '# heading\n> quote\n1. list\n12) also a list\n- item\n* star\n+ plus\n'
        '```\ncode\n```\n~~~\n<div>html</div>\n[ref]: https://evil.example\n'
        '===\n---\n| a | b |\n  # indented heading\nplain *words* stay';
    final now = fixtureStart;
    final session =
        own(
              title: 'Notes\n# split',
              source: '# not a heading\n> not a quote',
              goal: '1. not a list\n# nor a heading',
            )
            .saveDraft(hostile, now)
            .saveWithoutCheck(now)
            .recordSelfCheck(
              SelfCheck(
                marks: const [
                  SelfCheckMark(
                    quote: '# not a heading',
                    mark: SelfMark.missed,
                  ),
                ],
                note: 'line one\n# not a heading\n> nor a quote',
                at: now,
              ),
              now,
            );
    final text = md(session);
    expect(
      text,
      contains('''
> \\# heading
> \\> quote
> 1\\. list
> 12\\) also a list
> \\- item
> \\* star
> \\+ plus
> \\`\\`\\`
> code
> \\`\\`\\`
> \\~\\~\\~
> \\<div>html\\</div>
> \\[ref\\]: https://evil.example
> \\=\\=\\=
> \\---
> \\| a | b |
>   \\# indented heading
> plain \\*words\\* stay
'''),
    );
    expect(text, startsWith('# Notes # split\n'));
    expect(
      text,
      contains('Your learning question: 1. not a list\n\\# nor a heading'),
    );
    expect(text, contains('> \\# not a heading\n> \\> not a quote'));
    expect(text, contains('- Missed: “# not a heading”'));
    expect(
      text,
      contains('Your note: line one\n\\# not a heading\n\\> nor a quote'),
    );
    final headings = [
      for (final line in text.split('\n'))
        if (line.startsWith('#')) line,
    ];
    expect(headings, [
      '# Notes # split',
      '## Your source',
      '## First explanation · 2026-11-01',
      '### Your comparison',
    ]);
    for (final line in text.split('\n')) {
      expect(line.startsWith('```'), isFalse, reason: line);
      expect(line.startsWith('<'), isFalse, reason: line);
      if (line.startsWith('> ')) {
        expect(
          RegExp(r'^\s*([#>\-*+=_~<\[`|]|\d+[.)])').hasMatch(line.substring(2)),
          isFalse,
          reason: line,
        );
      }
    }
  });

  test('ordinary punctuation is not escaped', () {
    const prose =
        'It was 100% sure, costs \$5 or \$10, a_b_c, 3 < 4 and 5 > 2, 2 * 3, '
        'a | b, Q&A! the #tag, C:\\temp, 1.5 kg, -5 degrees, => ok.';
    final text = md(own(source: prose, goal: prose));
    expect(text, contains('> $prose\n'));
    expect(text, contains('Your learning question: $prose\n'));
    expect(text, isNot(contains('\\%')));
    expect(text, isNot(contains('\\_')));
    expect(text, isNot(contains('\\!')));
  });

  test('line starts escape only real block markers', () {
    final text = md(
      own(
        source:
            '#hashtag\n-5 degrees\n1.5 kg\n+1 point\n12) not\n3.14\n'
            '# real\n- real\n1. real\n+ real\n> real\n| real\n===\n--\n--|--',
      ),
    );
    expect(
      text,
      contains('''
> #hashtag
> -5 degrees
> 1.5 kg
> +1 point
> 12\\) not
> 3.14
> \\# real
> \\- real
> 1\\. real
> \\+ real
> \\> real
> \\| real
> \\=\\=\\=
> \\--
> \\--|--
'''),
    );
  });

  test('emphasis, code and backslashes stay literal', () {
    final text = md(
      own(source: 'a *b* and _c_ and `d` and snake_case and C:\\*x and end\\'),
    );
    expect(
      text,
      contains(
        '> a \\*b\\* and \\_c\\_ and \\`d\\` and snake_case and C:\\\\\\*x and end\\\\\n',
      ),
    );
  });

  test('own material without a link and odd links stay safe', () {
    final plain = md(own());
    expect(plain, contains('# My notes\n\nYour material\n\n'));
    expect(plain, isNot(contains('](')));
    final script = md(own(url: 'javascript:alert(1)'));
    expect(script, isNot(contains('](')));
    expect(script, isNot(contains('javascript')));
    expect(
      md(
        own(label: '[x] notes', url: 'https://en.wikipedia.org/wiki/Go_(lang)'),
      ),
      contains('[\\[x\\] notes](https://en.wikipedia.org/wiki/Go_%28lang%29)'),
    );
    expect(
      md(own(label: '', url: 'https://go.dev/doc')),
      contains('[https://go.dev/doc](https://go.dev/doc)'),
    );
    expect(md(own(label: '> label')), contains('\n\n\\> label\n\n'));
    expect(
      md(own(url: 'https://a.example/x\n\n# H')),
      isNot(contains('](')),
      reason: 'a link with whitespace is not a link',
    );
  });

  test(
    'inline links, images, HTML and comments in learner text stay inert',
    () {
      const hostile =
          'see [x](obsidian://open?vault=a) and [y](javascript:alert(1)) '
          '![](https://tracker.example/p.png) <a href="intent:#Intent">tap</a> '
          '<mailto:me@example.com> %% hidden to the end \$\$ x \$\$';
      final now = fixtureStart;
      final session = own(source: hostile)
          .saveDraft(hostile, now)
          .saveWithoutCheck(now);
      final text = md(session);
      final body = text.split('\n').skip(1).join('\n');
      expect(RegExp(r'(?<!\\)\]\(').hasMatch(body), isFalse);
      expect(RegExp(r'(?<!\\)<[A-Za-z]').hasMatch(body), isFalse);
      expect(RegExp(r'(?<!\\)!(?<!\\!)\[').hasMatch(body), isFalse);
      expect(RegExp(r'(?<!\\)\[').hasMatch(body), isFalse);
      expect(body, isNot(contains('%%')));
      expect(body, isNot(contains(r'$$')));
      expect(body, contains(r'\[x\](obsidian://open?vault=a)'));
      expect(body, contains(r'!\[\](https://tracker.example/p.png)'));
    },
  );

  test('Arabic text stays verbatim and headings follow the app language', () {
    const answer = 'الخطأ الفارغ يعني أنه لا يوجد خطأ.\n1. ثم يقرر المستدعي';
    final ar = lookupAppLocalizations(const Locale('ar'));
    final session = own(
      title: 'الأخطاء في Go',
      source: 'الخطأ الفارغ يعني أنه لا يوجد خطأ.',
    ).saveDraft(answer, fixtureStart).saveWithoutCheck(fixtureStart);
    final text = md(session, ar);
    expect(text, startsWith('# الأخطاء في Go\n'));
    expect(
      text,
      contains('> الخطأ الفارغ يعني أنه لا يوجد خطأ.\n> 1\\. ثم يقرر المستدعي'),
    );
    expect(
      text,
      contains('## ${ar.stageWithDate(ar.attemptExplanation, '2026-11-01')}'),
    );
    expect(text, contains(ar.stageSaved));
    expect(text, contains('## ${ar.selfCheckSource}'));
  });

  testWidgets('the export screen previews, shares and copies the note', (
    tester,
  ) async {
    final session = fixtureDisputedAgain();
    final shared = <(String, String)>[];
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(
      app(
        ExportScreen(
          session: session,
          share: (text, subject, origin) async => shared.add((text, subject)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final expected = sessionMarkdown(
      session,
      markdownLabelsFor(en),
      date: (value) => DateFormat.yMMMd('en').format(value.toLocal()),
    );
    final preview = tester.widget<SelectableText>(
      find.byKey(const Key('markdown-preview')),
    );
    expect(preview.data, expected);
    expect(preview.style!.fontFamily, 'monospace');
    expect(find.text(en.sessionShareMarkdown), findsOneWidget);
    expect(find.text(en.exportMarkdownBody), findsOneWidget);
    await tester.tap(find.byKey(const Key('markdown-share')));
    await tester.pumpAndSettle();
    expect(shared, [(expected, session.title)]);
    await tester.tap(find.byKey(const Key('markdown-copy')));
    await tester.pumpAndSettle();
    expect(copied, [expected]);
    expect(find.text(en.exportCopied), findsOneWidget);
  });

  testWidgets('a failed share says so and keeps copy available', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        ExportScreen(
          session: fixtureChecked(),
          share: (text, subject, origin) async => throw StateError('no app'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('markdown-share')));
    await tester.pumpAndSettle();
    expect(find.text(en.exportShareFailed), findsOneWidget);
    expect(find.byKey(const Key('markdown-copy')), findsOneWidget);
  });

  testWidgets('the session menu opens the Markdown preview of that session', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = fixtureSelfChecked();
    final store = MemoryStore()
      ..sessions[session.id] = session
      ..settings['apiBase'] = 'https://private-service.example'
      ..settings['accessCode'] = 'secret-access-code';
    await tester.pumpWidget(
      app(SessionScreen(initialSession: session, store: store)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(en.sessionMore));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.sessionShareMarkdown));
    await tester.pumpAndSettle();
    expect(find.byType(ExportScreen), findsOneWidget);
    final text = tester
        .widget<SelectableText>(find.byKey(const Key('markdown-preview')))
        .data!;
    expect(text, startsWith('# Saved and compared\n'));
    expect(text, contains('Your note: I skipped the caller part.'));
    expect(text, isNot(contains('private-service')));
    expect(text, isNot(contains('secret-access-code')));
    expect(text, isNot(contains(session.draft)));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ExportScreen), findsNothing);
    expect(find.byType(SessionScreen), findsOneWidget);
  });
}
