import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:flutter/material.dart';

/// Said to the buyer before they pay, whenever the deal carries a delivery fee: refusing the parcel for their own
/// reasons (changed mind, not home after 2 tries, no reason) once a rider or courier picked it up gives the delivery
/// fee to the seller; a wrong, damaged or very late item refunds everything. The rule itself is the server's.
class RefuseDeliveryNote extends StatelessWidget {
  const RefuseDeliveryNote({super.key, required this.fee});
  final double fee;

  @override
  Widget build(BuildContext context) =>
      fee > 0 ? KitNote(key: const Key('refuse-delivery-note'), text: tr.refuseDeliveryNote(naira(fee)), caution: true) : const SizedBox.shrink();
}
