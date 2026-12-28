import 'dart:convert';
import 'dart:io';

/// The answers of the laptop from test/fixtures. See tools/make_fixtures.py.
dynamic fixture(String name) =>
    jsonDecode(File('test/fixtures/$name').readAsStringSync());
