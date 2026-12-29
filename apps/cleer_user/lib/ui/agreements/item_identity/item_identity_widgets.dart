import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/item_identity/item_identity.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The seller's optional IMEI (with a second one for dual-SIM phones) or VIN box, with the nudge under it.
/// A wrong number shows its plain message once the person stops typing in the box, or has typed the full length.
class ItemIdentityFields extends HookWidget {
  const ItemIdentityFields({super.key, required this.kind, this.initialValue = '', this.initialValue2 = '', required this.onChanged});
  final ItemIdentityKind kind;
  final String initialValue;
  final String initialValue2;
  final void Function(String value, String value2) onChanged;

  @override
  Widget build(BuildContext context) {
    final first = useTextEditingController(text: initialValue);
    final second = useTextEditingController(text: initialValue2);
    final imei = kind == ItemIdentityKind.imei;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _IdentityBox(key: const ValueKey('item-id-field'), controller: first, kind: kind, label: imei ? tr.itemIdImeiLabel : tr.itemIdVinLabel,
          onChanged: () => onChanged(first.text, second.text)),
      if (imei) ...[
        const Gap(10),
        _IdentityBox(key: const ValueKey('item-id-field-2'), controller: second, kind: kind, label: tr.itemIdImei2Label,
            onChanged: () => onChanged(first.text, second.text)),
      ],
      const Gap(8),
      KitNote(icon: PhosphorIconsFill.shieldCheck, text: imei ? tr.itemIdNudge : tr.itemIdNudgeCar),
    ]);
  }
}

class _IdentityBox extends HookWidget {
  const _IdentityBox({super.key, required this.controller, required this.kind, required this.label, required this.onChanged});
  final TextEditingController controller;
  final ItemIdentityKind kind;
  final String label;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final focus = useFocusNode();
    useListenable(focus);
    useListenable(controller);
    final typed = controller.text.replaceAll(RegExp(r'[\s-]'), '');
    final full = typed.length >= (kind == ItemIdentityKind.imei ? 15 : 17);
    final error = !focus.hasFocus || full ? itemIdentityError(kind, controller.text) : null;
    return TextField(
      controller: controller,
      focusNode: focus,
      onChanged: (_) => onChanged(),
      keyboardType: kind == ItemIdentityKind.imei ? TextInputType.number : TextInputType.text,
      textCapitalization: kind == ItemIdentityKind.vin ? TextCapitalization.characters : TextCapitalization.none,
      decoration: InputDecoration(labelText: label, helperText: tr.itemIdOptional, errorText: error, errorMaxLines: 3),
    );
  }
}

/// The seller's sheet to add, change or remove the number on an unpaid deal.
class ItemIdentityEditSheet extends HookConsumerWidget {
  const ItemIdentityEditSheet({super.key, required this.agreementId, required this.kind, this.current});
  final String agreementId;
  final ItemIdentityKind kind;
  final ItemIdentityInfo? current;

  static Future<void> show(BuildContext context, {required String agreementId, required ItemIdentityKind kind, ItemIdentityInfo? current}) =>
      CustomBottomSheet.show(context: context, scrollable: true, child: ItemIdentityEditSheet(agreementId: agreementId, kind: kind, current: current));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = useState(current?.value ?? '');
    final value2 = useState(current?.value2 ?? '');
    final busy = useState(false);
    final valid = value.value.trim().isNotEmpty && cleanIdentity(kind, value.value) != null &&
        (value2.value.trim().isEmpty || cleanImei(value2.value) != null);
    Future<void> save(String v, String v2) async {
      busy.value = true;
      try {
        await saveItemIdentity(ref, agreementId, kind, v, v2);
        if (context.mounted) {
          Navigator.of(context).pop();
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.itemIdSaved)));
        }
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(kind == ItemIdentityKind.imei ? tr.itemIdAddImei : tr.itemIdAddVin, style: Theme.of(context).textTheme.titleLarge),
      const Gap(16),
      ItemIdentityFields(kind: kind, initialValue: value.value, initialValue2: value2.value, onChanged: (a, b) {
        value.value = a;
        value2.value = b;
      }),
      const Gap(16),
      FilledButton(key: const ValueKey('item-id-save'), onPressed: valid && !busy.value ? () => save(value.value, value2.value) : null, child: Text(tr.itemIdSave)),
      if (current != null)
        TextButton(onPressed: busy.value ? null : () => save('', ''), child: Text(tr.itemIdRemove)),
      const Gap(8),
    ]);
  }
}

/// The handover check: "Dial *#06# and check the IMEI matches", Matches / Doesn't match. "Doesn't match" is saved
/// and opens the report-a-problem form with "Not the phone/car the seller listed" chosen; the money is held when the
/// report is sent, the same as any other problem.
class ItemIdentityCheck extends HookConsumerWidget {
  const ItemIdentityCheck({super.key, required this.agreementId, required this.identity, this.onMismatch});
  final String agreementId;
  final ItemIdentityInfo identity;
  /// Opens the report form; by default the dispute screen with the mismatch reason.
  final VoidCallback? onMismatch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = useState(false);
    final imei = identity.kind == ItemIdentityKind.imei;
    Future<void> answer(bool matches) async {
      busy.value = true;
      try {
        await answerItemIdentity(ref, agreementId, matches: matches);
      } catch (e) {
        // The report itself is what holds the money, so a failed save of the answer never stops it.
        if (matches && context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        if (context.mounted) busy.value = false;
      }
      if (!matches && context.mounted) (onMismatch ?? () => DisputeRoute(id: agreementId, reason: identityMismatchReason).push(context))();
    }

    final shown = identity.value2 == null ? identity.value : '${identity.value} / ${identity.value2}';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(imei ? tr.itemIdCheckImei : tr.itemIdCheckVin, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
      const Gap(2),
      SelectableText(shown, style: const TextStyle(fontSize: 13, color: AppColors.grey800, fontFeatures: [FontFeature.tabularFigures()])),
      const Gap(8),
      if (identity.checked)
        Text(identity.matches ? tr.itemIdAnsweredMatches : tr.itemIdAnsweredMismatch,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: identity.matches ? AppColors.success : AppColors.error))
      else
        Row(children: [
          Expanded(child: OutlinedButton(key: const ValueKey('item-id-matches'), onPressed: busy.value ? null : () => answer(true), child: Text(tr.itemIdMatches))),
          const Gap(8),
          Expanded(child: OutlinedButton(key: const ValueKey('item-id-mismatch'), onPressed: busy.value ? null : () => answer(false), child: Text(tr.itemIdDoesntMatch))),
        ]),
    ]);
  }
}

/// The number on the deal summary, for whichever side is looking. Nothing at all when no number was added and none
/// can be (a deal that isn't for a phone or car, a buyer, or a paid deal).
class ItemIdentityCard extends ConsumerWidget {
  const ItemIdentityCard({super.key, required this.agreement, required this.userId, this.showCheck = true, this.gapBelow = 0});
  final Agreement agreement;
  final String? userId;
  /// Whether the buyer's Matches / Doesn't match buttons show here (off where the inspection card carries them).
  final bool showCheck;
  final double gapBelow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = agreement.id;
    if (id == null || userId == null) return const SizedBox.shrink();
    final view = ref.watch(itemIdentityProvider(id)).value;
    if (view == null) return const SizedBox.shrink();
    final isSeller = (agreement.recipientId ?? agreement.recipient?.id) == userId;
    final identity = view.identity;
    final kind = identity?.kind ?? itemIdentityKindFor(category: agreement.category, description: agreement.description);
    if (kind == null) return const SizedBox.shrink();
    final imei = kind == ItemIdentityKind.imei;
    Widget wrap(Widget child) => Padding(
          padding: EdgeInsets.only(bottom: gapBelow),
          child: KitCard(key: const ValueKey('item-id-card'), child: child),
        );
    const small = TextStyle(fontSize: 12, color: AppColors.grey600, height: 1.4);
    const main = TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.grey1000, height: 1.4);

    if (identity == null) {
      if (!(isSeller && view.canEdit)) return const SizedBox.shrink();
      return wrap(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(imei ? tr.itemIdNudge : tr.itemIdNudgeCar, style: small),
        const Gap(8),
        Align(alignment: Alignment.centerLeft, child: OutlinedButton.icon(
          key: const ValueKey('item-id-add'),
          onPressed: () => ItemIdentityEditSheet.show(context, agreementId: id, kind: kind),
          icon: const PhosphorIcon(PhosphorIconsRegular.plus, size: 16),
          label: Text(imei ? tr.itemIdAddImei : tr.itemIdAddVin),
        )),
      ]));
    }

    final v = identity.value, v2 = identity.value2;
    final headline = isSeller
        ? (imei ? (v2 == null ? tr.itemIdSellerImei(v) : tr.itemIdSellerImeiTwo(v, v2)) : tr.itemIdSellerVin(v))
        : (imei ? (v2 == null ? tr.itemIdBuyerImei(v) : tr.itemIdBuyerImeiTwo(v, v2)) : tr.itemIdBuyerVin(v));
    return wrap(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        PhosphorIcon(imei ? PhosphorIconsRegular.deviceMobile : PhosphorIconsRegular.car, size: 20, color: AppColors.brandDeep),
        const Gap(10),
        Expanded(child: SelectableText(headline, style: main)),
        if (isSeller && view.canEdit)
          TextButton(key: const ValueKey('item-id-edit'), onPressed: () => ItemIdentityEditSheet.show(context, agreementId: id, kind: kind, current: identity), child: Text(tr.itemIdEdit)),
      ]),
      if (isSeller && identity.checked) ...[
        const Gap(6),
        Text(identity.matches ? tr.itemIdBuyerSaidMatches : tr.itemIdBuyerSaidMismatch,
            style: small.copyWith(fontWeight: FontWeight.w600, color: identity.matches ? AppColors.success : AppColors.error)),
      ] else if (isSeller && !view.canEdit) ...[
        const Gap(6),
        Text(tr.itemIdSellerLocked, style: small),
      ],
      if (!isSeller) ...[
        if (view.canAnswer && showCheck && !identity.checked) ...[
          const Gap(10),
          ItemIdentityCheck(agreementId: id, identity: identity),
        ] else if (identity.checked) ...[
          const Gap(6),
          Text(identity.matches ? tr.itemIdAnsweredMatches : tr.itemIdAnsweredMismatch,
              style: small.copyWith(fontWeight: FontWeight.w600, color: identity.matches ? AppColors.success : AppColors.error)),
        ] else ...[
          const Gap(6),
          Text(tr.itemIdBuyerHint, style: small),
        ],
      ],
    ]));
  }
}
