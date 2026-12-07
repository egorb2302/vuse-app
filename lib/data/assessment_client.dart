import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

class AssessmentFailure implements Exception {
  const AssessmentFailure(this.code, {this.retryAt, this.spent});
  final String code;
  final DateTime? retryAt;
  final bool? spent;

  @override
  String toString() => 'AssessmentFailure($code)';
}

class CheckQuota {
  const CheckQuota({
    required this.left,
    required this.resetsAt,
    required this.observedAt,
  });
  final int left;
  final DateTime resetsAt;
  final DateTime observedAt;

  bool get current => DateTime.now().toUtc().isBefore(resetsAt);
}

final checkQuota = ValueNotifier<CheckQuota?>(null);

CheckQuota? quotaFromHeaders(String? left, String? reset, DateTime now) {
  final count = int.tryParse(left?.trim() ?? '');
  final DateTime at;
  try {
    at = DateTime.parse(reset?.trim() ?? '').toUtc();
  } on FormatException {
    return null;
  }
  if (count == null || count < 0 || count > 10000) return null;
  if (!at.isAfter(now) || at.isAfter(now.add(const Duration(days: 2)))) {
    return null;
  }
  return CheckQuota(left: count, resetsAt: at, observedAt: now);
}

bool? _spent(String? value) => switch (value?.trim()) {
  '1' => true,
  '0' => false,
  _ => null,
};

DateTime? _retryDate(String? value) {
  if (value == null) return null;
  final now = DateTime.now().toUtc();
  final seconds = int.tryParse(value.trim());
  DateTime target;
  if (seconds != null) {
    target = now.add(Duration(seconds: seconds.clamp(0, 86400)));
  } else {
    try {
      target = HttpDate.parse(value).toUtc();
    } on FormatException {
      return null;
    } on HttpException {
      return null;
    }
  }
  if (!target.isAfter(now)) return null;
  final latest = now.add(const Duration(days: 1));
  return target.isAfter(latest) ? latest : target;
}

abstract interface class AssessmentService {
  Future<Map<String, dynamic>> assess({
    required String source,
    required String goal,
    required String answer,
    String? audience,
  });
}

class HttpAssessmentService implements AssessmentService {
  HttpAssessmentService({
    required this.baseUrl,
    this.accessToken = '',
    this.language = 'en',
  });
  final String baseUrl;
  final String accessToken;
  final String language;

  @override
  Future<Map<String, dynamic>> assess({
    required String source,
    required String goal,
    required String answer,
    String? audience,
  }) async {
    final base = Uri.tryParse(baseUrl);
    if (base == null ||
        !base.hasAuthority ||
        !['https', 'http'].contains(base.scheme) ||
        (base.path.isNotEmpty && base.path != '/') ||
        base.userInfo.isNotEmpty ||
        base.query.isNotEmpty ||
        base.fragment.isNotEmpty) {
      throw const AssessmentFailure('not_configured');
    }
    final local = ['127.0.0.1', 'localhost', '10.0.2.2'].contains(base.host);
    if (base.scheme != 'https' && !local) {
      throw const AssessmentFailure('not_configured');
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      return await (() async {
        final request = await client.postUrl(base.resolve('/assess'));
        request.followRedirects = false;
        request.headers.contentType = ContentType.json;
        if (accessToken.isNotEmpty) {
          request.headers.set(
            HttpHeaders.authorizationHeader,
            'Bearer $accessToken',
          );
        }
        request.write(
          jsonEncode({
            'goal': goal,
            'source': source,
            'answer': answer,
            if (language != 'en') 'language': language,
            'audience': ?audience,
          }),
        );
        final response = await request.close();
        final quota = quotaFromHeaders(
          response.headers.value('x-vuse-checks-left'),
          response.headers.value('x-vuse-checks-reset'),
          DateTime.now().toUtc(),
        );
        if (quota != null) checkQuota.value = quota;
        final spent = _spent(response.headers.value('x-vuse-check-spent'));
        final bytes = <int>[];
        await for (final chunk in response) {
          bytes.addAll(chunk);
          if (bytes.length > 100000) {
            throw AssessmentFailure('invalid_assessment', spent: spent);
          }
        }
        final decoded = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
        if (response.statusCode != 200) {
          if (response.statusCode == 401 || response.statusCode == 403) {
            throw const AssessmentFailure('access_denied');
          }
          final error = decoded['error'];
          throw AssessmentFailure(
            error is Map && error['code'] is String
                ? error['code'] as String
                : 'unavailable',
            retryAt: [429, 503].contains(response.statusCode)
                ? _retryDate(
                    response.headers.value(HttpHeaders.retryAfterHeader),
                  )
                : null,
            spent: spent,
          );
        }
        try {
          return validateFeedback(
            decoded['assessment'],
            source: source,
            answer: answer,
          );
        } on AssessmentFailure catch (failure) {
          throw AssessmentFailure(failure.code, spent: spent);
        }
      })().timeout(const Duration(seconds: 55));
    } on AssessmentFailure {
      rethrow;
    } catch (_) {
      throw const AssessmentFailure('unavailable');
    } finally {
      client.close(force: true);
    }
  }
}

Map<String, dynamic> validateFeedback(
  dynamic value, {
  required String source,
  required String answer,
}) {
  bool bounded(dynamic text, int max) =>
      text is String && text.trim().isNotEmpty && text.length <= max;
  if (value is! Map ||
      !bounded(value['summary'], 500) ||
      value['findings'] is! List ||
      (value['findings'] as List).isEmpty ||
      (value['findings'] as List).length > 5) {
    throw const AssessmentFailure('invalid_assessment');
  }
  for (final item in value['findings'] as List) {
    if (item is! Map ||
        !['correct', 'revise', 'unverified'].contains(item['kind']) ||
        !bounded(item['answerQuote'], 800) ||
        !answer.contains(item['answerQuote'] as String) ||
        !bounded(item['explanation'], 1000)) {
      throw const AssessmentFailure('invalid_finding');
    }
    final evidence = item['evidenceQuote'];
    if (item['kind'] == 'unverified'
        ? evidence != ''
        : !bounded(evidence, 1500) || !source.contains(evidence as String)) {
      throw const AssessmentFailure('invalid_evidence');
    }
  }
  final follow = value['followUp'];
  if (follow is! Map ||
      !bounded(follow['question'], 600) ||
      !bounded(follow['purpose'], 400)) {
    throw const AssessmentFailure('invalid_follow_up');
  }
  return Map<String, dynamic>.from(value);
}
