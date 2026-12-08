import 'package:cleer/domain/policies/agreement_action_policy.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/agreement_details_screen.dart' show paymentStatusText;
import 'package:cleer/ui/agreements/agreement_details/widgets/link_security_sheet.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations_en.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final sample = SampleData.ongoingAgreements.first;
final buyer = SampleData.guestUser.copyWith(id: 'buyer');
final seller = buyer.copyWith(id: 'seller');
Agreement deal(InitiatorRole role, AgreementStatus status) => sample.copyWith(
  status: status, initiatorRole: role,
  initiatorId: role == InitiatorRole.sender ? 'buyer' : 'seller',
  senderId: 'buyer', recipientId: 'seller', sender: buyer, recipient: seller,
);
class _User extends UserProfile {
  _User(this.user); final User user;
  @override Future<User?> build() async => user;
}
class _Deals extends UserOngoingAgreements {
  _Deals(this.agreement); final Agreement agreement;
  @override Future<List<Agreement>> build() async => [agreement];
}
void main() {
  test('link security is offered to the creator only, and never claims a lock the server does not enforce', () {
    final a = deal(InitiatorRole.sender, AgreementStatus.awaitingFunding);
    expect(pendingAgreementAwaitsOtherParty(a, 'seller'), isTrue);
    expect(canManageAgreementLink(a, 'seller'), isFalse);
    expect(canManageAgreementLink(a, 'buyer'), isTrue);
    expect(canManageAgreementLink(a, null), isFalse);
    expect(LinkSecuritySheet.phoneRow(locked: false, buyerCreated: false, masked: 'Not locked'), ('Locked to their number', 'No phone number is set for this link.', 'Off'));
    expect(LinkSecuritySheet.phoneRow(locked: true, buyerCreated: false, masked: '+234803•••00').$2, 'Only +234803•••00 can accept');
    // A buyer's offer is not held to the number: the row must not say locked, sent or "On".
    final offer = LinkSecuritySheet.phoneRow(locked: true, buyerCreated: true, masked: '+234803•••00');
    expect(offer.$1, 'Made for their number');
    expect(offer.$2, contains('not locked'));
    expect(offer.$2, isNot(contains('Only')));
    expect(offer.$3, isEmpty);
  });
  test('the payment row says held only while the money is really held', () {
    final l10n = AppLocalizationsEn();
    String? text(AgreementStatus s) => paymentStatusText(l10n, s);
    for (final s in [AgreementStatus.draft, AgreementStatus.awaitingRecipient, AgreementStatus.awaitingFunding]) {
      expect(text(s), 'Not yet paid', reason: '$s');
    }
    for (final s in [AgreementStatus.funded, AgreementStatus.inProgress, AgreementStatus.readyForRelease, AgreementStatus.disputed]) {
      expect(text(s), 'Paid · held safely', reason: '$s');
    }
    expect(text(AgreementStatus.processingRelease), 'Paid · being released');
    expect(text(AgreementStatus.released), 'Paid · released');
    expect(text(AgreementStatus.cancelled), isNull);
    expect(text(AgreementStatus.rejected), isNull);
  });
  for (final role in InitiatorRole.values) {
    test('acceptance is requested only from the invitee ($role)', () {
      final a=deal(role, AgreementStatus.awaitingRecipient);
      final invitee=role==InitiatorRole.sender?'seller':'buyer';
      final creator=role==InitiatorRole.sender?'buyer':'seller';
      expect(pendingAgreementNeedsAction(a, invitee), isTrue);
      expect(agreementUsesAcceptanceRoute(a, invitee), isTrue);
      expect(pendingAgreementNeedsAction(a, creator), isFalse);
      expect(pendingAgreementNeedsAction(a, null), isFalse);
      expect(pendingAgreementNeedsAction(a, 'stranger'), isFalse);
    });
    test('accepted seller opens details while buyer owes funding ($role)', () {
      final a=deal(role, AgreementStatus.awaitingFunding);
      expect(agreementUsesAcceptanceRoute(a, 'seller'), isFalse);
      expect(pendingAgreementNeedsAction(a, 'seller'), isFalse);
      expect(pendingAgreementAwaitsOtherParty(a, 'seller'), isTrue);
      expect(pendingAgreementNeedsAction(a, 'buyer'), isTrue);
      expect(pendingAgreementAwaitsOtherParty(a, 'buyer'), isFalse);
    });
    for(final user in [buyer,seller]) {
      test('homepage funding lists match role: $role / ${user.id}', () async {
        final c=ProviderContainer(overrides:[
          userProfileProvider.overrideWith(()=>_User(user)),
          userOngoingAgreementsProvider.overrideWith(()=>_Deals(deal(role, AgreementStatus.awaitingFunding))),
        ]);
        addTearDown(c.dispose);
        await c.read(userProfileProvider.future);
        await c.read(userOngoingAgreementsProvider.future);
        expect(c.read(needsActionAgreementsProvider),user.id=='buyer'?hasLength(1):isEmpty);
        expect(c.read(awaitingOtherPartyAgreementsProvider),user.id=='seller'?hasLength(1):isEmpty);
      });
    }
  }
  test('a buyer who accepted a seller’s deal but can’t pay yet opens the deal, not the accept page again', () {
    final ready = deal(InitiatorRole.recipient, AgreementStatus.awaitingFunding);
    expect(agreementUsesAcceptanceRoute(ready, 'buyer'), isTrue);
    expect(agreementUsesAcceptanceRoute(ready.copyWith(needsDeliveryAddress: true), 'buyer'), isFalse);
    expect(agreementUsesAcceptanceRoute(ready.copyWith(hasDeliveryAddress: true), 'buyer'), isFalse);
    expect(agreementUsesAcceptanceRoute(ready.copyWith(hasDeliveryAddress: true, deliveryChoice: 'SELF'), 'buyer'), isTrue);
    // Still to be accepted: the accept page, whatever delivery needs.
    expect(agreementUsesAcceptanceRoute(deal(InitiatorRole.recipient, AgreementStatus.awaitingRecipient).copyWith(needsDeliveryAddress: true), 'buyer'), isTrue);
  });
  test('funded and terminal agreements never reopen acceptance', () {
    for(final status in [AgreementStatus.funded,AgreementStatus.inProgress,AgreementStatus.cancelled,AgreementStatus.released]) {
      expect(agreementUsesAcceptanceRoute(deal(InitiatorRole.sender,status),'seller'),isFalse);
    }
  });
}
