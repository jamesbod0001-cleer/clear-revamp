import 'dart:async';
import 'package:cleer_api/src/sync/live_refresh.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('events during a read schedule one fresh follow-up without overlapping reads', () async {
    var calls = 0, active = 0, maxActive = 0;
    final first = Completer<void>();
    final sync = LiveRefreshController(refresh: () async {
      calls++; active++; if (active > maxActive) maxActive = active;
      if (calls == 1) await first.future;
      active--;
    });
    final pending = sync.request();
    sync.request(); sync.request(); first.complete(); await pending;
    expect(calls, 2); expect(maxActive, 1); sync.dispose();
  });
  testWidgets('bursts coalesce, pause stops requests and resume reconciles once', (tester) async {
    var calls = 0;
    final sync = LiveRefreshController(refresh: () async { calls++; });
    sync.notify(); sync.notify(); sync.notify();
    await tester.pump(const Duration(milliseconds: 500));
    expect(calls, 0); // still collecting the burst
    sync.notify();
    await tester.pump(const Duration(milliseconds: 600));
    expect(calls, 1);
    sync.pause(); sync.notify(); await sync.request();
    await tester.pump(const Duration(seconds: 6)); expect(calls, 1);
    sync.resume(); await tester.pump(); expect(calls, 2);
    sync.dispose(); await tester.pump(const Duration(seconds: 6)); expect(calls, 2);
  });
  testWidgets('slow reads do not accumulate periodic follow-up requests', (tester) async {
    var reads = 0;
    final blocked = Completer<void>();
    final sync = LiveRefreshController(interval: const Duration(seconds: 1), refresh: () async {
      reads++;
      if (reads == 1) await blocked.future;
    });
    sync.start();
    await tester.pump(const Duration(seconds: 1));
    expect(reads, 1);
    await tester.pump(const Duration(seconds: 8));
    expect(reads, 1);
    blocked.complete(); await tester.pump();
    expect(reads, 1);
    await tester.pump(const Duration(seconds: 1));
    expect(reads, 2);
    sync.dispose();
  });
  test('failed refresh can recover and never exposes unhandled background errors', () async {
    var calls = 0, errors = 0;
    final sync = LiveRefreshController(refresh: () async { calls++; if (calls == 1) throw StateError('offline'); }, onError: (_, __) => errors++);
    await sync.request(); await sync.request();
    expect(calls, 2); expect(errors, 1); sync.dispose();
  });
}
