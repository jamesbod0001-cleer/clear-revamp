import 'package:cleer/domain/providers/chat/chat_seen.dart';
import 'package:cleer/ui/chat/widgets/chat_link_guard.dart';
import 'package:cleer/ui/chat/widgets/deal_chat_parts.dart';
import 'package:cleer/ui/security/blocked/blocked_people.dart';
import 'package:cleer_api/cleer_api.dart' show kycRepositoryProvider;
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart' show webSafeMaxWidth, webSafeQuality;
import 'package:cleer/ui/agreements/extensions/agreement_ui_extensions.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

/// Route: AgreementChatRoute (/agreements/details/:id/chat). Saved as dispute evidence.
/// Off-platform payment attempts are flagged server-side (scan-chat-message) and a warning appears for both sides.
class AgreementChatScreen extends HookConsumerWidget {
  const AgreementChatScreen({super.key, required this.agreementId});
  final String agreementId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(agreementDetailsProvider(agreementId)).value?.chatAccepted == true ? ref.watch(agreementChatProvider(agreementId)) : const AsyncData<List<ChatMessage>>([]);
    final agreement = ref.watch(agreementDetailsProvider(agreementId)).value;
    final me = ref.watch(userProfileProvider).value;
    final c = useTextEditingController();
    final scroll = useScrollController();
    final sending = useState(false);

    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent); });
      // Everything shown here has now been seen: the deal page stops saying "new message".
      if (async.hasValue) Future.microtask(() => ref.read(chatSeenProvider.notifier).mark(agreementId, DateTime.now()));
      return null;
    }, [async.value?.length]);

    Future<void> send({String? photoKey}) async {
      final participants = agreement?.participants ?? [];
      if (participants.isEmpty || agreement?.canSendChat != true) return;
      final body = c.text.trim();
      if (body.isEmpty && photoKey == null) return;
      sending.value = true;
      try {
        await ref.read(agreementChatProvider(agreementId).notifier).send(participants: participants, body: body.isEmpty ? null : body, photoKey: photoKey);
        c.clear();
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        sending.value = false;
      }
    }

    // The deal's own steps between the messages (status changes and delivery updates, with their photos).
    final events = agreement?.chatAccepted == true
        ? dealChatEvents(
            history: ref.watch(agreementStatusHistoryProvider(agreementId)).value ?? const [],
            delivery: ref.watch(agreementDeliveryProvider(agreementId)).value?.events ?? const [],
            amount: agreement!.amount)
        : const <DealChatEvent>[];
    final replyMinutes = usualReplyMinutes(async.value ?? const [], me?.id);
    final canCall = ref.watch(dealCallAvailableProvider(agreementId)).value == true;
    final chips = agreement == null ? const <String>[] : dealChatQuickReplies(agreement, me?.id);
    final name = agreement?.counterpartyName(me).isNotEmpty == true ? agreement!.counterpartyName(me) : tr.chat;

    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(backgroundColor: AppColors.surfaceMuted, title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(name, style: context.typo.titleMedium),
        // Only when this chat has enough replies to say it; never a made-up figure.
        if (replyMinutes != null) Text(usualReplyText(replyMinutes), key: const Key('dealReplyTime'), style: context.typo.bodySmall, overflow: TextOverflow.ellipsis),
      ]), actions: [
        if (canCall)
          IconButton(
            key: const Key('dealCall'),
            tooltip: tr.dhxCallTooltip,
            icon: const PhosphorIcon(PhosphorIconsBold.phone),
            onPressed: () => startDealCall(context, ref, agreementId: agreementId, name: name),
          ),
      ]),
      body: Column(children: [
        if (agreement != null) Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: DealStrip(agreement: agreement, me: me?.id)),
        Container(
          width: double.infinity, margin: const EdgeInsets.fromLTRB(16, 0, 16, 8), padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: context.color.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: context.color.outline)),
          child: Row(children: [PhosphorIcon(PhosphorIconsFill.shieldCheck, size: 16, color: AppColors.brandDeep), const Gap(8),
            Expanded(child: Text(tr.keepPaymentsInCleerThisChat, style: context.typo.bodySmall))]),
        ),
        Expanded(child: async.when(
          loading: () => const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
          error: (e, _) => Center(child: Text(failureText(e))),
          data: (all) {
            // Messages from someone this person blocked are hidden here too (the server removes new ones).
            final blocked = ref.watch(blockedIdsProvider);
            final msgs = blocked.isEmpty ? all : all.where((m) => !blocked.contains(m.senderId)).toList();
            // Messages and deal steps in one thread, by time.
            final items = <Object>[...msgs, ...events]..sort((a, b) => _at(a).compareTo(_at(b)));
            return items.isEmpty
              ? Center(child: Text(agreement?.chatAccepted == true ? tr.sayHelloAndAgreeOnDelivery : tr.chatOpensAfterAcceptance, style: context.typo.bodyMedium))
              : ListView.builder(controller: scroll, padding: const EdgeInsets.symmetric(horizontal: 16), itemCount: items.length, itemBuilder: (_, i) => switch (items[i]) {
                  final DealChatEvent e => DealEventCard(event: e),
                  final ChatMessage m => _Msg(m: m, mine: m.senderId == me?.id, agreementId: agreementId, meId: me?.id),
                  _ => const SizedBox.shrink(),
                });
          },
        )),
        if (chips.isNotEmpty && agreement?.canSendChat == true)
          SizedBox(
            height: 44,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), children: [
              for (final chip in chips) Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ActionChip(
                  key: ValueKey('quickReply:$chip'),
                  label: Text(chip),
                  backgroundColor: context.color.white,
                  side: BorderSide(color: context.color.outline),
                  onPressed: sending.value ? null : () { c.text = chip; send(); },
                ),
              ),
            ]),
          ),
        SafeArea(top: false, child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 12, 8),
          child: Row(children: [
            IconButton(icon: const Icon(Icons.add_a_photo_outlined), onPressed: sending.value || agreement?.canSendChat != true ? null : () async {
              final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: webSafeMaxWidth, imageQuality: webSafeQuality);
              if (f == null) return;
              final key = await ref.uploadProof(f, folder: 'deliveries', scope: 'chat-$agreementId');
              await send(photoKey: key);
            }),
            Expanded(child: TextField(controller: c, enabled: agreement?.canSendChat == true, minLines: 1, maxLines: 4, textCapitalization: TextCapitalization.sentences, decoration: InputDecoration(hintText: tr.message))),
            const Gap(6),
            // Only the send button follows the typing: listening at the top redrew the whole chat, and sorted every
            // message again, on each key.
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: c,
              builder: (_, typed, _) => IconButton.filled(onPressed: typed.text.trim().isEmpty || sending.value || agreement?.canSendChat != true ? null : () => send(), icon: const Icon(Icons.send)),
            ),
          ]),
        )),
      ]),
    );
  }
}

DateTime _at(Object item) => switch (item) { final DealChatEvent e => e.at, final ChatMessage m => m.createdAt, _ => DateTime(1970) };

class _Msg extends StatelessWidget {
  const _Msg({required this.m, required this.mine, required this.agreementId, this.meId});
  final ChatMessage m;
  final bool mine;
  final String agreementId;
  final String? meId;
  @override
  Widget build(BuildContext context) {
    final t = DateFormat('h:mm a').format(m.createdAt);
    // Scam-Fake-Staff and Scam-Off-Platform: the person the message was sent to is offered what to do about it.
    if (m.kind == ChatKind.warning && const {'FAKE_STAFF', 'PAY_DIRECT', 'ACCOUNT_NUMBER'}.contains(m.flagReason)) {
      return ScamWarningCard(message: m, agreementId: agreementId, forMe: m.aboutUserId != null && m.aboutUserId != meId);
    }
    if (m.kind == ChatKind.warning || m.kind == ChatKind.system) {
      return Container(
        margin: const EdgeInsets.symmetric(vertical: 8), padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: m.kind == ChatKind.warning ? AppColors.errorLight : context.color.grayComponent, borderRadius: BorderRadius.circular(12)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          PhosphorIcon(m.kind == ChatKind.warning ? PhosphorIconsFill.warning : PhosphorIconsRegular.info, size: 18, color: m.kind == ChatKind.warning ? AppColors.error : null),
          const Gap(8), Expanded(child: Text(m.body ?? '', style: context.typo.bodySmall)),
        ]),
      );
    }
    // A link from the other person that doesn't go to Cleer is hidden, with a note saying where it went.
    final (linksHidden, hiddenHosts) = m.body == null || mine ? (m.body, const <String>[]) : hideOutsideLinks(m.body!);
    final body = linksHidden == null || mine ? linksHidden : hideNumbers(linksHidden);
    final bubble = Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 6), padding: const EdgeInsets.all(10), constraints: const BoxConstraints(maxWidth: 290),
        decoration: BoxDecoration(color: mine ? context.color.primary : context.color.white, borderRadius: BorderRadius.circular(14), border: m.flagged ? Border.all(color: AppColors.error) : Border.all(color: context.color.outline)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          if (m.photoKey != null) SizedBox(width: 200, height: 200, child: ProofThumbs(keys: [m.photoKey!])),
          if (body != null) Text(body, style: context.typo.bodyMedium.copyWith(color: mine ? context.color.secondary : null)),
          const Gap(2),
          Text(t, style: context.typo.labelSmall.copyWith(color: mine ? AppColors.secondaryA60 : context.color.grey800)),
        ]),
      ),
    );
    if (hiddenHosts.isEmpty) return bubble;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      bubble,
      ConstrainedBox(constraints: const BoxConstraints(maxWidth: 290), child: HiddenLinkNote(hosts: hiddenHosts)),
      const Gap(6),
    ]);
  }
}


/// A warning the chat scanner posted. Who sent the message is offered nothing; the other person can report them, and
/// is told what to do instead (keep the money held, or pay through Cleer).
class ScamWarningCard extends HookConsumerWidget {
  const ScamWarningCard({super.key, required this.message, required this.agreementId, required this.forMe});
  final ChatMessage message;
  final String agreementId;
  final bool forMe;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final staff = message.flagReason == 'FAKE_STAFF';
    final done = useState<String?>(null);
    final busy = useState(false);

    Future<void> report() async {
      if (busy.value) return;
      busy.value = true;
      // Someone posing as Cleer staff is reported and blocked; a seller asking to be paid outside Cleer is reported.
      final r = await ref.read(kycRepositoryProvider).accountAction(staff ? 'blockPerson' : 'reportChat', {
        'agreementId': agreementId,
        'reason': message.flagReason,
        if (staff && message.aboutUserId != null) 'userId': message.aboutUserId,
      });
      if (!context.mounted) return;
      busy.value = false;
      if (staff) ref.invalidate(blockedPeopleProvider);
      r.fold((_) => done.value = staff ? tr.scamBlocked : tr.scamReported, (e) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e)))));
    }

    return Container(
      key: ValueKey('scam-${message.flagReason}'),
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AppColors.errorLight, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.error.withValues(alpha: .3))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const PhosphorIcon(PhosphorIconsFill.warningOctagon, size: 18, color: AppColors.error),
          const Gap(8),
          Expanded(child: Text(staff ? tr.scamFakeStaffTitle : tr.scamOffTitle, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000))),
        ]),
        const Gap(6),
        // The scanner's own sentence for a fake member of staff; the board's for paying outside Cleer.
        Text(staff ? (message.body ?? '').replaceFirst(RegExp(r'^This is not Cleer\.\s*'), '') : tr.scamOffBody, style: context.typo.bodySmall.copyWith(color: AppColors.grey800, height: 1.4)),
        if (!staff) ...[const Gap(4), Text(tr.scamOffRemoved, style: context.typo.bodySmall.copyWith(color: AppColors.grey800, height: 1.4))],
        if (forMe) ...[
          const Gap(10),
          if (done.value != null)
            Text(done.value!, key: const ValueKey('scam-done'), style: context.typo.bodySmall.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000))
          else
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton(
                key: const ValueKey('scam-report'),
                style: FilledButton.styleFrom(backgroundColor: AppColors.error, foregroundColor: AppColors.white, minimumSize: const Size(0, 40)),
                onPressed: busy.value ? null : report,
                child: Text(staff ? tr.scamReportPerson : tr.scamReportSeller),
              ),
              OutlinedButton(
                key: const ValueKey('scam-safe'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
                // Nothing moves: the money is already held. For paying outside Cleer, the deal page is where to pay.
                onPressed: () => staff ? done.value = tr.scamKeptHeld : Navigator.of(context).maybePop(),
                child: Text(staff ? tr.scamKeepHeld : tr.scamPaySafely),
              ),
            ]),
        ],
      ]),
    );
  }
}
