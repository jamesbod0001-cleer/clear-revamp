import 'package:cleer_core/models/agreement/agreement.dart' show Agreement;
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/kyc/widgets/limit_gate.dart' show naira;
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart';
import 'package:cleer/ui/delivery/widgets/mark_as_shipped_view.dart';
import 'live_delivery_map.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// Route: DeliveryRoute (/agreements/details/:id/delivery).
/// Seller picks a method (courier / rider / bus); the buyer can set an in-person meetup.
/// Both sides then watch the same proof chain live.
class DeliveryScreen extends ConsumerWidget {
  const DeliveryScreen({super.key, required this.agreementId, this.asStaff = false});
  final String agreementId;
  /// Opened by shop staff with the Shipping role: they act as the seller and can't read the deal itself.
  final bool asStaff;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final agreement = ref.watch(agreementDetailsProvider(agreementId)).value;
    final me = ref.watch(userProfileProvider).value;
    final async = ref.watch(agreementDeliveryProvider(agreementId));
    final isSeller = asStaff || (agreement?.recipientId ?? agreement?.recipient?.id) != null && (agreement?.recipientId ?? agreement?.recipient?.id) == me?.id;
    final sellerName = agreement?.recipient?.firstName ?? agreement?.recipientName?.split(' ').first;
    final buyerName = agreement?.sender?.firstName ?? agreement?.senderName?.split(' ').first;
    final ctl = ref.read(agreementDeliveryProvider(agreementId).notifier);

    Future<String?> setMeetup(Map<String, dynamic> p) async {
      try {
        await ctl.run('setMeetup', p);
        return null;
      } catch (e) {
        return failureText(e);
      }
    }

    // Prototype header: white back button, title, deal line.
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Row(children: [
        Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Color(0xFFE6E8EB))),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => Navigator.of(context).maybePop(),
            child: const SizedBox(width: 40, height: 40, child: Center(child: PhosphorIcon(PhosphorIconsRegular.arrowLeft, size: 20, color: Color(0xFF1C211C)))),
          ),
        ),
        const Gap(12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr.delivery, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, letterSpacing: -.2, height: 1.3, color: Color(0xFF1C211C))),
            if (agreement != null)
              Text('#${agreement.shortCode} · ${agreement.description.split(',').first}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, height: 1.3, color: Color(0xFF6D716D))),
          ]),
        ),
      ]),
    );
    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 640), child: header)),
          Expanded(child: _body(context, ref, async, agreement, isSeller, sellerName, buyerName, setMeetup)),
        ]),
      ),
    );
  }

  Widget _body(BuildContext context, WidgetRef ref, AsyncValue<DeliveryState> async, Agreement? agreement, bool isSeller, String? sellerName, String? buyerName, Future<String?> Function(Map<String, dynamic>) setMeetup) {
    return Container(
      child: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => _ErrorView(text: failureText(e), onRetry: () => ref.invalidate(agreementDeliveryProvider(agreementId))),
        data: (st) {
          final s = st.shipment;
          if (s == null || !s.isActive && s.status != ShipmentStatus.confirmed) {
            return isSeller
                ? MarkAsShippedView(agreementId: agreementId, amount: agreement?.amount ?? 0, buyerName: buyerName, itemName: agreement?.description.split(',').first)
                : _Waiting(
                    text: tr.hasnTChosenHowToDeliver(sellerName ?? tr.theSelleraebd8),
                    onMeetup: () => guestGuard(context, ref, () => CustomBottomSheet.show(context: context, child: MeetupSheet(sellerName: sellerName, onSet: setMeetup))),
                  );
          }
          final done = s.status == ShipmentStatus.confirmed;
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(agreementDeliveryProvider(agreementId)),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 120), children: [
                  if (s.method == DeliveryMethod.courier && s.provider != 'mock' && !s.externalTracking) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(color: const Color(0xFFEEFDF3), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFBFF5D3))),
                      child: Row(children: [
                        const PhosphorIcon(PhosphorIconsFill.truck, size: 20, color: Color(0xFF005833)),
                        const Gap(10),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(tr.trackCourierConfirmed, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3, color: Color(0xFF04190C))),
                            const Gap(1),
                            Text(tr.trackCourierConfirmedSub, style: const TextStyle(fontSize: 12, height: 1.3, color: Color(0xFF205634))),
                          ]),
                        ),
                      ]),
                    ),
                    const Gap(14),
                  ],
                  _SourceStrip(s: s, isSeller: isSeller),
                  const Gap(14),
                  _NowCard(
                    s: s,
                    isSeller: isSeller,
                    sellerName: sellerName,
                    buyerName: buyerName,
                    events: st.events,
                    actions: s.method == DeliveryMethod.meetup && !done && s.status != ShipmentStatus.delivered
                        ? _MeetupCheckIn(agreementId: agreementId, s: s, events: st.events, isSeller: isSeller, otherName: isSeller ? buyerName : sellerName)
                        : !isSeller && s.method == DeliveryMethod.bus && s.status == ShipmentStatus.atPark
                            ? _BusCollect(agreementId: agreementId, sellerName: sellerName)
                            : null,
                    footer: _WhoCard(agreementId: agreementId, s: s, isSeller: isSeller, ordersRider: st.riderPayment != null, otherName: isSeller ? buyerName : sellerName),
                  ),
                  if (s.method == DeliveryMethod.meetup && !done && s.status != ShipmentStatus.delivered) ...[
                    const Gap(12),
                    _MeetupCard(agreementId: agreementId, s: s, events: st.events, isSeller: isSeller, otherName: isSeller ? buyerName : sellerName, onReschedule: setMeetup),
                  ],
                  // The map only appears once a location has actually been shared.
                  if ((s.method == DeliveryMethod.rider || s.method == DeliveryMethod.courier) && st.events.any((e) => e.lat != null)) ...[const Gap(12), LiveDeliveryMap(shipment: s, events: st.events)],
                  if (s.method == DeliveryMethod.rider && s.riderPhoneType != null && s.riderPhoneType != 'SMART' && !done && s.status != ShipmentStatus.delivered) ...[
                    const Gap(8),
                    KitBanner(text: tr.trackNoLiveLocationBasic, tone: KitTone.neutral, icon: PhosphorIconsFill.mapPinLine),
                  ],
                  if (s.method == DeliveryMethod.bus && s.status == ShipmentStatus.inTransit) ...[
                    const Gap(8),
                    KitBanner(text: tr.trackBusNotTracked(s.destinationPark ?? tr.shipThePark), tone: KitTone.neutral, icon: PhosphorIconsFill.bus),
                  ],
                  const Gap(12),
                  if (st.riderPayment != null) ...[_RiderPaymentCard(payment: st.riderPayment!), const Gap(12)],
                  if (isSeller)
                    _SellerActions(agreementId: agreementId, s: s)
                  else
                    _BuyerActions(agreementId: agreementId, s: s, events: st.events, sellerName: sellerName),
                  const Gap(14),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xFFE6E8EB))),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(tr.everyStepWithProof, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: Color(0xFF1C211C))),
                      const Gap(12),
                      ProofTimeline(events: st.events),
                    ]),
                  ),
                ]),
              ),
            ),
          );
        },
      ),
    );
  }
}

String _when(DateTime t) => DateFormat('EEE d MMM, h:mm a').format(t.toLocal());

String _maskPhone(String? phone) {
  final d = (phone ?? '').replaceAll(RegExp(r'\D'), '');
  if (d.length < 10) return '';
  final tail = d.substring(d.length - 10);
  return '+234 ${tail.substring(0, 2)}• ••• •${tail.substring(7)}';
}

/// What is happening right now, in one navy card: who has the parcel, the status and what to do next.
class _NowCard extends StatelessWidget {
  const _NowCard({required this.s, required this.isSeller, this.sellerName, this.buyerName, this.footer, this.actions, this.events = const []});
  final Widget? footer, actions;
  final List<DeliveryEvent> events;
  final Shipment s;
  final bool isSeller;
  final String? sellerName, buyerName;

  @override
  Widget build(BuildContext context) {
    final seller = sellerName ?? tr.theSeller;
    final dest = s.destinationPark ?? tr.shipThePark;
    final (icon, eyebrow) = switch (s.method) {
      DeliveryMethod.courier when s.provider == 'mock' => (PhosphorIconsFill.package, tr.testCourier),
      DeliveryMethod.courier => (PhosphorIconsFill.package, tr.trackedBy(s.provider ?? tr.courier)),
      DeliveryMethod.rider => (PhosphorIconsFill.moped, tr.trackRiderEyebrow(s.riderName ?? tr.rider)),
      DeliveryMethod.bus => (PhosphorIconsFill.bus, [s.busCompany ?? tr.bus, if ((s.originPark ?? '').isNotEmpty) '${s.originPark} → $dest' else dest].join(' · ')),
      DeliveryMethod.meetup => (PhosphorIconsFill.handshake, tr.trackMeetupEyebrow),
    };
    final (title, detail) = switch ((s.method, s.status)) {
      (_, ShipmentStatus.confirmed) => (tr.trackConfirmedTitle, tr.deliveryConfirmedFundsReleasedToThe),
      (_, ShipmentStatus.issue) => (tr.trackIssueTitle, tr.trackIssueDetail),
      (DeliveryMethod.meetup, ShipmentStatus.delivered) => (tr.trackMeetupDoneTitle, isSeller ? tr.trackMeetupDoneSeller : tr.trackMeetupDoneBuyer(seller)),
      (DeliveryMethod.bus, ShipmentStatus.atPark) => (isSeller ? tr.trackBusAtParkTitle(dest) : tr.trackBusAtParkTitleBuyer(dest), isSeller ? tr.trackBusAtParkSeller : tr.trackBusAtParkBuyer),
      (_, ShipmentStatus.delivered) => (isSeller ? tr.delivered : tr.trackDeliveredTitle, isSeller ? tr.trackDeliveredSeller : tr.trackDeliveredBuyer),
      (DeliveryMethod.meetup, _) => (tr.trackMeetupCheckInTitle, _meetupDetail(seller, buyerName ?? tr.shipTheBuyer)),
      (DeliveryMethod.bus, _) => (tr.trackBusOnRoad, isSeller ? tr.trackBusOnRoadSeller(dest) : tr.trackBusOnRoadBuyer(dest)),
      (DeliveryMethod.rider, ShipmentStatus.created) => (tr.booked, tr.waitingForRiderFee),
      (DeliveryMethod.rider, ShipmentStatus.booked) => (tr.trackRiderBooked, tr.trackRiderBookedDetail),
      (DeliveryMethod.rider, ShipmentStatus.pickedUp) => (tr.pickedUp, isSeller ? tr.trackRiderPickedSeller : tr.trackHaveCodeReady),
      (DeliveryMethod.rider, _) => (tr.onTheWay, isSeller ? tr.trackRiderPickedSeller : tr.trackHaveCodeReady),
      (DeliveryMethod.courier, ShipmentStatus.outForDelivery) => (tr.trackOutForDelivery, isSeller ? tr.trackCourierUpdates(s.provider ?? tr.courier) : tr.trackHaveCodeReady),
      (DeliveryMethod.courier, ShipmentStatus.booked || ShipmentStatus.created) => (tr.trackCourierBooked, tr.trackCourierBookedDetail),
      (DeliveryMethod.courier, _) => (
          statusText(s.status),
          s.externalTracking
              ? (s.destinationCountry == 'NG' ? tr.trackWaybillBySeller : tr.overseasTrackingDestination(s.destinationCountry ?? ''))
              : s.eta != null
                  ? tr.trackEta(_when(s.eta!))
                  : tr.trackCourierUpdates(s.provider ?? tr.courier)
        ),
    };
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: const Color(0xFF030551), borderRadius: BorderRadius.circular(20)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: const Color(0x2460E491), borderRadius: BorderRadius.circular(12)),
            child: Center(child: PhosphorIcon(icon, size: 22, color: const Color(0xFF60E491))),
          ),
          const Gap(12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(eyebrow, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, height: 1.3, color: Color(0xFFA3B1CC))),
              const Gap(2),
              Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, height: 1.25, color: Color(0xFFFAFAFA))),
              if (detail.isNotEmpty) ...[
                const Gap(2),
                Text(detail, style: const TextStyle(fontSize: 12, height: 1.4, color: Color(0xFFC2CBDE))),
              ],
            ]),
          ),
        ]),
        if (actions != null) ...[const Gap(14), actions!],
        if (footer != null) ...[const Gap(12), footer!],
      ]),
    );
  }

  String _meetupDetail(String seller, String buyer) {
    final mine = isSeller ? 'SELLER_APP' : 'BUYER_APP';
    final theyAreHere = events.any((e) => e.type == 'MEETUP_CHECKIN' && e.source != mine);
    final place = s.meetupPlace?.name ?? tr.meetup;
    if (isSeller) return theyAreHere ? tr.trackMeetupCheckInSellerHere(buyer, place) : tr.trackMeetupCheckInSeller(buyer);
    return theyAreHere ? tr.trackMeetupCheckInBuyerHere(seller, place) : tr.trackMeetupCheckInBuyer;
  }
}

String _ago(DateTime t) {
  final m = DateTime.now().difference(t.toLocal()).inMinutes;
  if (m < 1) return tr.trackAgoJustNow;
  if (m < 60) return tr.trackAgoMin(m);
  return tr.trackAgoAt(DateFormat('h:mm a').format(t.toLocal()));
}

Future<void> _runDelivery(BuildContext context, WidgetRef ref, String agreementId, String action, Map<String, dynamic> payload, String? ok) async {
  if (ref.read(guestModeProvider)) { guestGuard(context, ref, () {}); return; }
  try {
    await ref.read(agreementDeliveryProvider(agreementId).notifier).run(action, payload);
    if (ok != null && context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok)));
  } catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
  }
}

/// Green "I’m here" inside the navy card. The server checks the phone is within 50 m of the agreed place.
class _MeetupCheckIn extends ConsumerWidget {
  const _MeetupCheckIn({required this.agreementId, required this.s, required this.events, required this.isSeller, this.otherName});
  final String agreementId;
  final Shipment s;
  final List<DeliveryEvent> events;
  final bool isSeller;
  final String? otherName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mine = isSeller ? 'SELLER_APP' : 'BUYER_APP';
    final iAmHere = events.any((e) => e.type == 'MEETUP_CHECKIN' && e.source == mine);
    final theirs = events.where((e) => e.type == 'MEETUP_CHECKIN' && e.source != mine).lastOrNull;
    final other = (otherName ?? (isSeller ? tr.shipTheBuyer : tr.theSeller)).split(' ').first;
    final help = [tr.trackCheckinWithin, if (theirs != null) tr.trackCheckinOther(other, _ago(theirs.occurredAt))].join(' · ');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _NavyButton(
        label: iAmHere ? tr.trackCheckedInAgain : tr.trackImHere,
        icon: PhosphorIconsBold.mapPin,
        primary: true,
        onTap: () async => _runDelivery(context, ref, agreementId, 'meetupCheckin', await currentPosition(), tr.checkedIn),
      ),
      const Gap(8),
      Text(help, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, height: 1.4, color: Color(0xFFA3B1CC))),
    ]);
  }
}

/// Bus parcel at the park: the buyer collects and confirms, or reports a problem, from the navy card.
class _BusCollect extends ConsumerWidget {
  const _BusCollect({required this.agreementId, this.sellerName});
  final String agreementId;
  final String? sellerName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final seller = sellerName ?? tr.theSeller;
    void release() => CustomBottomSheet.show(context: context, child: BuyerConfirmSheet(onConfirm: (keys) async => _runDelivery(context, ref, agreementId, 'buyerConfirm', {'photoKeys': keys, ...await currentPosition()}, tr.thanksFundsAreOnTheWay)));
    void report() => CustomBottomSheet.show(context: context, child: ReportDeliveryIssueSheet(onSubmit: (note, keys) => _runDelivery(context, ref, agreementId, 'reportIssue', {'note': note, 'photoKeys': keys}, tr.reportedFundsStayInEscrowUntil)));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: _NavyButton(label: tr.trackCollectedFine, icon: PhosphorIconsBold.check, primary: true, onTap: release)),
        const Gap(8),
        Expanded(child: _NavyButton(label: tr.trackProblemWithIt, icon: PhosphorIconsBold.warning, primary: false, onTap: report)),
      ]),
      const Gap(4),
      Center(
        child: InkWell(
          onTap: () async => _runDelivery(context, ref, agreementId, 'notArrived', await currentPosition(), tr.trackNotArrivedSaved(seller)),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
            child: Text(tr.trackNotArrivedYet, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1.3, color: Color(0xFFC2CBDE), decoration: TextDecoration.underline, decorationStyle: TextDecorationStyle.dotted, decorationColor: Color(0xFFC2CBDE))),
          ),
        ),
      ),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: const Color(0x0DFAFAFA), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0x33A3B1CC))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const PhosphorIcon(PhosphorIconsFill.videoCamera, size: 16, color: Color(0xFFF5D7B5)),
          const Gap(8),
          Expanded(child: Text(tr.trackUnboxingTip, style: const TextStyle(fontSize: 12, height: 1.4, color: Color(0xFFC2CBDE)))),
        ]),
      ),
    ]);
  }
}

/// Buttons that sit on the navy card: mint fill for the main action, outlined for the alternative.
class _NavyButton extends StatelessWidget {
  const _NavyButton({required this.label, required this.icon, required this.primary, required this.onTap});
  final String label;
  final IconData icon;
  final bool primary;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final fg = primary ? const Color(0xFF04190C) : const Color(0xFFFFB8B8);
    return Material(
      color: primary ? const Color(0xFF60E491) : Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: primary ? BorderSide.none : const BorderSide(color: Color(0x66A3B1CC))),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 46,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            PhosphorIcon(icon, size: 16, color: fg),
            const Gap(6),
            Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3, color: fg))),
          ]),
        ),
      ),
    );
  }
}

/// Who is carrying it and how to reach them: waybill to copy, rider link, park agent to call, or directions.
class _WhoCard extends ConsumerWidget {
  const _WhoCard({required this.agreementId, required this.s, required this.isSeller, this.ordersRider = false, this.otherName});
  final String agreementId;
  final Shipment s;
  final bool isSeller, ordersRider;
  final String? otherName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void toast(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
    String initials(String name) {
      final w = name.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
      if (w.isEmpty) return '?';
      return (w.length == 1 ? w.first.substring(0, w.first.length.clamp(1, 2)) : w[0][0] + w[1][0]).toUpperCase();
    }

    late final String name, sub;
    String? cta;
    IconData? ctaIcon;
    VoidCallback? go;
    switch (s.method) {
      case DeliveryMethod.courier:
        name = s.provider == 'mock' ? tr.testCourier : (s.provider ?? tr.courier);
        sub = s.provider == 'mock'
            ? tr.testCourierNoTracking
            : s.waybillNumber != null
                ? tr.trackWaybillFrom(s.waybillNumber!, name)
                : tr.liveStatusFrom(name);
        if (s.waybillNumber != null) {
          cta = tr.copy;
          ctaIcon = PhosphorIconsBold.copy;
          go = () async {
            await Clipboard.setData(ClipboardData(text: s.waybillNumber!));
            toast(tr.trackWaybillCopied);
          };
        } else if (s.trackingUrl != null && s.provider != 'mock') {
          cta = tr.trackTrack;
          ctaIcon = PhosphorIconsBold.mapPin;
          go = () => launchUrl(Uri.parse(s.trackingUrl!));
        }
      case DeliveryMethod.rider:
        name = tr.trackRiderName(s.riderName ?? tr.rider);
        final type = switch (s.riderPhoneType) { 'BASIC' => tr.trackPhoneBasic, 'VOICE' => tr.trackPhoneVoice, _ => tr.trackPhoneSmart };
        sub = [if (isSeller || ordersRider) _maskPhone(s.riderPhone), type, if ((s.riderRef ?? '').isNotEmpty) tr.trackRef(s.riderRef!)].where((x) => x.isNotEmpty).join(' · ');
        if ((isSeller || ordersRider) && s.isActive && s.status != ShipmentStatus.delivered) {
          cta = tr.trackRiderLink;
          ctaIcon = PhosphorIconsBold.link;
          go = () => guestGuard(context, ref, () async {
                try {
                  final r = await ref.read(agreementDeliveryProvider(agreementId).notifier).run('shareRiderLink');
                  final link = r['riderLink'];
                  if (link is String && context.mounted) await showRiderLinkDialog(context, link, smsFailed: false);
                } catch (e) {
                  if (context.mounted) toast(failureText(e));
                }
              });
        }
      case DeliveryMethod.bus:
        final route = [if ((s.originPark ?? '').isNotEmpty) s.originPark!, if ((s.destinationPark ?? '').isNotEmpty) s.destinationPark!].join(' → ');
        name = [s.busCompany ?? tr.bus, if (route.isNotEmpty) route].join(' · ');
        final phone = s.busAgentPhone ?? s.busDriverPhone;
        sub = [
          if ((s.busPlate ?? '').isNotEmpty) tr.trackBusPlate(s.busPlate!),
          if ((s.waybillNumber ?? '').isNotEmpty) tr.trackWaybill(s.waybillNumber!),
          if (phone == null) tr.trackNoAgentNumber,
        ].join(' · ');
        if (phone != null) {
          cta = s.busAgentPhone != null ? tr.trackCallAgent : tr.trackCallDriver;
          ctaIcon = PhosphorIconsBold.phone;
          go = () => launchUrl(Uri(scheme: 'tel', path: phone));
        }
      case DeliveryMethod.meetup:
        final place = s.meetupPlace?.name ?? tr.meetup;
        name = otherName != null ? tr.trackMeetWith(otherName!, isSeller ? tr.trackRoleBuyer : tr.trackRoleSeller) : place;
        sub = otherName == null
            ? (s.meetupAt == null ? '' : _when(s.meetupAt!))
            : s.meetupAt == null
                ? place
                : tr.trackMeetAtWhen(place, _when(s.meetupAt!));
        cta = tr.trackDirections;
        ctaIcon = PhosphorIconsBold.navigationArrow;
        go = () => _openDirections(s);
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: const Color(0x12FAFAFA), borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: const BoxDecoration(color: Color(0xFFC0DFFF), shape: BoxShape.circle),
          child: Text(initials(s.method == DeliveryMethod.meetup && otherName != null ? otherName! : name), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1, color: Color(0xFF030551))),
        ),
        const Gap(10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3, color: Color(0xFFFAFAFA))),
            if (sub.isNotEmpty) Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, height: 1.3, color: Color(0xFFA3B1CC))),
          ]),
        ),
        if (cta != null) ...[
          const Gap(8),
          InkWell(
            onTap: go,
            borderRadius: BorderRadius.circular(8),
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6), child: Text(cta, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1.3, color: Color(0xFF60E491)))),
          ),
        ],
      ]),
    );
  }
}

Future<void> _openDirections(Shipment s) {
  final p = s.meetupPlace;
  final dest = p?.lat != null && p?.lng != null ? '${p!.lat},${p.lng}' : (p?.name ?? '');
  return launchUrl(Uri.https('www.google.com', '/maps/dir/', {'api': '1', 'destination': dest}), mode: LaunchMode.externalApplication);
}

/// Meetup details with everything needed before the handover: directions, calendar, running late, check-in.
class _MeetupCard extends ConsumerWidget {
  const _MeetupCard({required this.agreementId, required this.s, required this.events, required this.isSeller, required this.onReschedule, this.otherName});
  final String agreementId;
  final Shipment s;
  final List<DeliveryEvent> events;
  final bool isSeller;
  final String? otherName;
  final Future<String?> Function(Map<String, dynamic>) onReschedule;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctl = ref.read(agreementDeliveryProvider(agreementId).notifier);
    final other = otherName ?? (isSeller ? tr.shipTheBuyer : tr.theSeller);
    void toast(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
    Future<void> run(String a, Map<String, dynamic> p, String ok) async {
      if (ref.read(guestModeProvider)) { guestGuard(context, ref, () {}); return; }
      try {
        await ctl.run(a, p);
        if (context.mounted) toast(ok);
      } catch (e) {
        if (context.mounted) toast(failureText(e));
      }
    }

    final mine = isSeller ? 'SELLER_APP' : 'BUYER_APP';
    final checkins = events.where((e) => e.type == 'MEETUP_CHECKIN');
    final iAmHere = checkins.any((e) => e.source == mine);
    final theyAreHere = checkins.any((e) => e.source != mine);
    final late = events.where((e) => e.type == 'MEETUP_LATE').lastOrNull;
    final (pill, tone) = iAmHere && theyAreHere
        ? (tr.trackBothHere, KitTone.good)
        : theyAreHere
            ? (tr.trackOtherIsHere(other), KitTone.good)
            : iAmHere
                ? (tr.trackWaitingFor(other), KitTone.warn)
                : (tr.trackMeetupSet, KitTone.info);
    final at = s.meetupAt;
    final place = s.meetupPlace?.name ?? tr.meetup;

    Future<void> calendar() async {
      if (at == null) return;
      String z(DateTime d) => '${DateFormat("yyyyMMdd'T'HHmmss").format(d.toUtc())}Z';
      await launchUrl(
        Uri.https('calendar.google.com', '/calendar/render', {
          'action': 'TEMPLATE',
          'text': tr.trackCalendarTitle,
          'dates': '${z(at)}/${z(at.add(const Duration(minutes: 30)))}',
          'location': place,
        }),
        mode: LaunchMode.externalApplication,
      );
    }

    final actions = <(IconData, String, VoidCallback)>[
      (PhosphorIconsBold.navigationArrow, tr.trackDirections, () => _openDirections(s)),
      (PhosphorIconsBold.calendarPlus, tr.trackAddToCalendar, calendar),
      (PhosphorIconsBold.chatText, tr.trackMessage, () => AgreementChatRoute(id: agreementId).push(context)),
      (
        PhosphorIconsBold.clockClockwise,
        tr.trackReschedule,
        () {
          // The buyer owns the meetup details; the seller asks in chat.
          if (isSeller) {
            toast(s.meetupFlexible ? tr.trackRescheduleAskBuyer(other) : tr.trackRescheduleFixed(other));
            AgreementChatRoute(id: agreementId).push(context);
          } else {
            guestGuard(context, ref, () => CustomBottomSheet.show(context: context, child: MeetupSheet(sellerName: otherName, initial: s, onSet: onReschedule)));
          }
        }
      ),
    ];

    return KitCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: const Color(0xFFE8EFFC), borderRadius: BorderRadius.circular(12)),
            child: const Center(child: PhosphorIcon(PhosphorIconsFill.calendarCheck, size: 20, color: Color(0xFF030551))),
          ),
          const Gap(12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(at == null ? tr.trackMeetupSet : _when(at), style: context.typo.titleSmall.copyWith(color: AppColors.grey1000)),
              Text(tr.trackPlaceWaits(place, s.meetupWaitMinutes ?? 30), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
            ]),
          ),
          const Gap(8),
          KitPill(pill, tone: tone),
        ]),
        if (late != null) ...[
          const Gap(8),
          KitPill('${late.sourceText} · ${late.note ?? tr.trackRunningLate}', tone: KitTone.warn, icon: PhosphorIconsBold.clock),
        ],
        const Gap(12),
        Row(children: [
          for (final (i, a) in actions.indexed) ...[
            if (i > 0) const Gap(6),
            Expanded(
              child: Material(
                color: AppColors.surfaceMuted,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: a.$3,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
                    child: Column(children: [
                      PhosphorIcon(a.$1, size: 20, color: AppColors.secondary),
                      const Gap(4),
                      FittedBox(fit: BoxFit.scaleDown, child: Text(a.$2, maxLines: 1, textAlign: TextAlign.center, style: context.typo.labelSmall.copyWith(fontSize: 11, color: AppColors.grey800, fontWeight: FontWeight.w600))),
                    ]),
                  ),
                ),
              ),
            ),
          ],
        ]),
        const Gap(12),
        Row(children: [
          Text(tr.trackRunningLateQ, style: context.typo.bodySmall.copyWith(color: AppColors.grey800)),
          const Gap(8),
          Expanded(
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              for (final m in [10, 20, 30]) KitChip(label: tr.trackPlusMinutes(m), selected: false, onTap: () => run('meetupLate', {'minutes': m}, tr.trackToldLate(other, m))),
            ]),
          ),
        ]),
        const Gap(12),
        Material(
          color: AppColors.surfaceMuted,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => SharePlus.instance.share(ShareParams(text: tr.trackShareMeetupText(place, at == null ? '' : _when(at)))),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(children: [
                const PhosphorIcon(PhosphorIconsBold.userPlus, size: 20, color: Color(0xFF030551)),
                const Gap(12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr.trackShareMeetup, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3, color: Color(0xFF1C211C))),
                    Text(tr.trackShareMeetupHelp, style: const TextStyle(fontSize: 11, height: 1.3, color: Color(0xFF6D716D))),
                  ]),
                ),
              ]),
            ),
          ),
        ),
        const Gap(12),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(padding: EdgeInsets.only(top: 1), child: PhosphorIcon(PhosphorIconsFill.lightbulb, size: 15, color: Color(0xFFC2700A))),
          const Gap(8),
          Expanded(child: Text(tr.trackMeetupSafety, style: const TextStyle(fontSize: 12, height: 1.45, color: Color(0xFF4A4F4A)))),
        ]),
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
      DeliveryMethod.courier when s.provider == 'mock' => tr.testCourierNoTracking,
      DeliveryMethod.courier => s.externalTracking
          ? (s.destinationCountry == 'NG' ? 'Waybill added by seller' : tr.overseasTrackingAddedBySeller)
          : tr.liveStatusFrom(s.provider ?? tr.courier),
      DeliveryMethod.rider => tr.updatesFromRiderLink,
      DeliveryMethod.bus => tr.sellerPhotosArrivalSignals,
      DeliveryMethod.meetup => tr.confirmedByCheckins,
    };
    return Row(children: [
      Expanded(
        child: Align(alignment: Alignment.centerLeft, child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(color: context.color.infoLight, borderRadius: BorderRadius.circular(20)),
          child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.labelSmall.copyWith(color: context.color.blue800, fontSize: 11, fontWeight: FontWeight.w600)),
        )),
      ),
      const Gap(8),
      Text(isSeller ? tr.sellerView : tr.buyerView, style: context.typo.labelSmall.copyWith(color: context.color.grey600, fontSize: 11)),
    ]);
  }
}

String statusText(ShipmentStatus s) => switch (s) {
      ShipmentStatus.created || ShipmentStatus.booked => tr.booked, ShipmentStatus.pickedUp => tr.pickedUp, ShipmentStatus.inTransit => tr.inTransit,
      ShipmentStatus.atPark => tr.atPark, ShipmentStatus.outForDelivery => tr.onTheWay, ShipmentStatus.delivered => tr.delivered, ShipmentStatus.confirmed => tr.confirmed,
      ShipmentStatus.issue => tr.problem, ShipmentStatus.failed => tr.failed, ShipmentStatus.cancelled => tr.cancelled };

/// What the seller can do for this shipment state.
class _SellerActions extends ConsumerWidget {
  const _SellerActions({required this.agreementId, required this.s});
  final String agreementId;
  final Shipment s;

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
    if (done) return KitBanner(text: tr.deliveryConfirmedFundsReleasedToThe, tone: KitTone.good);
    // Rider shipments wait in CREATED until the rider's fee is funded; the server refuses pickup until then.
    final awaitingRiderFee = s.method == DeliveryMethod.rider && s.status == ShipmentStatus.created;
    final canEnterCode = !s.externalTracking && s.method != DeliveryMethod.bus && !awaitingRiderFee && !{ShipmentStatus.delivered, ShipmentStatus.issue}.contains(s.status);
    final buttons = <Widget>[
      if (awaitingRiderFee) KitBanner(text: tr.waitingForRiderFee, tone: KitTone.warn),
      if (s.externalTracking && s.waybillNumber != null && s.destinationCountry != 'NG') SelectableText(tr.overseasTrackingNumberLabel(s.waybillNumber!)),
      if (s.method == DeliveryMethod.bus && s.status != ShipmentStatus.delivered) KitBanner(text: tr.trackBusSellerWaits, tone: KitTone.info, icon: PhosphorIconsFill.handTap),
      if (canEnterCode)
        KitPrimaryButton(
          label: tr.enterBuyerSHandoverCode,
          icon: PhosphorIconsBold.key,
          onPressed: () => CustomBottomSheet.show(context: context, child: EnterHandoverCodeSheet(onSubmit: (code) async => run('confirmCode', {'code': code, ...await currentPosition()}, s.method == DeliveryMethod.meetup ? tr.handedOverFundsReleased : tr.deliveredTheBuyerNowHas24h))),
        ),
      if (s.method == DeliveryMethod.meetup && canEnterCode) KitBanner(text: tr.trackSellerCodeHelp, tone: KitTone.info),
      if ((s.status == ShipmentStatus.booked || s.status == ShipmentStatus.created && !awaitingRiderFee) && s.method == DeliveryMethod.rider)
        _ActionButton(icon: PhosphorIconsBold.camera, label: tr.markAsPickedUp, onPressed: () async { final keys = await pickAndUploadPhotos(context, ref, scope: 'handover'); if (keys != null) await run('markPickedUp', {'photoKeys': keys, ...await currentPosition()}, tr.markedAsPickedUp); }),
      if (s.method == DeliveryMethod.rider && s.status != ShipmentStatus.delivered)
        _ActionButton(icon: PhosphorIconsBold.phoneCall, label: tr.sendRiderAVoiceCall, onPressed: () => run('callRider', {}, tr.callingTheRiderWithInstructions)),
      if (s.trackingUrl != null && s.provider != 'mock') _ActionButton(icon: PhosphorIconsBold.mapPin, label: tr.openCourierTracking, onPressed: () => launchUrl(Uri.parse(s.trackingUrl!))),
      if (!s.externalTracking && s.status != ShipmentStatus.delivered)
        TextButton(
          style: TextButton.styleFrom(foregroundColor: AppColors.error),
          onPressed: () => _confirmCancel(context, () => run('cancel', {'reason': tr.sellerCancelled}, tr.deliveryCancelled)),
          child: Text(tr.cancelThisDelivery),
        ),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final b in buttons) Padding(padding: const EdgeInsets.only(bottom: 8), child: b)]);
  }

  void _confirmCancel(BuildContext context, VoidCallback onYes) => showDialog(context: context, builder: (c) => AlertDialog(
        title: Text(tr.cancelDeliveryd5243),
        content: Text(tr.theBuyerWillBeNotifiedFunds),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(tr.keep)), FilledButton(onPressed: () { Navigator.pop(c); onYes(); }, child: Text(tr.cancelDelivery))],
      ));
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.icon, required this.label, required this.onPressed});
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Color(0xFFE6E8EB))),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            height: 44,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              PhosphorIcon(icon, size: 16, color: const Color(0xFF030551)),
              const Gap(6),
              Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3, color: Color(0xFF030551)))),
            ]),
          ),
        ),
      );
}

class _BuyerActions extends HookConsumerWidget {
  const _BuyerActions({required this.agreementId, required this.s, required this.events, this.sellerName});
  final String agreementId;
  final Shipment s;
  final List<DeliveryEvent> events;
  final String? sellerName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctl = ref.read(agreementDeliveryProvider(agreementId).notifier);
    final seller = sellerName ?? tr.theSeller;
    Future<void> run(String a, [Map<String, dynamic> p = const {}, String? ok]) async {
      if (ref.read(guestModeProvider)) { guestGuard(context, ref, () {}); return; }
      try {
        await ctl.run(a, p);
        if (ok != null && context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok)));
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      }
    }

    void release() => CustomBottomSheet.show(context: context, child: BuyerConfirmSheet(onConfirm: (keys) => run('buyerConfirm', {'photoKeys': keys}, tr.thanksFundsAreOnTheWay)));
    void report() => CustomBottomSheet.show(context: context, child: ReportDeliveryIssueSheet(onSubmit: (note, keys) => run('reportIssue', {'note': note, 'photoKeys': keys}, tr.reportedFundsStayInEscrowUntil)));
    Future<String?> showCode() async {
      if (ref.read(guestModeProvider)) { guestGuard(context, ref, () {}); return null; }
      try {
        final r = await ctl.run('resendCode');
        return r['handoverCode'] as String?;
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
        return null;
      }
    }

    if (s.status == ShipmentStatus.confirmed) return KitBanner(text: tr.deliveryConfirmedFundsReleasedToThe, tone: KitTone.good);
    final delivered = s.status == ShipmentStatus.delivered;
    final inspected = events.any((e) => e.type == 'MEETUP_CHECKLIST');
    final children = <Widget>[
      if (s.externalTracking) KitBanner(text: tr.overseasTrackingBuyerHelp, tone: KitTone.info),
      // Bus: the driver confirms nothing, so the buyer collects and confirms at the park.
      if (s.method == DeliveryMethod.bus && !delivered) ...[
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xFFC0CBE0), width: 1.5)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const PhosphorIcon(PhosphorIconsFill.handTap, size: 22, color: Color(0xFF030551)),
            const Gap(12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr.trackBusSelfTitle, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.3, color: Color(0xFF1C211C))),
                const Gap(4),
                Text(tr.trackBusSelfBody(s.destinationPark ?? tr.shipThePark), style: const TextStyle(fontSize: 13, height: 1.45, color: Color(0xFF4A4F4A))),
              ]),
            ),
          ]),
        ),
        if (s.status != ShipmentStatus.atPark) ...[
          KitPrimaryButton(
            label: tr.myPackageIsAtThePark,
            icon: PhosphorIconsBold.mapPin,
            navy: true,
            onPressed: () async {
              final keys = await pickAndUploadPhotos(context, ref, scope: 'park');
              await run('busArrived', {'photoKeys': keys ?? [], ...await currentPosition()}, tr.thanksNowCheckThePackageBefore);
            },
          ),
          _ActionButton(icon: PhosphorIconsBold.clock, label: tr.trackNotArrivedYet, onPressed: () async => run('notArrived', await currentPosition(), tr.trackNotArrivedSaved(seller))),
        ],
      ],
      // Meetup: check the item first, because giving the code releases the money at once.
      if (s.method == DeliveryMethod.meetup && !delivered)
        if (inspected)
          _CodeCard(onShow: showCode, help: tr.trackCodeHelpMeetup)
        else
          _InspectCard(
            onAllGood: (items, keys) => run('meetupChecklist', {'items': items, 'photoKeys': keys}, tr.trackShowCodeTo(seller)),
            onWrong: report,
          ),
      if (s.method != DeliveryMethod.meetup && s.method != DeliveryMethod.bus && !s.externalTracking && !delivered)
        _CodeCard(onShow: showCode, help: tr.tapToShowHandover),
      if (delivered || s.externalTracking) ...[
        if (delivered) KitBanner(text: tr.trackCodeUsed, tone: KitTone.good, icon: PhosphorIconsFill.key),
        KitPrimaryButton(label: tr.iReceivedItReleaseFunds, icon: PhosphorIconsBold.lockSimpleOpen, onPressed: release),
      ],
      if (s.method != DeliveryMethod.bus || delivered)
        Row(children: [
          if (!delivered && !s.externalTracking && s.method != DeliveryMethod.meetup) ...[
            Expanded(child: _ActionButton(icon: PhosphorIconsBold.clock, label: tr.trackNotArrivedYet, onPressed: () async => run('notArrived', await currentPosition(), tr.trackNotArrivedSaved(seller)))),
            const Gap(8),
          ],
          Expanded(child: _ActionButton(icon: PhosphorIconsBold.warningCircle, label: tr.reportAProblem, onPressed: report)),
        ]),
      Center(
        child: InkWell(
          onTap: () => DisputeRoute(id: agreementId).push(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
            child: Text(tr.openADispute, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3, color: Color(0xFF365287), decoration: TextDecoration.underline, decorationStyle: TextDecorationStyle.dotted)),
          ),
        ),
      ),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final b in children) Padding(padding: const EdgeInsets.only(bottom: 8), child: b)]);
  }
}

/// "Check it before you hand over the code": every item ticked unlocks the code.
class _InspectCard extends HookConsumerWidget {
  const _InspectCard({required this.onAllGood, required this.onWrong});
  final Future<void> Function(List<String> items, List<String> photoKeys) onAllGood;
  final VoidCallback onWrong;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final checks = [
      (tr.trackCheckMatches, tr.trackCheckMatchesHelp),
      (tr.trackCheckWorks, tr.trackCheckWorksHelp),
      (tr.trackCheckDamage, tr.trackCheckDamageHelp),
      (tr.trackCheckComplete, tr.trackCheckCompleteHelp),
    ];
    final on = useState(<int>{});
    final keys = useState<List<String>>([]);
    final busy = useState(false);
    final all = on.value.length == checks.length;
    return KitCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(tr.trackCheckBeforeCode, style: context.typo.titleSmall.copyWith(color: AppColors.grey1000))),
          Text(all ? tr.allGood : '${on.value.length} / ${checks.length}', style: context.typo.labelSmall.copyWith(color: all ? AppColors.success : AppColors.grey600, fontWeight: FontWeight.w600)),
        ]),
        const Gap(8),
        for (final (i, c) in checks.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Material(
              color: on.value.contains(i) ? AppColors.successLight : AppColors.surfaceMuted,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => on.value = on.value.contains(i) ? ({...on.value}..remove(i)) : {...on.value, i},
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Row(children: [
                    PhosphorIcon(on.value.contains(i) ? PhosphorIconsFill.checkCircle : PhosphorIconsRegular.circle, size: 22, color: on.value.contains(i) ? AppColors.green700 : AppColors.grey300),
                    const Gap(10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(c.$1, style: context.typo.labelMedium.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w600)),
                        Text(c.$2, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        const Gap(4),
        KitProofTile(
          icon: PhosphorIconsBold.camera,
          title: keys.value.isEmpty ? tr.photoOfTheItem : tr.photoSAdded('${keys.value.length}'),
          subtitle: tr.trackInspectionPhotoHelp,
          done: keys.value.isNotEmpty,
          onTap: () async {
            final k = await pickAndUploadPhotos(context, ref, scope: 'meetup');
            if (k != null) keys.value = [...keys.value, ...k];
          },
        ),
        const Gap(10),
        Row(children: [
          Expanded(
            flex: 3,
            child: KitPrimaryButton(
              label: tr.trackAllGoodShowCode,
              busy: busy.value,
              onPressed: all
                  ? () async {
                      busy.value = true;
                      await onAllGood([for (final i in on.value) checks[i].$1], keys.value);
                      if (context.mounted) busy.value = false;
                    }
                  : null,
            ),
          ),
          const Gap(8),
          Expanded(
            flex: 2,
            child: SizedBox(
              height: 50,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: AppColors.error, side: const BorderSide(color: AppColors.redBorder), backgroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), padding: const EdgeInsets.symmetric(horizontal: 8)),
                onPressed: onWrong,
                child: Text(tr.trackSomethingsWrong, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
          ),
        ]),
        if (!all) Padding(padding: const EdgeInsets.only(top: 8), child: Text(tr.trackTickEachCheck, textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: AppColors.grey600))),
      ]),
    );
  }
}

class _CodeCard extends HookConsumerWidget {
  const _CodeCard({required this.onShow, required this.help});
  final Future<String?> Function() onShow;
  final String help;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final code = useState<String?>(null);
    final digits = code.value?.split('') ?? List.filled(6, '•');
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Color(0xFFE6E8EB), width: 2)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: code.value == null ? () async => code.value = await onShow() : null,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const PhosphorIcon(PhosphorIconsFill.key, size: 18, color: Color(0xFF030551)),
              const Gap(8),
              Expanded(child: Text(tr.yourHandoverCodeTitle, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.3, color: Color(0xFF1C211C)))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: const Color(0xFFFDF0E1), borderRadius: BorderRadius.circular(20)),
                child: Text(tr.notUsedYet, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, height: 1.3, color: Color(0xFF7A5320))),
              ),
            ]),
            const Gap(10),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (final (i, d) in digits.indexed) ...[
                if (i > 0) const Gap(8),
                Flexible(
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 52),
                    height: 60,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: const Color(0xFFF6F7F9), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE2E3E4))),
                    child: Text(d, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w600, height: 1, color: Color(0xFF030551))),
                  ),
                ),
              ],
            ]),
            const Gap(10),
            Text(help, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, height: 1.45, color: Color(0xFF575C57))),
          ]),
        ),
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
      for (final (i, e) in events.indexed)
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              width: 24,
              child: Column(children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(color: e.type == 'ISSUE' ? const Color(0xFF9F1B1D) : const Color(0xFF005833), shape: BoxShape.circle),
                  child: Center(child: PhosphorIcon(e.type == 'ISSUE' ? PhosphorIconsBold.warning : PhosphorIconsBold.check, size: 12, color: Colors.white)),
                ),
                if (i < events.length - 1) Expanded(child: Container(width: 2, constraints: const BoxConstraints(minHeight: 14), color: const Color(0xFF3B935C))),
              ]),
            ),
            const Gap(12),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(bottom: i < events.length - 1 ? 14 : 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: Text(e.title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: Color(0xFF1C211C)))),
                    const Gap(6),
                    Text(f.format(e.occurredAt), style: const TextStyle(fontSize: 11, height: 1.5, color: Color(0xFF9B9E9B))),
                  ]),
                  const Gap(4),
                  Text('${e.sourceText}${e.lat != null ? tr.gps : ''}', style: const TextStyle(fontSize: 12, height: 1.3, color: Color(0xFF6D716D))),
                  if (e.note != null && e.type != 'MEETUP_SET') Text(e.note!, style: const TextStyle(fontSize: 12, height: 1.3, color: Color(0xFF6D716D))),
                  if (e.mediaKeys.isNotEmpty) ...[
                    const Gap(4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(color: const Color(0xFFEBF1FC), borderRadius: BorderRadius.circular(8)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const PhosphorIcon(PhosphorIconsFill.camera, size: 11, color: Color(0xFF1D3B75)),
                        const Gap(5),
                        Text(tr.file('${e.mediaKeys.length}', e.mediaKeys.length == 1 ? '' : 's').replaceFirst(RegExp(r'^[\s·]+'), ''), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, height: 1.3, color: Color(0xFF1D3B75))),
                      ]),
                    ),
                    const Gap(6),
                    ProofThumbs(keys: e.mediaKeys),
                  ],
                ]),
              ),
            ),
          ]),
        ),
    ]);
  }
}

class _RiderPaymentCard extends StatelessWidget {
  const _RiderPaymentCard({required this.payment});
  final RiderPayment payment;
  @override
  Widget build(BuildContext context) {
    final text = switch (payment.status) {
      'AWAITING_RECIPIENT' => tr.riderFeeAwaitingRider,
      'AWAITING_FUNDING' => tr.riderFeeAwaitingFunding,
      'FUNDED' || 'IN_PROGRESS' => tr.riderFeeSecured,
      'READY_FOR_RELEASE' || 'PROCESSING_RELEASE' => tr.riderFeeReleasing,
      'RELEASED' => tr.riderFeePaid,
      'DISPUTED' => tr.riderFeeOnHold,
      _ => tr.riderFeeCancelled,
    };
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: context.color.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: context.color.blue300)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          PhosphorIcon(PhosphorIconsFill.motorcycle, size: 18, color: context.color.secondary),
          const Gap(8),
          Expanded(child: Text(tr.riderPaymentTitle, style: context.typo.titleSmall)),
          Text(naira(payment.amount), style: context.typo.titleSmall),
        ]),
        const Gap(6),
        Text(text, style: context.typo.bodySmall.copyWith(color: context.color.grey800)),
        if (payment.awaitingFunding) ...[
          const Gap(10),
          // Funding uses the normal agreement payment flow, so bank transfer and USSD work in the browser and the app.
          SizedBox(width: double.infinity, child: FilledButton(onPressed: () => AgreementDetailsRoute(id: payment.id).push(context), child: Text(tr.payRiderFee(naira(payment.amount))))),
        ],
      ]),
    );
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting({required this.text, this.onMeetup});
  final String text;
  final VoidCallback? onMeetup;
  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(24), children: [
            Center(child: KitIconBox(PhosphorIconsFill.package, size: 64)),
            const Gap(14),
            Text(text, textAlign: TextAlign.center, style: context.typo.bodyMedium.copyWith(color: AppColors.grey800)),
            if (onMeetup != null) ...[
              const Gap(24),
              KitCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    const KitIconBox(PhosphorIconsFill.handshake),
                    const Gap(12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(tr.trackMeetInsteadTitle, style: context.typo.titleSmall.copyWith(color: AppColors.grey1000)),
                        Text(tr.trackMeetInsteadBody, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                      ]),
                    ),
                  ]),
                  const Gap(12),
                  KitPrimaryButton(label: tr.trackSetUpMeetup, navy: true, icon: PhosphorIconsBold.mapPin, onPressed: onMeetup),
                ]),
              ),
            ],
          ]),
        ),
      );
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.text, required this.onRetry});
  final String text;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text(text), const Gap(8), OutlinedButton(onPressed: onRetry, child: Text(tr.tryAgain))]));
}
