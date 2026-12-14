import 'package:cleer/domain/providers/page_notes_store.dart';
import 'package:cleer/ui/business/tools/tool_screens_a.dart';
import 'package:cleer/ui/business/tools/tool_screens_b.dart';
import 'package:cleer/ui/business/widgets/business_tools_screen.dart';
import 'package:cleer/ui/business/tools/tools_data.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/details_test.dart' show guestOverrides;
import 'screenshots/harness.dart';

const _phone = Size(390, 844);

Future<void> _open(WidgetTester tester, Widget screen, {Size size = _phone}) => pumpScreen(tester, screen, size: size, overrides: guestOverrides);

Future<void> _tap(WidgetTester tester, String text) async {
  final f = find.text(text).last;
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.tap(f);
  await tester.pump();
}

void main() {
  testWidgets('hub: grid follows the business type and holds the storefront', (tester) async {
    await _open(tester, const BusinessToolsScreen(), size: const Size(390, 2600));
    expect(find.text('Business tools'), findsOneWidget);
    expect(find.text('Autopilot is on'), findsOneWidget);
    expect(find.text('A gown sold, packed, delivered and paid while you slept'), findsOneWidget);
    expect(find.text('My storefront'), findsOneWidget);
    for (final k in modeDefs[BizMode.products]!.$2.split(' ')) {
      expect(find.text(toolDefs[k]!.$1), findsOneWidget, reason: k);
    }
    await snap(tester, 'tools_hub_products');
    await _tap(tester, 'Services');
    expect(find.text('Bookings filled, reminded and paid without a single call'), findsOneWidget);
    expect(find.text('Bookings'), findsOneWidget);
    expect(find.text('Pre-orders'), findsNothing);
    await _tap(tester, 'Contractors');
    expect(find.text('Staged jobs'), findsOneWidget);
    await _tap(tester, 'Freelance & gigs');
    expect(find.text('Deliver work'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('every tool on any business type sits under one hub heading', () {
    final grouped = [for (final g in toolGroups) ...g.$2];
    expect(grouped.toSet().length, grouped.length, reason: 'a tool is listed under two headings');
    for (final m in BizMode.values) {
      for (final k in modeDefs[m]!.$2.split(' ')) {
        expect(grouped, contains(k), reason: '$k has no heading');
      }
    }
    for (final k in grouped) {
      expect(toolDefs.keys, contains(k));
    }
  });

  testWidgets('hub: Products shows the five headings in order with every tool under its own heading', (tester) async {
    await pumpScreen(tester, const BusinessToolsScreen(), size: const Size(390, 2600), overrides: [...guestOverrides, localFlagsProvider.overrideWithValue(LocalFlags(read: (_) async => null, write: (_, _) async {}))]);
    await tester.pump();
    double top(Finder f) => tester.getTopLeft(f).dy;
    final heads = [for (final id in ['sell', 'paid', 'customers', 'delivery', 'records']) top(find.byKey(ValueKey('tools-group-$id')))];
    expect(heads, [...heads]..sort());
    expect(find.text('Sell'), findsOneWidget);
    expect(find.text('Get paid'), findsOneWidget);
    expect(find.text('Records'), findsOneWidget);
    final shown = modeDefs[BizMode.products]!.$2.split(' ');
    for (final (i, (_, keys)) in toolGroups.indexed) {
      for (final k in keys.where(shown.contains)) {
        final y = top(find.text(toolDefs[k]!.$1));
        expect(y, greaterThan(heads[i]), reason: k);
        if (i + 1 < heads.length) expect(y, lessThan(heads[i + 1]), reason: k);
      }
    }
    // Bringing products in needs a signed-in seller, so the preview does not offer it.
    expect(find.text('Import products'), findsNothing);
    expect(find.text('Everything for running your business, grouped by what you want to do.'), findsOneWidget);
    await snap(tester, 'tools_hub_grouped');
  });

  testWidgets('every hub card opens its screen', (tester) async {
    await _open(tester, const BusinessToolsScreen(), size: const Size(390, 2800));
    const titles = {
      'today': 'While you were away', 'customers': 'Your best week is coming', 'promote': 'Post now', 'supplier': 'Buying stock', 'pre': 'Pre-order',
      'voice': 'Now say what it is', 'warn': 'Orders waiting to ship', 'stock': 'Try it: a buyer pays for a gown', 'delivery': 'From Lekki to', 'track': 'Order #8F2K',
      'split': 'Example deal released', 'crypto': 'Accept USDT on my links', 'books': 'Profit this week', 'statement': 'Download PDF', 'staff': 'Bisi Ibrahim',
    };
    for (final e in titles.entries) {
      await _tap(tester, toolDefs[e.key]!.$1);
      await tester.pumpAndSettle();
      expect(find.text(e.value), findsWidgets, reason: e.key);
      await tester.tap(find.byIcon(PhosphorIconsRegular.arrowLeft).last);
      await tester.pumpAndSettle();
    }
    await _tap(tester, 'Autopilot is on');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Autopilot rules'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('autopilot plays the deal step by step', (tester) async {
    await _open(tester, const AutopilotToolScreen(), size: const Size(390, 1500));
    expect(find.text('8 steps'), findsOneWidget);
    expect(find.text('1 step'), findsOneWidget);
    await snap(tester, 'tools_auto');
    await _tap(tester, 'Watch a deal run itself');
    expect(find.text('Running…'), findsOneWidget);
    expect(find.text('1 steps'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 9000));
    await tester.pump();
    expect(find.text('Watch again'), findsOneWidget);
    await _tap(tester, 'Reply to buyers when I\'m busy');
    expect(tester.takeException(), isNull);
  });

  testWidgets('each business mode reaches the end of its Autopilot demo', (tester) async {
    await _open(tester, const BusinessToolsScreen(), size: const Size(390, 2200));
    for (final mode in BizMode.values) {
      await _tap(tester, modeDefs[mode]!.$1);
      await _tap(tester, 'Autopilot is on');
      await tester.pumpAndSettle();
      final flow = autoFlows[mode]!;
      expect(find.text(flow.deal), findsOneWidget);
      await _tap(tester, 'Watch a deal run itself');
      for (var step = 0; step < flow.steps.length; step++) {
        await tester.pump(const Duration(milliseconds: 900));
      }
      expect(find.text('Watch again'), findsOneWidget);
      await tester.tap(find.byIcon(PhosphorIconsRegular.arrowLeft).last);
      await tester.pumpAndSettle();
      expect(find.text(flow.head), findsOneWidget);
    }
  });

  testWidgets('today: acting on a task marks it done', (tester) async {
    await _open(tester, TodayToolScreen(open: (_, _) {}), size: const Size(390, 1000));
    expect(find.text('Needs you · 2 left'), findsOneWidget);
    await snap(tester, 'tools_today');
    await _tap(tester, 'Approve');
    expect(find.text('Needs you · 1 left'), findsOneWidget);
    expect(find.text('Reorder sent. Chidi is paid in stages through Cleer.'), findsOneWidget);
    await _tap(tester, 'Reply');
    expect(find.text('Needs you · all clear'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('customers: campaign sends and reports the result', (tester) async {
    await _open(tester, const CustomersToolScreen(), size: const Size(390, 1000));
    await snap(tester, 'tools_customers');
    await _tap(tester, 'Message 128 buyers');
    expect(find.text('Sending on WhatsApp…'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1700));
    expect(find.text('128 sent · 9 paid already · ₦214,000 locked'), findsOneWidget);
    await _tap(tester, 'Repeat 34');
    expect(find.text('Send thank-you offer'), findsOneWidget);
  });

  testWidgets('promote: tabs change the post and Post now confirms', (tester) async {
    await _open(tester, const PromoteToolScreen(), size: const Size(390, 1000));
    expect(find.text('214 happy buyers'), findsOneWidget);
    await snap(tester, 'tools_promote');
    await _tap(tester, 'New in');
    expect(find.text('Ankara gowns, sizes 10–16'), findsOneWidget);
    await _tap(tester, 'Post now');
    expect(find.text('Posted to WhatsApp status and Instagram story'), findsOneWidget);
  });

  testWidgets('buying stock releases stage by stage', (tester) async {
    await _open(tester, const SupplierToolScreen(), size: const Size(390, 900));
    expect(find.text('₦315,000 still locked'), findsOneWidget);
    await snap(tester, 'tools_supplier');
    await _tap(tester, 'Photos received · release ₦135,000');
    expect(find.text('₦180,000 still locked'), findsOneWidget);
    await _tap(tester, 'Stock checked · release ₦180,000');
    expect(find.text('Stock received · Chidi paid in full'), findsOneWidget);
    expect(find.text('₦0 still locked'), findsOneWidget);
  });

  testWidgets('pre-order outcomes', (tester) async {
    await _open(tester, const PreOrderToolScreen(), size: const Size(390, 1000));
    await snap(tester, 'tools_pre');
    await _tap(tester, 'Shipment failed');
    expect(find.text('₦912,000 refunded to 38 buyers'), findsOneWidget);
    await _tap(tester, 'Share pre-order link');
    expect(find.textContaining('cleerpayments.com/p/WIG-DEC'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('voice note becomes a listing', (tester) async {
    await _open(tester, const VoiceListingToolScreen(), size: const Size(390, 1000));
    await snap(tester, 'tools_voice');
    await _tap(tester, 'Hold to record');
    expect(find.text('Listening…'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1700));
    expect(find.text('Writing your listing…'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1700));
    expect(find.text('Listing ready · check before posting'), findsOneWidget);
    await snap(tester, 'tools_voice_done');
  });

  testWidgets('check a buyer: clean, reported, and report sent', (tester) async {
    await _open(tester, const BuyerWarningsToolScreen(), size: const Size(390, 1000));
    await _tap(tester, 'Tola Martins');
    expect(find.text('No reports'), findsOneWidget);
    await _tap(tester, 'Kene Obi');
    expect(find.text('3 sellers reported this number'), findsOneWidget);
    await snap(tester, 'tools_warn');
    await _tap(tester, 'Refused delivery');
    expect(find.textContaining('Report sent: "Refused delivery"'), findsOneWidget);
  });

  testWidgets('stock: a sale reserves a piece and the last one pauses the link', (tester) async {
    await _open(tester, const StockToolScreen(), size: const Size(390, 900));
    for (final msg in ['Tola paid ₦27,500. 1 gown reserved for her.', 'Tola paid ₦27,500. 1 gown reserved for her.', 'Tola paid ₦27,500. Last gown reserved for her. Link paused.', 'Gown is sold out. The payment link stopped taking orders.']) {
      await _tap(tester, 'Try it: a buyer pays for a gown');
      expect(find.text(msg), findsOneWidget);
    }
    expect(find.text('Sold out · link paused'), findsOneWidget);
    await snap(tester, 'tools_stock');
  });

  testWidgets('books: receipts lower the profit', (tester) async {
    await _open(tester, const BooksToolScreen(), size: const Size(390, 1000));
    expect(find.text('₦106,000'), findsOneWidget);
    await snap(tester, 'tools_books');
    await _tap(tester, 'Snap a receipt');
    expect(find.text('₦102,500'), findsOneWidget);
  });

  testWidgets('statement: period changes the figures', (tester) async {
    await _open(tester, const StatementToolScreen(), size: const Size(390, 1000));
    expect(find.text('₦2,610,000'), findsOneWidget);
    expect(find.text('₦435,000'), findsOneWidget);
    await snap(tester, 'tools_statement');
    await _tap(tester, '12 months');
    expect(find.text('₦4,980,000'), findsOneWidget);
  });

  testWidgets('staff, split and delivery prices respond to taps', (tester) async {
    await _open(tester, const StaffToolScreen(), size: const Size(390, 1000));
    await snap(tester, 'tools_staff');
    await _tap(tester, 'Invite staff');
    expect(find.textContaining('Invite sent on WhatsApp'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('split payouts: shares switch off and a helper is added', (tester) async {
    await _open(tester, const SplitToolScreen(), size: const Size(390, 1000));
    expect(find.text('₦21,600'), findsOneWidget); // you: 45% of ₦48,000
    await snap(tester, 'tools_split');
    await _tap(tester, 'Ngozi Eze');
    expect(find.text('₦36,000'), findsOneWidget); // 75%
    await _tap(tester, 'Add someone');
    expect(find.text('Kunle Ade'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('delivery prices: Autopilot pick and your pick', (tester) async {
    await _open(tester, const DeliveryPricesToolScreen(), size: const Size(390, 1000));
    expect(find.text('Autopilot pick'), findsOneWidget);
    await snap(tester, 'tools_delivery');
    await _tap(tester, 'inDrive Courier');
    expect(find.text('Your pick'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('booking outcomes', (tester) async {
    await _open(tester, const BookingToolScreen(), size: const Size(390, 1000));
    await snap(tester, 'tools_booking');
    await _tap(tester, 'Client no-show');
    expect(find.text('You keep ₦24,000 · ₦56,000 refunded'), findsOneWidget);
  });

  testWidgets('quote is accepted and opens the staged job, which pays out stage by stage', (tester) async {
    await _open(tester, const QuoteToolScreen(), size: const Size(390, 1000));
    await snap(tester, 'tools_quote');
    await _tap(tester, 'Send quote');
    expect(find.text('Sent on WhatsApp · waiting for Mrs. Bello'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1900));
    expect(find.text('Accepted · ₦1,170,000 paid & locked'), findsOneWidget);
    await _tap(tester, 'Open job');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Kitchen · Mrs. Bello'), findsOneWidget);
    expect(find.text('₦1,170,000 still locked'), findsOneWidget);
    await _tap(tester, 'Client wants something extra?');
    expect(find.text('Marble worktop · change'), findsOneWidget);
    for (final label in ['Send photos: Start', 'Send photos: Cabinets in', 'Send photos: Finished', 'Send photos: Marble worktop']) {
      await _tap(tester, label);
      expect(find.text('Mrs. Bello is checking the photos'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1900));
      await tester.pump();
    }
    expect(find.text('Job complete · paid in full'), findsOneWidget);
    expect(find.text('₦1,350,000'), findsOneWidget);
    await snap(tester, 'tools_job_done');
  });

  testWidgets('deliver work: changes, then silence pays automatically', (tester) async {
    await _open(tester, const DeliverToolScreen(), size: const Size(390, 1000));
    await _tap(tester, 'Send work for review');
    expect(find.text('Zuri has 5 days to reply'), findsOneWidget);
    await snap(tester, 'tools_deliver');
    await _tap(tester, 'Asks for changes');
    expect(find.text('Revision 1 of 2. Included in the price.'), findsOneWidget);
    await _tap(tester, 'Send revised work');
    await _tap(tester, 'Goes silent');
    expect(find.text('5 days, no reply · ₦150,000 released'), findsOneWidget);
  });

  testWidgets('USDT: a payment converts to naira; plans renew; tracking advances', (tester) async {
    await _open(tester, const CryptoToolScreen(), size: const Size(390, 1100));
    await _tap(tester, 'Try it: a buyer abroad pays');
    expect(find.text('Chioma in London sent 35.20 USDT · converting…'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1900));
    expect(find.text('₦52,100'), findsOneWidget);
    await snap(tester, 'tools_crypto');
    await _tap(tester, 'Accept USDT on my links');
    expect(find.text('Turn on USDT first'), findsOneWidget);
  });

  testWidgets('monthly plans renew', (tester) async {
    await _open(tester, const PlansToolScreen(), size: const Size(390, 1000));
    expect(find.text('₦810,000'), findsOneWidget);
    await _tap(tester, 'Try it: a new month starts');
    await tester.pump(const Duration(milliseconds: 1900));
    expect(find.text('17 clients renewed automatically · ₦765,000 locked'), findsOneWidget);
    await snap(tester, 'tools_plans');
  });

  testWidgets('tracking link advances', (tester) async {
    await _open(tester, const TrackToolScreen(), size: const Size(390, 1000));
    expect(find.text('Today, 2–4 pm'), findsOneWidget);
    await _tap(tester, 'Next update');
    expect(find.text('About 25 min'), findsOneWidget);
    await _tap(tester, 'Next update');
    expect(find.text('Rider is here'), findsOneWidget);
    await snap(tester, 'tools_track');
    expect(tester.takeException(), isNull);
  });
}
