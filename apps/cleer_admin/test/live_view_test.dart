import 'dart:async';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
class ChangingApi extends AdminApi {
  final changes = StreamController<Map<String, dynamic>>.broadcast();
  int count = 0;
  String status = 'OPEN';
  List<String> permissions = ['access.request'];
  @override Stream<Map<String, dynamic>> watchChanges() => changes.stream;
  @override Future<dynamic> query(String view, [Map<String, dynamic> params = const {}]) async { count++; if (view == 'me') return {'id': 'staff', 'name': 'Staff', 'email': 'staff@example.com', 'role': 'SUPER_ADMIN', 'permissions': permissions}; return {'status': status}; }
}
void main() {
  testWidgets('admin view rereads on committed change events without reopening the screen', (tester) async {
    final api = ChangingApi();
    final container = ProviderContainer(overrides: [adminApiProvider.overrideWithValue(api)]);
    final key = viewProvider(vk('disputes'));
    final subscription = container.listen(key, (_, __) {});
    await tester.pump();
    expect((await container.read(key.future))['status'], 'OPEN');
    api.status = 'RESOLVED'; api.changes.add({'kind': 'Dispute'});
    await tester.pump(); await tester.pump(const Duration(milliseconds: 200)); await tester.pump();
    expect(container.read(key).value['status'], 'RESOLVED');
    expect(api.count, 2);
    subscription.close(); container.dispose(); await api.changes.close();
  });
  testWidgets('automatic refresh does not repeat audited data reveals or AI requests', (tester) async {
    final api = ChangingApi(); final container = ProviderContainer(overrides: [adminApiProvider.overrideWithValue(api)]);
    final key = viewProvider(vk('user', {'reveal': true, 'reason': 'review customer request'}));
    final sub = container.listen(key, (_, __) {}); await tester.pump(); await container.read(key.future);
    api.changes.add({'kind': 'User'}); await tester.pump(const Duration(seconds: 12));
    expect(api.count, 1);
    sub.close(); container.dispose(); await api.changes.close();
  });
  testWidgets('staff grant changes refresh effective permissions without registering the device again', (tester) async {
    final api = ChangingApi(); final container = ProviderContainer(overrides: [adminApiProvider.overrideWithValue(api)]);
    final sub = container.listen(sessionProvider, (_, __) {});
    await tester.pump(); await container.read(sessionProvider.future);
    expect(container.read(sessionProvider).value!.can('refund.issue'), false);
    api.permissions = ['access.request', 'refund.issue']; api.changes.add({'kind': 'StaffAccessGrant'});
    await tester.pump(); await tester.pump(); await container.read(sessionProvider.future);
    expect(container.read(sessionProvider).value!.can('refund.issue'), true);
    expect(api.count, 2);
    sub.close(); container.dispose(); await api.changes.close();
  });

}
