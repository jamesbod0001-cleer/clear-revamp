import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/extensions/agreement_ui_extensions.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart' show ProofThumbs;
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

/// Prototype v2 deal chat (`tchat`): the deal strip, quick replies, deal events in the thread, the reply-time line and
/// the call button. Everything here comes from the deal's own records; nothing is made up.

/// Whether the call button shows: the server says so (delivery-action callCheck, shared/deal-call.ts). Off where the
/// voice provider can't connect two calls, before the deal is accepted and after it ends. Never in preview.
final dealCallAvailableProvider = FutureProvider.autoDispose.family<bool, String>((ref, agreementId) async {
  if (ref.watch(guestModeProvider)) return false;
  try {
    final r = await ref.watch(deliveryRepositoryProvider).action(agreementId, 'callCheck');
    return r.getOrNull()?['available'] == true;
  } catch (_) {
    return false;
  }
});

/// How long the other person usually takes to answer in this chat, in minutes: the middle of their reply times to
/// [me]'s messages. Null with fewer than [minSamples] replies, so the line only shows when it means something.
int? usualReplyMinutes(List<ChatMessage> messages, String? me, {int minSamples = 3}) {
  if (me == null) return null;
  final talk = [for (final m in messages) if (m.kind == ChatKind.text || m.kind == ChatKind.photo) m]
    ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  final waits = <int>[];
  DateTime? askedAt;
  for (final m in talk) {
    if (m.senderId == me) {
      askedAt ??= m.createdAt;
    } else if (askedAt != null) {
      waits.add(m.createdAt.difference(askedAt).inSeconds);
      askedAt = null;
    }
  }
  if (waits.length < minSamples) return null;
  waits.sort();
  final mid = waits[waits.length ~/ 2];
  return (mid / 60).ceil().clamp(1, 1 << 30);
}

String usualReplyText(int minutes) =>
    minutes < 60 ? tr.dhxRepliesMin(minutes) : tr.dhxRepliesHours((minutes / 60).round());

/// One-tap replies for where the deal is, and whether [me] is the buyer or the seller.
List<String> dealChatQuickReplies(Agreement a, String? me) {
  if (me == null || !a.canSendChat) return const [];
  final buyer = (a.senderId ?? a.sender?.id) == me;
  return switch (a.status) {
    AgreementStatus.awaitingFunding => buyer ? [tr.dhxQrPayingNow, tr.dhxQrAvailable] : [tr.dhxQrReadyWhenPaid],
    AgreementStatus.funded || AgreementStatus.inProgress =>
      buyer ? [tr.dhxQrShipped, tr.dhxQrTracking, tr.dhxQrAnyUpdate] : [tr.dhxQrPacking, tr.dhxQrOnTheWay],
    AgreementStatus.readyForRelease => buyer ? [tr.dhxQrChecking, tr.dhxQrThanks] : [tr.dhxQrAllGood],
    _ => buyer ? [tr.dhxQrAnyUpdate, tr.dhxQrThanks] : [tr.dhxQrThanks],
  };
}

/// A step of the deal shown in the chat between the messages: a status change, or a delivery update (with its photos).
class DealChatEvent {
  const DealChatEvent({required this.text, required this.at, required this.icon, this.photoKeys = const []});
  final String text;
  final DateTime at;
  final PhosphorIconData icon;
  final List<String> photoKeys;
}

/// The deal's own timeline as chat cards: its status history and its delivery updates, oldest first.
List<DealChatEvent> dealChatEvents({required List<StatusHistory> history, required List<DeliveryEvent> delivery, required double amount}) {
  final out = <DealChatEvent>[];
  String? last;
  for (final h in [...history]..sort((a, b) => (a.createdAt ?? DateTime(1970)).compareTo(b.createdAt ?? DateTime(1970)))) {
    if (h.entityType != 'AGREEMENT' || h.createdAt == null) continue;
    final (String? text, PhosphorIconData icon) = switch (h.newStatus) {
      'AWAITING_FUNDING' => (tr.dhxEvAccepted, PhosphorIconsBold.handshake),
      'FUNDED' => (tr.dhxEvFunded(naira(amount)), PhosphorIconsFill.lockSimple),
      'READY_FOR_RELEASE' => (tr.dhxEvDelivered, PhosphorIconsBold.package),
      'PROCESSING_RELEASE' || 'RELEASED' => (tr.dhxEvReleased, PhosphorIconsBold.checkCircle),
      'DISPUTED' => (tr.dhxEvDisputed, PhosphorIconsBold.flag),
      'CANCELLED' => (tr.dhxEvCancelled, PhosphorIconsBold.xCircle),
      _ => (null, PhosphorIconsBold.check),
    };
    if (text == null || text == last) continue;
    last = text;
    out.add(DealChatEvent(text: text, at: h.createdAt!, icon: icon));
  }
  for (final e in delivery) {
    if (e.type == 'LOCATION') continue; // A position on the way is for the map, not the chat.
    out.add(DealChatEvent(text: e.title, at: e.occurredAt, icon: e.mediaKeys.isEmpty ? PhosphorIconsBold.truck : PhosphorIconsFill.camera, photoKeys: e.mediaKeys));
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  return out;
}

/// The deal at the top of the chat: the item, the amount and where it stands. Tapping opens the deal.
class DealStrip extends StatelessWidget {
  const DealStrip({super.key, required this.agreement, required this.me});
  final Agreement agreement;
  final String? me;

  @override
  Widget build(BuildContext context) {
    final a = agreement;
    return Material(
      key: const Key('dealStrip'),
      color: context.color.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: context.color.outline)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => a.id == null ? null : AgreementDetailsRoute(id: a.id!).go(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(children: [
            const PhosphorIcon(PhosphorIconsFill.lockSimple, size: 16, color: AppColors.brandDeep),
            const Gap(8),
            Expanded(child: Text(a.description, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600))),
            const Gap(8),
            Text(naira(a.amount), style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600)),
            const Gap(8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: a.getStatusPillColor(context), borderRadius: BorderRadius.circular(8)),
              child: Text(a.getStatusText(context, me: me), style: context.typo.labelSmall.copyWith(color: a.getStatusTextColor(context), fontWeight: FontWeight.w600)),
            ),
            const Gap(4),
            PhosphorIcon(PhosphorIconsBold.caretRight, size: 12, color: context.color.grey600),
          ]),
        ),
      ),
    );
  }
}

/// A deal step in the thread: a small centred card, with the photos when the step carried some.
class DealEventCard extends StatelessWidget {
  const DealEventCard({super.key, required this.event});
  final DealChatEvent event;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            PhosphorIcon(event.icon, size: 16, color: AppColors.brandDeep),
            const Gap(8),
            Expanded(child: Text(event.text, style: context.typo.bodySmall.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000))),
            Text(DateFormat('d MMM, h:mm a').format(event.at), style: context.typo.labelSmall.copyWith(color: context.color.grey600)),
          ]),
          if (event.photoKeys.isNotEmpty) ...[const Gap(8), ProofThumbs(keys: event.photoKeys)],
        ]),
      );
}

/// Asks first, then has Cleer ring the caller and connect them (shared/deal-call.ts). Nobody's number is shown.
Future<void> startDealCall(BuildContext context, WidgetRef ref, {required String agreementId, required String name}) async {
  final go = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(tr.dhxCallTitle(name)),
      content: Text(tr.dhxCallBody),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr.dhxCallCancel)),
        FilledButton(key: const Key('dealCallGo'), onPressed: () => Navigator.pop(c, true), child: Text(tr.dhxCallStart)),
      ],
    ),
  );
  if (go != true || !context.mounted) return;
  final r = await ref.read(deliveryRepositoryProvider).action(agreementId, 'callOther');
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.fold((_) => tr.dhxCallRinging, (e) => failureText(e)))));
}
