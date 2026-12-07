import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/data/app_update.dart';

const goodUrl =
    'https://github.com/egorb2302/vuse-releases/releases/latest/download/vuse.apk';

String health(Object? latest, Object? url) => jsonEncode({
  'ok': true,
  'app': {'latestVersion': latest, 'downloadUrl': url},
});

void main() {
  test('only a strictly greater semantic version counts as newer', () {
    expect(isNewerVersion('0.10.0', '0.9.0'), isTrue);
    expect(isNewerVersion('1.0.0', '0.10.0'), isTrue);
    expect(isNewerVersion('0.10.1', '0.10.0'), isTrue);
    expect(isNewerVersion('0.10.0', '0.10.0'), isFalse);
    expect(isNewerVersion('0.9.0', '0.10.0'), isFalse);
    expect(isNewerVersion('0.9.9', '0.10.0'), isFalse);
    for (final bad in [
      '',
      '1',
      '1.2',
      '1.2.3.4',
      'v1.2.3',
      '1.2.3-beta',
      '01.x.0',
      ' 1.2.3',
      null,
      5,
      {},
    ]) {
      expect(isNewerVersion(bad, '0.10.0'), isFalse, reason: '$bad');
    }
  });

  test('download links are limited to the releases repository on GitHub', () {
    expect(validDownloadUrl(goodUrl), goodUrl);
    expect(
      validDownloadUrl(
        'https://github.com/egorb2302/vuse-releases/releases/download/v0.10.0/vuse.apk',
      ),
      isNotNull,
    );
    for (final bad in [
      'http://github.com/egorb2302/vuse-releases/releases/latest/download/vuse.apk',
      'https://evil.example/egorb2302/vuse-releases/releases/latest/download/vuse.apk',
      'https://github.com.evil.example/egorb2302/vuse-releases/x',
      'https://api.github.com/egorb2302/vuse-releases/x',
      'https://github.com/egorb2302/vuse/releases/latest/download/vuse.apk',
      'https://github.com/egorb2302/vuse-releases-evil/x',
      'https://github.com/egorb2302/vuse-releases/../../evil/x',
      'https://user@github.com/egorb2302/vuse-releases/x',
      'https://github.com:8443/egorb2302/vuse-releases/x',
      'https://github.com/egorb2302/vuse-releases/x#frag',
      'javascript:alert(1)',
      '',
      null,
      42,
    ]) {
      expect(validDownloadUrl(bad), isNull, reason: '$bad');
    }
  });

  test('a health body yields an update only when everything is valid', () {
    final update = parseAppUpdate(health('0.10.0', goodUrl), '0.9.0');
    expect(update?.version, '0.10.0');
    expect(update?.url, goodUrl);
    expect(parseAppUpdate(health('0.10.0', goodUrl), '0.10.0'), isNull);
    expect(parseAppUpdate(health('0.9.0', goodUrl), '0.10.0'), isNull);
    expect(parseAppUpdate(health('nonsense', goodUrl), '0.9.0'), isNull);
    expect(
      parseAppUpdate(
        health('0.10.0', 'http://github.com/egorb2302/vuse-releases/x'),
        '0.9.0',
      ),
      isNull,
    );
    expect(parseAppUpdate(health('0.10.0', null), '0.9.0'), isNull);
    expect(parseAppUpdate(jsonEncode({'ok': true}), '0.9.0'), isNull);
    expect(parseAppUpdate(jsonEncode({'app': 'x'}), '0.9.0'), isNull);
    expect(parseAppUpdate('[]', '0.9.0'), isNull);
    expect(parseAppUpdate('not json', '0.9.0'), isNull);
    expect(parseAppUpdate('', '0.9.0'), isNull);
  });

  test('the health request is a plain GET with no credentials', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final seen = <String>[];
    final auth = <String?>[];
    final subscription = server.listen((request) async {
      seen.add('${request.method} ${request.uri.path}');
      auth.add(request.headers.value(HttpHeaders.authorizationHeader));
      request.response.write(health('0.10.0', goodUrl));
      await request.response.close();
    });
    addTearDown(subscription.cancel);
    final body = await fetchHealth('http://127.0.0.1:${server.port}');
    expect(seen, ['GET /health']);
    expect(auth, [null]);
    expect(parseAppUpdate(body!, '0.9.0')?.version, '0.10.0');
  });

  test(
    'errors, redirects, oversized bodies and bad addresses give nothing',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var mode = 'error';
      final subscription = server.listen((request) async {
        switch (mode) {
          case 'error':
            request.response.statusCode = 500;
            request.response.write('{}');
          case 'redirect':
            request.response.statusCode = 302;
            request.response.headers.set(HttpHeaders.locationHeader, '/other');
          case 'huge':
            request.response.write('x' * 30000);
        }
        await request.response.close();
      });
      addTearDown(subscription.cancel);
      final base = 'http://127.0.0.1:${server.port}';
      for (final next in ['error', 'redirect', 'huge']) {
        mode = next;
        expect(await fetchHealth(base), isNull, reason: next);
      }
      expect(await fetchHealth(''), isNull);
      expect(await fetchHealth('http://example.com'), isNull);
      expect(await fetchHealth('https://api.github.com'), isNull);
      expect(await fetchHealth('https://example.com/path'), isNull);
      expect(await fetchHealth('ftp://example.com'), isNull);
    },
  );

  test('a closed port gives nothing instead of throwing', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final port = server.port;
    await server.close(force: true);
    expect(await fetchHealth('http://127.0.0.1:$port'), isNull);
  });
}
