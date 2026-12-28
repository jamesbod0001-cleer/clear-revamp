import 'package:cleer/ui/abroad/abroad_screens.dart' show AbroadDealLinks;
import 'package:cleer/domain/providers/page_notes_store.dart';
import 'package:cleer/ui/delivery/widgets/delivery_scene.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/release_auth_dialog.dart' show askReleasePassword;
import 'package:cleer/ui/delivery/widgets/delivery_edge_screens.dart' show CourierPageScreen, CourierQuietBanner;
import 'package:cleer/ui/core/widgets/share_text.dart';
import 'dart:convert';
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
import 'package:cleer/ui/cancel/cancel_widgets.dart' show AgreementCancelSection;
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/domain/providers/v7/cancel_providers.dart' show cancelOptionsProvider;
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart';
import 'package:cleer/ui/delivery/widgets/mark_as_shipped_view.dart';
import 'package:cleer/ui/delivery/widgets/door_widgets.dart';
import 'live_delivery_map.dart';
import 'courier_steps.dart';
import 'new_address_sheet.dart';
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
import 'package:url_launcher/url_launcher.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:cleer_core/config/app_config.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';

/// Route: DeliveryRoute (/agreements/details/:id/delivery).
/// Seller picks a method (courier / rider / bus); the buyer can set an in-person meetup.
/// Both sides then watch the same proof chain live.
class DeliveryScreen extends ConsumerWidget {
  const DeliveryScreen({super.key, required this.agreementId, this.asStaff = false, this.staffOrder});
  final String agreementId;
  /// Opened by shop staff with the Shipping role: they act as the seller and can't read the deal itself.
  final bool asStaff;
  /// For staff, who can't read the deal: the order line and buyer's first name from their shop's order list.
  final ({String code, String item, String buyer})? staffOrder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final agreement = ref.watch(agreementDetailsProvider(agreementId)).value;
    final me = ref.watch(userProfileProvider).value;
    final async = ref.watch(agreementDeliveryProvider(agreementId));
    final isSeller = asStaff || (agreement?.recipientId ?? agreement?.recipient?.id) != null && (agreement?.recipientId ?? agreement?.recipient?.id) == me?.id;
    final sellerName = agreement?.recipient?.firstName ?? agreement?.recipientName?.split(' ').first;
    final buyerName = agreement?.sender?.firstName ?? agreement?.senderName?.split(' ').first ?? staffOrder?.buyer;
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
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: AppColors.border)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => Navigator.of(context).maybePop(),
            child: const SizedBox(width: 40, height: 40, child: Center(child: PhosphorIcon(PhosphorIconsRegular.arrowLeft, size: 20, color: AppColors.grey1000))),
          ),
        ),
        const Gap(12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr.delivery, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, letterSpacing: -.2, height: 1.3, color: AppColors.grey1000)),
            if (agreement != null || staffOrder != null)
              Text(agreement != null ? '#${agreement.shortCode} · ${agreement.description.split(',').first}' : tr.staffOrderLine(staffOrder!.code, staffOrder!.item),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, height: 1.3, color: AppColors.grey600)),
          ]),
        ),
      ]),
    );
    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 640), child: header)),
          // Nothing role-specific is drawn until we know who is looking: guessing "buyer" while the profile loads
          // would put the buyer's screen (handover code card included) in front of the seller.
          Expanded(child: asStaff || (agreement != null && me != null)
              ? _body(context, ref, async, agreement, isSeller, sellerName, buyerName, setMeetup)
              : const Center(child: CircularProgressIndicator(color: AppColors.brandDeep))),
        ]),
      ),
    );
  }

  Future<void> _notMyRider(BuildContext context, WidgetRef ref, String rider) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(tr.ckxNotMyRiderTitle),
        content: Text(tr.ckxNotMyRiderBody(rider)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr.cancel)),
          FilledButton(key: const ValueKey('notMyRider-confirm'), onPressed: () => Navigator.pop(d, true), child: Text(tr.ckxNotMyRiderStop)),
        ],
      ),
    );
    if (sure == true && context.mounted) await _runDelivery(context, ref, agreementId, 'notMyRider', const {}, tr.ckxNotMyRiderDone);
  }

  Widget _body(BuildContext context, WidgetRef ref, AsyncValue<DeliveryState> async, Agreement? agreement, bool isSeller, String? sellerName, String? buyerName, Future<String?> Function(Map<String, dynamic>) setMeetup) {
    return Container(
      child: async.when(
        loading: () => const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
        error: (e, _) => _ErrorView(text: failureText(e), onRetry: () => ref.invalidate(agreementDeliveryProvider(agreementId))),
        data: (st) {
          final s = st.shipment;
          // A courier booking Cleer could not confirm is being checked with the courier: both sides wait, nobody books
          // again or sets up another way meanwhile (the server refuses every step until staff settle it).
          if (st.bookingPending) {
            return _Waiting(
              key: const ValueKey('bookingPending'),
              icon: PhosphorIconsFill.hourglassMedium,
              title: tr.dlvBookingCheckTitle,
              text: isSeller ? tr.dlvBookingCheckSeller : tr.dlvBookingCheckBuyer(sellerName ?? tr.theSeller),
            );
          }
          if (s == null || !s.isActive && s.status != ShipmentStatus.confirmed) {
            // The seller sees the request inside the shipping form; the buyer needs it here to pay it.
            if (!isSeller && st.topUp != null && (st.topUp!.awaitingFunding || st.topUp!.paid)) {
              return Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 640), child: ListView(padding: const EdgeInsets.all(16), children: [DeliveryTopUpCard(payment: st.topUp!, isSeller: false, onDecline: st.topUp!.awaitingFunding ? () => _runDelivery(context, ref, agreementId, 'declineTopUp', const {}, tr.topUpDeclined) : null)])));
            }
            // The last delivery didn't go through (a courier failed, or a rider brought it back): each side is told what
            // happened and what comes next, instead of a blank form or "hasn't chosen yet".
            final failed = s != null && (s.status == ShipmentStatus.failed || s.status == ShipmentStatus.returned);
            final back = s != null && (s.status == ShipmentStatus.returned || st.events.any((e) => e.type == 'RETURNED'));
            final courier = st.courierName ?? tr.courier;
            final seller = sellerName ?? tr.theSeller;
            return isSeller
                ? MarkAsShippedView(
                    agreementId: agreementId, amount: agreement?.amount ?? 0, asStaff: asStaff, buyerName: buyerName, itemName: agreement?.description.split(',').first ?? staffOrder?.item,
                    notice: !failed ? null : s.kind == DeliveryKind.rider ? tr.dlvRiderReturnedSeller : back ? tr.dlvCourierReturnedSeller(courier) : tr.dlvCourierFailedSeller(courier),
                  )
                : _Waiting(
                    key: ValueKey(failed ? 'lastDeliveryFailed' : 'waitingForSeller'),
                    text: !failed
                        ? tr.hasnTChosenHowToDeliver(sellerName ?? tr.theSelleraebd8)
                        : s.kind == DeliveryKind.rider
                            ? tr.dlvRiderReturnedBuyer(seller)
                            : back
                                ? tr.trackFailedBackWithSeller
                                : tr.trackLastDeliveryFailed,
                    // Path-Failed: where the parcel is, and what the buyer can do next. Nothing has been released.
                    title: failed && !back && s.kind != DeliveryKind.rider ? tr.trackReturningToSeller : null,
                    note: failed ? tr.trackFailedNext(seller) : null,
                    // Path-Failed: where the money is, a way to talk to the seller, and to ask to cancel.
                    extra: failed && agreement != null
                        ? [
                            KitNote(key: const ValueKey('delivery-failed-held'), text: tr.trackFailedHeld(naira(agreement!.amount)), icon: PhosphorIconsFill.lockSimple),
                            const Gap(10),
                            OutlinedButton.icon(
                              key: const ValueKey('delivery-failed-chat'),
                              onPressed: () => AgreementChatRoute(id: agreementId).push(context),
                              icon: const PhosphorIcon(PhosphorIconsBold.chatCircleDots, size: 18),
                              label: Text(tr.detailsChatWith(seller)),
                            ),
                            const Gap(10),
                            AgreementCancelSection(agreement: agreement!),
                          ]
                        // After paying and before anything is booked, the buyer changes the address once (shared/paid-address-change.ts).
                        : st.can('changeAddress')
                            ? [
                                OutlinedButton.icon(
                                  key: const ValueKey('act:changeAddress'),
                                  onPressed: () async {
                                    final place = await askNewDropoff(context, beforeBooking: true);
                                    if (place != null && context.mounted) await _runDelivery(context, ref, agreementId, 'changeAddress', {'dropoff': place}, tr.paidAddrChanged);
                                  },
                                  icon: const PhosphorIcon(PhosphorIconsBold.mapPin, size: 18),
                                  label: Text(tr.newAddrChange),
                                ),
                              ]
                            : const [],
                    // Only when the server would take it: not in a dispute, a booking under review, or once delivered.
                    onMeetup: st.can('setMeetup') ? () => guestGuard(context, ref, () => CustomBottomSheet.show(context: context, child: MeetupSheet(sellerName: sellerName, onSet: setMeetup))) : null,
                  );
          }
          final done = s.status == ShipmentStatus.confirmed;
          // The "rider is at your door" card only once the rider says they are at the buyer's gate (their "I'm at the gate"
          // step), never while they are still collecting from the seller, and not after they said they couldn't deliver.
          final atDoor = st.events.where((e) => e.type == 'AT_DOOR').lastOrNull;
          final notDelivered = st.events.where((e) => e.type == 'NOT_DELIVERED').lastOrNull;
          final riderAtDoor = !isSeller && s.kind == DeliveryKind.rider && agreement != null &&
              {ShipmentStatus.pickedUp, ShipmentStatus.inTransit, ShipmentStatus.outForDelivery}.contains(s.status) &&
              atDoor != null && (notDelivered == null || atDoor.occurredAt.isAfter(notDelivered.occurredAt));
          final courierName = st.courierName ?? s.provider ?? tr.courier;
          // Whether this person has already tapped “I’m here” at a meetup: after that, the handover is the main step.
          final iAmHere = st.events.any((e) => e.type == 'MEETUP_CHECKIN' && e.source == (isSeller ? 'SELLER_APP' : 'BUYER_APP'));
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(agreementDeliveryProvider(agreementId)),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 120), children: [
                  if (s.kind == DeliveryKind.unknown) ...[KitBanner(text: tr.deliveryUnknownKind, tone: KitTone.info), const Gap(14)],
                  // The seller's own rider is taking it: the seller needs the buyer's address to brief them.
                  if (isSeller && st.buyerAddress != null) ...[BuyerAddressCard(place: st.buyerAddress!), const Gap(14)],
                  // The seller's pickup code until the rider collects: the rider types it to confirm pickup.
                  if (isSeller && st.pickupCode != null) ...[_PickupCodeCard(code: st.pickupCode!, rider: s.riderName ?? tr.theRider, returning: s.status == ShipmentStatus.returning), const Gap(14)],
                  // When the buyer asked for it at checkout (as soon as possible, or a day and time window).
                  if (st.deliveryWhen != null && !done && s.status != ShipmentStatus.delivered) ...[
                    KitBanner(key: const ValueKey('deliveryWhen'), icon: PhosphorIconsFill.calendarCheck, tone: KitTone.info, text: tr.ckxBuyerWants(deliveryWhenText(st.deliveryWhen!))),
                    const Gap(14),
                  ],
                  if (s.issueOpenAt != null && !done && s.status != ShipmentStatus.returning) ...[KitBanner(text: '${tr.trackIssueTitle}. ${tr.trackIssueDetail}', tone: KitTone.warn), const Gap(14)],
                  // The courier stopped scanning the parcel: both sides are told Cleer is chasing it.
                  if (st.courierQuietAt != null && agreement != null && !done) ...[
                    CourierQuietBanner(agreement: agreement, isBuyer: !isSeller, courierName: courierName, quietAt: st.courierQuietAt!),
                    const Gap(14),
                  ],
                  // The rider couldn't deliver: the buyer can still reach them before the parcel goes back.
                  if (s.status == ShipmentStatus.returning) ...[KitBanner(key: const ValueKey('riderReturning'), text: isSeller ? tr.riderReturningSeller : tr.riderReturningBuyer(s.riderName ?? tr.theRider, s.riderPhone ?? ''), tone: KitTone.warn), const Gap(14)],
                  if (s.status == ShipmentStatus.returned) ...[KitBanner(text: tr.riderReturnedBanner, tone: KitTone.info), const Gap(14)],
                  if (riderAtDoor) ...[
                    _RiderDoorQrCard(shortCode: agreement.shortCode, amount: agreement.amount, currency: agreement.currency),
                    const Gap(8),
                    // Who is there, and "verified" only when Cleer checked their ID.
                    DoorHeader(riderName: s.riderName ?? tr.theRider, courier: st.courierName, verified: st.riderVerified),
                    const Gap(14),
                  ],
                  _NowCard(
                    s: s,
                    isSeller: isSeller,
                    releaseHeld: st.releaseHeld,
                    sellerName: sellerName,
                    buyerName: buyerName,
                    events: st.events,
                    courierName: courierName,
                    // When the buyer's time to check ends, once the item is delivered and the clock is running.
                    checkBy: s.status == ShipmentStatus.delivered && !st.releaseHeld && !st.disputed ? agreement?.releaseEligibleAt : null,
                    // The one thing to do now. Meetup check-in comes first; after it, the handover itself.
                    actions: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                      if (st.can('meetupCheckin'))
                        KeyedSubtree(key: const ValueKey('act:meetupCheckin'), child: _MeetupCheckIn(agreementId: agreementId, s: s, events: st.events, isSeller: isSeller, can: st.can, otherName: isSeller ? buyerName : sellerName))
                      else if (!isSeller && s.kind == DeliveryKind.bus && s.status == ShipmentStatus.atPark && st.can('buyerConfirm'))
                        _BusCollect(agreementId: agreementId, canReport: st.can('reportIssue')),
                      if (isSeller)
                        _SellerActions(agreementId: agreementId, s: s, st: st, asStaff: asStaff, hero: true, checkedIn: iAmHere)
                      else
                        _BuyerActions(agreementId: agreementId, s: s, st: st, events: st.events, sellerName: sellerName, hero: true, checkedIn: iAmHere),
                    ]),
                    footer: _WhoCard(agreementId: agreementId, s: s, isSeller: isSeller, ordersRider: st.riderPayment != null, canShareRiderLink: st.can('shareRiderLink'), courierName: courierName, otherName: isSeller ? buyerName : sellerName),
                  ),
                  // A courier Cleer booked (or the test courier): every step from booked to paid, with the one happening now.
                  if (s.kind == DeliveryKind.courierBooked || s.kind == DeliveryKind.courierPractice) ...[
                    if (st.can('practiceStep')) ...[const Gap(12), _PracticeCourierCard(agreementId: agreementId, status: s.status)],
                    const Gap(12),
                    CourierStepsCard(
                      shipment: s, isSeller: isSeller, events: st.events, sellerName: sellerName, buyerName: buyerName, releaseHeld: st.releaseHeld,
                      checkBy: s.status == ShipmentStatus.delivered && !st.releaseHeld && !st.disputed ? agreement?.releaseEligibleAt : null,
                    ),
                    if (isSeller) ...[const Gap(12), CourierBookingCard(shipment: s, courierName: courierName, deliveryArea: st.deliveryArea, paidDeliveryFee: st.paidDeliveryFee)],
                  ],
                  // The seller's own rider: the six steps from packing to paid (prototype v2, "Dispatch · seller").
                  if (isSeller && s.kind == DeliveryKind.rider) ...[
                    const Gap(12),
                    RiderStepsCard(
                      shipment: s, events: st.events, shortCode: agreement?.shortCode, buyerName: buyerName, releaseHeld: st.releaseHeld,
                      checkBy: s.status == ShipmentStatus.delivered && !st.releaseHeld && !st.disputed ? agreement?.releaseEligibleAt : null,
                      // The person collecting is not the rider on the job: the pickup stops and Cleer support is alerted.
                      onNotMyRider: st.can('notMyRider') ? () => _notMyRider(context, ref, s.riderName ?? tr.theRider) : null,
                      // Only once the server can call the rider with both numbers hidden (riderCallBridge).
                      onCallRider: st.riderCallBridge && st.can('callRider') ? () => _runDelivery(context, ref, agreementId, 'callRider', const {}, tr.ckxCalling(s.riderName ?? tr.theRider)) : null,
                    ),
                  ],
                  if (st.can('meetupLate')) ...[
                    const Gap(12),
                    _MeetupCard(agreementId: agreementId, s: s, events: st.events, isSeller: isSeller, asStaff: asStaff, canReschedule: st.can('setMeetup'), otherName: isSeller ? buyerName : sellerName, onReschedule: setMeetup),
                  ],
                  // The map only appears once the rider or courier has shared a location.
                  if ((s.kind == DeliveryKind.rider || s.kind == DeliveryKind.courierBooked) && carrierLocationEvents(st.events).isNotEmpty) ...[const Gap(12), LiveDeliveryMap(shipment: s, events: st.events)],
                  if (s.kind == DeliveryKind.rider && s.riderPhoneType != null && s.riderPhoneType != 'SMART' && !done && s.status != ShipmentStatus.delivered) ...[
                    const Gap(8),
                    KitBanner(text: tr.trackNoLiveLocationBasic, tone: KitTone.neutral, icon: PhosphorIconsFill.mapPinLine),
                  ],
                  if (s.kind == DeliveryKind.bus && s.status == ShipmentStatus.inTransit) ...[
                    const Gap(8),
                    KitBanner(text: tr.trackBusNotTracked(s.destinationPark ?? tr.shipThePark), tone: KitTone.neutral, icon: PhosphorIconsFill.bus),
                  ],
                  const Gap(12),
                  if (st.riderPayment != null) ...[_RiderPaymentCard(payment: st.riderPayment!, asStaff: asStaff), const Gap(12)],
                  if (isSeller)
                    _SellerActions(agreementId: agreementId, s: s, st: st, asStaff: asStaff, checkedIn: iAmHere)
                  else
                    _BuyerActions(agreementId: agreementId, s: s, st: st, events: st.events, sellerName: sellerName, checkedIn: iAmHere, atDoor: riderAtDoor, itemName: agreement?.description),
                  const Gap(14),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.border)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(tr.everyStepWithProof, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000)),
                      const Gap(12),
                      ProofTimeline(events: st.events),
                    ]),
                  ),
                  // A parcel going to another country: packing proof, both time zones, customs and the rules.
                  if (s.destinationCountry != null && s.destinationCountry != 'NG') AbroadDealLinks(agreementId: agreementId),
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

/// A deadline as people say it: "Tue 4 pm", or "Tue 4:30 pm" when it is not on the hour.
String _shortWhen(DateTime t) => DateFormat(t.minute == 0 ? 'EEE h a' : 'EEE h:mm a').format(t).replaceAll('AM', 'am').replaceAll('PM', 'pm');

String _maskPhone(String? phone) {
  final d = (phone ?? '').replaceAll(RegExp(r'\D'), '');
  if (d.length < 10) return '';
  final tail = d.substring(d.length - 10);
  return '+234 ${tail.substring(0, 2)}• ••• •${tail.substring(7)}';
}

/// What is happening right now, in one white card: who has the parcel (named once, here), the status, when the
/// buyer's check ends, the one thing to do next, and how to reach whoever is carrying it.
class _NowCard extends StatelessWidget {
  const _NowCard({required this.s, required this.isSeller, required this.courierName, this.sellerName, this.buyerName, this.footer, this.actions, this.events = const [], this.releaseHeld = false, this.checkBy});
  /// The money is held for Cleer's check, so a confirmed delivery doesn't say it was released.
  final bool releaseHeld;
  final Widget? footer, actions;
  /// The courier's name for people, from the server.
  final String courierName;
  final List<DeliveryEvent> events;
  final Shipment s;
  final bool isSeller;
  final String? sellerName, buyerName;
  /// When the buyer's time to check the item ends (the deal's release time), if that clock is running.
  final DateTime? checkBy;

  @override
  Widget build(BuildContext context) {
    final seller = sellerName ?? tr.theSeller;
    final dest = s.destinationPark ?? tr.shipThePark;
    final (icon, eyebrow) = switch (s.method) {
      DeliveryMethod.courier when s.kind == DeliveryKind.courierPractice => (PhosphorIconsFill.package, tr.testCourier),
      DeliveryMethod.courier => (PhosphorIconsFill.package, courierName),
      DeliveryMethod.rider => (PhosphorIconsFill.moped, tr.trackRiderEyebrow(s.riderName ?? tr.rider)),
      DeliveryMethod.bus => (PhosphorIconsFill.bus, [s.busCompany ?? tr.bus, if ((s.originPark ?? '').isNotEmpty) '${s.originPark} → $dest' else dest].join(' · ')),
      DeliveryMethod.meetup => (PhosphorIconsFill.handshake, tr.trackMeetupEyebrow),
    };
    final (title, detail) = switch ((s.method, s.status)) {
      (_, ShipmentStatus.confirmed) => (tr.trackConfirmedTitle, releaseHeld ? tr.dlvConfirmedHeldForCheck : tr.deliveryConfirmedFundsReleasedToThe),
      (_, ShipmentStatus.issue) => (tr.trackIssueTitle, tr.trackIssueDetail),
      (DeliveryMethod.meetup, ShipmentStatus.delivered) => (tr.trackMeetupDoneTitle, isSeller ? tr.trackMeetupDoneSeller : tr.trackMeetupDoneBuyer(seller)),
      (DeliveryMethod.bus, ShipmentStatus.atPark) => (isSeller ? tr.trackBusAtParkTitle(dest) : tr.trackBusAtParkTitleBuyer(dest), isSeller ? tr.trackBusAtParkSeller : tr.trackBusAtParkBuyer),
      // Delivered by the courier's own record, not by a code.
      (DeliveryMethod.courier, ShipmentStatus.delivered) when s.kind == DeliveryKind.courierBooked =>
        (isSeller ? tr.delivered : tr.trackCourierDeliveredTitle, isSeller ? tr.trackDeliveredSeller : tr.trackCourierDeliveredBuyer),
      // "Handed over with your code" only where a code exists.
      (_, ShipmentStatus.delivered) when !s.kind.usesHandoverCode => (tr.delivered, isSeller ? tr.trackDeliveredSeller : tr.trackDeliveredBuyer),
      (_, ShipmentStatus.delivered) => (isSeller ? tr.delivered : tr.trackDeliveredTitle, isSeller ? tr.trackDeliveredSeller : tr.trackDeliveredBuyer),
      (DeliveryMethod.meetup, _) => (tr.trackMeetupCheckInTitle, _meetupDetail(seller, buyerName ?? tr.shipTheBuyer)),
      (DeliveryMethod.bus, _) => (tr.trackBusOnRoad, isSeller ? tr.trackBusOnRoadSeller(dest) : tr.trackBusOnRoadBuyer(dest)),
      (DeliveryMethod.rider, ShipmentStatus.created) => (tr.booked, tr.waitingForRiderFee),
      (DeliveryMethod.rider, ShipmentStatus.booked) => (tr.trackRiderBooked, tr.trackRiderBookedDetail),
      (DeliveryMethod.rider, ShipmentStatus.pickedUp) => (tr.pickedUp, isSeller ? tr.trackRiderPickedSeller : tr.trackHaveCodeReady),
      (DeliveryMethod.rider, _) => (tr.onTheWay, isSeller ? tr.trackRiderPickedSeller : tr.trackHaveCodeReady),
      // The courier is named once, in the line above the title, so the detail never repeats it.
      (DeliveryMethod.courier, ShipmentStatus.outForDelivery) => (
          tr.trackOutForDelivery,
          isSeller ? '' : s.kind.usesHandoverCode ? tr.trackHaveCodeReady : tr.trackCourierOnWayBuyer
        ),
      (DeliveryMethod.courier, ShipmentStatus.booked || ShipmentStatus.created) => (tr.trackCourierBooked, tr.trackCourierBookedDetail),
      (DeliveryMethod.courier, _) => (
          statusText(s.status),
          s.kind == DeliveryKind.ownWaybill
              ? (s.destinationCountry == 'NG' ? '' : tr.overseasTrackingDestination(s.destinationCountry ?? ''))
              : s.eta != null
                  ? tr.trackEta(_when(s.eta!))
                  : ''
        ),
    };
    // Where this screen's updates come from, for this kind of delivery, in one quiet line. Every kind is named, so a
    // new one must be added here. (An unknown kind already has its own notice above the card.)
    final source = switch (s.kind) {
      DeliveryKind.courierPractice => isSeller ? tr.testCourierNoTracking : tr.practiceCourierBuyer,
      DeliveryKind.courierBooked => tr.trackCourierConfirmsLine,
      DeliveryKind.ownWaybill => s.destinationCountry == 'NG' ? tr.trackWaybillBySeller : tr.overseasTrackingAddedBySeller,
      DeliveryKind.rider => tr.updatesFromRiderLink,
      DeliveryKind.bus => tr.sellerPhotosArrivalSignals,
      DeliveryKind.meetup => tr.confirmedByCheckins,
      DeliveryKind.unknown => null,
    };
    final live = s.status != ShipmentStatus.confirmed && s.status != ShipmentStatus.delivered && s.status != ShipmentStatus.issue;
    final deadline = checkBy != null && checkBy!.isAfter(DateTime.now()) ? checkBy!.toLocal() : null;
    return Container(
      key: const ValueKey('trackHero'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: AppColors.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // The picture of where the parcel is, from the real status only. Nothing for a kind this app does not know.
        // The parcel opens in front of them once per delivery, remembered on this phone.
        Consumer(
          builder: (context, ref, _) => DeliveryScene(
            shipmentId: s.id,
            status: s.status,
            kind: s.kind,
            releaseHeld: releaseHeld,
            opened: ref.watch(openedParcelsProvider),
            onOpened: ref.read(openedParcelsProvider.notifier).mark,
          ),
        ),
        if (s.kind != DeliveryKind.unknown) const Gap(14),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(12)),
            child: Center(child: PhosphorIcon(icon, size: 22, color: AppColors.secondary)),
          ),
          const Gap(12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(eyebrow, key: const ValueKey('trackEyebrow'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey700)),
              const Gap(2),
              Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, height: 1.25, color: AppColors.secondary)),
              if (detail.isNotEmpty) ...[
                const Gap(2),
                Text(detail, style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.grey700)),
              ],
              if (deadline != null) ...[
                const Gap(8),
                KitPill(isSeller ? tr.trackBuyerChecksBy(_shortWhen(deadline)) : tr.trackCheckBy(_shortWhen(deadline)), key: const ValueKey('trackCheckBy'), tone: KitTone.info, icon: PhosphorIconsBold.clock),
              ] else if (source != null && live) ...[
                const Gap(4),
                Text(source, key: const ValueKey('trackSource'), style: const TextStyle(fontSize: 12, height: 1.35, color: AppColors.grey600)),
              ],
            ]),
          ),
        ]),
        ?actions,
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

/// "I received it": the money goes to the seller, unless a hold the buyer's word doesn't answer (a dispute, a seller's
/// report, a review) keeps it with Cleer for a quick check. The server says which, so the message is never wrong.
Future<void> _confirmReceived(BuildContext context, WidgetRef ref, String agreementId, Map<String, dynamic> payload) async {
  if (ref.read(guestModeProvider)) { guestGuard(context, ref, () {}); return; }
  // This sends the money, so it asks for the password like any release; the server checks it.
  final password = await askReleasePassword(context, ref);
  if (password == null || !context.mounted) return;
  try {
    final r = await ref.read(agreementDeliveryProvider(agreementId).notifier).run('buyerConfirm', {...payload, 'password': password});
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r['held'] == true ? tr.dlvThanksMoneyHeldForCheck : tr.thanksFundsAreOnTheWay)));
  } catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
  }
}

/// "I’m here" inside the hero card: the mint main button until this person has checked in, a quiet one after. The server checks the phone is within 50 m of the agreed place.
class _MeetupCheckIn extends ConsumerWidget {
  const _MeetupCheckIn({required this.agreementId, required this.s, required this.events, required this.isSeller, required this.can, this.otherName});
  final String agreementId;
  final Shipment s;
  final List<DeliveryEvent> events;
  final bool isSeller;
  /// The server's allowed steps for this person (shop staff may check in, but can't suggest, report a no-show or leave).
  final bool Function(String action) can;
  final String? otherName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mine = isSeller ? 'SELLER_APP' : 'BUYER_APP';
    final iAmHere = events.any((e) => e.type == 'MEETUP_CHECKIN' && e.source == mine);
    final theirs = events.where((e) => e.type == 'MEETUP_CHECKIN' && e.source != mine).lastOrNull;
    final other = (otherName ?? (isSeller ? tr.shipTheBuyer : tr.theSeller)).split(' ').first;
    final help = [tr.trackCheckinWithin, if (theirs != null) tr.trackCheckinOther(other, _ago(theirs.occurredAt))].join(' · ');
    // After the meeting time and the waiting time, whoever came can say the other didn't.
    final overdue = s.meetupAt != null && DateTime.now().isAfter(s.meetupAt!.add(Duration(minutes: s.meetupWaitMinutes ?? 30)));
    // A suggestion from the seller newer than the buyer's last setting.
    final lastSet = events.where((e) => e.type == 'MEETUP_SET').lastOrNull;
    final lastProposed = events.where((e) => e.type == 'MEETUP_PROPOSED' && (lastSet == null || e.occurredAt.isAfter(lastSet.occurredAt))).lastOrNull;
    final Map<String, dynamic>? proposal = (() {
      try { return lastProposed?.note == null ? null : Map<String, dynamic>.from(jsonDecode(lastProposed!.note!) as Map); } catch (_) { return null; }
    })();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Gap(14),
      _HeroButton(
        label: iAmHere ? tr.trackCheckedInAgain : tr.trackImHere,
        icon: PhosphorIconsBold.mapPin,
        primary: !iAmHere,
        onTap: () async => _runDelivery(context, ref, agreementId, 'meetupCheckin', await currentPosition(), tr.checkedIn),
      ),
      const Gap(8),
      Text(help, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, height: 1.4, color: AppColors.grey600)),
      // The seller suggested another time or place since the buyer last set it: the buyer accepts or keeps theirs.
      if (!isSeller && proposal != null && can('setMeetup')) ...[
        const Gap(10),
        Container(
          key: const ValueKey('meetupProposal'),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(12)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr.meetupProposalText(other, [if (proposal['place'] != null) '${proposal['place']}', if (proposal['at'] != null) _when((DateTime.tryParse('${proposal['at']}') ?? DateTime.now()).toLocal())].join(' · ')), style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.grey1000)),
            TextButton(
              key: const ValueKey('act:acceptMeetupProposal'),
              onPressed: () => _runDelivery(context, ref, agreementId, 'setMeetup', {
                // Only the time changed: keep the pinned place. A new place by name has no position yet.
                'place': proposal['place'] == null && s.meetupPlace != null ? s.meetupPlace!.toJson() : {'name': proposal['place'] ?? s.meetupPlace?.name ?? ''},
                'at': proposal['at'] ?? s.meetupAt?.toUtc().toIso8601String(),
                'waitMinutes': s.meetupWaitMinutes ?? 30,
                if (proposal['place'] == null && s.meetupPlace?.lat != null) 'pinnedVenue': true,
              }, tr.meetupUpdated),
              child: Text(tr.meetupAcceptChange),
            ),
          ]),
        ),
      ],
      const Gap(6),
      Wrap(alignment: WrapAlignment.center, spacing: 4, children: [
        if (can('proposeMeetupChange'))
          TextButton(key: const ValueKey('act:proposeMeetupChange'), onPressed: () => _proposeMeetupChange(context, ref, agreementId), child: Text(tr.meetupSuggestChange)),
        if (overdue && can('meetupNoShow'))
          TextButton(key: const ValueKey('act:meetupNoShow'), onPressed: () async => _runDelivery(context, ref, agreementId, 'meetupNoShow', await currentPosition(), tr.meetupNoShowRecorded(other)), child: Text(tr.meetupTheyDidntCome(other))),
        if (can('meetupLeave')) TextButton(
          key: const ValueKey('act:meetupLeave'),
          onPressed: () async {
            final go = await showDialog<bool>(context: context, builder: (d) => AlertDialog(
              title: Text(tr.meetupLeaveTitle), content: Text(tr.meetupLeaveBody),
              actions: [TextButton(onPressed: () => Navigator.of(d).pop(false), child: Text(tr.earlyReleaseWait)), TextButton(onPressed: () => Navigator.of(d).pop(true), child: Text(tr.meetupLeaveConfirm))],
            ));
            if (go == true && context.mounted) await _runDelivery(context, ref, agreementId, 'meetupLeave', {...await currentPosition(), 'reason': 'Felt unsafe'}, tr.meetupLeft);
          },
          child: Text(tr.meetupLeave, style: const TextStyle(color: AppColors.error)),
        ),
      ]),
    ]);
  }
}

/// The seller suggests another place (typed) and/or time (picked); the buyer is told and can accept it.
Future<void> _proposeMeetupChange(BuildContext context, WidgetRef ref, String agreementId) async {
  final place = TextEditingController();
  DateTime? at;
  final go = await showDialog<bool>(context: context, builder: (d) => StatefulBuilder(builder: (d, setState) => AlertDialog(
    title: Text(tr.meetupSuggestChange),
    content: Column(mainAxisSize: MainAxisSize.min, children: [
      TextField(controller: place, decoration: InputDecoration(labelText: tr.meetupNewPlace)),
      const Gap(8),
      OutlinedButton(
        onPressed: () async {
          final now = DateTime.now();
          final day = await showDatePicker(context: d, firstDate: now, lastDate: now.add(const Duration(days: 30)), initialDate: now);
          if (day == null || !d.mounted) return;
          final time = await showTimePicker(context: d, initialTime: TimeOfDay.fromDateTime(now.add(const Duration(hours: 2))));
          if (time == null) return;
          setState(() => at = DateTime(day.year, day.month, day.day, time.hour, time.minute));
        },
        child: Text(at == null ? tr.meetupNewTime : _when(at!)),
      ),
    ]),
    actions: [TextButton(onPressed: () => Navigator.of(d).pop(false), child: Text(tr.earlyReleaseWait)), TextButton(onPressed: () => Navigator.of(d).pop(true), child: Text(tr.meetupSend))],
  )));
  if (go != true || !context.mounted) return;
  await _runDelivery(context, ref, agreementId, 'proposeMeetupChange', {if (place.text.trim().isNotEmpty) 'placeName': place.text.trim(), if (at != null) 'at': at!.toUtc().toIso8601String()}, tr.meetupSuggestionSent);
}

/// Bus parcel at the park: the buyer collects and confirms from the hero card; a problem is the quiet choice under it.
class _BusCollect extends ConsumerWidget {
  const _BusCollect({required this.agreementId, required this.canReport});
  final String agreementId;
  final bool canReport;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void release() => CustomBottomSheet.show(context: context, child: BuyerConfirmSheet(onConfirm: (keys) async => _confirmReceived(context, ref, agreementId, {'photoKeys': keys, ...await currentPosition()})));
    void report() => CustomBottomSheet.show(context: context, child: ReportDeliveryIssueSheet(reasons: deliveryIssueReasons(isSeller: false, s: null), onSubmit: (note, keys) => _runDelivery(context, ref, agreementId, 'reportIssue', {'note': note, 'photoKeys': keys}, tr.reportedFundsStayInEscrowUntil)));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Gap(14),
      KeyedSubtree(key: const ValueKey('act:buyerConfirm'), child: _HeroButton(label: tr.trackCollectedFine, icon: PhosphorIconsBold.check, primary: true, onTap: release)),
      if (canReport) ...[
        const Gap(4),
        Center(child: TextButton(key: const ValueKey('act:reportIssue'), onPressed: report, child: Text(tr.trackProblemWithIt))),
      ],
      const Gap(8),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: AppColors.surfaceMuted, borderRadius: BorderRadius.circular(12)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const PhosphorIcon(PhosphorIconsFill.videoCamera, size: 16, color: AppColors.brandDeep),
          const Gap(8),
          Expanded(child: Text(tr.trackUnboxingTip, style: const TextStyle(fontSize: 12, height: 1.4, color: AppColors.grey800))),
        ]),
      ),
    ]);
  }
}

/// The hero card's button: mint for the one thing to do now, a white outlined one when it is only a second choice.
class _HeroButton extends StatelessWidget {
  const _HeroButton({required this.label, required this.icon, required this.primary, required this.onTap});
  final String label;
  final IconData icon;
  final bool primary;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final fg = primary ? AppColors.green1000 : AppColors.secondary;
    return Material(
      color: primary ? AppColors.primary : Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: primary ? BorderSide.none : const BorderSide(color: AppColors.border)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 50,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            PhosphorIcon(icon, size: 16, color: fg),
            const Gap(6),
            Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.3, color: fg))),
          ]),
        ),
      ),
    );
  }
}

/// Who is carrying it and how to reach them: waybill to copy, rider link, park agent to call, or directions.
class _WhoCard extends ConsumerWidget {
  const _WhoCard({required this.agreementId, required this.s, required this.isSeller, required this.courierName, this.ordersRider = false, this.canShareRiderLink = false, this.otherName});
  final String agreementId;
  final Shipment s;
  final bool isSeller, ordersRider, canShareRiderLink;
  final String courierName;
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
    VoidCallback? go;
    switch (s.method) {
      case DeliveryMethod.courier:
        final practice = s.kind == DeliveryKind.courierPractice;
        // The courier is named once, above the title: this row is only its waybill number and the way to track it.
        name = s.waybillNumber != null && !practice ? tr.trackWaybillNo(s.waybillNumber!) : '';
        sub = '';
        // The courier's own page first, for both sides; otherwise the waybill number to copy.
        if (s.trackingUrl != null && !practice) {
          cta = tr.trackTrack;
          // Through a page that says it's the courier's, not Cleer's, and warns about fee links in texts.
          go = () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CourierPageScreen(shipment: s, courierName: courierName)));
        } else if (s.waybillNumber != null) {
          cta = tr.copy;
          go = () async {
            await Clipboard.setData(ClipboardData(text: s.waybillNumber!));
            toast(tr.trackWaybillCopied);
          };
        }
      case DeliveryMethod.rider:
        // The rider is named above the title: this row is their number, phone type and job reference.
        final type = switch (s.riderPhoneType) { 'BASIC' => tr.trackPhoneBasic, 'VOICE' => tr.trackPhoneVoice, _ => tr.trackPhoneSmart };
        name = [if (isSeller || ordersRider) _maskPhone(s.riderPhone), type].where((x) => x.isNotEmpty).join(' · ');
        sub = (s.riderRef ?? '').isNotEmpty ? tr.trackRef(s.riderRef!) : '';
        if (canShareRiderLink) {
          cta = tr.trackRiderLink;
          go = () => guestGuard(context, ref, () async {
                try {
                  final r = await ref.read(agreementDeliveryProvider(agreementId).notifier).run('shareRiderLink');
                  final link = r['riderLink'];
                  if (link is String && context.mounted) await showRiderLinkDialog(context, link, smsFailed: false, riderPhone: s.riderPhone, riderRef: s.riderRef);
                } catch (e) {
                  if (context.mounted) toast(failureText(e));
                }
              });
        }
      case DeliveryMethod.bus:
        // The company and route are the hero's eyebrow: this row is the waybill, the plate and who to call.
        final phone = s.busAgentPhone ?? s.busDriverPhone;
        name = (s.waybillNumber ?? '').isNotEmpty ? tr.trackWaybillNo(s.waybillNumber!) : s.busCompany ?? tr.bus;
        sub = [
          if ((s.busPlate ?? '').isNotEmpty) tr.trackBusPlate(s.busPlate!),
          if (phone == null) tr.trackNoAgentNumber,
        ].join(' · ');
        if (phone != null) {
          cta = s.busAgentPhone != null ? tr.trackCallAgent : tr.trackCallDriver;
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
        go = () => _openDirections(s);
    }
    // Nothing to show for a courier with no waybill number and no tracking page yet.
    if (name.isEmpty && cta == null) return const SizedBox.shrink();
    final person = s.method == DeliveryMethod.rider || s.method == DeliveryMethod.meetup;
    return Container(
      key: const ValueKey('trackWho'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: AppColors.surfaceMuted, borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: const BoxDecoration(color: AppColors.brandTint, shape: BoxShape.circle),
          child: person
              ? Text(initials(s.method == DeliveryMethod.meetup ? otherName ?? name : s.riderName ?? name), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1, color: AppColors.secondary))
              : PhosphorIcon(s.method == DeliveryMethod.bus ? PhosphorIconsBold.bus : PhosphorIconsBold.barcode, size: 16, color: AppColors.secondary),
        ),
        const Gap(10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (name.isNotEmpty) Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000)),
            if (sub.isNotEmpty) Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, height: 1.3, color: AppColors.grey600)),
          ]),
        ),
        if (cta != null) ...[
          const Gap(8),
          InkWell(
            onTap: go,
            borderRadius: BorderRadius.circular(8),
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6), child: Text(cta, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.brandDeep))),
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
  const _MeetupCard({required this.agreementId, required this.s, required this.events, required this.isSeller, required this.onReschedule, this.canReschedule = false, this.otherName, this.asStaff = false});
  final String agreementId;
  final Shipment s;
  final List<DeliveryEvent> events;
  final bool isSeller;
  /// Shop staff can't open the deal's chat: they are told to ask the owner instead of being sent to a closed page.
  final bool asStaff;
  /// The buyer owns the meetup details; when the server allows it they change them here, otherwise they ask in chat.
  final bool canReschedule;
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
      if (!asStaff) (PhosphorIconsBold.chatText, tr.trackMessage, () => AgreementChatRoute(id: agreementId).push(context)),
      (
        PhosphorIconsBold.clockClockwise,
        tr.trackReschedule,
        () {
          // The buyer owns the meetup details; the seller asks in chat, and shop staff ask the owner.
          if (asStaff) {
            toast(tr.staffMeetupAskOwner);
          } else if (!canReschedule) {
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
            decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(12)),
            child: const Center(child: PhosphorIcon(PhosphorIconsFill.calendarCheck, size: 20, color: AppColors.secondary)),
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
              for (final m in [10, 20, 30]) KeyedSubtree(key: ValueKey('act:meetupLate:$m'), child: KitChip(label: tr.trackPlusMinutes(m), selected: false, onTap: () => run('meetupLate', {'minutes': m}, tr.trackToldLate(other, m)))),
            ]),
          ),
        ]),
        const Gap(12),
        Material(
          color: AppColors.surfaceMuted,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => shareText(context, tr.trackShareMeetupText(place, at == null ? '' : _when(at))),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(children: [
                const PhosphorIcon(PhosphorIconsBold.userPlus, size: 20, color: AppColors.secondary),
                const Gap(12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr.trackShareMeetup, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000)),
                    Text(tr.trackShareMeetupHelp, style: const TextStyle(fontSize: 11, height: 1.3, color: AppColors.grey600)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
        const Gap(12),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(padding: EdgeInsets.only(top: 1), child: PhosphorIcon(PhosphorIconsFill.lightbulb, size: 15, color: AppColors.amberStrong)),
          const Gap(8),
          Expanded(child: Text(tr.trackMeetupSafety, style: const TextStyle(fontSize: 12, height: 1.45, color: AppColors.grey800))),
        ]),
      ]),
    );
  }
}

String statusText(ShipmentStatus s) => switch (s) {
      ShipmentStatus.created || ShipmentStatus.booked => tr.booked, ShipmentStatus.pickedUp => tr.pickedUp, ShipmentStatus.inTransit => tr.inTransit,
      ShipmentStatus.atPark => tr.atPark, ShipmentStatus.outForDelivery => tr.onTheWay, ShipmentStatus.delivered => tr.delivered, ShipmentStatus.confirmed => tr.confirmed,
      ShipmentStatus.issue => tr.problem, ShipmentStatus.failed => tr.failed, ShipmentStatus.cancelled => tr.cancelled,
      ShipmentStatus.returning => tr.statusReturning, ShipmentStatus.returned => tr.statusReturned };

/// What the seller can do now: only the steps the server allows (DeliveryState.actions), never a guess.
class _SellerActions extends ConsumerWidget {
  const _SellerActions({required this.agreementId, required this.s, required this.st, this.asStaff = false, this.hero = false, this.checkedIn = false});
  /// Inside the hero card: only the one main step (or nothing). Outside it: everything else, as quiet choices.
  final bool hero;
  /// At a meetup, whether the seller has tapped “I’m here”. Until then that is the main step, not the code.
  final bool checkedIn;
  final String agreementId;
  final Shipment s;
  final DeliveryState st;
  /// Shop staff can ship for the owner, but only the owner can cancel a delivery or bring a problem to Cleer.
  final bool asStaff;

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

    // The hero card already says a confirmed delivery is confirmed, and where the money is.
    if (s.status == ShipmentStatus.confirmed) return const SizedBox.shrink();
    // Rider shipments wait in CREATED until the rider's fee is funded; the server refuses pickup until then.
    final awaitingRiderFee = s.kind == DeliveryKind.rider && s.status == ShipmentStatus.created;
    void report() => CustomBottomSheet.show(context: context, child: ReportDeliveryIssueSheet(reasons: deliveryIssueReasons(isSeller: true, s: s), onSubmit: (note, keys) => run('reportIssue', {'note': note, 'photoKeys': keys}, tr.reportedFundsStayInEscrowUntil)));
    // After the buyer's code is accepted: how long the buyer really has to check, from the deal (never a fixed "24h").
    Future<String> deliveredText() async {
      if (s.kind == DeliveryKind.meetup) return tr.handedOverFundsReleased;
      int? sec;
      if (!asStaff) {
        try {
          sec = (await ref.refresh(cancelOptionsProvider(agreementId).future).timeout(const Duration(seconds: 4))).inspectionWindowSec;
        } catch (_) {/* said without the time */}
      }
      return sec != null && sec > 0 ? tr.dlvDeliveredBuyerHas(checkWindowText(sec)) : tr.dlvDeliveredBuyerChecks;
    }

    final codeFirst = st.can('confirmCode') && (!st.can('meetupCheckin') || checkedIn);
    final pickupFirst = !codeFirst && st.can('markPickedUp') && !st.can('meetupCheckin');
    void enterCode() => CustomBottomSheet.show(context: context, child: EnterHandoverCodeSheet(onSubmit: (code) async {
          if (ref.read(guestModeProvider)) { guestGuard(context, ref, () {}); return; }
          try {
            await ctl.run('confirmCode', {'code': code, ...await currentPosition()});
            final ok = await deliveredText();
            if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok)));
          } catch (e) {
            if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
          }
        }));
    Future<void> pickedUp() async { final keys = await pickAndUploadPhotos(context, ref, scope: 'handover'); if (keys != null) await run('markPickedUp', {'photoKeys': keys, ...await currentPosition()}, tr.markedAsPickedUp); }
    if (hero) {
      // The one main step, in mint, inside the hero card.
      if (codeFirst) return Padding(padding: const EdgeInsets.only(top: 14), child: KeyedSubtree(key: const ValueKey('act:confirmCode'), child: KitPrimaryButton(label: tr.enterBuyerSHandoverCode, icon: PhosphorIconsBold.key, onPressed: enterCode)));
      if (pickupFirst) return Padding(padding: const EdgeInsets.only(top: 14), child: KeyedSubtree(key: const ValueKey('act:markPickedUp'), child: KitPrimaryButton(label: tr.markAsPickedUp, icon: PhosphorIconsBold.camera, onPressed: pickedUp)));
      return const SizedBox.shrink();
    }
    final notConfirmed = !asStaff && !st.disputed && (s.kind == DeliveryKind.bus || s.kind == DeliveryKind.ownWaybill) && s.status != ShipmentStatus.delivered;
    final canReport = st.can('reportIssue') && s.issueOpenAt == null;
    final buttons = <Widget>[
      if (awaitingRiderFee) KitBanner(text: tr.waitingForRiderFee, tone: KitTone.warn),
      if (s.kind == DeliveryKind.ownWaybill && s.waybillNumber != null && s.destinationCountry != 'NG') SelectableText(tr.overseasTrackingNumberLabel(s.waybillNumber!)),
      if (s.kind == DeliveryKind.bus && s.status != ShipmentStatus.delivered) KitBanner(text: tr.trackBusSellerWaits, tone: KitTone.info, icon: PhosphorIconsFill.handTap),
      // Before the seller has checked in at a meetup, the code is a second choice under the hero's “I’m here”.
      if (st.can('confirmCode') && !codeFirst)
        KeyedSubtree(key: const ValueKey('act:confirmCode'), child: _ActionButton(icon: PhosphorIconsBold.key, label: tr.enterBuyerSHandoverCode, onPressed: enterCode)),
      if (s.kind == DeliveryKind.meetup && st.can('confirmCode')) KitBanner(text: asStaff ? tr.staffSellerCodeHelp : tr.trackSellerCodeHelp, tone: KitTone.info),
      if (st.can('markPickedUp') && !pickupFirst)
        KeyedSubtree(key: const ValueKey('act:markPickedUp'), child: _ActionButton(icon: PhosphorIconsBold.camera, label: tr.markAsPickedUp, onPressed: pickedUp)),
      if (st.cancelRequested) KitBanner(key: const ValueKey('cancelRequestSent'), text: tr.dlvCancelRequestSent, tone: KitTone.info, icon: PhosphorIconsFill.checkCircle),
      if (st.can('askCancelCourier') && !st.cancelRequested)
        KeyedSubtree(key: const ValueKey('act:askCancelCourier'), child: _ActionButton(icon: PhosphorIconsBold.xCircle, label: tr.askCleerToCancel, onPressed: () => run('askCancelCourier', {}, tr.askCleerToCancelSent))),
      if (st.can('itemReturned'))
        KeyedSubtree(key: const ValueKey('act:itemReturned'), child: _ActionButton(icon: PhosphorIconsBold.arrowUUpLeft, label: tr.itemBackWithMe, onPressed: () async { final keys = await pickAndUploadPhotos(context, ref, scope: 'handover'); await run('itemReturned', {'photoKeys': keys ?? []}, tr.itemBackRecorded); })),
      // The buyer changes the address: once before the first try, or after a failed try (shared/rider-new-address.ts).
      // A rider the seller asked who hasn't accepted yet: the change before booking (changeAddress).
      if (st.can('changeAddress') && !st.can('newAddress'))
        KeyedSubtree(key: const ValueKey('act:changeAddress'), child: _ActionButton(icon: PhosphorIconsBold.mapPin, label: tr.newAddrChange, onPressed: () async {
          final place = await askNewDropoff(context, beforeBooking: true);
          if (place != null && context.mounted) await run('changeAddress', {'dropoff': place}, tr.paidAddrChanged);
        })),
      if (st.can('newAddress'))
        KeyedSubtree(key: const ValueKey('act:newAddress'), child: _ActionButton(icon: PhosphorIconsBold.mapPin, label: s.status == ShipmentStatus.returning ? tr.newAddrButton : tr.newAddrChange, onPressed: () async {
          if (ref.read(guestModeProvider)) { guestGuard(context, ref, () {}); return; }
          final place = await askNewDropoff(context);
          if (place == null) return;
          try {
            final r = await ctl.run('newAddress', {'dropoff': place});
            final extra = r['extra'];
            if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(extra is num && extra > 0 ? (r['pending'] == true ? tr.newAddrPayFirst(naira(extra)) : tr.newAddrSentExtra(naira(extra))) : tr.newAddrSent)));
          } catch (e) {
            if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
          }
        })),
      if (st.can('setRiderPickup'))
        KeyedSubtree(key: const ValueKey('act:setRiderPickup'), child: _ActionButton(icon: PhosphorIconsBold.mapPin, label: s.pickupAddress == null ? tr.riderAddPickup : tr.riderChangePickup,
            onPressed: () async { final p = await askRiderPickup(context, s.pickupAddress); if (p != null) await run('setRiderPickup', {'pickup': p}, tr.riderPickupSaved); })),
      if (s.kind == DeliveryKind.rider && s.pickupAddress == null && st.can('setRiderPickup')) KitBanner(text: tr.riderPickupMissing, tone: KitTone.warn, icon: PhosphorIconsFill.mapPin),
      if (st.can('callRider'))
        KeyedSubtree(key: const ValueKey('act:callRider'), child: _ActionButton(icon: PhosphorIconsBold.phoneCall, label: tr.sendRiderAVoiceCall, onPressed: () => run('callRider', {}, tr.callingTheRiderWithInstructions))),
      // One way in for anything that has gone wrong: report a problem, or (for a bus or the seller's own courier, which
      // only move when the buyer confirms) bring a silent buyer to Cleer.
      if (canReport || notConfirmed)
        _SomethingWrongLink(choices: [
          if (canReport) (key: 'act:reportIssue', icon: PhosphorIconsBold.warningCircle, label: tr.reportAProblem, onTap: report),
          if (notConfirmed) (key: 'wrong:notConfirmed', icon: PhosphorIconsBold.handPalm, label: tr.trackSellerBuyerNotConfirmed, onTap: () => DisputeRoute(id: agreementId).push(context)),
        ]),
      if (st.can('cancel'))
        KeyedSubtree(key: const ValueKey('act:cancel'), child: TextButton(
          style: TextButton.styleFrom(foregroundColor: AppColors.error),
          onPressed: () => _confirmCancel(context, () => run('cancel', {'reason': tr.sellerCancelled}, tr.deliveryCancelled)),
          child: Text(tr.cancelThisDelivery),
        )),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final b in buttons) Padding(padding: const EdgeInsets.only(bottom: 8), child: b)]);
  }

  void _confirmCancel(BuildContext context, VoidCallback onYes) => showDialog(context: context, builder: (c) => AlertDialog(
        title: Text(tr.cancelDeliveryd5243),
        content: Text(tr.theBuyerWillBeNotifiedFunds),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(tr.keep)), FilledButton(style: FilledButton.styleFrom(backgroundColor: AppColors.error, foregroundColor: Colors.white), onPressed: () { Navigator.pop(c); onYes(); }, child: Text(tr.cancelDelivery))],
      ));
}

/// Testing only. The test courier moves on by itself every few minutes; this moves it one step now, so the whole
/// delivery can be walked through. The server offers the step only for the test courier, never a real one.
class _PracticeCourierCard extends HookConsumerWidget {
  const _PracticeCourierCard({required this.agreementId, required this.status});
  final String agreementId;
  final ShipmentStatus status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = useState(false);
    final next = switch (status) {
      ShipmentStatus.created || ShipmentStatus.booked => tr.dlvPracticeNextCollected,
      ShipmentStatus.pickedUp => tr.dlvPracticeNextOnWay,
      ShipmentStatus.inTransit => tr.dlvPracticeNextOut,
      _ => tr.dlvPracticeNextDelivered,
    };
    return Container(
      key: const ValueKey('practiceCourier'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(18)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr.dlvPracticeTitle, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.secondary)),
        const Gap(2),
        Text(tr.dlvPracticeBody, style: const TextStyle(fontSize: 12, height: 1.4, color: AppColors.grey700)),
        const Gap(10),
        KeyedSubtree(
          key: const ValueKey('act:practiceStep'),
          child: _ActionButton(
            icon: PhosphorIconsBold.fastForward,
            label: tr.dlvPracticeNext(next),
            onPressed: busy.value
                ? null
                : () async {
                    busy.value = true;
                    await _runDelivery(context, ref, agreementId, 'practiceStep', const {}, null);
                    if (context.mounted) busy.value = false;
                  },
          ),
        ),
      ]),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.icon, required this.label, required this.onPressed});
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: AppColors.border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            height: 44,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              PhosphorIcon(icon, size: 16, color: AppColors.secondary),
              const Gap(6),
              Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.secondary))),
            ]),
          ),
        ),
      );
}

class _BuyerActions extends HookConsumerWidget {
  const _BuyerActions({required this.agreementId, required this.s, required this.st, required this.events, this.sellerName, this.hero = false, this.checkedIn = false, this.atDoor = false, this.itemName});
  /// Inside the hero card: only the one main step (or nothing). Outside it: everything else, as quiet choices.
  final bool hero;
  /// At a meetup, whether the buyer has tapped “I’m here”. Until then that is the main step, not the checklist.
  final bool checkedIn;
  final String agreementId;
  final Shipment s;
  /// Only the steps the server allows the buyer now are offered.
  final DeliveryState st;
  final List<DeliveryEvent> events;
  final String? sellerName;
  /// The rider says they are at the buyer's gate: the code card says to check first, with "What arrived?" and refusing.
  final bool atDoor;
  /// What the deal is for, named in "What arrived?".
  final String? itemName;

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

    // Two steps: the button, then one sheet with the tick and "Release money". When a courier has not recorded delivery
    // yet ("the rider is at your gate, press release" is the classic scam) the same sheet carries the warning.
    void release() {
      final early = s.status != ShipmentStatus.delivered && (s.kind == DeliveryKind.courierBooked || s.kind == DeliveryKind.ownWaybill);
      CustomBottomSheet.show(context: context, child: BuyerConfirmSheet(warning: early ? tr.earlyReleaseOneLine : null, onConfirm: (keys) => _confirmReceived(context, ref, agreementId, {'photoKeys': keys})));
    }
    void report() => CustomBottomSheet.show(context: context, child: ReportDeliveryIssueSheet(reasons: deliveryIssueReasons(isSeller: false, s: s), onSubmit: (note, keys) => run('reportIssue', {'note': note, 'photoKeys': keys}, tr.reportedFundsStayInEscrowUntil)));
    // The buyer's current code (the same one until it expires, then a new one). "Text me my code" texts that same code.
    Future<_ShownCode?> showCode({bool sms = false}) async {
      if (ref.read(guestModeProvider)) { guestGuard(context, ref, () {}); return null; }
      try {
        final r = await ctl.run('resendCode', {if (sms) 'sms': true});
        final code = r['handoverCode'] as String?;
        if (sms && context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.codeTexted)));
        return code == null ? null : (code: code, expiresAt: DateTime.tryParse('${r['expiresAt'] ?? ''}'));
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
        return null;
      }
    }

    // The hero card already says a confirmed delivery is confirmed, and where the money is.
    if (s.status == ShipmentStatus.confirmed) return const SizedBox.shrink();
    final delivered = s.status == ShipmentStatus.delivered;
    final inspected = events.any((e) => e.type == 'MEETUP_CHECKLIST');
    // "I received it" where the buyer's word is what moves the money on: after a handover or courier scan, or for a
    // parcel Cleer gets no handover record for (the seller's own courier, or a Cleer courier that has not scanned yet).
    // A bus parcel is confirmed by the buyer at the park, straight from "on its way" (no extra "at the park" step).
    final offerRelease = st.can('buyerConfirm') && (delivered || s.kind == DeliveryKind.ownWaybill || s.kind == DeliveryKind.courierBooked || s.kind == DeliveryKind.bus);
    // At the park the hero's "Collected · it's fine" is the buyer's confirm, so it is not offered a second time.
    final busAtPark = s.kind == DeliveryKind.bus && s.status == ShipmentStatus.atPark;
    // The main step, in mint, inside the hero card: releasing once the item is delivered, or telling Cleer the bus parcel
    // has reached the park. Before delivery, releasing is only a second choice under the card.
    final releaseFirst = offerRelease && delivered && !busAtPark;
    final parkFirst = !releaseFirst && s.kind == DeliveryKind.bus && !delivered && !busAtPark && st.can('busArrived');
    Future<void> atPark() async {
      final keys = await pickAndUploadPhotos(context, ref, scope: 'park');
      await run('busArrived', {'photoKeys': keys ?? [], ...await currentPosition()}, tr.thanksNowCheckThePackageBefore);
    }
    if (hero) {
      if (releaseFirst) return Padding(padding: const EdgeInsets.only(top: 14), child: KeyedSubtree(key: const ValueKey('act:buyerConfirm'), child: KitPrimaryButton(label: tr.iReceivedItReleaseFunds, icon: PhosphorIconsBold.lockSimpleOpen, onPressed: release)));
      if (parkFirst) return Padding(padding: const EdgeInsets.only(top: 14), child: KeyedSubtree(key: const ValueKey('act:busArrived'), child: KitPrimaryButton(label: tr.myPackageIsAtThePark, icon: PhosphorIconsBold.mapPin, onPressed: atPark)));
      return const SizedBox.shrink();
    }
    final canReport = st.can('reportIssue') && s.issueOpenAt == null;
    final children = <Widget>[
      if (s.kind == DeliveryKind.ownWaybill) KitBanner(text: s.trackingUrl != null ? tr.overseasTrackingBuyerHelp : tr.trackWaybillBuyerHelp, tone: KitTone.info),
      if (!delivered && (s.kind == DeliveryKind.courierBooked || s.kind == DeliveryKind.ownWaybill)) KitBanner(text: tr.dontPayCourierAtDoor, tone: KitTone.warn),
      // Bus: the driver confirms nothing, so the buyer collects and confirms at the park (the hero card, once there).
      if (s.kind == DeliveryKind.bus && !delivered && !busAtPark)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.border)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const PhosphorIcon(PhosphorIconsFill.handTap, size: 22, color: AppColors.secondary),
            const Gap(12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr.trackBusSelfTitle, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000)),
                const Gap(4),
                // Path-Bus: which bus and parks, and what to show at the desk.
                if (s.busCompany != null && s.originPark != null && s.destinationPark != null) ...[
                  Text(tr.trackBusRoute(s.busCompany!, s.originPark!, s.destinationPark!), key: const ValueKey('bus-route'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.45, color: AppColors.grey1000)),
                  const Gap(2),
                ],
                Text(tr.trackBusSelfBody(s.destinationPark ?? tr.shipThePark), style: const TextStyle(fontSize: 13, height: 1.45, color: AppColors.grey800)),
                const Gap(4),
                Text(tr.trackBusDeskId, style: const TextStyle(fontSize: 13, height: 1.45, color: AppColors.grey800)),
              ]),
            ),
          ]),
        ),
      // Meetup: check the item first, because giving the code releases the money at once.
      if (s.kind == DeliveryKind.meetup)
        if (inspected && st.can('resendCode'))
          KeyedSubtree(key: const ValueKey('act:resendCode'), child: _CodeCard(onShow: showCode, help: tr.trackCodeHelpMeetup))
        else if (!inspected && st.can('meetupChecklist'))
          KeyedSubtree(key: const ValueKey('act:meetupChecklist'), child: _InspectCard(
            // The mint button belongs to "I'm here" until the buyer has checked in.
            primary: checkedIn || !st.can('meetupCheckin'),
            onAllGood: (items, keys) => run('meetupChecklist', {'items': items, 'photoKeys': keys}, tr.trackShowCodeTo(seller)),
            onWrong: report,
          )),
      if (s.kind != DeliveryKind.meetup && st.can('resendCode'))
        KeyedSubtree(key: const ValueKey('act:resendCode'), child: _CodeCard(onShow: showCode, help: atDoor ? tr.doorCheckFirst : s.kind == DeliveryKind.courierBooked ? tr.trackCodeHelpCourier : tr.tapToShowHandover)),
      if (atDoor && st.can('resendCode')) KitNote(key: const ValueKey('door-no-code'), text: tr.doorNoCodeNoHandover, icon: PhosphorIconsFill.shieldCheck),
      // "What arrived?": only for a deal with a list of 2 or more items (the server sends partOffer), at the door or
      // once delivered, wherever the buyer could accept it all.
      if (st.partOffer != null && st.can('acceptPart') && (atDoor || delivered))
        WhatArrivedCard(agreementId: agreementId, offer: st.partOffer!, sellerName: seller, itemName: itemName ?? tr.item, onWrong: report),
      if (atDoor && st.can('refuseParcel')) RefuseParcelButton(agreementId: agreementId, deliveryFee: st.refusalDeliveryFee),
      // Del-2-Track, Path-Abroad: while it travels, where the money is.
      if (!delivered && s.kind != DeliveryKind.meetup)
        KitNote(key: const ValueKey('track-held'), text: s.kind == DeliveryKind.ownWaybill && s.trackingUrl != null ? tr.trackHeldUntilArrived : tr.trackHeldUntilConfirm, icon: PhosphorIconsFill.lockSimple),
      if (delivered && s.kind.usesHandoverCode) KitBanner(text: tr.trackCodeUsed, tone: KitTone.good, icon: PhosphorIconsFill.key),
      if (offerRelease && !releaseFirst && !busAtPark) KeyedSubtree(key: const ValueKey('act:buyerConfirm'), child: _ActionButton(icon: PhosphorIconsBold.lockSimpleOpen, label: tr.iReceivedItReleaseFunds, onPressed: release)),
      // One way in for anything that has gone wrong, instead of three separate links.
      if (st.can('notArrived') || canReport || !st.disputed)
        _SomethingWrongLink(choices: [
          if (st.can('notArrived')) (key: 'act:notArrived', icon: PhosphorIconsBold.clock, label: tr.trackNotArrivedYet, onTap: () async => run('notArrived', await currentPosition(), tr.trackNotArrivedSaved(seller))),
          // At the park the hero card already has its own "Problem with it".
          if (canReport && !(busAtPark && st.can('buyerConfirm'))) (key: 'act:reportIssue', icon: PhosphorIconsBold.warningCircle, label: tr.reportAProblem, onTap: report),
          if (!st.disputed) (key: 'wrong:dispute', icon: PhosphorIconsBold.scales, label: tr.dlvAskCleerToStepIn, onTap: () => DisputeRoute(id: agreementId).push(context)),
        ]),
      // The buyer cancels a meetup they set up (or a rider they ordered) before the handover. The money stays held.
      if (st.can('cancel'))
        KeyedSubtree(key: const ValueKey('act:cancel'), child: TextButton(
          style: TextButton.styleFrom(foregroundColor: AppColors.error),
          onPressed: () async {
            final meetup = s.kind == DeliveryKind.meetup;
            final go = await showDialog<bool>(context: context, builder: (d) => AlertDialog(
              title: Text(meetup ? tr.dlvMeetupCancelTitle : tr.cancelDeliveryd5243),
              content: Text(meetup ? tr.dlvMeetupCancelBody(seller) : tr.theBuyerWillBeNotifiedFunds),
              actions: [
                TextButton(onPressed: () => Navigator.of(d).pop(false), child: Text(tr.keep)),
                FilledButton(key: const ValueKey('confirmCancel'), style: FilledButton.styleFrom(backgroundColor: AppColors.error, foregroundColor: Colors.white), onPressed: () => Navigator.of(d).pop(true), child: Text(meetup ? tr.dlvMeetupCancel : tr.cancelDelivery)),
              ],
            ));
            if (go == true && context.mounted) await run('cancel', {'reason': meetup ? 'Buyer cancelled the meetup' : 'Buyer cancelled the rider'}, meetup ? tr.dlvMeetupCancelled : tr.deliveryCancelled);
          },
          child: Text(s.kind == DeliveryKind.meetup ? tr.dlvMeetupCancel : tr.cancelThisDelivery),
        )),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final b in children) Padding(padding: const EdgeInsets.only(bottom: 8), child: b)]);
  }
}

/// How long the buyer has to check, in words: "24 hours", "2 hours", "45 minutes".
String checkWindowText(int seconds) {
  if (seconds % 3600 == 0) return tr.dlvHours(seconds ~/ 3600);
  if (seconds >= 3600) return tr.dlvHoursMinutes(seconds ~/ 3600, (seconds % 3600) ~/ 60);
  return tr.dlvMinutes((seconds / 60).ceil());
}

typedef _WrongChoice = ({String key, IconData icon, String label, VoidCallback onTap});

/// "Something wrong?": one quiet link that opens the choices (not arrived, a problem with the item, asking Cleer to
/// step in). Each choice runs exactly what its own button used to.
class _SomethingWrongLink extends StatelessWidget {
  const _SomethingWrongLink({required this.choices});
  final List<_WrongChoice> choices;
  @override
  Widget build(BuildContext context) {
    if (choices.isEmpty) return const SizedBox.shrink();
    return Center(
      child: TextButton(
        key: const ValueKey('somethingWrong'),
        onPressed: () => CustomBottomSheet.show<void>(
          context: context,
          scrollable: true,
          child: Builder(
            builder: (sheet) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(tr.dlvSomethingWrong, style: sheet.typo.titleLarge),
              const Gap(8),
              for (final c in choices)
                ListTile(
                  key: ValueKey(c.key),
                  contentPadding: EdgeInsets.zero,
                  leading: PhosphorIcon(c.icon, size: 20, color: AppColors.secondary),
                  title: Text(c.label, style: sheet.typo.bodyMedium.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w600)),
                  trailing: const PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: AppColors.grey500),
                  onTap: () { Navigator.of(sheet).pop(); c.onTap(); },
                ),
              const Gap(8),
            ]),
          ),
        ),
        child: Text(tr.dlvSomethingWrong),
      ),
    );
  }
}

/// "Check it before you hand over the code": every item ticked unlocks the code.
class _InspectCard extends HookConsumerWidget {
  const _InspectCard({required this.onAllGood, required this.onWrong, this.primary = true});
  /// Whether "All good" is the step's one mint button (it is not while "I'm here" still is).
  final bool primary;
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
          title: keys.value.isEmpty ? tr.photoOfTheItem : tr.proofPhotosAdded(keys.value.length),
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
            child: Builder(builder: (_) {
              final go = all && !busy.value
                  ? () async {
                      busy.value = true;
                      await onAllGood([for (final i in on.value) checks[i].$1], keys.value);
                      if (context.mounted) busy.value = false;
                    }
                  : null;
              if (primary) return KitPrimaryButton(label: tr.trackAllGoodShowCode, busy: busy.value, onPressed: go);
              return SizedBox(height: 52, child: OutlinedButton(onPressed: go, child: Text(tr.trackAllGoodShowCode, maxLines: 1, overflow: TextOverflow.ellipsis)));
            }),
          ),
          const Gap(8),
          Expanded(
            flex: 2,
            child: SizedBox(
              height: 52,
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

typedef _ShownCode = ({String code, DateTime? expiresAt});

class _CodeCard extends HookConsumerWidget {
  const _CodeCard({required this.onShow, required this.help});
  /// Fetches the current code from the server; with sms, it is also texted (the same code, never a new one).
  final Future<_ShownCode?> Function({bool sms}) onShow;
  final String help;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = useState<_ShownCode?>(null);
    final busy = useState(false);
    final digits = shown.value?.code.split('') ?? List.filled(6, '•');
    final expiresAt = shown.value?.expiresAt;
    final expired = expiresAt != null && expiresAt.isBefore(DateTime.now());
    Future<void> fetch({bool sms = false}) async {
      if (busy.value) return;
      busy.value = true;
      final r = await onShow(sms: sms);
      if (!context.mounted) return;
      busy.value = false;
      if (r != null) shown.value = r;
    }

    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: AppColors.border, width: 2)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        // Tapping again always shows the current code: the same one, or a new one once it has expired.
        onTap: () => fetch(),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const PhosphorIcon(PhosphorIconsFill.key, size: 18, color: AppColors.secondary),
              const Gap(8),
              Expanded(child: Text(tr.yourHandoverCodeTitle, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: AppColors.amberTint, borderRadius: BorderRadius.circular(20)),
                child: Text(tr.notUsedYet, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.amberText)),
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
                    decoration: BoxDecoration(color: AppColors.surfaceMuted, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.outline)),
                    child: Text(d, style: TextStyle(fontSize: 26, fontWeight: FontWeight.w600, height: 1, color: expired ? AppColors.grey400 : AppColors.secondary)),
                  ),
                ),
              ],
            ]),
            const Gap(10),
            Text(
              shown.value == null ? help : expired ? tr.dlvCodeExpired : [if (expiresAt != null) tr.dlvCodeWorksUntil(_when(expiresAt)), tr.dlvCodeRefreshHint].join(' · '),
              key: const ValueKey('handoverCodeHint'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, height: 1.45, color: expired ? AppColors.error : AppColors.grey700),
            ),
            TextButton(key: const ValueKey('act:resendCode:sms'), onPressed: busy.value ? null : () => fetch(sms: true), child: Text(tr.textMeMyCode)),
          ]),
        ),
      ),
    );
  }
}

/// The seller's 4-digit pickup code, shown until the rider collects, and again while a parcel the rider couldn't deliver
/// comes back. The rider types it on their phone (link, USSD or SMS) to confirm pickup, or the return.
class _PickupCodeCard extends StatelessWidget {
  const _PickupCodeCard({required this.code, required this.rider, this.returning = false});
  final String code, rider;
  final bool returning;
  @override
  Widget build(BuildContext context) {
    final name = rider.split(' ').first;
    final cap = name.isEmpty ? name : name[0].toUpperCase() + name.substring(1);
    return Container(
      key: const ValueKey('riderPickupCode'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: AppColors.successLight, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.green200)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const PhosphorIcon(PhosphorIconsFill.key, size: 18, color: AppColors.success),
          const Gap(8),
          Expanded(child: Text(returning ? tr.dlvReturnCodeShow(name) : tr.dlvPickupCodeShow(name), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.green1000))),
        ]),
        const Gap(10),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (final (i, d) in code.split('').indexed) ...[
            if (i > 0) const Gap(8),
            Container(
              width: 52,
              height: 60,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.green200)),
              child: Text(d, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w600, height: 1, color: AppColors.secondary)),
            ),
          ],
        ]),
        const Gap(10),
        Text(returning ? tr.dlvReturnCodeHelp(cap) : tr.dlvPickupCodeHelp(cap), textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, height: 1.45, color: AppColors.green850)),
      ]),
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
                  decoration: BoxDecoration(color: e.type == 'ISSUE' ? AppColors.error : AppColors.success, shape: BoxShape.circle),
                  child: Center(child: PhosphorIcon(e.type == 'ISSUE' ? PhosphorIconsBold.warning : PhosphorIconsBold.check, size: 12, color: Colors.white)),
                ),
                if (i < events.length - 1) Expanded(child: Container(width: 2, constraints: const BoxConstraints(minHeight: 14), color: AppColors.green700)),
              ]),
            ),
            const Gap(12),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(bottom: i < events.length - 1 ? 14 : 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: Text(e.title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000))),
                    const Gap(6),
                    Text(f.format(e.occurredAt), style: const TextStyle(fontSize: 11, height: 1.5, color: AppColors.grey400)),
                  ]),
                  const Gap(4),
                  Text('${e.sourceText}${e.lat != null ? tr.gps : ''}', style: const TextStyle(fontSize: 12, height: 1.3, color: AppColors.grey600)),
                  if (e.note != null && e.type != 'MEETUP_SET') Text(e.note!, style: const TextStyle(fontSize: 12, height: 1.3, color: AppColors.grey600)),
                  if (e.mediaKeys.isNotEmpty) ...[
                    const Gap(4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(8)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const PhosphorIcon(PhosphorIconsFill.camera, size: 11, color: AppColors.blue800),
                        const Gap(5),
                        Text(tr.file('${e.mediaKeys.length}', e.mediaKeys.length == 1 ? '' : 's').replaceFirst(RegExp(r'^[\s·]+'), ''), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.blue800)),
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

class _RiderDoorQrCard extends StatelessWidget {
  const _RiderDoorQrCard({
    required this.shortCode,
    required this.amount,
    required this.currency,
  });

  final String shortCode;
  final double amount;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final paymentUrl =
        '${AppConfig.appBaseUrl}/pod/${shortCode.toUpperCase()}';
    final formatted = naira(amount);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            color: Colors.white,
            child: QrImageView(
              data: paymentUrl,
              size: 92,
              padding: EdgeInsets.zero,
            ),
          ),
          const Gap(12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.riderIsAtYourDoor,
                  style: context.typo.titleSmall,
                ),
                const Gap(4),
                Text(
                  tr.dlvHeldByCleer,
                  style: context.typo.bodyMedium,
                ),
                const Gap(4),
                Text(
                  formatted,
                  style: context.typo.bodyMedium,
                ),
                const Gap(8),
                TextButton(
                  onPressed: () => RiderEscrowConfirmationRoute(
                    shortCode: shortCode,
                  ).push(context),
                  child: Text(l10n.scanRidersCleerQr),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RiderPaymentCard extends StatelessWidget {
  const _RiderPaymentCard({required this.payment, this.asStaff = false});
  final RiderPayment payment;
  /// The fee is the shop owner's to pay: their staff see where it stands but have no pay button.
  final bool asStaff;
  @override
  Widget build(BuildContext context) {
    final text = payment.waitingForRiderBank ? tr.riderFeeAwaitingBank : switch (payment.status) {
      'AWAITING_RECIPIENT' => payment.fromHeld ? tr.riderFeeAwaitingRiderHeld : tr.riderFeeAwaitingRider,
      'AWAITING_FUNDING' => asStaff ? tr.staffRiderFeeOwnerPays : tr.riderFeeAwaitingFunding,
      'FUNDED' || 'IN_PROGRESS' => payment.fromHeld ? tr.riderFeeSecuredHeld : tr.riderFeeSecured,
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
        if (payment.awaitingFunding && !asStaff) ...[
          const Gap(10),
          // Funding uses the normal agreement payment flow, so bank transfer and USSD work in the browser and the app.
          SizedBox(width: double.infinity, child: FilledButton(onPressed: () => AgreementDetailsRoute(id: payment.id).push(context), child: Text(tr.payRiderFee(naira(payment.amount))))),
        ],
      ]),
    );
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting({super.key, required this.text, this.onMeetup, this.title, this.note, this.extra = const [], this.icon = PhosphorIconsFill.package});
  final List<Widget> extra;
  final String text;
  final String? title, note;
  final IconData icon;
  final VoidCallback? onMeetup;
  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(24), children: [
            Center(child: KitIconBox(icon, size: 64)),
            const Gap(14),
            if (title != null) ...[Text(title!, textAlign: TextAlign.center, style: context.typo.titleMedium.copyWith(color: AppColors.grey1000)), const Gap(6)],
            Text(text, textAlign: TextAlign.center, style: context.typo.bodyMedium.copyWith(color: AppColors.grey800)),
            if (note != null) ...[const Gap(14), KitNote(key: const ValueKey('delivery-failed-next'), text: note!)],
            if (extra.isNotEmpty) ...[const Gap(14), ...extra],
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
                  KitPrimaryButton(label: tr.trackSetUpMeetup, icon: PhosphorIconsBold.mapPin, onPressed: onMeetup),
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

/// The seller asked the buyer to add money for delivery because courier prices rose. The buyer pays it like any deal.
class DeliveryTopUpCard extends StatelessWidget {
  const DeliveryTopUpCard({super.key, required this.payment, required this.isSeller, this.onDecline});
  final RiderPayment payment;
  final bool isSeller;
  /// The buyer won't pay the extra: the seller is told and picks another way.
  final VoidCallback? onDecline;
  @override
  Widget build(BuildContext context) {
    final amount = naira(payment.amount);
    final text = payment.paid ? tr.topUpPaid(amount) : isSeller ? tr.topUpWaitingSeller(amount) : tr.topUpAwaitingBuyer(amount);
    return Container(
      key: const ValueKey('delivery-top-up'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: context.color.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: context.color.blue300)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          PhosphorIcon(PhosphorIconsFill.package, size: 18, color: context.color.secondary),
          const Gap(8),
          Expanded(child: Text(tr.topUpTitle, style: context.typo.titleSmall)),
          Text(amount, style: context.typo.titleSmall),
        ]),
        const Gap(6),
        Text(text, style: context.typo.bodySmall.copyWith(color: context.color.grey800)),
        if (!isSeller && payment.awaitingFunding) ...[
          const Gap(10),
          SizedBox(width: double.infinity, child: FilledButton(onPressed: () => AgreementDetailsRoute(id: payment.id).push(context), child: Text(tr.topUpPay(amount)))),
          if (onDecline != null) SizedBox(width: double.infinity, child: TextButton(key: const ValueKey('act:declineTopUp'), onPressed: onDecline, child: Text(tr.topUpDecline))),
        ],
      ]),
    );
  }
}
