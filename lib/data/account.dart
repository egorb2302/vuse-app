import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'assessment_client.dart';
import 'session_store.dart';

const googleClientId = String.fromEnvironment('VUSE_GOOGLE_CLIENT_ID');
const accountSetting = 'account';

enum SignInProblem {
  noAccount,
  notConfigured,
  unavailable,
  network,
  rejected,
  serviceDown,
  noService,
  failed,
}

class SignInException implements Exception {
  const SignInException(this.problem);
  final SignInProblem problem;

  @override
  String toString() => 'SignInException(${problem.name})';
}

class GoogleIdentityResult {
  const GoogleIdentityResult({
    required this.idToken,
    this.email = '',
    this.name = '',
  });
  final String idToken;
  final String email;
  final String name;
}

abstract interface class GoogleIdentity {
  Future<GoogleIdentityResult?> signIn(String clientId);
  Future<void> signOut();
}

class DeviceGoogleIdentity implements GoogleIdentity {
  const DeviceGoogleIdentity();

  static const _channel = MethodChannel('dev.vuse.vuse/account');

  @override
  Future<GoogleIdentityResult?> signIn(String clientId) async {
    final Map<String, Object?>? result;
    try {
      result = await _channel.invokeMapMethod<String, Object?>('signIn', {
        'clientId': clientId,
      });
    } on PlatformException catch (error) {
      if (error.code == 'cancelled') return null;
      throw SignInException(switch (error.code) {
        'no_account' => SignInProblem.noAccount,
        'not_configured' => SignInProblem.notConfigured,
        'unavailable' => SignInProblem.unavailable,
        'network' => SignInProblem.network,
        _ => SignInProblem.failed,
      });
    } on MissingPluginException {
      throw const SignInException(SignInProblem.unavailable);
    }
    final token = result?['idToken'];
    if (token is! String || token.isEmpty) {
      throw const SignInException(SignInProblem.failed);
    }
    final email = result?['email'];
    final name = result?['name'];
    return GoogleIdentityResult(
      idToken: token,
      email: email is String ? email : '',
      name: name is String ? name : '',
    );
  }

  @override
  Future<void> signOut() async {
    try {
      await _channel.invokeMethod<void>('signOut');
    } catch (_) {}
  }
}

class Account {
  const Account({
    required this.token,
    required this.expiresAt,
    this.email = '',
    this.name = '',
  });
  final String token;
  final DateTime expiresAt;
  final String email;
  final String name;

  String get label => name.isNotEmpty ? name : email;

  Map<String, Object> toJson() => {
    'token': token,
    'expiresAt': expiresAt.toUtc().toIso8601String(),
    'email': email,
    'name': name,
  };
}

Future<Account?> savedAccount(SessionRepository store, {DateTime? now}) async {
  final raw = await store.setting(accountSetting);
  if (raw == null || raw.isEmpty) return null;
  try {
    final data = jsonDecode(raw);
    if (data is! Map<String, dynamic>) return null;
    final token = data['token'];
    final expires = DateTime.tryParse(data['expiresAt'] as String? ?? '');
    if (token is! String || !token.startsWith('vuse1.') || expires == null) {
      return null;
    }
    if (!expires.isAfter((now ?? DateTime.now()).toUtc())) return null;
    final email = data['email'];
    final name = data['name'];
    return Account(
      token: token,
      expiresAt: expires,
      email: email is String ? email : '',
      name: name is String ? name : '',
    );
  } catch (_) {
    return null;
  }
}

Future<void> forgetAccount(SessionRepository store) =>
    store.saveSetting(accountSetting, '');

Future<void> forgetAccountIfStill(SessionRepository store, String token) async {
  final raw = await store.setting(accountSetting);
  if (raw != null && raw.contains(token)) await forgetAccount(store);
}

bool isLocalService(String baseUrl) {
  final uri = Uri.tryParse(baseUrl);
  return uri != null &&
      ['127.0.0.1', 'localhost', '10.0.2.2'].contains(uri.host);
}

Uri? serviceUri(String baseUrl, String path) {
  final base = Uri.tryParse(baseUrl);
  if (base == null ||
      !base.hasAuthority ||
      !['https', 'http'].contains(base.scheme) ||
      (base.path.isNotEmpty && base.path != '/') ||
      base.userInfo.isNotEmpty ||
      base.query.isNotEmpty ||
      base.fragment.isNotEmpty) {
    return null;
  }
  final local = ['127.0.0.1', 'localhost', '10.0.2.2'].contains(base.host);
  if (base.scheme != 'https' && !local) return null;
  return base.resolve(path);
}

typedef SessionExchange = Future<({String token, DateTime expiresAt})> Function(
  String baseUrl,
  String idToken,
);

Future<({String token, DateTime expiresAt})> exchangeGoogleToken(
  String baseUrl,
  String idToken,
) async {
  final uri = serviceUri(baseUrl, '/auth/google');
  if (uri == null) throw const SignInException(SignInProblem.noService);
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    return await (() async {
      final request = await client.postUrl(uri);
      request.followRedirects = false;
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode({'idToken': idToken}));
      final response = await request.close();
      final bytes = <int>[];
      await for (final chunk in response) {
        bytes.addAll(chunk);
        if (bytes.length > 10000) {
          throw const SignInException(SignInProblem.failed);
        }
      }
      if (response.statusCode == 401) {
        throw const SignInException(SignInProblem.rejected);
      }
      if (response.statusCode != 200) {
        throw SignInException(
          response.statusCode >= 500
              ? SignInProblem.serviceDown
              : SignInProblem.failed,
        );
      }
      final body = jsonDecode(utf8.decode(bytes));
      final token = body is Map ? body['sessionToken'] : null;
      final expires = body is Map
          ? DateTime.tryParse(body['expiresAt'] as String? ?? '')
          : null;
      if (token is! String || !token.startsWith('vuse1.') || expires == null) {
        throw const SignInException(SignInProblem.failed);
      }
      return (token: token, expiresAt: expires.toUtc());
    })().timeout(const Duration(seconds: 30));
  } on SignInException {
    rethrow;
  } on TimeoutException {
    throw const SignInException(SignInProblem.network);
  } on SocketException {
    throw const SignInException(SignInProblem.network);
  } on HandshakeException {
    throw const SignInException(SignInProblem.network);
  } on HttpException {
    throw const SignInException(SignInProblem.network);
  } catch (_) {
    throw const SignInException(SignInProblem.failed);
  } finally {
    client.close(force: true);
  }
}

Future<Account?> signInWithGoogle({
  required SessionRepository store,
  required String baseUrl,
  String clientId = googleClientId,
  GoogleIdentity identity = const DeviceGoogleIdentity(),
  SessionExchange exchange = exchangeGoogleToken,
}) async {
  if (clientId.isEmpty) {
    throw const SignInException(SignInProblem.notConfigured);
  }
  final google = await identity.signIn(clientId);
  if (google == null) return null;
  final session = await exchange(baseUrl, google.idToken);
  final account = Account(
    token: session.token,
    expiresAt: session.expiresAt,
    email: google.email,
    name: google.name,
  );
  await store.saveSetting(accountSetting, jsonEncode(account.toJson()));
  return account;
}

Future<void> signOutOfGoogle(
  SessionRepository store, {
  GoogleIdentity identity = const DeviceGoogleIdentity(),
}) async {
  await forgetAccount(store);
  await identity.signOut();
}

class AccountAssessmentService implements AssessmentService {
  AccountAssessmentService({
    required this.store,
    required this.baseUrl,
    required this.language,
    AssessmentService Function(String token)? build,
  }) : _build =
           build ??
           ((token) => HttpAssessmentService(
             baseUrl: baseUrl,
             accessToken: token,
             language: language,
           ));

  final SessionRepository store;
  final String baseUrl;
  final String language;
  final AssessmentService Function(String token) _build;

  @override
  Future<Map<String, dynamic>> assess({
    required String source,
    required String goal,
    required String answer,
    String? audience,
  }) async {
    final code = await store.setting('gatewayToken') ?? '';
    if (code.isNotEmpty) {
      return _build(
        code,
      ).assess(source: source, goal: goal, answer: answer, audience: audience);
    }
    if (serviceUri(baseUrl, '/assess') == null) {
      throw const AssessmentFailure('not_configured');
    }
    final account = await savedAccount(store);
    if (account == null) {
      if (isLocalService(baseUrl)) {
        return _build('').assess(
          source: source,
          goal: goal,
          answer: answer,
          audience: audience,
        );
      }
      final stale = await store.setting(accountSetting);
      throw AssessmentFailure(
        stale != null && stale.isNotEmpty ? 'session_expired' : 'signed_out',
      );
    }
    try {
      return await _build(
        account.token,
      ).assess(source: source, goal: goal, answer: answer, audience: audience);
    } on AssessmentFailure catch (failure) {
      if (failure.code != 'access_denied') rethrow;
      try {
        await forgetAccountIfStill(store, account.token);
      } catch (_) {}
      throw const AssessmentFailure('session_expired');
    }
  }
}
