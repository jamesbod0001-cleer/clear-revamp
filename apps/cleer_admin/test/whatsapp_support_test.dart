import 'dart:async';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/l10n/generated/app_localizations.dart';
import 'package:cleer_admin/ui/pages/support_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class InboxApi extends AdminApi {
  final changes = StreamController<Map<String, dynamic>>.broadcast();
  final actions = <Map<String, dynamic>>[];
  final queries = <Map<String, dynamic>>[];
  bool blocked = false;
  bool failSend = false;
  String delivery = 'ACCEPTED';
  @override
  Stream<Map<String, dynamic>> watchChanges() => changes.stream;
  @override
  Future<dynamic> query(
    String view, [
    Map<String, dynamic> params = const {},
  ]) async {
    queries.add({'view': view, ...params});
    if (view == 'support') return <Map<String, dynamic>>[];
    if (view == 'supportThread')
      return {
        'thread': {
          'id': 'wa_test',
          'channel': 'WHATSAPP',
          'status': 'WAITING_HUMAN',
          'subject': 'WhatsApp · Customer',
          'userId': 'external-whatsapp',
        },
        'messages': [
          {
            'id': 'm',
            'sender': 'ADMIN',
            'senderName': 'Agent',
            'text': 'How can we help?',
            'createdAt': '2026-11-13T12:00:00Z',
            'deliveryStatus': delivery,
          },
        ],
        'replyBlocked': blocked
            ? 'WhatsApp replies are not enabled yet.'
            : null,
      };
    throw StateError(view);
  }

  @override
  Future<ActionResult> action(
    String action,
    Map<String, dynamic> payload, {
    String? reason,
  }) async {
    actions.add({'action': action, ...payload});
    if (failSend) throw AdminError('ERROR', 'Acceptance unconfirmed');
    return const ActionResult(ok: true, message: 'Accepted');
  }
}

void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget page,
    InboxApi api,
    Size size,
  ) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(api.changes.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [adminApiProvider.overrideWithValue(api)],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: page),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'phone inbox has channel selection without overflowing at 320px',
    (tester) async {
      final api = InboxApi();
      await pump(tester, const SupportPage(), api, const Size(320, 740));
      await tester.tap(find.text('WhatsApp'));
      await tester.pumpAndSettle();
      expect(api.queries.last['channel'], 'WHATSAPP');
      expect(find.textContaining('No WhatsApp conversations'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'phone conversation is readable and unverified WhatsApp contacts have no financial profile link',
    (tester) async {
      final api = InboxApi();
      await pump(
        tester,
        const SupportThreadPage(id: 'wa_test'),
        api,
        const Size(390, 844),
      );
      expect(find.text('How can we help?'), findsOneWidget);
      expect(find.textContaining('delivery pending'), findsOneWidget);
      await tester.tap(find.text('Context'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Their Cleer identity has not been verified'),
        findsOneWidget,
      );
      expect(find.text('Open user'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'desktop reply keeps its request id on timeout and uses a separate no-message resolution action',
    (tester) async {
      final api = InboxApi()..failSend = true;
      await pump(
        tester,
        const SupportThreadPage(id: 'wa_test'),
        api,
        const Size(1280, 900),
      );
      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Send'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Hello',
      );
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Send'))
            .onPressed,
        isNotNull,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Send'));
      await tester.pumpAndSettle();
      expect(api.actions.length, 2);
      expect(api.actions[0]['requestId'], api.actions[1]['requestId']);
      expect(api.actions[0]['requestId'], matches(RegExp(r'^[a-f0-9]{32}$')));
      api.failSend = false;
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OutlinedButton, 'Resolve'));
      await tester.pumpAndSettle();
      expect(api.actions.last['action'], 'support.resolve');
      expect(api.actions.last.containsKey('text'), isFalse);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'server hold disables sending and live delivery receipts update the open thread',
    (tester) async {
      final api = InboxApi()..blocked = true;
      await pump(
        tester,
        const SupportThreadPage(id: 'wa_test'),
        api,
        const Size(390, 844),
      );
      expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Send'))
            .onPressed,
        isNull,
      );
      api.delivery = 'DELIVERED';
      api.changes.add({'kind': 'SupportMessage'});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(find.text('Delivered'), findsOneWidget);
      expect(api.actions, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
