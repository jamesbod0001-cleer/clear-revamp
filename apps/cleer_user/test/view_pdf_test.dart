// "View PDF" in a browser: the PDF opens in a new tab in the browser's own viewer (the in-app viewer needs a script
// from another site, which the app's security rules refuse). The button must never do nothing.
import 'dart:typed_data';

import 'package:cleer/ui/statements/pdf_actions.dart';
import 'package:cleer/ui/statements/pdf_tab_stub.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/harness.dart';

class _Tab extends PdfTab {
  _Tab({this.blocked = false});
  final bool blocked;
  Uint8List? shown;
  bool closed = false;
  @override
  bool get opened => !blocked;
  @override
  void show(Uint8List bytes) => shown = bytes;
  @override
  void close() => closed = true;
}

void main() {
  Future<void> tapView(WidgetTester tester, {required _Tab tab, required Future<Uint8List> Function() build, List<String>? waits}) async {
    await pumpScreen(tester, Scaffold(body: Builder(builder: (context) => TextButton(
        onPressed: () => viewPdf(context, title: 'Receipt', filename: 'r.pdf', buildPdf: build, inBrowser: true, openTab: (wait) { waits?.add(wait); return tab; }),
        child: const Text('go')))));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
  }

  testWidgets('the tab is opened at once and the built PDF is put in it', (tester) async {
    final tab = _Tab(), waits = <String>[];
    final bytes = Uint8List.fromList([37, 80, 68, 70]);
    await tapView(tester, tab: tab, build: () async => bytes, waits: waits);
    expect(waits, ['Opening your PDF…']);
    expect(tab.shown, bytes);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a PDF that cannot be built closes the tab and says so', (tester) async {
    final tab = _Tab();
    await tapView(tester, tab: tab, build: () async => throw StateError('no connection'));
    expect(tab.closed, isTrue);
    expect(tab.shown, isNull);
    expect(find.text('Couldn’t build the PDF. Check your connection and try again.'), findsOneWidget);
  });
}
