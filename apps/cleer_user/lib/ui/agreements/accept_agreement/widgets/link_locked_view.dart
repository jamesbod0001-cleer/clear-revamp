import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_core/config/app_config.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:gap/gap.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

/// Shown by AcceptAgreementScreen when joinAgreement/getAgreementPreview throws
/// LINK_LOCKED_TO_OTHER_NUMBER, LINK_EXPIRED, LINK_ALREADY_USED or LINK_UNAVAILABLE.
enum LinkBlockReason { otherNumber, otherAccount, expired, used, unavailable }

LinkBlockReason? linkBlockReasonFrom(Object error) {
  final m = error.toString();
  if (m.contains('LINK_LOCKED_TO_OTHER_NUMBER'))
    return LinkBlockReason.otherNumber;
  if (m.contains('LINK_ASSIGNED_TO_OTHER_ACCOUNT'))
    return LinkBlockReason.otherAccount;
  if (m.contains('LINK_EXPIRED')) return LinkBlockReason.expired;
  if (m.contains('LINK_ALREADY_USED')) return LinkBlockReason.used;
  if (m.contains('LINK_UNAVAILABLE') || m.contains('no longer available'))
    return LinkBlockReason.unavailable;
  return null;
}

class LinkLockedView extends StatelessWidget {
  const LinkLockedView({
    super.key,
    required this.reason,
    this.lockedToMasked,
    this.onReport,
  });
  final LinkBlockReason reason;
  final String? lockedToMasked;
  final VoidCallback? onReport;

  @override
  Widget build(BuildContext context) {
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
        tr.thisLinkHasAlreadyBeenUsed,
        tr.someoneAlreadyAcceptedThisAgreementLinks,
        true,
      ),
      LinkBlockReason.unavailable => (
        tr.thisLinkIsnTAvailable,
        tr.itMayHaveBeenCancelledRevoked,
        false,
      ),
    };
    void report() => onReport != null ? onReport!() : const ScamShieldRoute().push(context);
    return ColoredBox(
      color: const Color(0xFFF6F7F9),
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
                      color: scam ? const Color(0xFFFBEEF2) : const Color(0xFFFDF0E3),
                      border: Border.all(color: scam ? const Color(0xFFEED8D8) : const Color(0xFFF1DCC2), width: 2),
                    ),
                    child: Center(
                      child: PhosphorIcon(scam ? PhosphorIconsBold.lockKey : PhosphorIconsBold.clockCountdown,
                          size: 42, color: scam ? const Color(0xFF9F1B1D) : const Color(0xFF7A4A12)),
                    ),
                  ),
                  const Gap(18),
                  Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600, height: 1.3, color: Color(0xFF1C211C))),
                  const Gap(12),
                  Text(body, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w400, height: 1.5, color: Color(0xFF575C57))),
                ]),
              ),
              if (scam) ...[
                Material(
                  color: const Color(0xFF9F1B1D),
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
                    child: Text(tr.verifyADifferentLink, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3, color: Color(0xFF365287))),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// Top bar of every shared-link screen: "Close" and the proof that this is the real Cleer.
class LinkHeaderBar extends StatelessWidget {
  const LinkHeaderBar({super.key});

  @override
  Widget build(BuildContext context) {
    void close() => context.canPop() ? context.pop() : HomeRoute().go(context);
    return Container(
      decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: Color(0xFFE6E8EB)))),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(children: [
        InkWell(
          onTap: close,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(tr.linkClose, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: Color(0xFF365287))),
          ),
        ),
        const Gap(8),
        Expanded(
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(color: const Color(0xFFEEFDF3), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFBFF5D3))),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              const PhosphorIcon(PhosphorIconsFill.sealCheck, size: 12, color: Color(0xFF205634)),
              const Gap(6),
              Flexible(
                child: Text(tr.linkGenuineShort(AppConfig.publicHost),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1.3, color: Color(0xFF205634))),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}
