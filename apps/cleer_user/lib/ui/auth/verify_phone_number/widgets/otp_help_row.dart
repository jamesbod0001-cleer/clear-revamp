import 'package:cleer/ui/auth/widgets/sms_consent_dialog.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'dart:async';
import 'package:cleer/ui/core/localization/error_messages.dart';
import 'package:cleer/ui/core/localization/user_error.dart';
import 'package:cleer_core/cleer_core.dart';

import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

/// Gap 12 — replaces ResendCodeTimer on the verify screen.
/// Countdown, then "Resend SMS" and "Send via WhatsApp" (needs a WhatsApp OTP sender — see HANDOFF).
class OtpHelpRow extends HookWidget {
  const OtpHelpRow({
    super.key,
    required this.onResendSms,
    this.onSendWhatsApp,
    this.seconds = 45,
    this.requiresSmsConsent = true,
  });

  final Future<void> Function() onResendSms;
  final Future<void> Function()? onSendWhatsApp;
  final int seconds;
  final bool requiresSmsConsent;

  @override
  Widget build(BuildContext context) {
    final left = useState(seconds);
    final busy = useState(false);
    useEffect(() {
      final t = Timer.periodic(const Duration(seconds: 1), (_) {
        if (left.value > 0) left.value--;
      });
      return t.cancel;
    }, const []);

    if (left.value > 0) {
      return Text.rich(
        TextSpan(
          children: [
            TextSpan(text: tr.resendCodeIn),
            TextSpan(
              text: '0:${left.value.toString().padLeft(2, '0')}',
              style: TextStyle(
                color: context.color.grey1000,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        style: context.typo.bodyMedium.copyWith(color: context.color.grey600),
      );
    }

    return Wrap(
      alignment: WrapAlignment.center,
      spacing: Dimens.spacing.sp16,
      children: [
        TextButton(
          onPressed: busy.value
              ? null
              : () async {
                  busy.value = true;
                  try {
                    final sent = requiresSmsConsent
                        ? await withSmsConsent(context, onResendSms)
                        : await (() async {
                            await onResendSms();
                            return true;
                          })();
                    if (sent && context.mounted) left.value = seconds;
                  } catch (e) {
                    if (context.mounted)
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            e is AuthFailure
                                ? getAuthErrorMessage(e, context)
                                : userErrorText(e),
                          ),
                        ),
                      );
                  } finally {
                    if (context.mounted) busy.value = false;
                  }
                },
          child: Text(tr.signupResendCode),
        ),
        if (onSendWhatsApp != null)
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: context.color.success),
            onPressed: busy.value
                ? null
                : () async {
                    busy.value = true;
                    try {
                      await onSendWhatsApp!();
                      if (context.mounted) left.value = seconds;
                    } catch (e) {
                      if (context.mounted)
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              e is AuthFailure
                                  ? getAuthErrorMessage(e, context)
                                  : userErrorText(e),
                            ),
                          ),
                        );
                    } finally {
                      if (context.mounted) busy.value = false;
                    }
                  },
            icon: PhosphorIcon(
              PhosphorIconsFill.whatsappLogo,
              size: Dimens.size.s18,
            ),
            label: Text(tr.sendViaWhatsapp),
          ),
        const Gap(0),
      ],
    );
  }
}
