import 'package:cleer/ui/core/localization/tr.dart';
import 'dart:async';

import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// Gap 12 — replaces ResendCodeTimer on the verify screen.
/// Countdown, then "Resend SMS" and "Send via WhatsApp" (needs a WhatsApp OTP sender — see HANDOFF).
class OtpHelpRow extends HookWidget {
  const OtpHelpRow({super.key, required this.onResendSms, this.onSendWhatsApp, this.seconds = 45});

  final Future<void> Function() onResendSms;
  final Future<void> Function()? onSendWhatsApp;
  final int seconds;

  @override
  Widget build(BuildContext context) {
    final left = useState(seconds);
    useEffect(() {
      final t = Timer.periodic(const Duration(seconds: 1), (_) {
        if (left.value > 0) left.value--;
      });
      return t.cancel;
    }, const []);

    if (left.value > 0) {
      return Text.rich(
        TextSpan(children: [
          TextSpan(text: tr.resendCodeIn),
          TextSpan(
            text: '0:${left.value.toString().padLeft(2, '0')}',
            style: TextStyle(color: context.color.grey1000, fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ]),
        style: context.typo.bodyMedium.copyWith(color: context.color.grey600),
      );
    }

    return Wrap(
      alignment: WrapAlignment.center,
      spacing: Dimens.spacing.sp16,
      children: [
        TextButton(
          onPressed: () async {
            await onResendSms();
            left.value = seconds;
          },
          child: Text(tr.resendSms),
        ),
        if (onSendWhatsApp != null)
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: context.color.success),
            onPressed: () async {
              await onSendWhatsApp!();
              left.value = seconds;
            },
            icon: PhosphorIcon(PhosphorIcons.whatsappLogo(PhosphorIconsStyle.fill), size: Dimens.size.s18),
            label: Text(tr.sendViaWhatsapp),
          ),
        const Gap(0),
      ],
    );
  }
}
