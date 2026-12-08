import 'package:cleer/ui/auth/verify_phone_number/widgets/otp_help_row.dart' show otpCountdown;
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer_core/config/nigerian_networks.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/widgets/buttons/app_back_button.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';

/// Opened from "Code not arriving?" on the code screen: the other ways to get the sign-up code.
///
/// It sends nothing itself. Each choice calls back into the code screen's own resend, which keeps the single
/// countdown and the consent step, and this screen closes once a new code has gone out.
class CodeNotArrivingScreen extends HookWidget {
  const CodeNotArrivingScreen({
    super.key,
    required this.destination,
    required this.secondsLeft,
    required this.onTextAgain,
    this.onWhatsApp,
    this.onCallMe,
    this.phoneNumber,
    this.onChangeNumber,
  });

  /// The masked number the code went to.
  final String destination;

  /// The code screen's countdown. Another text can go out when it reaches zero.
  final ValueListenable<int> secondsLeft;
  final Future<bool> Function() onTextAgain;
  final Future<bool> Function()? onWhatsApp;

  /// Reads the code out on a call. Null where calls are not switched on for this number.
  final Future<bool> Function()? onCallMe;

  /// The full number in international form. A Nigerian number is shown with its network and gets the Do Not
  /// Disturb note; any other number is shown as [destination].
  final String? phoneNumber;
  final VoidCallback? onChangeNumber;

  @override
  Widget build(BuildContext context) {
    final left = useValueListenable(secondsLeft);
    final busy = useState(false);

    Future<void> choose(Future<bool> Function() send) async {
      busy.value = true;
      final sent = await send();
      if (!context.mounted) return;
      busy.value = false;
      if (sent) Navigator.of(context).pop();
    }

    final whatsApp = onWhatsApp;
    final call = onCallMe;
    final changeNumber = onChangeNumber;
    // "MTN · 0803 ••• 4567" for a Nigerian number; otherwise the number as the sign-in service masked it.
    final line = NigerianMobile.tryParse(phoneNumber);
    final network = line?.network;
    final sentTo = line == null
        ? destination
        : network == null
            ? line.masked
            : tr.otpLateOnNetwork(network.label, line.masked);
    final anotherWay = whatsApp != null || call != null;
    final dndNote = line == null
        ? null
        : network == null
            ? (anotherWay
                ? tr.otpLateDnd(CleerRules.dndAllowKeyword, CleerRules.dndShortcode)
                : tr.otpLateDndNoWhatsApp(CleerRules.dndAllowKeyword, CleerRules.dndShortcode))
            : (anotherWay
                ? tr.otpLateDndNetwork(network.label, network.dndAllowKeyword, CleerRules.dndShortcode)
                : tr.otpLateDndNetworkOnly(network.label, network.dndAllowKeyword, CleerRules.dndShortcode));
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: AppBackButton(onPressed: () => Navigator.of(context).pop()),
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
                    children: [
                      Text(tr.otpLateTitle, style: context.typo.headlineSmall.copyWith(fontSize: 24, height: 1.35, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                      const Gap(12),
                      Text(tr.otpLateBody, style: context.typo.bodyMedium.copyWith(fontSize: 14, height: 1.5, fontWeight: FontWeight.w500, color: AppColors.grey800)),
                      const Gap(12),
                      KitCard(
                        padding: EdgeInsets.zero,
                        child: Column(
                          children: [
                            _Way(
                              key: const Key('late-code-text'),
                              icon: PhosphorIconsDuotone.chatText,
                              title: tr.otpLateTextAgain,
                              subtitle: left > 0 ? tr.otpLateWait(sentTo, otpCountdown(left)) : sentTo,
                              onTap: left > 0 || busy.value ? null : () => choose(onTextAgain),
                            ),
                            if (whatsApp != null) ...[
                              const Divider(height: 1, thickness: 1, color: AppColors.surfaceSoft),
                              _Way(
                                key: const Key('late-code-whatsapp'),
                                icon: PhosphorIconsDuotone.chatCircleText,
                                title: tr.otpLateWhatsApp,
                                subtitle: tr.otpLateSameNumber,
                                onTap: busy.value ? null : () => choose(whatsApp),
                              ),
                            ],
                            if (call != null) ...[
                              const Divider(height: 1, thickness: 1, color: AppColors.surfaceSoft),
                              _Way(
                                key: const Key('late-code-call'),
                                icon: PhosphorIconsDuotone.phoneCall,
                                title: tr.otpLateCall,
                                subtitle: tr.otpLateCallSub,
                                onTap: busy.value ? null : () => choose(call),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (dndNote != null) ...[
                        const Gap(12),
                        KitNote(key: const Key('late-code-dnd'), text: dndNote),
                      ],
                      const Gap(12),
                      KitNote(text: tr.otpLateNeverShare, caution: true),
                    ],
                  ),
                ),
                if (changeNumber != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
                    child: SizedBox(
                      height: 48,
                      child: TextButton(
                        key: const Key('late-code-change-number'),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.brand,
                          textStyle: context.typo.bodyMedium.copyWith(fontSize: 16, fontWeight: FontWeight.w600, letterSpacing: 0.24),
                        ),
                        onPressed: busy.value
                            ? null
                            : () {
                                Navigator.of(context).pop();
                                changeNumber();
                              },
                        child: Text(tr.otpLateChangeNumber),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One way to get the code: icon tile, title, a line underneath and a chevron.
class _Way extends StatelessWidget {
  const _Way({super.key, required this.icon, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final String title, subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        enabled: onTap != null,
        child: InkWell(
          onTap: onTap,
          child: Opacity(
            opacity: onTap == null ? 0.55 : 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(12)),
                    child: PhosphorIcon(icon, size: 20, color: AppColors.secondary),
                  ),
                  const Gap(12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: context.typo.labelMedium.copyWith(fontSize: 14, height: 1.3, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                        const Gap(1),
                        Text(
                          subtitle,
                          style: context.typo.bodySmall.copyWith(
                            fontSize: 12,
                            height: 1.35,
                            fontWeight: FontWeight.w400,
                            color: AppColors.grey600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Gap(12),
                  PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: AppColors.grey600),
                ],
              ),
            ),
          ),
        ),
      );
}
