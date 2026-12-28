import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lampion/core/version.dart';

void main() {
  test('the user sees the same version as in pubspec.yaml', () {
    final line = File('pubspec.yaml')
        .readAsLinesSync()
        .firstWhere((line) => line.startsWith('version:'));
    // What comes after the + only counts the builds.
    expect(line.split(':').last.split('+').first.trim(), version);
  });
}
