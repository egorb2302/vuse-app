import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/data/account.dart';

Future<(HttpServer, List<Map<String, Object?>>)> serve(
  int status,
  Object body, {
  Map<String, String> headers = const {},
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final seen = <Map<String, Object?>>[];
  server.listen((request) async {
    final text = await utf8.decodeStream(request);
    seen.add({
      'path': request.uri.path,
      'method': request.method,
      'authorization': request.headers.value(HttpHeaders.authorizationHeader),
      'body': text,
    });
    headers.forEach(request.response.headers.set);
    request.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(body is String ? body : jsonEncode(body));
    await request.response.close();
  });
  return (server, seen);
}

void main() {
  test(
    'a valid exchange posts only the ID token and returns the session',
    () async {
      final (server, seen) = await serve(200, {
        'sessionToken': 'vuse1.abc.def',
        'expiresAt': '2026-12-05T12:00:00.000Z',
      });
      addTearDown(() => server.close(force: true));
      final session = await exchangeGoogleToken(
        'http://127.0.0.1:${server.port}',
        'google-id-token',
      );
      expect(session.token, 'vuse1.abc.def');
      expect(session.expiresAt, DateTime.utc(2026, 12, 5, 12));
      expect(seen.single['path'], '/auth/google');
      expect(seen.single['method'], 'POST');
      expect(seen.single['authorization'], isNull);
      expect(jsonDecode(seen.single['body'] as String), {
        'idToken': 'google-id-token',
      });
    },
  );

  test('refusals, outages and odd answers map to sign-in problems', () async {
    for (final (status, body, problem) in [
      (
        401,
        {
          'error': {'code': 'invalid_id_token'},
        },
        SignInProblem.rejected,
      ),
      (
        503,
        {
          'error': {'code': 'service_not_configured'},
        },
        SignInProblem.serviceDown,
      ),
      (
        400,
        {
          'error': {'code': 'invalid_input'},
        },
        SignInProblem.failed,
      ),
      (
        200,
        {'sessionToken': 'not-a-session', 'expiresAt': '2026-12-05T12:00:00Z'},
        SignInProblem.failed,
      ),
      (200, 'not json', SignInProblem.failed),
      (
        200,
        {
          'sessionToken': 'vuse1.abc.def',
          'expiresAt': '2026-12-05T12:00:00Z',
          'pad': 'x' * 20000,
        },
        SignInProblem.failed,
      ),
    ]) {
      final (server, _) = await serve(status, body);
      try {
        await expectLater(
          exchangeGoogleToken('http://127.0.0.1:${server.port}', 'token'),
          throwsA(
            isA<SignInException>().having((e) => e.problem, 'problem', problem),
          ),
          reason: '$status $body',
        );
      } finally {
        await server.close(force: true);
      }
    }
  });

  test('a redirect is not followed', () async {
    final (target, reached) = await serve(200, {
      'sessionToken': 'vuse1.abc.def',
      'expiresAt': '2026-12-05T12:00:00Z',
    });
    final (server, _) = await serve(
      302,
      '',
      headers: {'location': 'http://127.0.0.1:${target.port}/auth/google'},
    );
    try {
      await expectLater(
        exchangeGoogleToken('http://127.0.0.1:${server.port}', 'token'),
        throwsA(
          isA<SignInException>().having(
            (e) => e.problem,
            'problem',
            SignInProblem.failed,
          ),
        ),
      );
      expect(reached, isEmpty);
    } finally {
      await server.close(force: true);
      await target.close(force: true);
    }
  });

  test(
    'an unreachable service is a network problem and bad URLs never connect',
    () async {
      final unused = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = unused.port;
      await unused.close();
      await expectLater(
        exchangeGoogleToken('http://127.0.0.1:$port', 'token'),
        throwsA(
          isA<SignInException>().having(
            (e) => e.problem,
            'problem',
            SignInProblem.network,
          ),
        ),
      );
      for (final url in [
        'http://vuse.example',
        'https://vuse.test/api',
        'not a url',
      ]) {
        await expectLater(
          exchangeGoogleToken(url, 'token'),
          throwsA(
            isA<SignInException>().having(
              (e) => e.problem,
              'problem',
              SignInProblem.noService,
            ),
          ),
        );
      }
    },
  );
}
