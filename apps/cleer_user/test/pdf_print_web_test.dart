// Printing in a browser must not add an inline <script>: the web app's Content Security Policy refuses it, and the
// printing package's web printing then fell back to a download. Run with: flutter test --platform chrome <this file>
@TestOn('browser')
library;

import 'dart:typed_data';

import 'package:cleer/ui/statements/pdf_print_web.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:web/web.dart' as web;

const _desktop = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

Future<Uint8List> _poster() {
  final doc = pw.Document()..addPage(pw.Page(build: (_) => pw.Center(child: pw.Text('Scan to book'))));
  return doc.save();
}

int _scripts() => web.document.querySelectorAll('script').length;

void main() {
  test('the PDF goes into a hidden blob: frame that is printed straight from Dart, with no script added', () async {
    final before = _scripts();
    final printed = <web.Window>[];
    await printInBrowser(await _poster(), userAgent: _desktop, printFrame: printed.add);
    expect(_scripts(), before, reason: 'no <script> element may be added');
    final frame = web.document.getElementById('cleer-print-frame')! as web.HTMLIFrameElement;
    expect(frame.src, startsWith('blob:'));
    expect(frame.style.visibility, 'hidden');
    expect(printed, hasLength(1));
  });

  test('a second print replaces the first frame', () async {
    await printInBrowser(await _poster(), userAgent: _desktop, printFrame: (_) {});
    await printInBrowser(await _poster(), userAgent: _desktop, printFrame: (_) {});
    expect(web.document.querySelectorAll('#cleer-print-frame').length, 1);
  });
}
