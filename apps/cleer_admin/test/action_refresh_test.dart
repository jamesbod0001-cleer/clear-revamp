import 'package:cleer_admin/data/admin_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _Api extends AdminApi {
  final reads = <String>[];
  @override
  Stream<Map<String, dynamic>> watchChanges() => const Stream.empty();
  @override
  Future<dynamic> query(String view, [Map<String, dynamic> params = const {}]) async {
    reads.add(view);
    return {'rows': const []};
  }
}

void main() {
  testWidgets('after a staff action goes through, every open page reads again at once', (tester) async {
    final api = _Api();
    final box = ProviderContainer(overrides: [adminApiProvider.overrideWithValue(api)]);
    box.listen(viewProvider(vk('serviceNotices')), (_, _) {});
    box.listen(viewProvider(vk('customers')), (_, _) {});
    await tester.pump();
    expect(api.reads, ['serviceNotices', 'customers']);

    adminActionDone();
    await tester.pump();
    expect(api.reads, ['serviceNotices', 'customers', 'serviceNotices', 'customers']);
    box.dispose();
  });

  testWidgets('revealed personal data is not read again on its own: each read is logged', (tester) async {
    final api = _Api();
    final box = ProviderContainer(overrides: [adminApiProvider.overrideWithValue(api)]);
    box.listen(viewProvider(vk('customer', {'id': 'u1', 'reveal': true})), (_, _) {});
    await tester.pump();
    expect(api.reads, ['customer']);

    adminActionDone();
    await tester.pump();
    expect(api.reads, ['customer']);
    box.dispose();
  });
}
