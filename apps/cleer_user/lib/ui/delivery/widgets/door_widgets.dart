import 'dart:convert';

import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/services/biometric_service.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer_api/cleer_api.dart' show amplifyAPIProvider;
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Sends "What arrived?" to the server: clientWrite acceptPart, with the same PIN (or password) as a full release.
/// A provider so tests can stand in for the server.
final acceptPartSubmitProvider = Provider<Future<void> Function(String agreementId, int accepted, String secret)>((ref) {
  return (agreementId, accepted, secret) async {
    final request = GraphQLRequest<String>(
      document: r'mutation W($action: String!, $input: AWSJSON!) { clientWrite(action: $action, input: $input) }',
      // The server checks the PIN when one is set, otherwise the password: the one box carries either.
      variables: {'action': 'acceptPart', 'input': jsonEncode({'agreementId': agreementId, 'accepted': accepted, 'pin': secret, 'password': secret})},
      authorizationMode: APIAuthorizationType.userPools,
    );
    final response = await ref.read(amplifyAPIProvider).mutate(request: request).response;
    if (response.hasErrors || response.data == null) throw Exception(response.errors.firstOrNull?.message ?? 'Could not accept the items');
  };
});

/// The words for each refusal reason (codes in CleerRules, the same as the server's door-outcome.ts).
String doorRefusalLabel(String reason) => switch (reason) {
      'WRONG_ITEM' => tr.doorRefuseWrongItem,
      'DAMAGED' => tr.doorRefuseDamaged,
      'NOT_AS_DESCRIBED' => tr.doorRefuseNotAsDescribed,
      'LATE' => tr.doorRefuseLate,
      'CHANGED_MIND' => tr.doorRefuseChangedMind,
      'NOT_HOME' => tr.doorRefuseNotHome,
      _ => tr.doorRefuseNoReason,
    };

/// The deal page line once the buyer accepted only some items: what each side gets, before the payout goes.
class PartSplitNote extends StatelessWidget {
  const PartSplitNote({super.key, required this.split, required this.isBuyer, this.deliveryFee = 0});
  final PartSplit split;
  final bool isBuyer;
  final double deliveryFee;
  @override
  Widget build(BuildContext context) => KitNote(
        key: const ValueKey('part-split-note'),
        icon: PhosphorIconsFill.package,
        text: isBuyer
            ? tr.dealPartSplitBuyer(split.accepted, split.units, naira(split.refund))
            : tr.dealPartSplitSeller(split.accepted, split.units, naira(split.sellerItems), deliveryFee > 0 ? tr.dealPartSplitPlusDelivery : '', naira(split.refund)),
      );
}

/// Who is at the gate. "verified" only when Cleer has checked the rider's ID.
class DoorHeader extends StatelessWidget {
  const DoorHeader({super.key, required this.riderName, this.courier, this.verified = false});
  final String riderName;
  final String? courier;
  final bool verified;
  @override
  Widget build(BuildContext context) {
    final line = [tr.doorRider(riderName), if (courier != null && courier!.isNotEmpty) courier!, if (verified) tr.doorVerified].join(' · ');
    // Under the "Rider is at your door" card, which already carries the title.
    return Row(key: const ValueKey('door-header'), children: [
      if (verified) ...[const PhosphorIcon(PhosphorIconsFill.sealCheck, key: ValueKey('door-verified'), size: 16, color: AppColors.secondary), const Gap(6)],
      Expanded(child: Text(line, key: const ValueKey('door-rider-line'), style: const TextStyle(fontSize: 13, height: 1.45, color: AppColors.grey800))),
    ]);
  }
}

/// "What arrived?": the buyer ticks the items that came and pays only for those. Accepting fewer than all moves money
/// at once (the missing items' price goes back to the buyer), so it asks for the PIN like a full release.
class WhatArrivedCard extends HookConsumerWidget {
  const WhatArrivedCard({super.key, required this.agreementId, required this.offer, required this.sellerName, required this.itemName, required this.onWrong});
  final String agreementId;
  final PartOffer offer;
  final String sellerName, itemName;
  final VoidCallback onWrong;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ticked = useState<Set<int>>({for (var i = 0; i < offer.units; i++) i});
    final k = ticked.value.length, m = offer.units;
    final partial = k >= 1 && k < m;
    Future<void> accept() async {
      if (ref.read(guestModeProvider)) { guestGuard(context, ref, () {}); return; }
      final back = offer.refundFor(m - k);
      // The same face/fingerprint step a full release asks for, before the PIN.
      final biometrics = ref.read(biometricServiceProvider);
      if (await biometrics.isAvailable() && !await biometrics.unlock(reason: tr.confirmReleaseIdentity)) return;
      if (!context.mounted) return;
      final ok = await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => _DoorPinDialog(agreementId: agreementId, accepted: k, units: m));
      if (ok != true || !context.mounted) return;
      ref.invalidate(agreementDeliveryProvider(agreementId));
      ref.invalidate(agreementDetailsProvider(agreementId));
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.doorPartDone(naira(back)))));
    }

    return Container(
      key: const ValueKey('door-what-arrived'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr.doorWhatArrived, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000)),
        const Gap(4),
        Text(tr.doorWhatArrivedHelp, style: const TextStyle(fontSize: 13, height: 1.45, color: AppColors.grey800)),
        const Gap(6),
        for (var i = 0; i < m; i++)
          CheckboxListTile(
            key: ValueKey('door-item-$i'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: ticked.value.contains(i),
            onChanged: (v) => ticked.value = v == true ? {...ticked.value, i} : ({...ticked.value}..remove(i)),
            title: Text(tr.doorItemN(itemName, i + 1, m), style: const TextStyle(fontSize: 14, color: AppColors.grey1000)),
          ),
        if (partial) ...[
          const Gap(6),
          Text(
            offer.deliveryFee > 0
                ? tr.doorSplitSummary(sellerName, naira(offer.sellerFor(k)), naira(offer.refundFor(m - k)), itemName)
                : tr.doorSplitSummaryNoDelivery(sellerName, naira(offer.sellerFor(k)), naira(offer.refundFor(m - k)), itemName),
            key: const ValueKey('door-split-summary'),
            style: const TextStyle(fontSize: 13, height: 1.45, color: AppColors.grey800),
          ),
          const Gap(10),
          KitPrimaryButton(key: const ValueKey('act:acceptPart'), label: tr.doorAcceptNofM(k, m), icon: PhosphorIconsBold.check, onPressed: accept),
        ],
        TextButton(key: const ValueKey('door-wrong-item'), onPressed: onWrong, child: Text(tr.doorWrongItem)),
      ]),
    );
  }
}

class _DoorPinDialog extends HookConsumerWidget {
  const _DoorPinDialog({required this.agreementId, required this.accepted, required this.units});
  final String agreementId;
  final int accepted, units;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final secret = useTextEditingController();
    final busy = useState(false), hidden = useState(true);
    final error = useState<String?>(null);
    Future<void> submit() async {
      // One send at a time; the server also treats a repeat of the same accept as done, not as a second payment.
      if (busy.value || secret.text.isEmpty) return;
      busy.value = true;
      error.value = null;
      try {
        await ref.read(acceptPartSubmitProvider)(agreementId, accepted, secret.text);
        if (context.mounted) Navigator.pop(context, true);
      } catch (e) {
        if (!context.mounted) return;
        error.value = failureText(e);
        busy.value = false;
      }
    }

    return PopScope(
      canPop: !busy.value,
      child: AlertDialog(
        title: Text(tr.doorPinTitle),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr.doorPinBody(accepted, units)),
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('door-pin'),
            controller: secret,
            obscureText: hidden.value,
            autocorrect: false,
            enableSuggestions: false,
            enabled: !busy.value,
            decoration: InputDecoration(labelText: tr.doorPinOrPassword, suffixIcon: IconButton(onPressed: () => hidden.value = !hidden.value, icon: Icon(hidden.value ? Icons.visibility : Icons.visibility_off))),
          ),
          if (error.value != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error.value!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
        ])),
        actions: [
          TextButton(onPressed: busy.value ? null : () => Navigator.pop(context, false), child: Text(tr.cancel)),
          FilledButton(
            key: const ValueKey('door-pin-submit'),
            onPressed: busy.value ? null : submit,
            child: busy.value ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: AppColors.brandDeep, strokeWidth: 2)) : Text(tr.doorAcceptNofM(accepted, units)),
          ),
        ],
      ),
    );
  }
}

/// "Refuse the parcel": the buyer must say why. The seller's fault holds the money and opens a dispute (the rider's
/// photos go with it); the buyer's own choice refunds them, less the delivery the rider already did.
class RefuseParcelButton extends ConsumerWidget {
  const RefuseParcelButton({super.key, required this.agreementId, this.deliveryFee = 0});
  final String agreementId;
  final double deliveryFee;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Future<void> refuse() async {
      if (ref.read(guestModeProvider)) { guestGuard(context, ref, () {}); return; }
      final reason = await CustomBottomSheet.show<String>(context: context, scrollable: true, child: RefuseParcelSheet(deliveryFee: deliveryFee));
      if (reason == null || !context.mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      try {
        final r = await ref.read(agreementDeliveryProvider(agreementId).notifier).run('refuseParcel', {'reason': reason});
        final next = r['next'];
        ref.invalidate(agreementDetailsProvider(agreementId));
        if (next == 'DISPUTE') {
          messenger.showSnackBar(SnackBar(content: Text(tr.doorRefusedHeld)));
          // The money is already held; the dispute is how Cleer checks the rider's photos and hears the seller.
          try {
            await ref.read(agreementDisputeCaseProvider(agreementId).notifier).run('open', {
              'reason': switch (reason) { 'DAMAGED' => 'damaged', 'LATE' => 'other', _ => 'not_as_described' },
              'description': tr.doorDisputeText(doorRefusalLabel(reason)),
            });
          } catch (_) {
            // Already open, or the network dropped: the dispute page lets the buyer finish it.
          }
          if (context.mounted) DisputeRoute(id: agreementId).push(context);
        } else {
          messenger.showSnackBar(SnackBar(content: Text(next == 'SETTLE' ? tr.doorRefusedSettle : tr.doorRefusedRefund)));
        }
      } catch (e) {
        messenger.showSnackBar(SnackBar(content: Text(failureText(e))));
      }
    }

    return TextButton.icon(
      key: const ValueKey('act:refuseParcel'),
      style: TextButton.styleFrom(foregroundColor: AppColors.error),
      onPressed: refuse,
      icon: const PhosphorIcon(PhosphorIconsBold.arrowUUpLeft, size: 18),
      label: Text(tr.doorRefuse),
    );
  }
}

/// The reasons, in two groups so the buyer sees what each one means for their money before choosing. Returns the code.
class RefuseParcelSheet extends HookWidget {
  const RefuseParcelSheet({super.key, this.deliveryFee = 0});
  final double deliveryFee;
  @override
  Widget build(BuildContext context) {
    final picked = useState<String?>(null);
    Widget group(String title, String body, List<String> reasons) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000)),
          const Gap(2),
          Text(body, style: const TextStyle(fontSize: 12, height: 1.45, color: AppColors.grey700)),
          for (final r in reasons)
            RadioListTile<String>(
              key: ValueKey('refuse:$r'),
              contentPadding: EdgeInsets.zero,
              value: r,
              // ignore: deprecated_member_use
              groupValue: picked.value,
              // ignore: deprecated_member_use
              onChanged: (v) => picked.value = v,
              title: Text(doorRefusalLabel(r), style: const TextStyle(fontSize: 14, color: AppColors.grey1000)),
            ),
        ]);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr.doorRefuseTitle, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, height: 1.3, color: AppColors.grey1000)),
        const Gap(12),
        group(tr.doorRefuseSellerFault, tr.doorRefuseSellerFaultBody, CleerRules.refusalSellerFault),
        const Gap(10),
        group(tr.doorRefuseBuyerChoice, deliveryFee > 0 ? tr.doorRefuseBuyerChoiceBody(naira(deliveryFee)) : tr.doorRefuseBuyerChoiceBodyNoFee, CleerRules.refusalBuyerChoice),
        const Gap(12),
        KitPrimaryButton(key: const ValueKey('refuse:confirm'), label: tr.doorRefuse, onPressed: picked.value == null ? null : () => Navigator.pop(context, picked.value)),
      ]),
    );
  }
}
