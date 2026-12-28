import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the rules in lib/core use no screens, database or phone', () {
    for (final file in Directory('lib/core').listSync().whereType<File>()) {
      for (final line in file.readAsLinesSync()) {
        if (!line.startsWith('import ')) continue;
        expect(line, isNot(contains('package:')), reason: file.path);
        expect(line, isNot(contains('../')), reason: file.path);
      }
    }
  });
}
