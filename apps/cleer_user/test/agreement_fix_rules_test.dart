import 'package:cleer/ui/agreements/accept_agreement/widgets/steps/agreement_details_step.dart' show guestMustSignInToDecline;
import 'package:cleer/ui/agreements/create_agreement/state/create_agreement_state.dart';
import 'package:cleer/ui/trusted/trusted_person_screens.dart' show trustedApprovedPage, trustedApprovedText;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter_test/flutter_test.dart';

AgreementPreview preview(InitiatorRole role, AgreementStatus status) => AgreementPreview(
      shortCode: 'AAAA-BBBB-CCCC', amount: 5000, currency: 'NGN', disbursementType: DisbursementType.oneTime,
      category: AgreementCategory.physicalGoods, description: 'Phone', initiatorRole: role, status: status);

void main() {
  test('declining is recorded and the sender told, so a guest signs in first for an offer or a request', () {
    final offer = preview(InitiatorRole.sender, AgreementStatus.awaitingRecipient);
    expect(guestMustSignInToDecline(signedIn: false, preview: offer), isTrue);
    expect(guestMustSignInToDecline(signedIn: true, preview: offer), isFalse);
    expect(guestMustSignInToDecline(signedIn: false, preview: preview(InitiatorRole.recipient, AgreementStatus.awaitingFunding)), isTrue);
  });

  test('a trusted person’s approval reads as released only when the money really moved', () {
    String page(String? release, {bool canRelease = true}) =>
        trustedApprovedPage(release: release, canRelease: canRelease, firstName: 'Kemi', owner: 'Ada', amount: '₦50,000').toString();
    expect(page('NONE'), isNot(contains('released ·')));
    expect(page('NONE'), contains('has not been released yet'));
    expect(page('NONE'), isNot(contains('has been paid')));
    expect(page(null), isNot(contains('has been paid')));
    expect(page('STARTED'), contains('on its way'));
    expect(page('STARTED'), isNot(contains('has been paid')));
    expect(page('PAID'), contains('The seller has been paid'));
    expect(page('NONE', canRelease: false), contains('We’ve told Ada it arrived and looks right.'));

    expect(trustedApprovedText('Kemi', canRelease: true, agreementStatus: AgreementStatus.readyForRelease), 'Kemi checked it. The money has not been released yet.');
    expect(trustedApprovedText('Kemi', canRelease: true, agreementStatus: AgreementStatus.processingRelease), 'Kemi checked it and released the money');
    expect(trustedApprovedText('Kemi', canRelease: false, agreementStatus: AgreementStatus.readyForRelease), contains('release when ready'));
  });

  test('a trusted person’s number may be typed with a leading 0 or 234', () {
    for (final typed in ['08023456789', '8023456789', '2348023456789']) {
      expect(isNigerianMobileLocal(nigerianLocalDigits(typed)), isTrue, reason: typed);
    }
    for (final typed in ['0802345678', '01234567890', '6023456789']) {
      expect(isNigerianMobileLocal(nigerianLocalDigits(typed)), isFalse, reason: typed);
    }
  });

  test('the number error never shows while a valid number is still being typed', () {
    for (final full in ['08023456789', '8023456789', '2348023456789']) {
      for (var i = 0; i <= full.length; i++) {
        expect(nigerianMobileTypedWrong(full.substring(0, i)), isFalse, reason: full.substring(0, i));
      }
    }
    for (final typed in ['1', '25', '01', '2341', '080234567890', '80234567891', '0802 345 67890']) {
      expect(nigerianMobileTypedWrong(typed), isTrue, reason: typed);
    }
  });
}
