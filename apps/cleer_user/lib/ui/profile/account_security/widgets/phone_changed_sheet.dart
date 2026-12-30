import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';

/// The last four digits only, as the server's messages show them (contact-change.ts maskPhone).
String lastFour(String phone) {
  final d = phone.replaceAll(RegExp(r'\D'), '');
  return '•••${d.length <= 4 ? d : d.substring(d.length - 4)}';
}

/// Whether two numbers are the same line, however they were written (+234…, 234…, 0803…).
bool sameNumber(String? a, String? b) {
  String digits(String? v) => (v ?? '').replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp(r'^0(?=\d{10}$)'), '234');
  return digits(a).isNotEmpty && digits(a) == digits(b);
}

/// After a phone change: what now uses the new number. The server has already moved Cleer on WhatsApp and a shop order
/// number that was the old phone (amplify/functions/shared/contact-change.ts followPhoneChange). A shop number the owner
/// set to something else is left alone, so it is offered here in one tap.
class PhoneChangedSheet extends HookWidget {
  const PhoneChangedSheet({super.key, required this.newPhone, this.whatsappNumber, this.shopNumber, this.hasShop = false, this.onUseForShop});

  final String newPhone;
  /// The masked WhatsApp number now connected, when there is one.
  final String? whatsappNumber;
  /// The shop's "WhatsApp number for orders", when the customer has a shop.
  final String? shopNumber;
  final bool hasShop;
  /// Saves the new number as the shop's order number; true when it was saved.
  final Future<bool> Function()? onUseForShop;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final busy = useState(false);
    final shopNow = useState(shopNumber);
    final shopFollows = sameNumber(shopNow.value, newPhone);
    final offerShop = hasShop && !shopFollows && (shopNow.value ?? '').trim().isNotEmpty && onUseForShop != null;

    Widget line(String text, {Key? key}) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(key: key, children: [
            Icon(PhosphorIconsFill.checkCircle, size: 20, color: context.color.primary),
            const Gap(10),
            Expanded(child: Text(text, style: context.typo.bodyMedium)),
          ]),
        );

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l10n.changePhoneDone, style: context.typo.titleLarge),
          const Gap(16),
          line(l10n.phoneMovedSignIn(lastFour(newPhone)), key: const Key('phone-moved-signin')),
          if (whatsappNumber != null) line(l10n.phoneMovedWhatsapp(whatsappNumber!), key: const Key('phone-moved-whatsapp')),
          if (hasShop && shopFollows) line(l10n.phoneMovedShop(lastFour(newPhone)), key: const Key('phone-moved-shop')),
          if (offerShop) ...[
            const Gap(6),
            OutlinedButton(
              key: const Key('phone-use-for-shop'),
              onPressed: busy.value
                  ? null
                  : () async {
                      busy.value = true;
                      final ok = await onUseForShop!();
                      if (!context.mounted) return;
                      busy.value = false;
                      if (ok) shopNow.value = newPhone;
                    },
              child: Text(l10n.phoneUseForShop(lastFour(newPhone))),
            ),
          ],
          const Gap(16),
          KitPrimaryButton(key: const Key('phone-changed-done'), label: l10n.done, onPressed: () => Navigator.of(context).pop()),
        ]),
      ),
    );
  }
}
