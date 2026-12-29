import 'package:cleer/ui/disputes/widgets/dispute_money_card.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/agreements/extensions/agreement_ui_extensions.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart';
import 'package:cleer/ui/disputes/widgets/dispute_confirm.dart';
import 'package:cleer/ui/disputes/widgets/dispute_complaint_pack.dart';
import 'package:cleer/ui/disputes/widgets/dispute_progress.dart';
import 'package:cleer/ui/agreements/item_identity/item_identity.dart';
import 'package:cleer/ui/agreements/item_identity/item_identity_widgets.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

Map<String, String> get disputeReasons => {
  'item_not_received': tr.issueReasonItemNotReceived,
  'not_as_described': tr.notAsDescribed,
  'damaged': tr.arrivedDamaged,
  'work_not_done': tr.workNotCompleted,
  'seller_unresponsive': tr.otherSideNotResponding,
  'booking_no_show': tr.businessBookingNoShowReason,
  identityMismatchReason: tr.disputeReasonIdentityMismatch,
  'buyer_unresponsive': tr.buyerWonTConfirm,
  'other': tr.somethingElse,
};

/// The reasons this person can pick, by deal type and side. A buyer of a service never sees "item not received"; a
/// seller is never offered a buyer's complaint. The server takes any of these; a missed booking it checks itself.
/// "Not the phone/car the seller listed" is offered to the buyer only when the seller recorded an IMEI or VIN.
List<String> disputeReasonOptions({required bool isBuyer, required bool isService, bool hasItemIdentity = false}) => isBuyer
    ? isService
        ? const ['work_not_done', 'not_as_described', 'seller_unresponsive', 'other']
        : ['item_not_received', 'not_as_described', 'damaged', if (hasItemIdentity) identityMismatchReason, 'seller_unresponsive', 'other']
    : isService
        ? const ['buyer_unresponsive', 'booking_no_show', 'other']
        : const ['buyer_unresponsive', 'other'];

/// The reason as words. Reasons the server sets itself, or ones this version does not know, never show as a code.
String disputeReasonLabel(String reason) => disputeReasons[reason] ?? (reason == cancelNotAnsweredReason ? tr.disputeReasonCancelNotAnswered : tr.disputeReasonFallback);

/// Route: DisputeRoute (/agreements/details/:id/dispute). Open → respond (48h) → evidence + messages → Cleer decides.
class DisputeScreen extends HookConsumerWidget {
  const DisputeScreen({super.key, required this.agreementId, this.initialReason});
  final String agreementId;
  /// The reason the form starts with (the IMEI/VIN check's "Doesn't match"); null starts with none chosen.
  final String? initialReason;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(agreementDisputeCaseProvider(agreementId));
    final me = ref.watch(userProfileProvider).value;
    final agreement = ref.watch(agreementDetailsProvider(agreementId)).value;
    final ctl = ref.read(agreementDisputeCaseProvider(agreementId).notifier);
    final messagesKey = GlobalKey();

    Future<bool> run(String a, Map<String, dynamic> p, [String? ok]) async {
      try {
        final r = await ctl.run(a, p);
        if (r['outcome'] == 'REVIEW') ok = tr.disputeAgreedCleerChecks;
        if (ok != null && context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok)));
        return true;
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
        return false;
      }
    }

    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(title: Text(tr.dispute), backgroundColor: AppColors.surfaceMuted),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
        error: (e, _) => Center(child: Text(failureText(e))),
        data: (v) {
          final d = v.dispute;
          if (d == null || !d.isOpen && d.status != 'RESOLVED') {
            // Which reasons fit depends on the deal and the side, so wait for both rather than guess.
            if (agreement == null || me == null) return const Center(child: CircularProgressIndicator(color: AppColors.brandDeep));
            final hasIdentity = ref.watch(itemIdentityProvider(agreementId)).value?.identity != null;
            return _OpenForm(isService: agreement.category.isService, isBuyer: (agreement.senderId ?? agreement.sender?.id) == me.id, hasItemIdentity: hasIdentity || initialReason == identityMismatchReason,
                initialReason: initialReason, onSubmit: (reason, text) => run('open', {'reason': reason, 'description': text}, tr.disputeOpenedFundsAreFrozenIn));
          }
          final iAmRespondent = d.respondentId == me?.id;
          final awaitingMe = iAmRespondent && d.stage == 'AWAITING_RESPONSE';
          // The outcome depends on which side I am. Until the deal and my profile are loaded that is unknown, so the
          // accept button stays off: it must never describe the opposite of what the server will do.
          final iAmSeller = disputeIAmSeller(myId: me?.id, sellerId: agreement?.recipientId ?? agreement?.recipient?.id, buyerId: agreement?.senderId ?? agreement?.sender?.id);
          final sideKnown = iAmSeller != null;
          final outcome = disputeAcceptOutcome(reason: d.reason, iAmSeller: iAmSeller ?? false);
          final amount = agreement == null ? '' : NumberFormat.currency(locale: 'en_NG', symbol: '₦', decimalDigits: 0).format(agreement.amount);
          final (acceptLabel, acceptTitle, acceptBody) = switch (outcome) {
            DisputeAcceptOutcome.agreeCancel => (tr.agreeToCancel, tr.disputeConfirmCancelTitle, tr.disputeConfirmCancelBody),
            DisputeAcceptOutcome.refundBuyer => (tr.acceptRefund, tr.disputeConfirmRefundTitle, tr.disputeConfirmRefundBody(amount)),
            DisputeAcceptOutcome.releaseToSeller => (tr.disputeAcceptRelease, tr.disputeConfirmReleaseTitle, tr.disputeConfirmReleaseBody(amount)),
          };
          return Column(children: [
            Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), children: [
              // Prototype: the agreement, its due date, and the issue summary with a way to share a side.
              if (agreement?.expectedReleaseDate != null) Text(tr.disputeInDisputeDue(DateFormat('d MMM').format(agreement!.expectedReleaseDate!)), style: context.typo.bodySmall.copyWith(color: AppColors.error, fontWeight: FontWeight.w600)),
              const Gap(8),
              if (iAmRespondent && d.isOpen) ...[
                // The side the issue is against sees who reported it and what happens next.
                Text(tr.disputeIssueReportedBy(agreement?.counterpartyName(me) ?? tr.disputeOtherPartyFallback), style: context.typo.titleSmall),
                const Gap(4),
                Text(tr.disputeFundsLockedBody, style: context.typo.bodySmall),
                const Gap(12),
              ],
              _StatusCard(d: d, awaitingMe: awaitingMe),
              const Gap(12),
              // The IMEI or VIN the seller recorded and the buyer's check of it (nothing when none was added).
              if (agreement != null) ItemIdentityCard(agreement: agreement, userId: me?.id, showCheck: false, gapBelow: 12),
              if (d.isOpen && d.decisionBy != null) ...[
                DisputeDecisionCard(dispute: d, lockedAmount: agreement?.amount ?? 0, reviewerName: v.reviewerName),
                const Gap(12),
              ],
              if (agreement != null && iAmSeller != null && d.isOpen && d.awaitingReturn) ...[
                DisputeReturnCard(agreement: agreement, iAmSeller: iAmSeller, dispute: d, onAction: (action, done) async {
                  if (action != 'bookReturn') return run(action, const {}, done);
                  // A return is booked by Cleer through the delivery service (it prices the courier and books it).
                  try {
                    await ref.read(agreementDeliveryProvider(agreementId).notifier).run('bookReturn');
                    ref.invalidate(agreementDisputeCaseProvider(agreementId));
                    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
                    return true;
                  } catch (e) {
                    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
                    return false;
                  }
                }),
                const Gap(12),
              ],
              if (agreement != null && iAmSeller != null && !d.isOpen) ...[
                DisputeMoneyCard(dispute: d, agreement: agreement, iAmSeller: iAmSeller),
                const Gap(12),
              ],
              if ((d.description ?? '').trim().isNotEmpty) ...[
                Text(tr.disputeWhatWasReported, style: context.typo.titleSmall),
                const Gap(4),
                Text(d.description!.trim(), style: context.typo.bodyMedium),
                const Gap(12),
              ],
              DisputeTimeline(dispute: d, evidence: v.evidence, reasonLabel: disputeReasonLabel(d.reason), raisedByMe: d.raisedById == me?.id, iAmRespondent: iAmRespondent,
                  otherName: (agreement?.counterpartyName(me) ?? tr.disputeOtherPartyFallback).split(' ').first),
              const Gap(12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const PhosphorIcon(PhosphorIconsRegular.headset),
                title: Text(tr.disputeTalkToCleer),
                subtitle: Text(tr.disputeResolutionChatWith(agreement?.counterpartyName(me) ?? tr.disputeOtherPartyFallback)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  final ctx = messagesKey.currentContext;
                  if (ctx != null) Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 300));
                },
              ),
              if (awaitingMe) ...[
                const Gap(12),
                Row(children: [
                  if (d.reason != 'booking_no_show') ...[
                    Expanded(child: OutlinedButton(onPressed: !sideKnown ? null : () async {
                      final note = await confirmDisputeStep(context, title: acceptTitle, body: acceptBody, cta: acceptLabel, dismiss: tr.cancel, withNote: true);
                      if (note != null) {
                        final done = outcome == DisputeAcceptOutcome.releaseToSeller
                            ? tr.sentCleerWillReviewBothSides
                            : tr.thanksResolved;
                        await run('respond', {'accept': true, 'body': note}, done);
                      }
                    }, child: Text(acceptLabel))),
                    const Gap(8),
                  ],
                  Expanded(child: FilledButton(onPressed: () => _respond(context, onSend: (b) => run('respond', {'accept': false, 'body': b}, tr.sentCleerWillReviewBothSides)), child: Text(tr.shareYourSide))),
                ]),
              ],
              if (d.raisedById == me?.id && d.isOpen) TextButton(onPressed: () async {
                final yes = await confirmDisputeStep(context, title: tr.disputeConfirmWithdrawTitle, body: tr.disputeConfirmWithdrawBody, cta: tr.withdrawDispute, dismiss: tr.disputeKeepOpen);
                if (yes != null) await run('withdraw', {}, tr.disputeWithdrawn);
              }, child: Text(tr.withdrawDispute)),
              const Gap(16),
              Row(children: [
                Text(tr.evidence, style: context.typo.titleMedium),
                const Spacer(),
                if (d.isOpen) TextButton.icon(onPressed: () => _addEvidence(context, ref, run), icon: const Icon(Icons.add), label: Text(tr.add)),
              ]),
              if (v.evidence.isEmpty) Text(tr.noEvidenceYetPhotosVideosReceipts, style: context.typo.bodySmall),
              for (final e in v.evidence)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: PhosphorIcon(switch (e.kind) { 'VIDEO' => PhosphorIconsRegular.videoCamera, 'DOCUMENT' => PhosphorIconsRegular.fileText, 'DELIVERY_PROOF' => PhosphorIconsRegular.truck, _ => PhosphorIconsRegular.image }),
                  title: Text(e.note ?? e.kind.toLowerCase()),
                  subtitle: Text('${e.side == 'SYSTEM' ? tr.cleerDeliveryRecord : e.side.toLowerCase()} · ${DateFormat('d MMM, h:mm a').format(e.createdAt)}'),
                  trailing: e.key != null ? SizedBox(width: 64, child: ProofThumbs(keys: [e.key!])) : null,
                ),
              // Only the deal's buyer and seller can make the pack (the data is theirs to read anyway).
              if (agreement != null && complaintPackAllowed(agreement, me?.id))
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const Key('dispute-pack'),
                    onPressed: () async {
                      final buyer = agreement.senderName ?? agreement.sender?.fullName ?? tr.packBuyer;
                      try {
                        await shareComplaintPack(agreement: agreement, dispute: d, evidence: v.evidence, messages: v.messages, reasonLabel: disputeReasonLabel(d.reason),
                            buyerName: buyer, sellerName: agreement.recipientName ?? agreement.recipient?.fullName ?? tr.packSeller);
                      } catch (_) {
                        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.disputePackFailed)));
                      }
                    },
                    icon: const PhosphorIcon(PhosphorIconsRegular.filePdf, size: 18),
                    label: Text(tr.disputeDownloadPack),
                  ),
                ),
              const Gap(16),
              KeyedSubtree(key: messagesKey, child: Text(tr.messages, style: context.typo.titleMedium)),
              const Gap(8),
              for (final m in v.messages) _Bubble(m: m, mine: m.senderId == me?.id),
            ])),
            if (d.isOpen) _Composer(onSend: (t) => run('message', {'body': t})),
          ]);
        },
      ),
    );
  }

  Future<void> _addEvidence(BuildContext context, WidgetRef ref, Future<void> Function(String, Map<String, dynamic>, [String?]) run) async {
    final kind = await showModalBottomSheet<String>(context: context, builder: (c) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.photo_camera_outlined), title: Text(tr.photos), onTap: () => Navigator.pop(c, 'PHOTO')),
          ListTile(leading: const Icon(Icons.description_outlined), title: Text(tr.documentOrScreenshot), onTap: () => Navigator.pop(c, 'DOCUMENT')),
        ])));
    if (kind == null || !context.mounted) return;
    final note = await _ask(context, tr.whatDoesThisShow);
    if (kind == 'PHOTO') {
      final keys = await pickAndUploadPhotos(context, ref, folder: 'disputes', scope: agreementId);
      for (final k in keys ?? const <String>[]) { await run('evidence', {'kind': 'PHOTO', 'key': k, 'note': note}); }
    } else {
      final res = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png']);
      if (res.isEmpty) return;
      final key = await ref.uploadProof(res.single.xFile, folder: 'disputes', scope: agreementId);
      await run('evidence', {'kind': 'DOCUMENT', 'key': key, 'note': note}, tr.evidenceAdded);
    }
  }

  Future<String?> _ask(BuildContext context, String title) {
    final c = TextEditingController();
    return showDialog<String>(context: context, builder: (d) => AlertDialog(
          title: Text(title), content: TextField(controller: c, autofocus: true, maxLines: 2),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(tr.skip)), FilledButton(onPressed: () => Navigator.pop(d, c.text.trim().isEmpty ? null : c.text.trim()), child: Text(tr.disputeOk))],
        ));
  }

  void _respond(BuildContext context, {required Future<void> Function(String) onSend}) async {
    final b = await _ask(context, tr.yourSideOfTheStory);
    if (b == null || b.isEmpty) return;
    await onSend(b);
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.d, required this.awaitingMe});
  final DisputeCase d;
  final bool awaitingMe;
  @override
  Widget build(BuildContext context) {
    final (title, body) = switch (d.stage) {
      'AWAITING_RESPONSE' => (awaitingMe ? tr.yourResponseIsNeeded : tr.waitingForTheOtherSide, (awaitingMe ? tr.youHaveUntilToRespondAfter : tr.theyHaveUntilToRespondAfter)('${d.respondBy != null ? DateFormat('EEE d MMM, h:mm a').format(d.respondBy!) : tr.t48Hours}')),
      'AWAITING_INFO' => (tr.cleerAskedForMoreInformation, tr.replyBelowOrAddEvidenceSo),
      'IN_REVIEW' => (tr.cleerIsReviewing, tr.aResolutionSpecialistIsLookingAt),
      _ => (tr.decided, switch (d.decision) { 'REFUND_BUYER' => tr.theBuyerIsBeingRefunded, 'RELEASE_TO_SELLER' => tr.fundsAreBeingReleasedToThe, 'SPLIT' => tr.buyDecidedSplitBody, _ => d.decisionNote ?? '' }),
    };
    return Container(
      padding: const EdgeInsets.all(16),
      // Light either way; the pale blue marks the one that waits on this person.
      decoration: BoxDecoration(color: awaitingMe ? context.color.infoLight : context.color.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: context.color.outline)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(disputeReasonLabel(d.reason), style: context.typo.labelMedium.copyWith(color: context.color.grey800)),
        const Gap(4),
        Text(title, style: context.typo.titleMedium.copyWith(color: context.color.secondary)),
        const Gap(4),
        Text(body, style: context.typo.bodySmall.copyWith(color: context.color.grey800)),
        if (d.isOpen) ...[const Gap(8), Text(tr.fundsStayFrozenInEscrowUntil, style: context.typo.bodySmall.copyWith(color: context.color.success, fontWeight: FontWeight.w600))],
      ]),
    );
  }
}

class _OpenForm extends HookWidget {
  const _OpenForm({required this.isBuyer, required this.isService, required this.onSubmit, this.hasItemIdentity = false, this.initialReason});
  final bool isBuyer;
  final bool isService;
  final bool hasItemIdentity;
  final String? initialReason;
  final Future<void> Function(String reason, String text) onSubmit;
  @override
  Widget build(BuildContext context) {
    final keys = disputeReasonOptions(isBuyer: isBuyer, isService: isService, hasItemIdentity: hasItemIdentity);
    final reason = useState<String?>(keys.contains(initialReason) ? initialReason : null);
    final text = useTextEditingController();
    final busy = useState(false);
    useListenable(text);
    final options = [for (final k in keys) MapEntry(k, disputeReasons[k]!)];
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text(tr.whatWentWrong, style: context.typo.headlineSmall),
      const Gap(6),
      Text(tr.openingADisputeFreezesTheFunds, style: context.typo.bodyMedium.copyWith(color: context.color.grey800)),
      const Gap(16),
      for (final e in options) RadioListTile<String>(contentPadding: EdgeInsets.zero, value: e.key, groupValue: reason.value, onChanged: (v) => reason.value = v, title: Text(e.value)),
      const Gap(8),
      TextField(controller: text, maxLines: 4, decoration: InputDecoration(hintText: tr.describeWhatHappenedAtLeast20)),
      const Gap(16),
      FilledButton(onPressed: reason.value != null && text.text.trim().length >= 20 && !busy.value ? () async { busy.value = true; await onSubmit(reason.value!, text.text.trim()); busy.value = false; } : null, child: Text(tr.openDispute)),
    ]);
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.m, required this.mine});
  final DisputeMessageItem m;
  final bool mine;
  @override
  Widget build(BuildContext context) {
    final admin = m.senderRole == 'ADMIN';
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(12), constraints: const BoxConstraints(maxWidth: 300),
        decoration: BoxDecoration(color: admin ? AppColors.blueWash : mine ? context.color.infoLight : context.color.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: context.color.outline)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (!mine) Text(admin ? (m.senderName ?? tr.cleer) : m.senderRole.toLowerCase(), style: context.typo.labelSmall),
          Text(m.body, style: context.typo.bodyMedium),
        ]),
      ),
    );
  }
}

class _Composer extends HookWidget {
  const _Composer({required this.onSend});
  final Future<void> Function(String) onSend;
  @override
  Widget build(BuildContext context) {
    final c = useTextEditingController();
    useListenable(c);
    return SafeArea(top: false, child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Row(children: [
        Expanded(child: TextField(controller: c, minLines: 1, maxLines: 4, decoration: InputDecoration(hintText: tr.message))),
        IconButton.filled(onPressed: c.text.trim().isEmpty ? null : () async { final t = c.text.trim(); c.clear(); await onSend(t); }, icon: const Icon(Icons.send)),
      ]),
    ));
  }
}
