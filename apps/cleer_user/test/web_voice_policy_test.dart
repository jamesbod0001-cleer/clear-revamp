import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  // Ava's own voice reaches the browser as a data: MP3 (audioplayers on web). With no media-src the page's
  // default-src 'self' blocks it and Ava silently falls back to the device's voice.
  test('the web page lets Ava\'s voice clip play', () {
    final html = File('web/index.html').readAsStringSync();
    final policy = RegExp(r'Content-Security-Policy" content="([^"]+)"').firstMatch(html)!.group(1)!;
    final media = policy.split(';').map((d) => d.trim()).firstWhere((d) => d.startsWith('media-src'), orElse: () => '');
    expect(media.split(' '), containsAll(["'self'", 'data:']));
  });
}
