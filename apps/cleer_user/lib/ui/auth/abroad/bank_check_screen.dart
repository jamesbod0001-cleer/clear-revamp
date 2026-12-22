import 'dart:async';

import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText, ProofUpload;
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart' show webSafeMaxWidth, webSafeQuality;
import 'package:cleer/domain/providers/v6/v6_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:image_picker/image_picker.dart';

/// An account number in groups of four, as people read one out: 7830 0142 55.
String groupedDigits(String number) => number.replaceAllMapped(RegExp(r'.{4}(?=.)'), (m) => '${m[0]} ');

/// Bank-Check: someone signing up from abroad proves a Nigerian bank account is theirs, with no Nigerian phone
/// number. They send a small amount ([CleerRules.bankCheckAmount], the server's figure) with the narration shown;
/// the server reads the name on the transfer, adds the account as their payout bank when it is in their verified
/// name, and refunds the money whatever the result (amplify/functions/bank-check-webhook).
///
/// The account to send to and the narration come from the server as soon as the page opens. After "I've sent" the
/// page asks every 4 seconds whether the transfer has been seen.
///
/// What can come back: a match (or a close match, like a missing middle name) adds the account; a new surname at
/// the bank asks for proof (marriage certificate or deed poll) for a person at Cleer to review; a business account
/// or someone else's account is refused; a wrong amount is sent back less the bank charge; a transfer not seen yet
/// can be checked again without sending twice.
class BankCheckScreen extends HookConsumerWidget {
  const BankCheckScreen({super.key, required this.onDone});
  final VoidCallback onDone;

  /// How often, and how many times, the page asks whether the transfer has arrived (5 minutes in all).
  static const pollEvery = Duration(seconds: 4);
  static const pollTries = 75;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final started = useState<BankCheckStart?>(null);
    // IDLE | STARTING | WAITING | MATCHED | MISMATCH | REVIEW | WRONG_AMOUNT | EXPIRED
    final status = useState('STARTING');
    // The transfer wasn't seen in time: "Check again" asks once more instead of asking them to send again.
    final notSeen = useState(false);
    final uploading = useState(false);
    final detail = useState<Map<String, dynamic>>({});
    final error = useState<String?>(null);
    final timer = useRef<Timer?>(null);

    Future<void> start() async {
      timer.value?.cancel();
      status.value = 'STARTING';
      error.value = null;
      notSeen.value = false;
      detail.value = {};
      try {
        final s = await startBankCheck(ref);
        if (!context.mounted) return;
        started.value = s;
      } catch (e) {
        if (!context.mounted) return;
        error.value = failureText(e);
      }
      status.value = 'IDLE';
    }

    useEffect(() {
      Future.microtask(start);
      return () => timer.value?.cancel();
    }, const []);

    final s = started.value, st = status.value;
    final amountValue = s?.amount ?? CleerRules.bankCheckAmount;
    final amount = naira(amountValue);

    void poll() {
      final check = started.value;
      if (check == null) return;
      timer.value?.cancel();
      status.value = 'WAITING';
      error.value = null;
      notSeen.value = false;
      var tries = 0;
      timer.value = Timer.periodic(pollEvery, (t) async {
        tries++;
        try {
          final r = await bankCheckStatus(ref, check.id);
          if (!context.mounted) {
            t.cancel();
            return;
          }
          final now = r['status'] as String? ?? 'PENDING';
          if (now != 'PENDING') {
            t.cancel();
            detail.value = r;
            status.value = now;
          } else if (tries >= pollTries) {
            t.cancel();
            status.value = 'IDLE';
            notSeen.value = true;
          }
        } catch (_) {
          // A failed ask is tried again on the next tick, but not for ever: with no connection or an ended
          // session every ask fails, and the screen must say so instead of checking endlessly.
          if (tries >= pollTries && context.mounted) {
            t.cancel();
            status.value = 'IDLE';
            error.value = tr.bankChkCouldNotCheck(amount);
          }
        }
      });
    }

    void copy(String what, String value) {
      Clipboard.setData(ClipboardData(text: value.replaceAll(' ', '')));
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.bankChkCopied(what))));
    }

    Widget fact(String label, String value, {bool strong = false, bool copyable = false, Key? key}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: [
              Text(label, style: context.typo.bodySmall.copyWith(fontSize: 13, height: 1.45, fontWeight: FontWeight.w400, color: AppColors.grey600)),
              const Gap(12),
              Expanded(
                child: Text(
                  value,
                  key: key,
                  textAlign: TextAlign.end,
                  style: context.typo.bodySmall.copyWith(fontSize: strong ? 14 : 13, height: 1.45, fontWeight: FontWeight.w600, color: strong ? AppColors.secondary : AppColors.grey1000),
                ),
              ),
              if (copyable) ...[
                const Gap(8),
                InkWell(
                  onTap: () => copy(label, value),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Semantics(label: tr.copy, button: true, child: const PhosphorIcon(PhosphorIconsRegular.copy, size: 16, color: AppColors.brandDeep)),
                  ),
                ),
              ],
            ],
          ),
        );

    Widget note(IconData icon, String text, {required Color bg, required Color fg, Key? key}) => Container(
          key: key,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PhosphorIcon(icon, size: 18, color: fg),
              const Gap(10),
              Expanded(child: Text(text, style: context.typo.bodySmall.copyWith(fontSize: 13, height: 1.45, fontWeight: FontWeight.w400, color: fg))),
            ],
          ),
        );

    Future<void> sendProof() async {
      final check = started.value;
      if (check == null || uploading.value) return;
      final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: webSafeMaxWidth, imageQuality: webSafeQuality);
      if (f == null || !context.mounted) return;
      uploading.value = true;
      error.value = null;
      try {
        final key = await ref.uploadProof(f, folder: 'kyc', scope: 'name-change');
        final r = await sendBankCheckProof(ref, check.id, key);
        if (!context.mounted) return;
        detail.value = {...detail.value, ...r};
      } catch (e) {
        if (context.mounted) error.value = failureText(e);
      } finally {
        if (context.mounted) uploading.value = false;
      }
    }

    final matched = st == 'MATCHED';
    final outcome = detail.value['outcome'] as String?;
    final proofSent = detail.value['proofSent'] == true;
    final inUse = detail.value['reason'] == 'ACCOUNT_IN_USE';
    final sender = '${detail.value['senderAccountName'] ?? tr.thatAccount}';

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: SizedBox(
                    height: 56,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton(
                        tooltip: tr.back,
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const PhosphorIcon(PhosphorIconsBold.arrowLeft, size: 20, color: AppColors.secondary),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
                    children: [
                      Text(tr.bankChkTitle, style: context.typo.headlineSmall.copyWith(fontSize: 24, height: 1.35, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                      const Gap(12),
                      Text(tr.bankChkBody(amount), key: const Key('bank-check-body'), style: context.typo.bodyMedium.copyWith(fontSize: 14, height: 1.5, fontWeight: FontWeight.w500, color: AppColors.grey800)),
                      const Gap(12),
                      if (st == 'STARTING' && s == null)
                        const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator(color: AppColors.brandDeep))),
                      if (s != null) ...[
                        KitCard(
                          key: const Key('bank-check-details'),
                          child: Column(
                            children: [
                              fact(tr.bank, s.accountBank),
                              fact(tr.bankChkAccountNumber, groupedDigits(s.accountNumber), copyable: true, key: const Key('bank-check-account')),
                              fact(tr.bankChkAccountName, s.accountName),
                              fact(tr.narration, s.reference, copyable: true, key: const Key('bank-check-narration')),
                              fact(tr.amount, amount, strong: true, key: const Key('bank-check-amount')),
                            ],
                          ),
                        ),
                        const Gap(8),
                        Text(tr.bankChkNarrationHelp, style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.4, color: AppColors.grey600)),
                        const Gap(12),
                      ],
                      note(PhosphorIconsFill.info, tr.bankChkNoNumber, bg: AppColors.brandTint, fg: AppColors.secondary),
                      const Gap(12),
                      note(PhosphorIconsRegular.arrowUUpLeft, tr.bankChkInUseNote(amount), bg: AppColors.grayComponent, fg: AppColors.grey800),
                      if (st == 'WAITING') ...[
                        const Gap(12),
                        note(PhosphorIconsBold.circleNotch, tr.lookingForYour('$amountValue'), bg: AppColors.grayComponent, fg: AppColors.grey800, key: const Key('bank-check-waiting')),
                      ],
                      if (matched) ...[
                        const Gap(12),
                        note(
                          PhosphorIconsFill.checkCircle,
                          tr.matchesYourVerifiedNameItS('${detail.value['senderAccountName'] ?? ''}', '${detail.value['bankName'] ?? ''}', '${detail.value['last4'] ?? ''}', '$amountValue'),
                          bg: AppColors.successLight,
                          fg: AppColors.success,
                          key: const Key('bank-check-matched'),
                        ),
                        if (outcome == 'CLOSE_MATCH') ...[
                          const Gap(8),
                          note(PhosphorIconsFill.info, tr.ckxBankCloseMatch, bg: AppColors.brandTint, fg: AppColors.secondary, key: const Key('bank-check-close')),
                        ],
                      ],
                      if (st == 'REVIEW') ...[
                        const Gap(12),
                        note(
                          PhosphorIconsFill.identificationCard,
                          proofSent ? tr.ckxBankProofSent : tr.ckxBankSurname(sender),
                          bg: AppColors.warningLight,
                          fg: AppColors.warning,
                          key: Key(proofSent ? 'bank-check-proof-sent' : 'bank-check-surname'),
                        ),
                        if (!proofSent) ...[
                          const Gap(8),
                          OutlinedButton.icon(
                            key: const Key('bank-check-upload-proof'),
                            onPressed: uploading.value ? null : sendProof,
                            icon: uploading.value
                                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.secondary))
                                : const PhosphorIcon(PhosphorIconsBold.uploadSimple, size: 16),
                            label: Text(tr.ckxBankUploadProof),
                          ),
                        ],
                      ],
                      if (st == 'WRONG_AMOUNT') ...[
                        const Gap(12),
                        note(
                          PhosphorIconsFill.arrowUUpLeft,
                          tr.ckxBankWrongAmount(naira((detail.value['receivedAmount'] as num?) ?? 0), naira((detail.value['returned'] as num?) ?? 0), amount),
                          bg: AppColors.warningLight,
                          fg: AppColors.warning,
                          key: const Key('bank-check-wrong-amount'),
                        ),
                        Center(child: TextButton(key: const Key('bank-check-new'), onPressed: start, child: Text(tr.ckxBankStartNew))),
                      ],
                      if (notSeen.value && st == 'IDLE') ...[
                        const Gap(12),
                        note(PhosphorIconsFill.hourglassMedium, tr.ckxBankNotArrived(amount), bg: AppColors.warningLight, fg: AppColors.warning, key: const Key('bank-check-late')),
                      ],
                      if (st == 'MISMATCH') ...[
                        const Gap(12),
                        note(
                          PhosphorIconsFill.xCircle,
                          inUse
                              ? tr.bankCheckAccountInUse(sender, '$amountValue')
                              : outcome == 'BUSINESS'
                                  ? tr.ckxBankBusiness(sender)
                                  : outcome == 'SURNAME_REFUSED'
                                      ? tr.ckxBankSurnameRefused
                                      : tr.isnTInYourNameSo(sender),
                          bg: AppColors.errorLight,
                          fg: AppColors.error,
                          key: const Key('bank-check-mismatch'),
                        ),
                        Center(child: TextButton(key: const Key('bank-check-again'), onPressed: start, child: Text(tr.tryAgain))),
                      ],
                      if (st == 'EXPIRED') Center(child: TextButton(key: const Key('bank-check-expired'), onPressed: start, child: Text(tr.thisCheckExpiredStartANew))),
                      if (error.value != null) ...[
                        const Gap(12),
                        note(PhosphorIconsFill.warningCircle, error.value!, bg: AppColors.errorLight, fg: AppColors.error, key: const Key('bank-check-error')),
                        // The check could not be started at all: try again, or leave it for later.
                        if (s == null) ...[
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(tr.weCouldntStartTheBankCheck, style: context.typo.bodySmall.copyWith(fontSize: 12, color: AppColors.grey600)),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              TextButton(key: const Key('bank-check-retry'), onPressed: start, child: Text(tr.tryAgain)),
                              TextButton(key: const Key('bank-check-later'), onPressed: onDone, child: Text(tr.doThisLater)),
                            ],
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
                  child: Column(
                    children: [
                      KeyedSubtree(
                        key: const Key('bank-check-primary'),
                        child: KitPrimaryButton(
                          label: matched
                              ? tr.continueText
                              : st == 'REVIEW'
                                  ? tr.doThisLater
                                  : st == 'WAITING'
                                      ? tr.checking
                                      : notSeen.value
                                          ? tr.ckxCheckAgain
                                          : tr.iVeSent('$amountValue'),
                          busy: st == 'WAITING',
                          onPressed: matched || st == 'REVIEW' ? onDone : (s != null && st == 'IDLE') ? poll : null,
                        ),
                      ),
                      const Gap(8),
                      SizedBox(
                        height: 48,
                        width: double.infinity,
                        child: TextButton(
                          key: const Key('bank-check-other-way'),
                          onPressed: () => HelpSupportRoute().push<void>(context),
                          child: Text(tr.bankChkOtherWay, style: context.typo.labelLarge.copyWith(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.brandDeep)),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
