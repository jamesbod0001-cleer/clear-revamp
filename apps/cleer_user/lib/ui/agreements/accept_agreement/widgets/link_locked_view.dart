import 'package:cleer/domain/providers/flutterwave/flutterwave_provider.dart';
import 'package:cleer/domain/providers/v7/cancel_providers.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/profile/payout_destination/widgets/add_bank_account_bottom_sheet.dart';
import 'package:cleer_core/cleer_core.dart' show CountryCode;
import 'package:cleer_core/config/app_config.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:gap/gap.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

/// Shown by AcceptAgreementScreen when joinAgreement/getAgreementPreview throws
/// LINK_LOCKED_TO_OTHER_NUMBER, LINK_EXPIRED, LINK_ALREADY_USED, LINK_UNAVAILABLE, DEAL_NOT_FOR_YOU or SIGN_IN_TO_CHECK.
///  - [used]: someone has already accepted the deal and the viewer is not on it.
///  - [notForYou]: the deal pays into a bank account the buyer named, and the viewer has not saved it as theirs.
///  - [signInToCheck]: the same kind of deal opened signed out: who it is for can only be checked once signed in.
enum LinkBlockReason { otherNumber, otherAccount, expired, used, unavailable, notFound, notForYou, signInToCheck }

/// Something that could be a Cleer deal code (older ones are 6 characters, newer XXXX-XXXX-XXXX).
final _codeShape = RegExp(r'^[A-Z0-9-]{4,20}$', caseSensitive: false);

/// [shortCode], when given, tells a mistyped link ("Agreement not found") from one that was real and has ended: the
/// server says the same for both so codes can't be probed, but a code that isn't the shape of one was never real.
LinkBlockReason? linkBlockReasonFrom(Object error, {String? shortCode}) {
  final m = error.toString();
  if (m.contains('AGREEMENT_NOT_FOUND') || m.contains('LINK_NOT_FOUND')) return LinkBlockReason.notFound;
  if (m.contains('DEAL_NOT_FOR_YOU')) return LinkBlockReason.notForYou;
  if (m.contains('SIGN_IN_TO_CHECK')) return LinkBlockReason.signInToCheck;
  if (m.contains('LINK_LOCKED_TO_OTHER_NUMBER'))
    return LinkBlockReason.otherNumber;
  if (m.contains('LINK_ASSIGNED_TO_OTHER_ACCOUNT'))
    return LinkBlockReason.otherAccount;
  if (m.contains('LINK_EXPIRED')) return LinkBlockReason.expired;
  if (m.contains('LINK_ALREADY_USED')) return LinkBlockReason.used;
  if (m.contains('LINK_UNAVAILABLE') || m.contains('no longer available'))
    return shortCode != null && !_codeShape.hasMatch(shortCode.trim()) ? LinkBlockReason.notFound : LinkBlockReason.unavailable;
  return null;
}

class LinkLockedView extends StatelessWidget {
  const LinkLockedView({
    super.key,
    required this.reason,
    this.lockedToMasked,
    this.onReport,
    this.shortCode,
    this.signedIn = true,
    this.onReload,
  });
  final LinkBlockReason reason;
  final String? lockedToMasked;
  final VoidCallback? onReport;

  /// The link's code: signing in comes back to it, and the account a bank-account deal pays into is read with it.
  final String? shortCode;
  final bool signedIn;

  /// Opens the link again (after a payout bank was added).
  final VoidCallback? onReload;

  @override
  Widget build(BuildContext context) {
    void signIn() => shortCode == null ? LoginRoute().go(context) : LoginRoute(redirectTo: '/a/$shortCode').go(context);
    final (title, body, scam) = switch (reason) {
      LinkBlockReason.otherNumber => (
        tr.thisAgreementIsForSomeoneElse,
        tr.itSLockedToSoYou('${lockedToMasked ?? tr.aDifferentNumber}'),
        true,
      ),
      LinkBlockReason.otherAccount => (
        'This agreement is for another account',
        'This link has not been accepted by you. Sign in with the seller or buyer account assigned to this agreement, or ask the sender to create a new agreement with the correct details.',
        false,
      ),
      LinkBlockReason.expired => (
        tr.thisLinkHasExpired,
        tr.askTheSenderToShareA,
        false,
      ),
      LinkBlockReason.used => (
        tr.dealAcceptedTitle,
        signedIn ? tr.dealAcceptedBody : '${tr.dealAcceptedBody} ${tr.dealAcceptedSignIn}',
        false,
      ),
      // The body names the account (bank and last four digits) below, once it is read.
      LinkBlockReason.notForYou => (tr.dealNotForYouTitle, '', false),
      LinkBlockReason.signInToCheck => (tr.dealSignInToCheckTitle, tr.dealSignInToCheckBody, false),
      // Prototype v2 · le1 and le2.
      LinkBlockReason.unavailable => (
        tr.pfxLinkGoneTitle,
        tr.pfxLinkGoneBody,
        false,
      ),
      LinkBlockReason.notFound => (
        tr.pfxLinkNotFoundTitle,
        tr.pfxLinkNotFoundBody,
        false,
      ),
    };
    void report() => onReport != null ? onReport!() : const ScamShieldRoute().push(context);
    // Nothing on these to accept or decline: the one thing to do is sign in, or add the account the deal pays into.
    final action = switch (reason) {
      LinkBlockReason.signInToCheck => (tr.dealSignIn, signIn),
      LinkBlockReason.used when !signedIn => (tr.dealSignIn, signIn),
      LinkBlockReason.notForYou => (tr.dealAddPayoutBank, () => _addPayoutBank(context)),
      _ => null,
    };
    final icon = switch (reason) {
      LinkBlockReason.used => PhosphorIconsBold.handshake,
      LinkBlockReason.notForYou || LinkBlockReason.signInToCheck => PhosphorIconsBold.bank,
      _ => scam ? PhosphorIconsBold.lockKey : PhosphorIconsBold.clockCountdown,
    };
    return ColoredBox(
      color: AppColors.surfaceMuted,
      child: Column(children: [
        const LinkHeaderBar(),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 30),
                child: Column(children: [
                  Container(
                    width: 96,
                    height: 96,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: scam ? AppColors.errorLight : AppColors.amberTint,
                      border: Border.all(color: scam ? AppColors.redBorder : AppColors.warningLight, width: 2),
                    ),
                    child: Center(
                      child: PhosphorIcon(icon, size: 42, color: scam ? AppColors.error : AppColors.amberText),
                    ),
                  ),
                  const Gap(18),
                  Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000)),
                  const Gap(12),
                  if (reason == LinkBlockReason.notForYou && shortCode != null)
                    _NamedAccountSentence(shortCode: shortCode!, style: _bodyStyle)
                  else
                    Text(reason == LinkBlockReason.notForYou ? tr.dealNotForYouBodyUnknown : body, textAlign: TextAlign.center, style: _bodyStyle),
                ]),
              ),
              if (action case (final label, final onTap)) ...[
                Material(
                  key: const Key('linkBlockAction'),
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(14),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onTap,
                    child: SizedBox(
                      height: 50,
                      child: Center(
                        child: Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.green1000)),
                      ),
                    ),
                  ),
                ),
                const Gap(16),
              ],
              if (scam) ...[
                Material(
                  color: AppColors.error,
                  borderRadius: BorderRadius.circular(14),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: report,
                    child: SizedBox(
                      height: 50,
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        const PhosphorIcon(PhosphorIconsBold.flag, size: 16, color: Colors.white),
                        const Gap(6),
                        Text(tr.reportThisLink, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.3, color: Colors.white)),
                      ]),
                    ),
                  ),
                ),
                const Gap(16),
              ],
              Center(
                child: InkWell(
                  onTap: () => VerifyLinkRoute().push(context),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Text(tr.verifyADifferentLink, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.brandDeep)),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }

  static const _bodyStyle = TextStyle(fontSize: 14, fontWeight: FontWeight.w400, height: 1.5, color: AppColors.grey700);

  /// The existing add-a-payout-bank sheet. Once one is added the link opens again: if it was the account the deal pays
  /// into, the deal shows in full.
  Future<void> _addPayoutBank(BuildContext context) async {
    final added = await AddBankAccountBottomSheet.show(context);
    if (added != null) onReload?.call();
  }
}

/// "It pays into OPay ••••9765. If that's your account…": the bank and the last four digits only, as the server tells
/// anyone signed in (namedPayout). Without them, the same sentence without the account.
class _NamedAccountSentence extends ConsumerWidget {
  const _NamedAccountSentence({required this.shortCode, required this.style});
  final String shortCode;
  final TextStyle style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final named = ref.watch(namedPayoutProvider(shortCode)).value;
    final bankName = named == null ? null : ref.watch(getBanksProvider(CountryCode.NG)).value?.where((b) => b.code == named.bankCode).firstOrNull?.name;
    final text = named == null ? tr.dealNotForYouBodyUnknown : tr.dealNotForYouBody('${bankName ?? tr.namedPayoutTheBank} ••••${named.last4}');
    return Text(text, key: const Key('dealNotForYouBody'), textAlign: TextAlign.center, style: style);
  }
}

/// Top bar of every shared-link screen: "Close" and the proof that this is the real Cleer.
class LinkHeaderBar extends StatelessWidget {
  const LinkHeaderBar({super.key});

  @override
  Widget build(BuildContext context) {
    void close() => context.canPop() ? context.pop() : HomeRoute().go(context);
    return Container(
      decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: AppColors.border))),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(children: [
        InkWell(
          onTap: close,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(tr.linkClose, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.brandDeep)),
          ),
        ),
        const Gap(8),
        Expanded(
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(color: AppColors.successLight, borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.green200)),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              const PhosphorIcon(PhosphorIconsFill.sealCheck, size: 12, color: AppColors.green850),
              const Gap(6),
              Flexible(
                child: Text(tr.linkGenuineShort(AppConfig.publicHost),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.green850)),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}
