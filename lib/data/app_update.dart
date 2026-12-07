import 'dart:async';
import 'dart:convert';
import 'dart:io';

class AppUpdate {
  const AppUpdate({required this.version, required this.url});
  final String version;
  final String url;
}

typedef HealthFetch = Future<String?> Function(String apiBase);

const updateOwnerPath = '/egorb2302/vuse-releases/';
const _maxHealthBytes = 20000;

List<int>? _parts(Object? value) {
  if (value is! String) return null;
  final match = RegExp(r'^(\d{1,9})\.(\d{1,9})\.(\d{1,9})$').firstMatch(value);
  if (match == null) return null;
  return [for (var i = 1; i <= 3; i++) int.parse(match.group(i)!)];
}

bool isNewerVersion(Object? candidate, String current) {
  final next = _parts(candidate);
  final now = _parts(current);
  if (next == null || now == null) return false;
  for (var i = 0; i < 3; i++) {
    if (next[i] != now[i]) return next[i] > now[i];
  }
  return false;
}

String? validDownloadUrl(Object? value) {
  if (value is! String || value.length > 512) return null;
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host != 'github.com' ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort ||
      uri.hasFragment ||
      !uri.path.startsWith(updateOwnerPath) ||
      uri.path.contains('..')) {
    return null;
  }
  return value;
}

AppUpdate? parseAppUpdate(String body, String current) {
  try {
    final decoded = jsonDecode(body);
    if (decoded is! Map) return null;
    final app = decoded['app'];
    if (app is! Map) return null;
    final version = app['latestVersion'];
    final url = validDownloadUrl(app['downloadUrl']);
    if (url == null || !isNewerVersion(version, current)) return null;
    return AppUpdate(version: version as String, url: url);
  } catch (_) {
    return null;
  }
}

Uri? _healthUri(String apiBase) {
  final base = Uri.tryParse(apiBase.trim());
  if (base == null ||
      !base.hasAuthority ||
      base.host.isEmpty ||
      base.userInfo.isNotEmpty ||
      base.hasQuery ||
      base.hasFragment ||
      (base.path.isNotEmpty && base.path != '/')) {
    return null;
  }
  if (base.host == 'api.github.com') return null;
  final local = ['127.0.0.1', 'localhost', '10.0.2.2'].contains(base.host);
  if (base.scheme != 'https' && !(base.scheme == 'http' && local)) return null;
  return base.resolve('/health');
}

Future<String?> fetchHealth(String apiBase) async {
  final uri = _healthUri(apiBase);
  if (uri == null) return null;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  try {
    return await (() async {
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      final response = await request.close();
      if (response.statusCode != 200) return null;
      final bytes = <int>[];
      await for (final chunk in response) {
        bytes.addAll(chunk);
        if (bytes.length > _maxHealthBytes) return null;
      }
      return utf8.decode(bytes);
    })().timeout(const Duration(seconds: 8));
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}
