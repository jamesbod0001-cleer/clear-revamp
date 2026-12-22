import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:intl/intl.dart';

/// Where a courier delivery is on its way from "booked" to "paid": the step now, what is done, and what is still to
/// come, so neither side has to guess what happens after "Send item".
enum CourierStep { booked, collect, onTheWay, delivered, check, paid }

/// The step that is happening now. Everything before it is done; everything after is still to come.
/// A confirmed delivery whose money is held for Cleer's check stops at [CourierStep.paid] without ticking it.
CourierStep courierStepNow(ShipmentStatus status) => switch (status) {
      ShipmentStatus.created || ShipmentStatus.booked => CourierStep.collect,
      ShipmentStatus.pickedUp || ShipmentStatus.inTransit || ShipmentStatus.outForDelivery => CourierStep.onTheWay,
      ShipmentStatus.delivered => CourierStep.check,
      ShipmentStatus.confirmed => CourierStep.paid,
      _ => CourierStep.collect,
    };

/// "What happens next" for a courier Cleer booked (or the test courier): six steps, the same for both sides, each
/// worded for the person reading it.
class CourierStepsCard extends StatelessWidget {
  const CourierStepsCard({super.key, required this.shipment, required this.isSeller, required this.events, this.sellerName, this.buyerName, this.releaseHeld = false, this.checkBy});
  final Shipment shipment;
  final bool isSeller, releaseHeld;
  final List<DeliveryEvent> events;
  final String? sellerName, buyerName;

  /// When the buyer's check time ends, while that clock is running.
  final DateTime? checkBy;

  @override
  Widget build(BuildContext context) {
    final seller = sellerName ?? tr.theSeller, buyer = buyerName ?? tr.shipTheBuyer;
    final now = courierStepNow(shipment.status);
    final allDone = shipment.status == ShipmentStatus.confirmed && !releaseHeld;
    DateTime? at(String type) => events.where((e) => e.type == type).lastOrNull?.occurredAt;
    final f = DateFormat('d MMM, h:mm a');
    String? when(DateTime? t) => t == null ? null : f.format(t.toLocal());
    final onWayTitle = shipment.status == ShipmentStatus.outForDelivery ? tr.trackOutForDelivery : (isSeller ? tr.dlvStepOnWaySeller(buyer) : tr.dlvStepOnWayBuyer);
    final steps = <({CourierStep step, String title, String? sub, String? time})>[
      (step: CourierStep.booked, title: tr.dlvStepBooked, sub: null, time: when(at('BOOKED'))),
      (step: CourierStep.collect, title: isSeller ? tr.dlvStepCollectSeller : tr.dlvStepCollectBuyer(seller), sub: isSeller ? tr.dlvStepCollectSellerSub : null, time: when(at('PICKED_UP'))),
      (step: CourierStep.onTheWay, title: onWayTitle, sub: null, time: when(at('OUT_FOR_DELIVERY'))),
      (step: CourierStep.delivered, title: isSeller ? tr.dlvStepDeliveredSeller(buyer) : tr.dlvStepDeliveredBuyer, sub: null, time: when(at('DELIVERED') ?? shipment.deliveredAt)),
      (
        step: CourierStep.check,
        title: isSeller ? tr.dlvStepCheckSeller(buyer) : tr.dlvStepCheckBuyer,
        sub: checkBy != null && now == CourierStep.check
            ? (isSeller ? tr.dlvStepCheckSellerBy(f.format(checkBy!.toLocal())) : tr.dlvStepCheckBuyerBy(f.format(checkBy!.toLocal())))
            : (isSeller ? tr.dlvStepCheckSellerSub : tr.dlvStepCheckBuyerSub),
        time: when(shipment.confirmedAt),
      ),
      (step: CourierStep.paid, title: isSeller ? tr.dlvStepPaidSeller : tr.dlvStepPaidBuyer(seller), sub: releaseHeld && shipment.status == ShipmentStatus.confirmed ? tr.dlvConfirmedHeldForCheck : null, time: null),
    ];
    return Container(
      key: const ValueKey('courierSteps'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr.dlvStepsTitle, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000)),
        const Gap(12),
        for (final (i, s) in steps.indexed)
          _StepRow(
            key: ValueKey('courierStep:${s.step.name}'),
            title: s.title,
            sub: s.sub,
            time: s.time,
            state: allDone || s.step.index < now.index ? _StepState.done : s.step == now ? _StepState.now : _StepState.later,
            last: i == steps.length - 1,
          ),
      ]),
    );
  }
}

enum _StepState { done, now, later }

class _StepRow extends StatelessWidget {
  const _StepRow({super.key, required this.title, required this.state, required this.last, this.sub, this.time});
  final String title;
  final String? sub, time;
  final _StepState state;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final done = state == _StepState.done, current = state == _StepState.now;
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 24,
          child: Column(children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: done ? AppColors.success : current ? AppColors.secondary : Colors.white,
                shape: BoxShape.circle,
                border: done || current ? null : Border.all(color: AppColors.border, width: 2),
              ),
              child: Center(
                child: done
                    ? const PhosphorIcon(PhosphorIconsBold.check, size: 12, color: Colors.white)
                    : current
                        ? Container(width: 8, height: 8, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle))
                        : null,
              ),
            ),
            if (!last) Expanded(child: Container(width: 2, constraints: const BoxConstraints(minHeight: 14), color: done ? AppColors.green700 : AppColors.border)),
          ]),
        ),
        const Gap(12),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(bottom: last ? 0 : 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Text(title, style: TextStyle(fontSize: 14, fontWeight: current ? FontWeight.w700 : FontWeight.w600, height: 1.3, color: state == _StepState.later ? AppColors.grey600 : AppColors.grey1000)),
                ),
                if (current) ...[
                  const Gap(6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(8)),
                    child: Text(tr.dlvStepNow, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.secondary)),
                  ),
                ] else if (done && time != null) ...[
                  const Gap(6),
                  Text(time!, style: const TextStyle(fontSize: 11, height: 1.5, color: AppColors.grey400)),
                ],
              ]),
              if (sub != null && state != _StepState.done) ...[
                const Gap(2),
                Text(sub!, style: const TextStyle(fontSize: 12, height: 1.35, color: AppColors.grey600)),
              ],
            ]),
          ),
        ),
      ]),
    );
  }
}

/// What the seller booked, in one place: the courier, the booking number, where it is collected, where it is going
/// and what the delivery cost. Only rows Cleer has are shown.
class CourierBookingCard extends StatelessWidget {
  const CourierBookingCard({super.key, required this.shipment, required this.courierName, this.deliveryArea, this.paidDeliveryFee});
  final Shipment shipment;
  final String courierName;
  final String? deliveryArea;
  final double? paidDeliveryFee;

  @override
  Widget build(BuildContext context) {
    final rows = <(String, String)>[
      (tr.dlvBookingCourier, courierName),
      if ((shipment.waybillNumber ?? shipment.bookingRef ?? '').isNotEmpty) (tr.dlvBookingNumber, (shipment.waybillNumber ?? shipment.bookingRef)!),
      if ((shipment.pickupAddress ?? '').isNotEmpty) (tr.dlvBookingPickup, shipment.pickupAddress!),
      if ((deliveryArea ?? '').isNotEmpty) (tr.dlvBookingGoingTo, deliveryArea!),
      if ((paidDeliveryFee ?? 0) > 0) (tr.dlvBookingFee, tr.dlvBookingFeePaid(naira(paidDeliveryFee!))),
    ];
    return Container(
      key: const ValueKey('courierBooking'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr.dlvBookingTitle, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000)),
        const Gap(8),
        for (final (label, value) in rows)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 120, child: Text(label, style: const TextStyle(fontSize: 13, height: 1.35, color: AppColors.grey600))),
              Expanded(child: Text(value, textAlign: TextAlign.end, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.35, color: AppColors.grey1000))),
            ]),
          ),
      ]),
    );
  }
}

/// The note the server writes when the seller stops a pickup (shared/wrong-rider.ts WRONG_RIDER_NOTE).
const wrongRiderNote = 'Seller: this is not my rider. Pickup stopped.';

/// When the buyer wants it, in words: "As soon as possible", or "Tue 23 Dec, 12–4pm".
String deliveryWhenText(Map<String, dynamic> w) {
  if (w['asap'] == true) return tr.ckxWhenAsap;
  final day = DateTime.tryParse('${w['day']}');
  final slot = switch (w['slot']) { 'MORNING' => tr.ckxSlotMorning, 'EVENING' => tr.ckxSlotEvening, _ => tr.ckxSlotAfternoon };
  return day == null ? slot : '${DateFormat('EEE d MMM').format(day)}, $slot';
}

/// The seller's own rider, step by step (prototype v2, "Dispatch · seller, step by step"): pack, the rider comes,
/// the pickup code, on the way, the buyer's code, paid. Worded for the seller; the buyer keeps the tracking card.
enum RiderStep { pack, riderComes, pickupCode, onTheWay, buyerCode, paid }

/// The step happening now, from the shipment and its events. Returning or returned parcels stay on "on the way",
/// with the banners above saying what is happening.
RiderStep riderStepNow(ShipmentStatus status, List<DeliveryEvent> events) {
  bool has(String type) => events.any((e) => e.type == type);
  final atDoor = events.where((e) => e.type == 'AT_DOOR').lastOrNull, notDelivered = events.where((e) => e.type == 'NOT_DELIVERED').lastOrNull;
  return switch (status) {
    ShipmentStatus.created || ShipmentStatus.booked =>
      !has('PACKING_PHOTO') && !has('PACKING_VIDEO') ? RiderStep.pack : has('RIDER_AT_PICKUP') ? RiderStep.pickupCode : RiderStep.riderComes,
    ShipmentStatus.pickedUp || ShipmentStatus.inTransit || ShipmentStatus.outForDelivery =>
      atDoor != null && (notDelivered == null || atDoor.occurredAt.isAfter(notDelivered.occurredAt)) ? RiderStep.buyerCode : RiderStep.onTheWay,
    ShipmentStatus.delivered || ShipmentStatus.confirmed => RiderStep.paid,
    _ => RiderStep.onTheWay,
  };
}

class RiderStepsCard extends StatelessWidget {
  const RiderStepsCard({super.key, required this.shipment, required this.events, this.shortCode, this.buyerName, this.releaseHeld = false, this.checkBy, this.onNotMyRider, this.onCallRider});
  final Shipment shipment;
  final List<DeliveryEvent> events;
  final String? shortCode, buyerName;
  final bool releaseHeld;

  /// "This is not my rider": shown while the rider is on the way to collect or at the pickup. Null hides it.
  final VoidCallback? onNotMyRider;

  /// "Call the rider through Cleer", with both numbers hidden. Null hides it (the server cannot place such a call yet).
  final VoidCallback? onCallRider;

  /// When the buyer's check time ends, while that clock is running.
  final DateTime? checkBy;

  @override
  Widget build(BuildContext context) {
    final rider = shipment.riderName ?? tr.theRider, buyer = buyerName ?? tr.shipTheBuyer;
    final now = riderStepNow(shipment.status, events);
    // The seller already said the person collecting is not their rider (server shared/wrong-rider.ts).
    final stopped = events.any((e) => e.type == 'ISSUE' && e.note == wrongRiderNote) && (now == RiderStep.riderComes || now == RiderStep.pickupCode || now == RiderStep.pack);
    final allDone = shipment.status == ShipmentStatus.confirmed && !releaseHeld;
    DateTime? at(String type) => events.where((e) => e.type == type).lastOrNull?.occurredAt;
    final f = DateFormat('d MMM, h:mm a');
    String? when(DateTime? t) => t == null ? null : f.format(t.toLocal());
    final steps = <({RiderStep step, String title, String? sub, String? time})>[
      (step: RiderStep.pack, title: tr.riderStepPack, sub: (shortCode ?? '').isEmpty ? tr.riderStepPackSubNoCode : tr.riderStepPackSub(shortCode!), time: when(at('PACKING_PHOTO') ?? at('PACKING_VIDEO'))),
      (step: RiderStep.riderComes, title: tr.riderStepComes(rider), sub: tr.riderStepComesSub, time: when(at('RIDER_AT_PICKUP'))),
      (step: RiderStep.pickupCode, title: tr.riderStepPickupCode(rider), sub: tr.riderStepPickupCodeSub, time: when(at('PICKED_UP'))),
      (step: RiderStep.onTheWay, title: tr.riderStepOnTheWay(buyer), sub: tr.riderStepOnTheWaySub, time: when(at('AT_DOOR'))),
      (step: RiderStep.buyerCode, title: tr.riderStepBuyerCode(buyer), sub: tr.riderStepBuyerCodeSub, time: when(at('CODE_CONFIRMED') ?? shipment.deliveredAt)),
      (
        step: RiderStep.paid,
        title: tr.dlvStepPaidSeller,
        sub: releaseHeld && shipment.status == ShipmentStatus.confirmed
            ? tr.dlvConfirmedHeldForCheck
            : checkBy != null && now == RiderStep.paid ? tr.dlvStepCheckSellerBy(f.format(checkBy!.toLocal())) : tr.riderStepPaidSub,
        time: when(shipment.confirmedAt),
      ),
    ];
    return Container(
      key: const ValueKey('riderSteps'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr.dlvStepsTitle, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000)),
        const Gap(12),
        for (final (i, s) in steps.indexed)
          _StepRow(
            key: ValueKey('riderStep:${s.step.name}'),
            title: s.title,
            sub: s.sub,
            time: s.time,
            state: allDone || s.step.index < now.index ? _StepState.done : s.step == now ? _StepState.now : _StepState.later,
            last: i == steps.length - 1,
          ),
        if (stopped) ...[
          const Gap(12),
          Container(
            key: const ValueKey('pickupStopped'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.errorLight, borderRadius: BorderRadius.circular(12)),
            child: Text(tr.ckxPickupStopped, style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.error)),
          ),
        ] else if (onNotMyRider != null && (now == RiderStep.riderComes || now == RiderStep.pickupCode)) ...[
          const Gap(8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('notMyRider'),
              onPressed: onNotMyRider,
              icon: const PhosphorIcon(PhosphorIconsBold.userCircleMinus, size: 18, color: AppColors.error),
              label: Text(tr.ckxNotMyRider, style: const TextStyle(color: AppColors.error, fontWeight: FontWeight.w600)),
            ),
          ),
        ],
        if (onCallRider != null && !stopped && now != RiderStep.paid) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('callRiderBridge'),
              onPressed: onCallRider,
              icon: const PhosphorIcon(PhosphorIconsBold.phoneCall, size: 18),
              label: Text(tr.ckxCallThroughCleer(rider)),
            ),
          ),
        ],
      ]),
    );
  }
}
