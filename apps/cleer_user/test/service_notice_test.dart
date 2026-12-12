import 'package:cleer/ui/home/home/widgets/service_notice_banner.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.utc(2026, 12, 11, 12);
  ServiceNotice n(String id, int endsInMinutes) =>
      ServiceNotice(id: id, kind: 'PAYMENTS', title: 'Bank transfers are slow today', body: 'Your money is safe.', endsAt: now.add(Duration(minutes: endsInMinutes)));

  test('a notice is read from what the server sends, and a broken one is dropped', () {
    final ok = ServiceNotice.fromJson({'id': 'n1', 'kind': 'PAYOUTS', 'title': 'Payouts are delayed', 'body': 'Your money is safe.', 'endsAt': '2026-12-11T18:00:00Z'});
    expect(ok?.title, 'Payouts are delayed');
    expect(ok?.endsAt, DateTime.utc(2026, 12, 11, 18));
    expect(ServiceNotice.fromJson({'id': 'n2', 'title': '', 'body': 'x', 'endsAt': '2026-12-11T18:00:00Z'}), isNull);
    expect(ServiceNotice.fromJson({'id': 'n3', 'title': 'Hello there', 'body': 'x'}), isNull);
    expect(ServiceNotice.fromJson('nonsense'), isNull);
  });

  test('a notice stops showing once its time is up, even if the phone has not asked the server again', () {
    expect(noticesToShow([n('a', 30), n('b', -1)], const {}, now).map((x) => x.id), ['a']);
  });

  test('a notice the person closed stays closed', () {
    expect(noticesToShow([n('a', 30), n('b', 60)], const {'a'}, now).map((x) => x.id), ['b']);
  });
}
