import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/kyc/widgets/limit_gate.dart' show naira;
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart';
import 'live_delivery_map.dart';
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
    final isSeller = (agreement?.recipientId ?? agreement?.recipient?.id) != null && (agreement?.recipientId ?? agreement?.recipient?.id) == me?.id;

    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr.delivery, style: context.typo.titleLarge),
          if (agreement != null)
            Text('#${agreement.shortCode} · ${agreement.description}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
        ]),
        backgroundColor: AppColors.surfaceMuted,
        actions: [IconButton(tooltip: tr.chat, icon: PhosphorIcon(PhosphorIcons.chatCircleDots()), onPressed: () => AgreementChatRoute(id: agreementId).push(context))],
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => _ErrorView(text: failureText(e), onRetry: () => ref.invalidate(agreementDeliveryProvider(agreementId))),
        data: (st) {
          final s = st.shipment;
          if (s == null || !s.isActive && s.status != ShipmentStatus.confirmed) {
            return isSeller
                ? _ChooseMethod(agreementId: agreementId, amount: agreement?.amount ?? 0)
                : _Waiting(text: tr.hasnTChosenHowToDeliver('${agreement?.recipient?.firstName ?? tr.theSelleraebd8}'));
          }
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(agreementDeliveryProvider(agreementId)),
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
              _SourceStrip(s: s, isSeller: isSeller),
              const Gap(10),
              _Header(s: s),
              if (s.method == DeliveryMethod.rider || s.method == DeliveryMethod.courier) LiveDeliveryMap(shipment: s, events: st.events),
              const Gap(16),
              _Actions(agreementId: agreementId, s: s, isSeller: isSeller),
              const Gap(20),
              Row(children: [
                Text(tr.everyStepWithProof, style: context.typo.titleMedium),
                const Spacer(),
                PhosphorIcon(PhosphorIcons.shieldCheck(PhosphorIconsStyle.fill), size: 16, color: context.color.primary),
                const Gap(4),
                Text(tr.tamperProof, style: context.typo.bodySmall),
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
      DeliveryMethod.courier => (PhosphorIcons.truck(PhosphorIconsStyle.duotone), s.provider ?? tr.courier, s.eta != null ? 'ETA ${DateFormat('EEE d MMM, h:mm a').format(s.eta!)}' : tr.trackingLive),
      DeliveryMethod.rider => (PhosphorIcons.motorcycle(PhosphorIconsStyle.duotone), s.riderName ?? tr.rider, tr.refUpdatesByUssdSms('${s.riderRef ?? ''}')),
      DeliveryMethod.bus => (PhosphorIcons.bus(PhosphorIconsStyle.duotone), s.busCompany ?? tr.bus, tr.waybill('${s.waybillNumber ?? ''}', '${s.destinationPark ?? ''}')),
      DeliveryMethod.meetup => (PhosphorIcons.handshake(PhosphorIconsStyle.duotone), s.meetupPlace?.name ?? tr.meetup, s.meetupAt != null ? DateFormat('EEE d MMM, h:mm a').format(s.meetupAt!) : ''),
    };
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: context.color.secondary, borderRadius: BorderRadius.circular(20)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(color: context.color.primary.withValues(alpha: .14), borderRadius: BorderRadius.circular(12)),
          child: Center(child: PhosphorIcon(icon, size: 24, color: context.color.primary)),
        ),
        const Gap(12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.method == DeliveryMethod.courier ? tr.trackedBy(title) : title, style: context.typo.bodySmall.copyWith(color: context.color.blue300)),
          const Gap(2),
          Text(statusText(s.status), style: context.typo.titleLarge.copyWith(color: context.color.white)),
          const Gap(2),
          Text(sub, style: context.typo.bodySmall.copyWith(color: context.color.blue200)),
        ])),
      ]),
    );
  }
}

class _SourceStrip extends StatelessWidget {
  const _SourceStrip({required this.s, required this.isSeller});
  final Shipment s;
  final bool isSeller;
  @override
  Widget build(BuildContext context) {
    final text = switch (s.method) {
      DeliveryMethod.courier => tr.liveStatusFrom(s.provider ?? tr.courier),
      DeliveryMethod.rider => tr.updatesFromRiderLink,
      DeliveryMethod.bus => tr.sellerPhotosArrivalSignals,
      DeliveryMethod.meetup => tr.confirmedByCheckins,
    };
    return Row(children: [
      Flexible(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(color: context.color.infoLight, borderRadius: BorderRadius.circular(20)),
          child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.labelSmall.copyWith(color: context.color.blue800, fontSize: 11, fontWeight: FontWeight.w600)),
        ),
      ),
      const Spacer(),
      Text(isSeller ? tr.sellerView : tr.buyerView, style: context.typo.labelSmall.copyWith(color: context.color.grey600, fontSize: 11)),
    ]);
  }
}

String statusText(ShipmentStatus s) => switch (s) {
      ShipmentStatus.created || ShipmentStatus.booked => tr.booked, ShipmentStatus.pickedUp => tr.pickedUp, ShipmentStatus.inTransit => tr.inTransit,
      ShipmentStatus.atPark => tr.atPark, ShipmentStatus.outForDelivery => tr.onTheWay, ShipmentStatus.delivered => tr.delivered, ShipmentStatus.confirmed => tr.confirmed,
      ShipmentStatus.issue => tr.problem, ShipmentStatus.failed => tr.failed, ShipmentStatus.cancelled => tr.cancelled };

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
      if (ref.read(guestModeProvider)) { guestGuard(context, ref, () {}); return; }
      try {
        await ctl.run(a, p);
        if (ok != null && context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok)));
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      }
    }

    final done = s.status == ShipmentStatus.confirmed;
    final buttons = <Widget>[
      if (s.trackingUrl != null) OutlinedButton.icon(onPressed: () => launchUrl(Uri.parse(s.trackingUrl!)), icon: PhosphorIcon(PhosphorIcons.mapPin()), label: Text(tr.openCourierTracking)),
      if (isSeller && !done) ...[
        if (s.method == DeliveryMethod.rider) OutlinedButton.icon(onPressed: () => run('callRider', {}, tr.callingTheRiderWithInstructions), icon: PhosphorIcon(PhosphorIcons.phoneCall()), label: Text(tr.sendRiderAVoiceCall)),
        if ({ShipmentStatus.booked, ShipmentStatus.created}.contains(s.status) && s.method != DeliveryMethod.courier)
          OutlinedButton(onPressed: () async { final keys = await pickAndUploadPhotos(context, ref, scope: 'handover'); if (keys != null) await run('markPickedUp', {'photoKeys': keys, ...await currentPosition()}, tr.markedAsPickedUp); }, child: Text(tr.markAsPickedUp)),
        if (s.method != DeliveryMethod.bus && !{ShipmentStatus.delivered, ShipmentStatus.issue}.contains(s.status))
          FilledButton(onPressed: () => CustomBottomSheet.show(context: context, child: EnterHandoverCodeSheet(onSubmit: (code) async => run('confirmCode', {'code': code, ...await currentPosition()}, s.method == DeliveryMethod.meetup ? tr.handedOverFundsReleased : tr.deliveredTheBuyerNowHas24h))), child: Text(tr.enterBuyerSHandoverCode)),
        if (s.method == DeliveryMethod.meetup) OutlinedButton(onPressed: () async => run('meetupCheckin', await currentPosition(), tr.checkedIn), child: Text(tr.iVeArrived)),
        if (!{ShipmentStatus.delivered}.contains(s.status)) TextButton(onPressed: () => _confirmCancel(context, () => run('cancel', {'reason': tr.sellerCancelled}, tr.deliveryCancelled)), child: Text(tr.cancelThisDelivery)),
      ],
      if (!isSeller && !done) ...[
        _CodeCard(onShow: () async { if (ref.read(guestModeProvider)) { guestGuard(context, ref, () {}); return null; } final r = await ctl.run('resendCode'); return r['handoverCode'] as String?; }),
        if (s.method == DeliveryMethod.bus && s.status == ShipmentStatus.inTransit)
          OutlinedButton(onPressed: () async { final keys = await pickAndUploadPhotos(context, ref, scope: 'park'); await run('busArrived', {'photoKeys': keys ?? [], ...await currentPosition()}, tr.thanksNowCheckThePackageBefore); }, child: Text(tr.myPackageIsAtThePark)),
        if (s.method == DeliveryMethod.meetup) ...[
          OutlinedButton(onPressed: () async => run('meetupCheckin', await currentPosition(), tr.checkedIn), child: Text(tr.iVeArrived)),
          OutlinedButton(onPressed: () => CustomBottomSheet.show(context: context, child: MeetupChecklistSheet(onDone: (items, keys) => run('meetupChecklist', {'items': items, 'photoKeys': keys}, tr.checklistSaved))), child: Text(tr.checkTheItem)),
        ],
        FilledButton(onPressed: () => CustomBottomSheet.show(context: context, child: BuyerConfirmSheet(onConfirm: (keys) => run('buyerConfirm', {'photoKeys': keys}, tr.thanksFundsAreOnTheWay))), child: Text(tr.iReceivedItReleaseFunds)),
        TextButton(onPressed: () => CustomBottomSheet.show(context: context, child: ReportDeliveryIssueSheet(onSubmit: (note, keys) => run('reportIssue', {'note': note, 'photoKeys': keys}, tr.reportedFundsStayInEscrowUntil))), child: Text(tr.reportAProblem)),
        TextButton(onPressed: () => DisputeRoute(id: agreementId).push(context), child: Text(tr.openADispute)),
      ],
      if (done) Text(tr.deliveryConfirmedFundsReleasedToThe, style: context.typo.bodyMedium),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final b in buttons) Padding(padding: const EdgeInsets.only(bottom: 8), child: b)]);
  }

  void _confirmCancel(BuildContext context, VoidCallback onYes) => showDialog(context: context, builder: (c) => AlertDialog(
        title: Text(tr.cancelDeliveryd5243),
        content: Text(tr.theBuyerWillBeNotifiedFunds),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(tr.keep)), FilledButton(onPressed: () { Navigator.pop(c); onYes(); }, child: Text(tr.cancelDelivery))],
      ));
}

class _CodeCard extends HookConsumerWidget {
  const _CodeCard({required this.onShow});
  final Future<String?> Function() onShow;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final code = useState<String?>(null);
    final digits = code.value?.split('') ?? List.filled(4, '•');
    return InkWell(
      onTap: code.value == null ? () async => code.value = await onShow() : null,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: context.color.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: context.color.blue300)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            PhosphorIcon(PhosphorIcons.key(PhosphorIconsStyle.fill), size: 18, color: context.color.secondary),
            const Gap(8),
            Expanded(child: Text(tr.yourHandoverCodeTitle, style: context.typo.titleSmall)),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: AppColors.warningLight, borderRadius: BorderRadius.circular(10)),
              child: Text(tr.notUsedYet, style: context.typo.labelSmall.copyWith(color: context.color.warning, fontSize: 11)),
            ),
          ]),
          const Gap(12),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (final d in digits)
              Container(
                width: 44,
                height: 52,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                alignment: Alignment.center,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: context.color.outline)),
                child: Text(d, style: context.typo.titleLarge),
              ),
          ]),
          const Gap(10),
          Text(tr.tapToShowHandover, textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
        ]),
      ),
    );
  }
}

class ProofTimeline extends StatelessWidget {
  const ProofTimeline({super.key, required this.events});
  final List<DeliveryEvent> events;
  @override
  Widget build(BuildContext context) {
    if (events.isEmpty) return Text(tr.noUpdatesYet, style: context.typo.bodySmall);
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
                Text('${e.sourceText} · ${f.format(e.occurredAt)}${e.lat != null ? tr.gps : ''}${e.mediaKeys.isNotEmpty ? tr.file('${e.mediaKeys.length}', '${e.mediaKeys.length == 1 ? '' : 's'}') : ''}', style: context.typo.bodySmall.copyWith(color: context.color.grey800)),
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
    Widget tile(IconData i, String t, String d, VoidCallback onTap) => Expanded(
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
              decoration: BoxDecoration(color: context.color.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: context.color.outline)),
              child: Column(children: [
                PhosphorIcon(i, size: 26, color: context.color.secondary),
                const Gap(6),
                Text(t, style: context.typo.titleSmall),
                Text(d, textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: context.color.grey600, fontSize: 11)),
              ]),
            ),
          ),
        );
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text(tr.markAsShipped, style: context.typo.headlineSmall),
      const Gap(6),
      Text(tr.howAreYouSendingIt, style: context.typo.bodyMedium.copyWith(color: context.color.grey800)),
      const Gap(4),
      Text(tr.theBuyerSIsSafeIn('${naira(amount)}'), style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
      const Gap(16),
      Row(children: [
        tile(PhosphorIcons.truck(PhosphorIconsStyle.duotone), tr.courier, tr.courierExamples, () => CustomBottomSheet.show(context: context, child: CourierBookingSheet(agreementId: agreementId, onBook: (p) => run('bookCourier', p)))),
        const Gap(8),
        tile(PhosphorIcons.motorcycle(PhosphorIconsStyle.duotone), tr.myRider, tr.anyPhoneNoApp, () => CustomBottomSheet.show(context: context, child: AssignRiderSheet(onAssign: (p) => run('assignRider', p)))),
      ]),
      const Gap(8),
      Row(children: [
        tile(PhosphorIcons.bus(PhosphorIconsStyle.duotone), tr.busPark, tr.busExamples, () => BusShipmentRoute(id: agreementId).push(context)),
        const Gap(8),
        tile(PhosphorIcons.handshake(PhosphorIconsStyle.duotone), tr.inPerson, tr.meetAndHandOver, () => CustomBottomSheet.show(context: context, child: MeetupSheet(onSet: (p) => run('setMeetup', p)))),
      ]),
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
  Widget build(BuildContext context) => Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text(text), const Gap(8), OutlinedButton(onPressed: onRetry, child: Text(tr.tryAgain))]));
}
