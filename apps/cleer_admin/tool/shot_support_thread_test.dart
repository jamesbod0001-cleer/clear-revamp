import 'dart:io';
import 'package:cleer_admin/ui/pages/support_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'shot_harness.dart';

// Invented sample data. SHOT_THREAD=wa_1 shows the WhatsApp version.
String _ago(Duration d) => DateTime.now().toUtc().subtract(d).toIso8601String();

void main() {
  final id = Platform.environment['SHOT_THREAD'] ?? 't1';
  testWidgets('support conversation', (tester) => shoot(tester, () => SupportThreadPage(id: id), (view, params) => switch (view) {
        'supportThread' => id.startsWith('wa_')
            ? {
                'thread': {'id': id, 'channel': 'WHATSAPP', 'status': 'HUMAN', 'subject': 'WhatsApp · Customer ••• 4821', 'userId': 'external-whatsapp', 'assignedAdminName': 'Ada Obi', 'createdAt': _ago(const Duration(hours: 2)), 'lastInboundAt': _ago(const Duration(minutes: 30))},
                'messages': [
                  {'id': 'm1', 'sender': 'USER', 'senderName': 'Customer', 'text': 'Hello, is Cleer safe for buying a laptop from Instagram?', 'createdAt': _ago(const Duration(minutes: 30))},
                  {'id': 'm2', 'sender': 'ADMIN', 'senderName': 'Ada Obi', 'text': 'Yes. Your money is held until you confirm the laptop arrived as described.', 'createdAt': _ago(const Duration(minutes: 24)), 'deliveryStatus': 'DELIVERED'},
                ],
                'replyBlocked': null,
              }
            : {
                'thread': {'id': id, 'channel': 'IN_APP', 'status': 'WAITING_HUMAN', 'subject': 'Seller has not sent my phone after 4 days', 'userId': 'u1', 'agreementId': 'a1', 'assignedAdminName': null,
                  'handoffSummary': 'Buyer paid ₦185,000 four days ago. The seller has not marked the phone as sent. Buyer wants a refund or a delivery date.',
                  'createdAt': _ago(const Duration(hours: 4)), 'updatedAt': _ago(const Duration(hours: 3, minutes: 10)), 'lastInboundAt': _ago(const Duration(hours: 3, minutes: 10))},
                'messages': [
                  {'id': 'm1', 'sender': 'USER', 'senderName': 'Chidi N.', 'text': 'I paid for an iPhone 13 four days ago and the seller has gone quiet.', 'createdAt': _ago(const Duration(hours: 4))},
                  {'id': 'm2', 'sender': 'AI', 'text': 'I am sorry about the wait. Your money is still held safely by Cleer. I can see the seller has not marked the phone as sent yet.', 'createdAt': _ago(const Duration(hours: 3, minutes: 58))},
                  {'id': 'm3', 'sender': 'USER', 'senderName': 'Chidi N.', 'text': 'I want to talk to a person please. I need my money back if he will not send it.', 'createdAt': _ago(const Duration(hours: 3, minutes: 12))},
                  {'id': 'm4', 'sender': 'SYSTEM', 'text': 'Passed to the support team', 'createdAt': _ago(const Duration(hours: 3, minutes: 10))},
                ],
                'replyBlocked': null,
              },
        _ => null,
      }));
}
