import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/delivery/widgets/delivery_address_form.dart';
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart' show currentPosition;
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// After the rider couldn't deliver, the buyer can send them to a new address (CEO, 21 Dec 2026). Returns the address
/// in the shape the server takes, or null if the buyer closes the sheet. "I'm there now" adds the phone's location, so
/// Cleer can tell how far it is from the rider; further than the free distance, the buyer pays a small extra first.
/// [beforeBooking]: after paying and before anything is booked, the seller prices the new address (no rider extra).
Future<Map<String, dynamic>?> askNewDropoff(BuildContext context, {bool beforeBooking = false}) =>
    CustomBottomSheet.show<Map<String, dynamic>>(context: context, child: _NewAddressSheet(beforeBooking: beforeBooking));

class _NewAddressSheet extends HookConsumerWidget {
  const _NewAddressSheet({required this.beforeBooking});
  final bool beforeBooking;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(userProfileProvider).value;
    final form = useMemoized(GlobalKey<DeliveryAddressFormState>.new);
    final ready = useState(false);
    final here = useState(false);
    final busy = useState(false);
    return SingleChildScrollView(
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr.newAddrTitle, style: context.typo.titleLarge),
        const Gap(6),
        Text(beforeBooking ? tr.newAddrBodyPaid : tr.newAddrBody, style: context.typo.bodySmall.copyWith(color: AppColors.grey700, height: 1.4)),
        const Gap(12),
        DeliveryAddressForm(
          key: form,
          askSecondPhone: true,
          initialName: me == null ? null : '${me.firstName} ${me.lastName}'.trim(),
          initialPhone: me?.phoneNumber,
          onChanged: () => ready.value = form.currentState?.place != null,
        ),
        const Gap(8),
        SwitchListTile(
          key: const ValueKey('new-address-here'),
          contentPadding: EdgeInsets.zero,
          value: here.value,
          onChanged: (v) => here.value = v,
          title: Text(tr.newAddrHere),
          subtitle: Text(tr.newAddrHereSub),
        ),
        const Gap(8),
        KitPrimaryButton(
          label: beforeBooking ? tr.newAddrSave : tr.newAddrSend,
          busy: busy.value,
          onPressed: ready.value && !busy.value
              ? () async {
                  busy.value = true;
                  final place = Map<String, dynamic>.from(form.currentState!.place!);
                  if (here.value) {
                    final pos = await currentPosition();
                    if (pos['lat'] != null && pos['lng'] != null) place.addAll({'lat': pos['lat'], 'lng': pos['lng']});
                  }
                  if (context.mounted) Navigator.pop(context, place);
                }
              : null,
        ),
        const Gap(16),
      ]),
    );
  }
}
