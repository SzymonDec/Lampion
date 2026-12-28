import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Lets the user type only letters and digits, and at most 6 of them.
///
/// A code that is in the field already may be longer or have other characters,
/// such as A-1. It is never cut: those characters may stay.
class CodeFormatter extends TextInputFormatter {
  static const _most = 6;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final old = oldValue.text.characters;
    final allowed = RegExp(
      [r'[\p{L}\p{N}]', ...old.map(RegExp.escape)].join('|'),
      unicode: true,
    );
    final clean = FilteringTextInputFormatter.allow(allowed)
        .formatEditUpdate(oldValue, newValue);
    return LengthLimitingTextInputFormatter(max(_most, old.length))
        .formatEditUpdate(oldValue, clean);
  }
}
