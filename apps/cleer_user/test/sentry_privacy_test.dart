import 'package:cleer/config/sentry_privacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

void main() {
  test('secret pages keep their prefix and hide the rest; other pages are left as they are', () {
    expect(scrubPath('/w/pin/abc123'), '/w/hidden');
    expect(scrubPath('/t/tok-9'), '/t/hidden');
    expect(scrubPath('/o/K7P2'), '/o/hidden');
    expect(scrubPath('/door/K7P2/tok'), '/door/hidden');
    expect(scrubPath('/a/C2SF-2LCN-2BJ4'), '/a/hidden');
    expect(scrubPath('/pod/K7P2'), '/pod/hidden');
    expect(scrubPath('/agreements/details/a1'), '/agreements/details/a1');
    expect(scrubPath('/s/zainab-hair'), '/s/zainab-hair');
  });

  test('phone numbers, account numbers and emails are hidden from text; short numbers stay', () {
    expect(scrubText('No user for +234 803 000 0000'), 'No user for [number]');
    expect(scrubText('account 0123456789 failed'), 'account [number] failed');
    expect(scrubText('sent to ada.o@example.com'), 'sent to [email]');
    expect(scrubText('CLR-NET-4f2 status 503 after 450000 naira'), 'CLR-NET-4f2 status 503 after 450000 naira');
  });

  test('navigation breadcrumbs keep the page names and lose the route values', () {
    final crumb = Breadcrumb(category: 'navigation', data: {
      'state': 'didPush',
      'from': 'details/:id',
      'to': '/create_password',
      'to_arguments': {'phoneNumber': '+2348030000000'},
      'from_arguments': {'id': 'a1', 'counterparty': 'Ada Okafor'},
    });
    final out = scrubSentryBreadcrumb(crumb, Hint())!;
    expect(out.data, {'state': 'didPush', 'from': 'details/:id', 'to': '/create_password'});
  });

  test('errors: the page address loses its query and secret part, and the message its phone number', () {
    final event = SentryEvent(
      message: SentryMessage('Lookup failed for 08030000000'),
      transaction: '/w/pin/abc123',
      request: SentryRequest(url: 'https://testing.cleerpayments.com/o/K7P2', queryString: 'k=track-key', fragment: 'x'),
    );
    final out = scrubSentryEvent(event, Hint())!;
    expect(out.request!.url, 'https://testing.cleerpayments.com/o/hidden');
    expect(out.request!.queryString, isNull);
    expect(out.request!.fragment, isNull);
    expect(out.transaction, '/w/hidden');
    expect(out.message!.formatted, 'Lookup failed for [number]');
  });

  test('screen-load transactions lose the route arguments', () async {
    SentryTransaction? sent;
    final options = SentryOptions(dsn: 'https://key@o0.ingest.sentry.io/0')
      ..tracesSampleRate = 1
      ..beforeSendTransaction = (t, hint) {
        sent = scrubSentryTransaction(t, hint);
        return null; // nothing leaves the test
      };
    final hub = Hub(options);
    final span = hub.startTransaction('receipt', 'ui.load');
    span.setData('route_settings_arguments', {'counterparty': 'Ada Okafor'});
    span.setData('kept', 1);
    await span.finish();
    expect(sent, isNotNull);
    // ignore: deprecated_member_use
    expect(sent!.extra, {'kept': 1});
    expect(sent!.contexts.trace!.data, {'kept': 1});
  });
}
