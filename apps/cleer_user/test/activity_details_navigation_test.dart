import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/extensions/agreement_ui_extensions.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/widgets/activity_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'screenshots/harness.dart';
void main() {
  testWidgets('activity row opens its specific details route', (tester) async {
    final activity = Activity(id: 'payment-activity', userId: 'buyer', type: ActivityType.payment, heading: 'Payment secured', supportingText: 'For your order', createdAt: DateTime(2026));
    await pumpScreen(tester, Scaffold(body: Builder(builder: (context) => ActivityCard(activity: activity, onTap: () => ActivityDetailRoute(id: activity.id!).push(context)))), extraRoutes: [
      GoRoute(path: ActivityDetailRoute(id: activity.id!).location, builder: (_, _) => const Scaffold(body: Text('Payment activity details'))),
    ]);
    await tester.tap(find.text('Payment secured')); await tester.pumpAndSettle();
    expect(find.text('Payment activity details'), findsOneWidget);
  });
  test('counterparty names remain available without another users private User model', () {
    final a = SampleData.ongoingAgreements.first.copyWith(sender: null, recipient: null, senderId: SampleData.guestUser.id, recipientId: 'seller', recipientName: 'Ada Seller');
    expect(a.counterpartyName(SampleData.guestUser), 'Ada Seller');
    expect(a.isSentBy(SampleData.guestUser), isTrue);
  });
  test('initiator actions use scalar IDs when private nested profiles are absent', () {
    final a = SampleData.ongoingAgreements.first.copyWith(
      initiator: null, sender: null, recipient: null,
      initiatorId: SampleData.guestUser.id, senderId: SampleData.guestUser.id,
      recipientId: SampleData.chioma.id, status: AgreementStatus.awaitingRecipient,
    );
    // Waiting to be accepted: the other party acts, the initiator waits.
    expect(a.needsActionFrom(SampleData.guestUser), isFalse);
    expect(a.isAwaitingResponseFor(SampleData.guestUser), isTrue);
    expect(a.needsActionFrom(SampleData.chioma), isTrue);
    expect(a.counterpartyName(SampleData.guestUser), 'Seller');
    // Accepted and waiting for payment: the buyer acts even though they started it (a shop purchase), as on Home.
    final toPay = a.copyWith(status: AgreementStatus.awaitingFunding);
    expect(toPay.needsActionFrom(SampleData.guestUser), isTrue);
    expect(toPay.isAwaitingResponseFor(SampleData.guestUser), isFalse);
    expect(toPay.isAwaitingResponseFor(SampleData.chioma), isTrue);
  });
  testWidgets('closed agreement details identify the named counterparty', (tester) async {
    final a = SampleData.ongoingAgreements.first.copyWith(
      sender: null, recipient: null, senderId: SampleData.guestUser.id,
      recipientId: SampleData.chioma.id, recipientName: 'Ada Seller',
      status: AgreementStatus.cancelled, lastUpdatedBy: SampleData.chioma.id,
    );
    await pumpScreen(tester, Scaffold(body: Builder(builder: (context) => Text(a.getClosedReason(context, currentUser: SampleData.guestUser)!))));
    expect(find.text('Cancelled by Ada Seller'), findsOneWidget);
    expect(find.textContaining('other party'), findsNothing);
  });

}
