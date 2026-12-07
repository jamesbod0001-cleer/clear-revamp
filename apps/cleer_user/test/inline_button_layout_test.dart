import 'package:cleer_ui/themes/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The app theme gives filled and outlined buttons a full-width minimum. Text buttons must not have it: they sit next
/// to text in Rows and ListTiles (Copy, Change, Try again, Disconnect), where a full-width button squeezed the text
/// into one letter a line (seen on Manage notifications, 1 Dec 2026).
void main() {
  testWidgets('a text button next to text in a Row or a ListTile leaves the text its room', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(body: Column(children: [
        Row(children: [const Expanded(child: Text('https://testing.cleerpayments.com/p/abc', key: ValueKey('row-text'))), TextButton(onPressed: () {}, child: const Text('Copy'))]),
        ListTile(title: const Text('WhatsApp', key: ValueKey('tile-text')), subtitle: const Text('Connected · +1469•••05'),
            trailing: TextButton(onPressed: () {}, child: const Text('Disconnect'))),
      ])),
    ));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byKey(const ValueKey('row-text'))).width, greaterThan(200));
    expect(tester.getSize(find.byKey(const ValueKey('tile-text'))).width, greaterThan(60));
    expect(tester.getSize(find.widgetWithText(TextButton, 'Disconnect')).width, lessThan(200));
  });
}
