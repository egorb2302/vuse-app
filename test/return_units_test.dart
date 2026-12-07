import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/data/read_aloud.dart';
import 'package:vuse/data/reminders.dart';
import 'package:vuse/domain/learning_session.dart';

import 'return_fakes.dart';

LearningSession reviewing(String id, String title, DateTime at) {
  final now = DateTime(2026, 12, 6, 12);
  return returnSession(
    id: id,
    title: title,
    now: now.toUtc(),
  ).saveDraft('answer', now).saveWithoutCheck(now).requestReview(at, now);
}

void main() {
  group('reminderPlan', () {
    final now = DateTime(2026, 12, 6, 12);
    const evening = 18 * 60;

    test('a review on a later day fires at the chosen time that day', () {
      final plan = reminderPlan(
        [reviewing('a', 'Alpha', DateTime(2026, 12, 8))],
        now: now,
        minutes: evening,
      );
      expect(plan, hasLength(1));
      expect(plan.single.at, DateTime(2026, 12, 8, 18));
      expect(plan.single.titles, ['Alpha']);
    });

    test('a review set for a later hour keeps that hour', () {
      final plan = reminderPlan(
        [reviewing('a', 'Alpha', DateTime(2026, 12, 8, 20, 30))],
        now: now,
        minutes: evening,
      );
      expect(plan.single.at, DateTime(2026, 12, 8, 20, 30));
    });

    test('past moments, archived sessions and plain sessions are skipped', () {
      final plan = reminderPlan(
        [
          reviewing('a', 'Past', DateTime(2026, 12, 5)),
          reviewing('b', 'Earlier today', DateTime(2026, 12, 6, 9)),
          reviewing('c', 'Archived', DateTime(2026, 12, 9)).archive(now),
          returnSession(id: 'd', title: 'No review'),
        ],
        now: DateTime(2026, 12, 6, 19),
        minutes: evening,
      );
      expect(plan, isEmpty);
    });

    test('a review already answered today is not reminded', () {
      final answered = reviewing(
        'a',
        'Done',
        DateTime(2026, 12, 6, 9),
      ).saveDraft('recalled', now).submitPractice(now);
      expect(answered.reviewAt, isNotNull);
      expect(reminderPlan([answered], now: now, minutes: evening), isEmpty);
    });

    test('a review today still fires at the chosen time if it is ahead', () {
      final plan = reminderPlan(
        [reviewing('a', 'Today', DateTime(2026, 12, 6, 9))],
        now: now,
        minutes: evening,
      );
      expect(plan.single.at, DateTime(2026, 12, 6, 18));
    });

    test('same moment groups titles and moments are sorted', () {
      final plan = reminderPlan(
        [
          reviewing('a', 'Late', DateTime(2026, 12, 10)),
          reviewing('b', 'First', DateTime(2026, 12, 8)),
          reviewing('c', 'Second', DateTime(2026, 12, 8)),
        ],
        now: now,
        minutes: evening,
      );
      expect(plan.map((moment) => moment.at), [
        DateTime(2026, 12, 8, 18),
        DateTime(2026, 12, 10, 18),
      ]);
      expect(plan.first.titles, unorderedEquals(['First', 'Second']));
    });

    test('at most reminderMaxItems moments are planned', () {
      final plan = reminderPlan(
        [
          for (var i = 0; i < reminderMaxItems + 5; i++)
            reviewing('s$i', 'Title $i', DateTime(2027, 1, 1 + i)),
        ],
        now: now,
        minutes: evening,
      );
      expect(plan, hasLength(reminderMaxItems));
      expect(plan.first.titles, ['Title 0']);
    });

    test('times parse and format strictly', () {
      expect(parseReminderTime('18:00'), 1080);
      expect(parseReminderTime('00:00'), 0);
      expect(parseReminderTime('23:59'), 1439);
      for (final bad in ['', null, '24:00', '12:60', '1:00', '12:0', '12-00']) {
        expect(parseReminderTime(bad), isNull, reason: '$bad');
      }
      expect(formatReminderTime(1080), '18:00');
      expect(formatReminderTime(65), '01:05');
    });
  });

  group('guessSpeechLanguage', () {
    test('picks the language of the dominant script', () {
      expect(guessSpeechLanguage('Привет, как дела?', 'en'), 'ru');
      expect(guessSpeechLanguage('مرحبا بالعالم', 'en'), 'ar');
      expect(guessSpeechLanguage('नमस्ते दुनिया', 'en'), 'hi');
      expect(guessSpeechLanguage('これは日本語の文です。漢字も使います', 'en'), 'ja');
      expect(guessSpeechLanguage('这是一个中文句子', 'en'), 'zh');
    });

    test('Latin text follows the app language when it is Latin', () {
      expect(guessSpeechLanguage('Bonjour tout le monde', 'fr'), 'fr');
      expect(guessSpeechLanguage('Hello world', 'de'), 'de');
      expect(guessSpeechLanguage('Hello world', 'ru'), 'en');
      expect(guessSpeechLanguage('Hello world', 'ja'), 'en');
    });

    test('text with no letters falls back to the app language', () {
      expect(guessSpeechLanguage('12345 !?', 'ru'), 'ru');
      expect(guessSpeechLanguage('', 'es'), 'es');
    });

    test('mixed text goes to the larger script', () {
      expect(guessSpeechLanguage('Привет, привет, привет, hello', 'en'), 'ru');
      expect(guessSpeechLanguage('Hello, hello, hello, привет', 'en'), 'en');
    });
  });

  group('speechChunks', () {
    String squeeze(String text) => text.replaceAll(RegExp(r'\s+'), '');

    bool wellFormed(String text) {
      final units = text.codeUnits;
      for (var i = 0; i < units.length; i++) {
        final unit = units[i];
        if (unit >= 0xD800 && unit <= 0xDBFF) {
          if (i + 1 >= units.length ||
              units[i + 1] < 0xDC00 ||
              units[i + 1] > 0xDFFF) {
            return false;
          }
          i++;
        } else if (unit >= 0xDC00 && unit <= 0xDFFF) {
          return false;
        }
      }
      return true;
    }

    test('short text stays one chunk and empty text none', () {
      expect(speechChunks('Hello there.'), ['Hello there.']);
      expect(speechChunks('   \n '), isEmpty);
    });

    test('long prose is cut at sentence ends within the limit', () {
      final text = List.generate(
        400,
        (i) => 'This is sentence number $i, and it ends here.',
      ).join(' ');
      final chunks = speechChunks(text);
      expect(chunks.length, greaterThan(1));
      for (final chunk in chunks) {
        expect(chunk.length, lessThanOrEqualTo(readAloudChunk));
        expect(chunk, endsWith('.'));
      }
      expect(squeeze(chunks.join(' ')), squeeze(text));
    });

    test('surrogate pairs are never split', () {
      final text = 'a${'😀' * 1600}';
      for (final max in [readAloudChunk, 7, 100]) {
        final chunks = speechChunks(text, max: max);
        expect(chunks.length, greaterThan(1));
        for (final chunk in chunks) {
          expect(chunk.length, lessThanOrEqualTo(max));
          expect(wellFormed(chunk), isTrue, reason: 'max $max');
        }
        expect(chunks.join(), text, reason: 'max $max');
      }
    });

    test('text with no break points is cut by size and keeps its order', () {
      final text = List.generate(
        9000,
        (i) => String.fromCharCode(97 + i % 26),
      ).join();
      final chunks = speechChunks(text);
      expect(chunks, hasLength(3));
      expect(chunks.every((c) => c.length <= readAloudChunk), isTrue);
      expect(chunks.join(), text);
    });

    test('CJK and newline breaks keep the text intact', () {
      final text =
          List.generate(900, (i) => '第$i句です。\n').join() +
          List.generate(900, (i) => '文$i。').join();
      final chunks = speechChunks(text);
      for (final chunk in chunks) {
        expect(chunk.length, lessThanOrEqualTo(readAloudChunk));
        expect(wellFormed(chunk), isTrue);
      }
      expect(squeeze(chunks.join()), squeeze(text));
    });
  });
}
