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
