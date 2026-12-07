import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vuse/ui/text_limit.dart';

void main() {
  test(
    'pasted Unicode stays within the API bound without a split surrogate',
    () {
      const formatter = BoundedTextFormatter(6);
      final pasted = TextEditingValue(
        text: '12345😀tail',
        selection: const TextSelection.collapsed(offset: 11),
      );
      final result = formatter.formatEditUpdate(TextEditingValue.empty, pasted);
      expect(result.text, '12345');
      expect(result.selection.extentOffset, 5);
      expect(result.text.runes, isNot(contains(0xfffd)));
      final emoji = formatter.formatEditUpdate(
        TextEditingValue.empty,
        const TextEditingValue(text: '😀😀😀😀'),
      );
      expect(emoji.text, '😀😀😀');
      expect(emoji.text.length, 6);
    },
  );
}
