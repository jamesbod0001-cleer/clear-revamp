import 'package:cleer/ui/core/format/lagos_date.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Lagos is already on the next day during a US evening', () {
    // 2 Dec 21:08 in Texas is 3 Dec 03:08 UTC, which is 3 Dec in Lagos (deal ZF9L-EL65-7FTV picked 2 Dec).
    expect(lagosToday(DateTime.utc(2026, 12, 3, 3, 8)), DateTime(2026, 12, 3));
    expect(lagosToday(DateTime.utc(2026, 12, 2, 22, 59)), DateTime(2026, 12, 2));
    expect(lagosToday(DateTime.utc(2026, 12, 2, 23, 0)), DateTime(2026, 12, 3));
  });
}
