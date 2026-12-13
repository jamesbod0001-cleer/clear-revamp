import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/l10n/generated/app_localizations.dart';
import 'package:cleer_admin/ui/pages/notices_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _Api extends AdminApi {
  _Api(this.rows);
  final List<Map<String, dynamic>> rows;
  @override
  Stream<Map<String, dynamic>> watchChanges() => const Stream.empty();
  @override
  Future<dynamic> query(String view, [Map<String, dynamic> params = const {}]) async =>
      view == 'serviceNotices' ? {'rows': rows, 'limits': {'defaultHours': 6, 'maxHours': 72, 'titleMax': 60, 'bodyMax': 240, 'shownAtOnce': 2}} : null;
}

Future<void> _pump(WidgetTester tester, _Api api) async {
  tester.view.physicalSize = const Size(1280, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [adminApiProvider.overrideWithValue(api)],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const Scaffold(body: NoticesPage()),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  test('a notice can stay up for the listed times only, never past the server limit', () {
    expect(noticeHourChoices(72), [1, 3, 6, 12, 24, 48, 72]);
    expect(noticeHourChoices(12), [1, 3, 6, 12]);
  });

  testWidgets('shows what customers are being told now and what they were told before', (tester) async {
    await _pump(tester, _Api([
      {'id': 'n1', 'kind': 'PAYMENTS', 'title': 'Bank transfers are slow today', 'body': 'Transfers from some banks are arriving late. Your money is safe.', 'startsAt': '2026-12-11T09:00:00Z', 'endsAt': '2026-12-11T15:00:00Z', 'endedAt': null, 'live': true, 'postedBy': 'Jessica Blake', 'endedBy': null},
      {'id': 'n0', 'kind': 'DELIVERY', 'title': 'Couriers are not moving today', 'body': 'Deliveries are paused in some areas today.', 'startsAt': '2026-12-08T08:00:00Z', 'endsAt': '2026-12-08T20:00:00Z', 'endedAt': '2026-12-08T14:00:00Z', 'live': false, 'postedBy': 'Jessica Blake', 'endedBy': 'Sam Ade'},
    ]));
    expect(find.text('Service notices'), findsOneWidget);
    expect(find.text('Showing now (1)'), findsOneWidget);
    expect(find.text('Bank transfers are slow today'), findsOneWidget);
    expect(find.text('Paying in'), findsOneWidget);
    expect(find.text('Earlier notices'), findsOneWidget);
    expect(find.text('Couriers are not moving today'), findsOneWidget);
    expect(find.textContaining('ended early by Sam Ade'), findsOneWidget);
    // Someone without the right sees the notices but is not offered the buttons.
    expect(find.byKey(const Key('postNotice')), findsNothing);
    expect(find.text('End now'), findsNothing);
    expect(find.text('Supervisors and super admins can post or end a notice.'), findsOneWidget);
  });

  testWidgets('with nothing showing it says so', (tester) async {
    await _pump(tester, _Api([]));
    expect(find.text('Showing now (0)'), findsOneWidget);
    expect(find.textContaining('No notice is showing'), findsOneWidget);
  });
}
