import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/kyc/widgets/limit_gate.dart' show naira;
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

/// Route: DeliveryRoute (/agreements/details/:id/delivery).
/// Seller picks a method (courier / rider / bus / meetup); both sides watch the proof chain live.
class DeliveryScreen extends ConsumerWidget {
  const DeliveryScreen({super.key, required this.agreementId});
  final String agreementId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final agreement = ref.watch(agreementDetailsProvider(agreementId)).value;
    final me = ref.watch(userProfileProvider).value;
    final async = ref.watch(agreementDeliveryProvider(agreementId));
    final isSeller = agreement?.recipient?.id != null && agreement?.recipient?.id == me?.id;

    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),
      appBar: AppBar(
        title: const Text('Delivery'),
        backgroundColor: const Color(0xFFF6F7F9),
        actions: [IconButton(tooltip: 'Chat', icon: PhosphorIcon(PhosphorIcons.chatCircleDots()), onPressed: () => AgreementChatRoute(id: agreementId).push(context))],
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => _ErrorView(text: failureText(e), onRetry: () => ref.invalidate(agreementDeliveryProvider(agreementId))),
        data: (st) {
          final s = st.shipment;
          if (s == null || !s.isActive && s.status != ShipmentStatus.confirmed) {
            return isSeller
                ? _ChooseMethod(agreementId: agreementId, amount: agreement?.amount ?? 0)
                : _Waiting(text: '${agreement?.recipient?.firstName ?? 'The seller'} hasn’t chosen how to deliver yet. You’ll get a notification when they do.');
          }
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(agreementDeliveryProvider(agreementId)),
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
              _Header(s: s),
              const Gap(16),
              _Actions(agreementId: agreementId, s: s, isSeller: isSeller),
              const Gap(20),
              Row(children: [
                Text('Proof timeline', style: context.typo.titleMedium),
                const Spacer(),
                PhosphorIcon(PhosphorIcons.shieldCheck(PhosphorIconsStyle.fill), size: 16, color: context.color.primary),
                const Gap(4),
                Text('Tamper-proof', style: context.typo.bodySmall),
              ]),
              const Gap(8),
              ProofTimeline(events: st.events),
            ]),
          );
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.s});
  final Shipment s;
  @override
  Widget build(BuildContext context) {
    final (icon, title, sub) = switch (s.method) {
      DeliveryMethod.courier => (PhosphorIcons.truck(PhosphorIconsStyle.duotone), s.provider ?? 'Courier', s.eta != null ? 'ETA ${DateFormat('EEE d MMM, h:mm a').format(s.eta!)}' : 'Tracking live'),
      DeliveryMethod.rider => (PhosphorIcons.motorcycle(PhosphorIconsStyle.duotone), s.riderName ?? 'Rider', 'Ref ${s.riderRef ?? ''} · updates by USSD/SMS'),
      DeliveryMethod.bus => (PhosphorIcons.bus(PhosphorIconsStyle.duotone), s.busCompany ?? 'Bus', 'Waybill ${s.waybillNumber ?? ''} → ${s.destinationPark ?? ''}'),
      DeliveryMethod.meetup => (PhosphorIcons.handshake(PhosphorIconsStyle.duotone), s.meetupPlace?.name ?? 'Meetup', s.meetupAt != null ? DateFormat('EEE d MMM, h:mm a').format(s.meetupAt!) : ''),
    };
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: context.color.secondary, borderRadius: BorderRadius.circular(20)),
      child: Row(children: [
        PhosphorIcon(icon, size: 36, color: context.color.white),
        const Gap(12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: context.typo.titleMedium.copyWith(color: context.color.white)),
          Text(sub, style: context.typo.bodySmall.copyWith(color: context.color.white)),
        ])),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(color: context.color.white, borderRadius: BorderRadius.circular(20)),
          child: Text(statusText(s.status), style: context.typo.labelMedium.copyWith(color: context.color.secondary)),
        ),
      ]),
    );
  }
}

String statusText(ShipmentStatus s) => switch (s) {
      ShipmentStatus.created || ShipmentStatus.booked => 'Booked', ShipmentStatus.pickedUp => 'Picked up', ShipmentStatus.inTransit => 'In transit',
      ShipmentStatus.atPark => 'At park', ShipmentStatus.outForDelivery => 'On the way', ShipmentStatus.delivered => 'Delivered', ShipmentStatus.confirmed => 'Confirmed',
      ShipmentStatus.issue => 'Problem', ShipmentStatus.failed => 'Failed', ShipmentStatus.cancelled => 'Cancelled' };

/// Every button the current user can press for this shipment state. Each one calls deliveryAction.
class _Actions extends ConsumerWidget {
  const _Actions({required this.agreementId, required this.s, required this.isSeller});
  final String agreementId;
  final Shipment s;
  final bool isSeller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctl = ref.read(agreementDeliveryProvider(agreementId).notifier);
    Future<void> run(String a, [Map<String, dynamic> p = const {}, String? ok]) async {
      try {
        await ctl.run(a, p);
        if (ok != null && context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok)));
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      }
    }

    final done = s.status == ShipmentStatus.confirmed;
    final buttons = <Widget>[
      if (s.trackingUrl != null) OutlinedButton.icon(onPressed: () => launchUrl(Uri.parse(s.trackingUrl!)), icon: PhosphorIcon(PhosphorIcons.mapPin()), label: const Text('Open courier tracking')),
      if (isSeller && !done) ...[
        if (s.method == DeliveryMethod.rider) OutlinedButton.icon(onPressed: () => run('callRider', {}, 'Calling the rider with instructions'), icon: PhosphorIcon(PhosphorIcons.phoneCall()), label: const Text('Send rider a voice call')),
        if ({ShipmentStatus.booked, ShipmentStatus.created}.contains(s.status) && s.method != DeliveryMethod.courier)
          OutlinedButton(onPressed: () async { final keys = await pickAndUploadPhotos(context, ref, scope: 'handover'); if (keys != null) await run('markPickedUp', {'photoKeys': keys, ...await currentPosition()}, 'Marked as picked up'); }, child: const Text('Mark as picked up')),
        if (s.method != DeliveryMethod.bus && !{ShipmentStatus.delivered, ShipmentStatus.issue}.contains(s.status))
          FilledButton(onPressed: () => CustomBottomSheet.show(context: context, child: EnterHandoverCodeSheet(onSubmit: (code) async => run('confirmCode', {'code': code, ...await currentPosition()}, s.method == DeliveryMethod.meetup ? 'Handed over · funds released' : 'Delivered · the buyer now has 24h to report a problem (2h if perishable)'))), child: const Text('Enter buyer’s handover code')),
        if (s.method == DeliveryMethod.meetup) OutlinedButton(onPressed: () async => run('meetupCheckin', await currentPosition(), 'Checked in'), child: const Text('I’ve arrived')),
        if (!{ShipmentStatus.delivered}.contains(s.status)) TextButton(onPressed: () => _confirmCancel(context, () => run('cancel', {'reason': 'Seller cancelled'}, 'Delivery cancelled')), child: const Text('Cancel this delivery')),
      ],
      if (!isSeller && !done) ...[
        _CodeCard(onShow: () async { final r = await ctl.run('resendCode'); return r['handoverCode'] as String?; }),
        if (s.method == DeliveryMethod.bus && s.status == ShipmentStatus.inTransit)
          OutlinedButton(onPressed: () async { final keys = await pickAndUploadPhotos(context, ref, scope: 'park'); await run('busArrived', {'photoKeys': keys ?? [], ...await currentPosition()}, 'Thanks — now check the package before confirming'); }, child: const Text('My package is at the park')),
        if (s.method == DeliveryMethod.meetup) ...[
          OutlinedButton(onPressed: () async => run('meetupCheckin', await currentPosition(), 'Checked in'), child: const Text('I’ve arrived')),
          OutlinedButton(onPressed: () => CustomBottomSheet.show(context: context, child: MeetupChecklistSheet(onDone: (items, keys) => run('meetupChecklist', {'items': items, 'photoKeys': keys}, 'Checklist saved'))), child: const Text('Check the item')),
        ],
        FilledButton(onPressed: () => CustomBottomSheet.show(context: context, child: BuyerConfirmSheet(onConfirm: (keys) => run('buyerConfirm', {'photoKeys': keys}, 'Thanks! Funds are on the way to the seller.'))), child: const Text('I received it — release funds')),
        TextButton(onPressed: () => CustomBottomSheet.show(context: context, child: ReportDeliveryIssueSheet(onSubmit: (note, keys) => run('reportIssue', {'note': note, 'photoKeys': keys}, 'Reported · funds stay in escrow until Cleer reviews'))), child: const Text('Report a problem')),
        TextButton(onPressed: () => DisputeRoute(id: agreementId).push(context), child: const Text('Open a dispute')),
      ],
      if (done) Text('Delivery confirmed. Funds released to the seller.', style: context.typo.bodyMedium),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final b in buttons) Padding(padding: const EdgeInsets.only(bottom: 8), child: b)]);
  }

  void _confirmCancel(BuildContext context, VoidCallback onYes) => showDialog(context: context, builder: (c) => AlertDialog(
        title: const Text('Cancel delivery?'),
        content: const Text('The buyer will be notified. Funds stay in escrow until you arrange another delivery.'),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Keep')), FilledButton(onPressed: () { Navigator.pop(c); onYes(); }, child: const Text('Cancel delivery'))],
      ));
}

class _CodeCard extends HookConsumerWidget {
  const _CodeCard({required this.onShow});
  final Future<String?> Function() onShow;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final code = useState<String?>(null);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: context.color.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: context.color.outline)),
      child: Row(children: [
        PhosphorIcon(PhosphorIcons.password(PhosphorIconsStyle.duotone), color: context.color.secondary),
        const Gap(12),
        Expanded(child: Text(code.value != null ? 'Your handover code: ${code.value}' : 'Only share your handover code after you’ve checked the item. We sent it by SMS.', style: context.typo.bodySmall)),
        TextButton(onPressed: () async => code.value = await onShow(), child: Text(code.value == null ? 'Show new code' : 'New code')),
      ]),
    );
  }
}

class ProofTimeline extends StatelessWidget {
  const ProofTimeline({super.key, required this.events});
  final List<DeliveryEvent> events;
  @override
  Widget build(BuildContext context) {
    if (events.isEmpty) return Text('No updates yet.', style: context.typo.bodySmall);
    final f = DateFormat('d MMM, h:mm a');
    return Column(children: [
      for (final (i, e) in events.reversed.indexed)
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Column(children: [
              Container(width: 12, height: 12, margin: const EdgeInsets.only(top: 4), decoration: BoxDecoration(shape: BoxShape.circle, color: e.type == 'ISSUE' ? Theme.of(context).colorScheme.error : i == 0 ? context.color.primary : context.color.outline)),
              if (i < events.length - 1) Expanded(child: Container(width: 2, color: context.color.outline)),
            ]),
            const Gap(12),
            Expanded(child: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(e.title, style: context.typo.titleSmall),
                Text('${e.sourceText} · ${f.format(e.occurredAt)}${e.lat != null ? ' · GPS' : ''}${e.mediaKeys.isNotEmpty ? ' · ${e.mediaKeys.length} file${e.mediaKeys.length == 1 ? '' : 's'}' : ''}', style: context.typo.bodySmall.copyWith(color: context.color.grey800)),
                if (e.note != null && e.type != 'MEETUP_SET') Text(e.note!, style: context.typo.bodySmall),
                if (e.mediaKeys.isNotEmpty) ...[const Gap(6), ProofThumbs(keys: e.mediaKeys)],
              ]),
            )),
          ]),
        ),
    ]);
  }
}

class _ChooseMethod extends ConsumerWidget {
  const _ChooseMethod({required this.agreementId, required this.amount});
  final String agreementId;
  final double amount;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctl = ref.read(agreementDeliveryProvider(agreementId).notifier);
    Future<void> run(String a, Map<String, dynamic> p) async {
      try { await ctl.run(a, p); } catch (e) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e)))); }
    }
    Widget tile(IconData i, String t, String d, VoidCallback onTap) => Card(
          margin: const EdgeInsets.only(bottom: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: context.color.outline)),
          child: ListTile(contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6), leading: PhosphorIcon(i, size: 30, color: context.color.secondary), title: Text(t, style: context.typo.titleSmall), subtitle: Text(d), trailing: const Icon(Icons.chevron_right), onTap: onTap),
        );
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text('How will you deliver?', style: context.typo.headlineSmall),
      const Gap(6),
      Text('The buyer’s ${naira(amount)} is safe in escrow. Every step is recorded as proof.', style: context.typo.bodyMedium.copyWith(color: context.color.grey800)),
      const Gap(16),
      tile(PhosphorIcons.truck(PhosphorIconsStyle.duotone), 'Courier', 'GIG, Kwik and others · live tracking', () => CustomBottomSheet.show(context: context, child: CourierBookingSheet(agreementId: agreementId, onBook: (p) => run('bookCourier', p)))),
      tile(PhosphorIcons.motorcycle(PhosphorIconsStyle.duotone), 'My own rider', 'Works on any phone · USSD & SMS updates', () => CustomBottomSheet.show(context: context, child: AssignRiderSheet(onAssign: (p) => run('assignRider', p)))),
      tile(PhosphorIcons.bus(PhosphorIconsStyle.duotone), 'Bus / park waybill', 'Interstate · photos + waybill as proof', () => BusShipmentRoute(id: agreementId).push(context)),
      tile(PhosphorIcons.handshake(PhosphorIconsStyle.duotone), 'Meet in person', 'Pick a safe public place', () => CustomBottomSheet.show(context: context, child: MeetupSheet(onSet: (p) => run('setMeetup', p)))),
    ]);
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(32), child: Column(mainAxisSize: MainAxisSize.min, children: [
        PhosphorIcon(PhosphorIcons.package(PhosphorIconsStyle.duotone), size: 56, color: context.color.secondary), const Gap(12), Text(text, textAlign: TextAlign.center, style: context.typo.bodyMedium)])));
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.text, required this.onRetry});
  final String text;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text(text), const Gap(8), OutlinedButton(onPressed: onRetry, child: const Text('Try again'))]));
}
