import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/data/assessment_client.dart';

const source = 'The function executes before the error result is checked.';
const answer = 'The function runs first.';
Map<String, dynamic> validFeedback() => {
  'summary': 'The order is consistent with the source.',
  'findings': [
    {
      'kind': 'correct',
      'answerQuote': answer,
      'explanation': 'Execution precedes the check.',
      'evidenceQuote': source,
    },
  ],
  'followUp': {
    'question': 'What does a nil error tell you?',
    'purpose': 'Check the meaning of the result.',
  },
};

void main() {
  test(
    'checks send the feedback language only when it is not English',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final bodies = <Map<String, dynamic>>[];
      final subscription = server.listen((request) async {
        bodies.add(
          jsonDecode(await utf8.decodeStream(request)) as Map<String, dynamic>,
        );
        request.response.write(jsonEncode({'assessment': validFeedback()}));
        await request.response.close();
      });
      addTearDown(subscription.cancel);
      for (final language in ['en', 'ru', 'ar']) {
        await HttpAssessmentService(
          baseUrl: 'http://127.0.0.1:${server.port}',
          language: language,
        ).assess(source: source, goal: 'Explain.', answer: answer);
      }
      expect(bodies[0].keys.toSet(), {'goal', 'source', 'answer'});
      expect(bodies[1], {
        'goal': 'Explain.',
        'source': source,
        'answer': answer,
        'language': 'ru',
      });
      expect(bodies[2]['language'], 'ar');
    },
  );

  test('checks send audience only when it is set', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final bodies = <Map<String, dynamic>>[];
    final subscription = server.listen((request) async {
      bodies.add(
        jsonDecode(await utf8.decodeStream(request)) as Map<String, dynamic>,
      );
      request.response.write(jsonEncode({'assessment': validFeedback()}));
      await request.response.close();
    });
    addTearDown(subscription.cancel);
    final client = HttpAssessmentService(
      baseUrl: 'http://127.0.0.1:${server.port}',
    );
    await client.assess(source: source, goal: 'Explain.', answer: answer);
    await client.assess(
      source: source,
      goal: 'Explain.',
      answer: answer,
      audience: 'beginner',
    );
    expect(bodies[0].keys.toSet(), {'goal', 'source', 'answer'});
    expect(bodies[1]['audience'], 'beginner');
    expect(bodies[1].keys.toSet(), {'goal', 'source', 'answer', 'audience'});
  });

  test('checks left and spent checks are read from response headers', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final reset = DateTime.now().toUtc().add(const Duration(hours: 3));
    final replies = [
      (200, {'x-vuse-checks-left': '7', 'x-vuse-check-spent': '1'}),
      (502, {'x-vuse-checks-left': '6', 'x-vuse-check-spent': '1'}),
      (503, {'x-vuse-check-spent': '0'}),
      (200, {'x-vuse-checks-left': 'many'}),
      (200, {'x-vuse-check-spent': '1', 'x-test-invalid': '1'}),
    ];
    var index = 0;
    final subscription = server.listen((request) async {
      await request.drain<void>();
      final (status, headers) = replies[index++];
      request.response.statusCode = status;
      headers.forEach(request.response.headers.set);
      if (headers.containsKey('x-vuse-checks-left')) {
        request.response.headers.set(
          'x-vuse-checks-reset',
          reset.toIso8601String(),
        );
      }
      request.response.write(
        jsonEncode(
          headers.containsKey('x-test-invalid')
              ? {
                  'assessment': {...validFeedback(), 'findings': []},
                }
              : status == 200
              ? {'assessment': validFeedback()}
              : {
                  'error': {'code': status == 502 ? 'invalid_evidence' : 'x'},
                },
        ),
      );
      await request.response.close();
    });
    addTearDown(subscription.cancel);
    addTearDown(() => checkQuota.value = null);
    checkQuota.value = null;
    final client = HttpAssessmentService(
      baseUrl: 'http://127.0.0.1:${server.port}',
    );
    Future<AssessmentFailure?> run() async {
      try {
        await client.assess(source: source, goal: 'Explain.', answer: answer);
        return null;
      } on AssessmentFailure catch (failure) {
        return failure;
      }
    }

    expect(await run(), isNull);
    expect(checkQuota.value!.left, 7);
    expect(checkQuota.value!.resetsAt, reset);
    expect(checkQuota.value!.current, isTrue);
    final spent = await run();
    expect(spent!.spent, isTrue);
    expect(checkQuota.value!.left, 6);
    final refunded = await run();
    expect(refunded!.spent, isFalse);
    expect(checkQuota.value!.left, 6);
    expect(await run(), isNull);
    expect(checkQuota.value!.left, 6, reason: 'malformed count is ignored');
    final rejected = await run();
    expect(rejected!.code, 'invalid_assessment');
    expect(
      rejected.spent,
      isTrue,
      reason: 'a rejected answer still cost a check',
    );
    final now = DateTime.now().toUtc();
    expect(quotaFromHeaders('3', now.toIso8601String(), now), isNull);
    expect(
      quotaFromHeaders(
        '3',
        now.add(const Duration(days: 3)).toIso8601String(),
        now,
      ),
      isNull,
    );
    expect(quotaFromHeaders('-1', reset.toIso8601String(), now), isNull);
  });

  test('HTTP Retry-After is exposed as a bounded retry time', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final values = [
      '120',
      HttpDate.format(DateTime.now().toUtc().add(const Duration(minutes: 2))),
      'invalid',
      '99999999999',
    ];
    var index = 0;
    final subscription = server.listen((request) async {
      await request.drain<void>();
      request.response.statusCode = 503;
      request.response.headers.set(
        HttpHeaders.retryAfterHeader,
        values[index++],
      );
      request.response.write(
        jsonEncode({
          'error': {'code': 'provider_busy'},
        }),
      );
      await request.response.close();
    });
    addTearDown(subscription.cancel);
    final client = HttpAssessmentService(
      baseUrl: 'http://127.0.0.1:${server.port}',
    );
    for (var attempt = 0; attempt < values.length; attempt++) {
      AssessmentFailure? failure;
      try {
        await client.assess(source: source, goal: 'Explain.', answer: answer);
      } on AssessmentFailure catch (value) {
        failure = value;
      }
      expect(failure?.code, 'provider_busy');
      if (attempt == 2) {
        expect(failure!.retryAt, isNull);
      } else {
        final seconds = failure!.retryAt!
            .difference(DateTime.now().toUtc())
            .inSeconds;
        expect(
          seconds,
          inInclusiveRange(
            attempt == 3 ? 86390 : 110,
            attempt == 3 ? 86400 : 120,
          ),
        );
      }
    }
  });
  test('invented answer and evidence quotes cannot be shown as findings', () {
    final feedback = validFeedback();
    expect(
      validateFeedback(feedback, source: source, answer: answer),
      feedback,
    );
    final finding = (feedback['findings'] as List).single as Map;
    finding['evidenceQuote'] = 'Gravity makes errors nil.';
    expect(
      () => validateFeedback(feedback, source: source, answer: answer),
      throwsA(
        isA<AssessmentFailure>().having(
          (e) => e.code,
          'code',
          'invalid_evidence',
        ),
      ),
    );
    finding['evidenceQuote'] = source;
    finding['answerQuote'] = 'Something the learner did not say.';
    expect(
      () => validateFeedback(feedback, source: source, answer: answer),
      throwsA(isA<AssessmentFailure>()),
    );
  });

  test('unverified findings cannot carry a verified evidence quote', () {
    final feedback = validFeedback();
    final finding = (feedback['findings'] as List).single as Map;
    finding['kind'] = 'unverified';
    expect(
      () => validateFeedback(feedback, source: source, answer: answer),
      throwsA(isA<AssessmentFailure>()),
    );
    finding['evidenceQuote'] = '';
    expect(
      validateFeedback(feedback, source: source, answer: answer),
      feedback,
    );
  });

  test('missing follow-up and excessive findings fail closed', () {
    expect(
      () => validateFeedback(
        {...validFeedback(), 'followUp': null},
        source: source,
        answer: answer,
      ),
      throwsA(isA<AssessmentFailure>()),
    );
    final feedback = validFeedback();
    feedback['findings'] = List.filled(
      6,
      (feedback['findings'] as List).single,
    );
    expect(
      () => validateFeedback(feedback, source: source, answer: answer),
      throwsA(isA<AssessmentFailure>()),
    );
  });

  test(
    'HTTP client sends only the contract input and gateway credential',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final received = <Map<String, dynamic>>[];
      final subscription = server.listen((request) async {
        expect(request.uri.path, '/assess');
        expect(request.method, 'POST');
        expect(
          request.headers.value('authorization'),
          'Bearer test-alpha-code',
        );
        received.add(
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>,
        );
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'assessment': validFeedback(),
            'groundedIn': 'provided_source',
            'actualCost': 0,
          }),
        );
        await request.response.close();
      });
      addTearDown(subscription.cancel);
      final client = HttpAssessmentService(
        baseUrl: 'http://127.0.0.1:${server.port}',
        accessToken: 'test-alpha-code',
      );
      expect(
        await client.assess(
          source: source,
          goal: 'Explain execution order.',
          answer: answer,
        ),
        validFeedback(),
      );
      expect(received.single, {
        'source': source,
        'goal': 'Explain execution order.',
        'answer': answer,
      });
    },
  );

  test(
    'remote cleartext, embedded credentials and path URLs are rejected',
    () async {
      for (final url in [
        'http://example.com',
        'https://user:password@example.com',
        'https://example.com/other',
        'https://example.com?token=abc',
        '',
      ]) {
        await expectLater(
          HttpAssessmentService(baseUrl: url)
              .assess(source: source, goal: 'Explain.', answer: answer),
          throwsA(
            isA<AssessmentFailure>().having(
              (e) => e.code,
              'code',
              'not_configured',
            ),
          ),
        );
      }
    },
  );

  test(
    'authentication failure is distinct from temporary provider capacity',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final subscription = server.listen((request) async {
        await request.drain<void>();
        request.response.statusCode = 401;
        request.response.write(
          jsonEncode({
            'error': {'code': 'unauthorized'},
          }),
        );
        await request.response.close();
      });
      addTearDown(subscription.cancel);
      await expectLater(
        HttpAssessmentService(baseUrl: 'http://127.0.0.1:${server.port}')
            .assess(source: source, goal: 'Explain.', answer: answer),
        throwsA(
          isA<AssessmentFailure>().having(
            (e) => e.code,
            'code',
            'access_denied',
          ),
        ),
      );
    },
  );
}
