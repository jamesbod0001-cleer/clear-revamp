import 'package:cleer/domain/policies/agreement_action_policy.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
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
  test('funded and terminal agreements never reopen acceptance', () {
    for(final status in [AgreementStatus.funded,AgreementStatus.inProgress,AgreementStatus.cancelled,AgreementStatus.released]) {
      expect(agreementUsesAcceptanceRoute(deal(InitiatorRole.sender,status),'seller'),isFalse);
    }
  });
}
