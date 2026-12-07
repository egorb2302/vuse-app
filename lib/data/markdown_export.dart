import '../domain/learning_session.dart';
import 'links.dart';

class MarkdownLabels {
  const MarkdownLabels({
    required this.goal,
    required this.source,
    required this.attempt,
    required this.heading,
    required this.checked,
    required this.finding,
    required this.youWrote,
    required this.sourceSays,
    required this.quoted,
    required this.dispute,
    required this.savedWithoutCheck,
    required this.notCheckedYet,
    required this.comparison,
    required this.count,
    required this.selfMark,
    required this.note,
    required this.review,
  });

  final String goal;
  final String source;
  final String Function(AttemptKind kind) attempt;
  final String Function(String label, String date) heading;
  final String checked;
  final String Function(String kind) finding;
  final String youWrote;
  final String sourceSays;
  final String Function(String text) quoted;
  final String Function(DisputeMark mark) dispute;
  final String savedWithoutCheck;
  final String notCheckedYet;
  final String comparison;
  final String Function(SelfMark mark, int count) count;
  final String Function(SelfMark mark) selfMark;
  final String note;
  final String Function(String date) review;
}

final _indent = RegExp(r'^[ \t]*');
final _ordered = RegExp(r'^\d{1,9}(?=[.)](?:[ \t]|$))');
final _atx = RegExp(r'^#{1,6}(?:[ \t]|$)');
final _bullet = RegExp(r'^[-+*](?:[ \t]|$)');
final _rule = RegExp(r'^[-:| \t]+$');
final _setext = RegExp(r'^=+[ \t]*$');
final _wordChar = RegExp(r'[\p{L}\p{N}]', unicode: true);
final _tagStart = RegExp(r'[A-Za-z/!?]');
const _asciiPunctuation = r'''!"#$%&'()*+,-./:;<=>?@[\]^_`{|}~''';

String escapeMarkdownLine(String line) {
  final lead = _indent.firstMatch(line)!.end;
  if (lead >= line.length) return line;
  final head = line.substring(0, lead);
  final rest = line.substring(lead);
  final digits = _ordered.firstMatch(rest);
  if (digits != null) {
    return '$head${digits[0]}\\${rest.substring(digits.end)}';
  }
  final marker =
      rest[0] == '>' ||
      rest[0] == '|' ||
      _atx.hasMatch(rest) ||
      _bullet.hasMatch(rest) ||
      _setext.hasMatch(rest) ||
      (_rule.hasMatch(rest) && rest.contains('-'));
  return marker ? '$head\\$rest' : line;
}

bool _blank(String? c) => c == null || c == ' ' || c == '\t' || c == '\n';

bool _word(String? c) => c != null && _wordChar.hasMatch(c);

bool _needsEscape(String c, String? prev, String? next) {
  switch (c) {
    case '\\':
      return next == null || next == '\n' || _asciiPunctuation.contains(next);
    case '`':
    case '[':
    case ']':
      return true;
    case '<':
      return next != null && _tagStart.hasMatch(next);
    case '*':
      return !(_blank(prev) && _blank(next));
    case '_':
      return !(_blank(prev) && _blank(next)) && !(_word(prev) && _word(next));
    case '%':
    case r'$':
    case '~':
    case '=':
      return prev == c || next == c;
  }
  return false;
}

String escapeMarkdownInline(String text) {
  final out = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    final prev = i > 0 ? text[i - 1] : null;
    final next = i + 1 < text.length ? text[i + 1] : null;
    if (_needsEscape(c, prev, next)) out.write('\\');
    out.write(c);
  }
  return out.toString();
}

String _safeLine(String line) => escapeMarkdownLine(escapeMarkdownInline(line));

List<String> _lines(String text) =>
    text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');

String _flat(String text) =>
    _lines(text)
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .join(' ');

String _inline(String text) => escapeMarkdownInline(_flat(text));

String _paragraph(String text) => _lines(text.trim()).map(_safeLine).join('\n');

String _quote(String text) {
  final lines = _lines(text);
  var first = 0;
  var last = lines.length;
  while (first < last && lines[first].trim().isEmpty) {
    first++;
  }
  while (last > first && lines[last - 1].trim().isEmpty) {
    last--;
  }
  return lines
      .sublist(first, last)
      .map((line) => line.trim().isEmpty ? '>' : '> ${_safeLine(line)}')
      .join('\n');
}

String _labelled(String label, String text) {
  final lines = _lines(text.trim());
  return [
    '${escapeMarkdownInline(label)}: ${escapeMarkdownInline(lines.first)}',
    ...lines.skip(1).map(_safeLine),
  ].join('\n');
}

String _linkText(String text) => _inline(text);

String _linkTarget(String url) => url
    .replaceAll(' ', '%20')
    .replaceAll('<', '%3C')
    .replaceAll('>', '%3E')
    .replaceAll('(', '%28')
    .replaceAll(')', '%29');

bool _webLink(String url) => validWebLink(url) != null;

String sessionMarkdown(
  LearningSession session,
  MarkdownLabels labels, {
  required String Function(DateTime) date,
}) {
  final blocks = <String>['# ${_inline(session.title)}'];
  final label = session.sourceLabel.trim();
  final url = session.sourceUrl.trim();
  if (_webLink(url)) {
    final text = label.isEmpty ? url : label;
    blocks.add('[${_linkText(text)}](${_linkTarget(url)})');
  } else if (label.isNotEmpty) {
    blocks.add(_paragraph(_flat(label)));
  }
  if (session.goal.trim().isNotEmpty) {
    blocks.add(_labelled(labels.goal, session.goal));
  }
  if (session.source.trim().isNotEmpty) {
    blocks
      ..add('## ${_inline(labels.source)}')
      ..add(_quote(session.source));
  }
  final attempts = session.attempts;
  for (var i = 0; i < attempts.length; i++) {
    final attempt = attempts[i];
    blocks.add(
      '## ${_inline(labels.heading(labels.attempt(attempt.kind), date(attempt.at)))}',
    );
    if (attempt.prompt.trim().isNotEmpty) {
      blocks.add(_paragraph(attempt.prompt));
    }
    if (attempt.text.trim().isNotEmpty) blocks.add(_quote(attempt.text));
    final feedback = attempt.feedback;
    if (feedback != null) {
      blocks.add('### ${_inline(labels.checked)}');
      final findings = feedback['findings'];
      if (findings is List) {
        for (var index = 0; index < findings.length; index++) {
          final finding = findings[index];
          if (finding is! Map) continue;
          blocks.addAll(_finding(finding, attempt.disputeFor(index), labels));
        }
      }
    } else {
      final pending =
          i == attempts.length - 1 &&
          session.stage == SessionStage.awaitingFeedback;
      blocks.add(
        _paragraph(pending ? labels.notCheckedYet : labels.savedWithoutCheck),
      );
    }
    final check = attempt.selfCheck;
    if (check != null) blocks.addAll(_comparison(check, labels));
  }
  final reviewAt = session.reviewAt;
  if (session.stage == SessionStage.reviewDue && reviewAt != null) {
    blocks.add('## ${_inline(labels.review(date(reviewAt)))}');
  }
  return '${blocks.join('\n\n')}\n';
}

List<String> _finding(Map finding, DisputeMark? mark, MarkdownLabels labels) {
  String text(String key) =>
      finding[key] is String ? (finding[key] as String).trim() : '';
  final quote = text('answerQuote');
  final explanation = text('explanation');
  final evidence = text('evidenceQuote');
  return [
    '**${_inline(labels.finding(text('kind')))}**',
    if (quote.isNotEmpty) _labelled(labels.youWrote, labels.quoted(quote)),
    if (explanation.isNotEmpty) _paragraph(explanation),
    if (evidence.isNotEmpty)
      _quote('${labels.sourceSays}: ${labels.quoted(evidence)}'),
    if (mark != null) _paragraph(labels.dispute(mark)),
  ];
}

List<String> _comparison(SelfCheck check, MarkdownLabels labels) {
  final items = [
    for (final mark in SelfMark.values)
      if (check.count(mark) > 0)
        '- ${_inline(labels.count(mark, check.count(mark)))}',
    for (final mark in check.marks)
      '- ${_inline('${labels.selfMark(mark.mark)}: ${labels.quoted(mark.quote)}')}',
  ];
  return [
    '### ${_inline(labels.comparison)}',
    if (items.isNotEmpty) items.join('\n'),
    if (check.note.trim().isNotEmpty) _labelled(labels.note, check.note),
  ];
}
