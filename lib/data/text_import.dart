import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

const textImportMaxBytes = 1024 * 1024;

enum TextImportProblem { tooLarge, notText, unreadable }

class TextImportException implements Exception {
  const TextImportException(this.problem);
  final TextImportProblem problem;
}

class ImportedText {
  const ImportedText({required this.name, required this.text});
  final String name;
  final String text;

  String get titleFromName {
    final dot = name.lastIndexOf('.');
    final base = dot > 0 ? name.substring(0, dot) : name;
    return base.trim();
  }
}

bool isTextFileName(String name, {bool json = false}) {
  final lower = name.toLowerCase();
  return (json && lower.endsWith('.json')) ||
      lower.endsWith('.txt') ||
      lower.endsWith('.md') ||
      lower.endsWith('.markdown') ||
      lower.endsWith('.text');
}

ImportedText decodeImportedText(String name, List<int> bytes) {
  if (bytes.length > textImportMaxBytes) {
    throw const TextImportException(TextImportProblem.tooLarge);
  }
  String decoded;
  try {
    decoded = utf8.decode(bytes, allowMalformed: false);
  } on FormatException {
    throw const TextImportException(TextImportProblem.notText);
  }
  if (decoded.startsWith('﻿')) decoded = decoded.substring(1);
  if (decoded.contains('\u0000')) {
    throw const TextImportException(TextImportProblem.notText);
  }
  final text = decoded.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  return ImportedText(name: name, text: text);
}

abstract interface class TextImport {
  Future<ImportedText?> pick();
}

class DeviceTextImport implements TextImport {
  const DeviceTextImport({
    this.timeout = const Duration(minutes: 15),
    this.allowJson = false,
  });

  final Duration timeout;
  final bool allowJson;

  static const _channel = MethodChannel('dev.vuse.vuse/textimport');

  @override
  Future<ImportedText?> pick() async {
    final Object? raw;
    try {
      raw = await _channel
          .invokeMethod<Object?>('pick', {'json': allowJson})
          .timeout(timeout);
    } on TimeoutException {
      throw const TextImportException(TextImportProblem.unreadable);
    } on PlatformException catch (error) {
      if (error.code == 'cancelled') return null;
      throw TextImportException(switch (error.code) {
        'too_large' => TextImportProblem.tooLarge,
        'not_text' => TextImportProblem.notText,
        _ => TextImportProblem.unreadable,
      });
    } on MissingPluginException {
      throw const TextImportException(TextImportProblem.unreadable);
    }
    if (raw == null) return null;
    if (raw is! Map) {
      throw const TextImportException(TextImportProblem.unreadable);
    }
    final name = raw['name'];
    final bytes = raw['bytes'];
    if (name is! String || bytes is! Uint8List) {
      throw const TextImportException(TextImportProblem.unreadable);
    }
    final type = raw['type'];
    final textType =
        type is String &&
        ({
          'text/plain',
          'text/markdown',
          'text/x-markdown',
          if (allowJson) 'application/json',
        }.contains(type.toLowerCase()));
    if (!textType && !isTextFileName(name, json: allowJson)) {
      throw const TextImportException(TextImportProblem.notText);
    }
    return decodeImportedText(name, bytes);
  }
}
