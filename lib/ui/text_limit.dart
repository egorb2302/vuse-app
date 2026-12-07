import 'dart:math' as math;

import 'package:flutter/services.dart';

String boundText(String text, int limit) {
  if (text.length <= limit) return text;
  var end = limit;
  final last = text.codeUnitAt(end - 1);
  if (last >= 0xd800 && last <= 0xdbff) end--;
  return text.substring(0, end);
}

class BoundedTextFormatter extends TextInputFormatter {
  const BoundedTextFormatter(this.limit);
  final int limit;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.length <= limit) return newValue;
    final text = boundText(newValue.text, limit);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(
        offset: math.max(
          0,
          math.min(newValue.selection.extentOffset, text.length),
        ),
      ),
    );
  }
}
