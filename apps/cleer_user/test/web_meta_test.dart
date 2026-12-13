import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// WA-Share: a Cleer link pasted into WhatsApp previews as Cleer, never as the Flutter template.
void main() {
  test('the web page names Cleer and what it does in link previews', () {
    final html = File('web/index.html').readAsStringSync();
    expect(html, isNot(contains('A new Flutter project')));
    expect(html, contains('<title>Cleer</title>'));
    expect(html, contains('property="og:title" content="Cleer · held safely until delivery"'));
    expect(RegExp(r'property="og:description" content="[^"]*holds the money until').hasMatch(html), isTrue);
  });
}
