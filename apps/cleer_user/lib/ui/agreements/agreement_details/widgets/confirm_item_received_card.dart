import 'package:cleer/ui/agreements/agreement_details/widgets/delivered_item_card.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';

/// v6 · kept for existing call sites (agreement.getActionWidget). Delegates to the urgency card.
class ConfirmItemReceivedCard extends StatelessWidget {
  const ConfirmItemReceivedCard({super.key, required this.agreement, this.sellerFirstName});
  final Agreement agreement;
  final String? sellerFirstName;

  @override
  Widget build(BuildContext context) => DeliveredItemCard(agreement: agreement, sellerFirstName: sellerFirstName);
}
