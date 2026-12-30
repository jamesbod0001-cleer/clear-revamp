import 'package:cleer_admin/data/admin_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
class ChangingApi extends AdminApi {
  int count = 0;
  String status = 'OPEN';
  List<String> permissions = ['access.request'];
  @override Future<dynamic> query(String view, [Map<String, dynamic> params = const {}]) async { count++; if (view == 'me') return {'id': 'staff', 'name': 'Staff', 'email': 'staff@example.com', 'role': 'SUPER_ADMIN', 'permissions': permissions}; return {'status': status}; }
}
void main() {
  // Staff read only through adminQuery, never straight from AppSync, so there is no live push: open pages read again
  // on a timer and at once after the staff member's own actions.
  testWidgets('an open admin view reads again on its timer without reopening the screen', (tester) async {
    final api = ChangingApi();
    final container = ProviderContainer(overrides: [adminApiProvider.overrideWithValue(api)]);
    final key = viewProvider(vk('disputes'));
    final subscription = container.listen(key, (_, __) {});
    await tester.pump();
    expect((await container.read(key.future))['status'], 'OPEN');
    api.status = 'RESOLVED';
    await tester.pump(viewRefresh('disputes')); await tester.pump();
    expect(container.read(key).value['status'], 'RESOLVED');
    expect(api.count, 2);
    subscription.close(); container.dispose();
  });
  testWidgets('a staff member’s own action reads every open view again at once', (tester) async {
    final api = ChangingApi();
    final container = ProviderContainer(overrides: [adminApiProvider.overrideWithValue(api)]);
    final key = viewProvider(vk('disputes'));
    final subscription = container.listen(key, (_, __) {});
    await tester.pump(); await container.read(key.future);
    api.status = 'RESOLVED';
    adminActionDone();
    await tester.pump(); await tester.pump();
    expect(container.read(key).value['status'], 'RESOLVED');
    subscription.close(); container.dispose();
  });
  test('queues people are waiting on read again sooner than other pages', () {
    expect(viewRefresh('supportThread') < viewRefresh('disputes'), isTrue);
    expect(viewRefresh('overviewInsights'), const Duration(minutes: 5));
  });
  testWidgets('automatic refresh does not repeat audited data reveals or AI requests', (tester) async {
    final api = ChangingApi(); final container = ProviderContainer(overrides: [adminApiProvider.overrideWithValue(api)]);
    final key = viewProvider(vk('user', {'reveal': true, 'reason': 'review customer request'}));
    final sub = container.listen(key, (_, __) {}); await tester.pump(); await container.read(key.future);
    adminActionDone(); await tester.pump(const Duration(minutes: 2));
    expect(api.count, 1);
    sub.close(); container.dispose();
  });
  testWidgets('a granted permission shows within a minute without registering the device again', (tester) async {
    final api = ChangingApi(); final container = ProviderContainer(overrides: [adminApiProvider.overrideWithValue(api)]);
    final sub = container.listen(sessionProvider, (_, __) {});
    await tester.pump(); await container.read(sessionProvider.future);
    expect(container.read(sessionProvider).value!.can('refund.issue'), false);
    api.permissions = ['access.request', 'refund.issue'];
    await tester.pump(sessionRefresh); await tester.pump(); await container.read(sessionProvider.future);
    expect(container.read(sessionProvider).value!.can('refund.issue'), true);
    expect(api.count, 2);
    sub.close(); container.dispose();
  });
}
