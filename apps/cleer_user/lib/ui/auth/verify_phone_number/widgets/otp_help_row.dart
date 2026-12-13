import 'package:cleer/ui/auth/verify_phone_number/widgets/code_not_arriving_screen.dart';
import 'package:cleer/ui/auth/widgets/sms_consent_dialog.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'dart:async';
import 'package:cleer/ui/core/localization/error_messages.dart';
import 'package:cleer/ui/core/localization/user_error.dart';
import 'package:cleer_core/cleer_core.dart';

import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

/// Gap 12 — replaces ResendCodeTimer on the verify screen.
/// The countdown (then "Resend code") on the left and "Send via WhatsApp" on the right (needs a WhatsApp OTP sender
/// — see HANDOFF). For a texted code, "Code not arriving?" underneath opens the other ways to get it.
class OtpHelpRow extends HookWidget {
  const OtpHelpRow({
    super.key,
    required this.onResendSms,
    this.onSendWhatsApp,
    this.seconds = 45,
    this.requiresSmsConsent = true,
    this.onCallMe,
    this.lateCodeDestination,
    this.phoneNumber,
    this.onChangeNumber,
  });

  final Future<void> Function() onResendSms;
  final Future<void> Function()? onSendWhatsApp;
  final int seconds;
  final bool requiresSmsConsent;

  /// Reads the code out on a call to the same number. Null where calls are not switched on for this number.
  final Future<void> Function()? onCallMe;

  /// The masked number the code was texted to. When set, "Code not arriving?" is offered.
  final String? lateCodeDestination;

  /// The full number the code went to, in international form. A Nigerian number is shown with its network and
  /// gets that network's Do Not Disturb instruction.
  final String? phoneNumber;
  final VoidCallback? onChangeNumber;

  @override
  Widget build(BuildContext context) {
    final left = useState(seconds);
    final busy = useState(false);
    final sentOnWhatsApp = useState(false);
    useEffect(() {
      final t = Timer.periodic(const Duration(seconds: 1), (_) {
        if (left.value > 0) left.value--;
        if (left.value == 0 && sentOnWhatsApp.value) sentOnWhatsApp.value = false;
      });
      return t.cancel;
    }, const []);

    // Both report whether a new code went out, so the "code not arriving" screen knows when to close.
    Future<bool> run(Future<bool> Function() send) async {
      if (busy.value) return false;
      busy.value = true;
      try {
        final sent = await send();
        if (sent && context.mounted) left.value = seconds;
        return sent;
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(e is AuthFailure ? getAuthErrorMessage(e, context) : userErrorText(e))),
          );
        }
        return false;
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    Future<bool> resendSms() => run(() async {
          if (requiresSmsConsent) return withSmsConsent(context, onResendSms);
          await onResendSms();
          return true;
        });
    Future<bool> sendWhatsApp() => run(() async {
          await onSendWhatsApp!();
          if (context.mounted) sentOnWhatsApp.value = true;
          return true;
        });
    Future<bool> callMe() => run(() async {
          await onCallMe!();
          return true;
        });

    final countdown = Text.rich(
      TextSpan(
        children: [
          TextSpan(text: tr.resendCodeIn),
          TextSpan(
            text: otpCountdown(left.value),
            style: TextStyle(color: context.color.grey1000, fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ],
      ),
      style: context.typo.bodyMedium.copyWith(color: context.color.grey600),
    );

    final destination = lateCodeDestination;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: left.value > 0
                    ? countdown
                    : TextButton(
                        style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 44)),
                        onPressed: busy.value ? null : resendSms,
                        child: Text(tr.signupResendCode),
                      ),
              ),
            ),
            if (onSendWhatsApp != null)
              TextButton.icon(
                key: const Key('otp-whatsapp'),
                style: TextButton.styleFrom(
                  foregroundColor: context.color.success,
                  disabledForegroundColor: context.color.success,
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, 44),
                ),
                onPressed: busy.value || sentOnWhatsApp.value ? null : sendWhatsApp,
                icon: PhosphorIcon(PhosphorIconsFill.whatsappLogo, size: Dimens.size.s18),
                label: Text(sentOnWhatsApp.value ? tr.otpSentOnWhatsApp : tr.sendViaWhatsapp),
              ),
          ],
        ),
        if (destination != null) ...[
          const Gap(10),
          TextButton(
            key: const Key('otp-code-not-arriving'),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.brand,
              padding: EdgeInsets.zero,
              minimumSize: const Size(0, 44),
              textStyle: context.typo.bodyMedium.copyWith(fontSize: 15, height: 1.3, fontWeight: FontWeight.w600),
            ),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => CodeNotArrivingScreen(
                  destination: destination,
                  secondsLeft: left,
                  onTextAgain: resendSms,
                  onWhatsApp: onSendWhatsApp == null ? null : sendWhatsApp,
                  onCallMe: onCallMe == null ? null : callMe,
                  phoneNumber: phoneNumber,
                  onChangeNumber: onChangeNumber,
                ),
              ),
            ),
            child: Text(tr.otpCodeNotArriving),
          ),
        ],
      ],
    );
  }
}

/// Seconds as m:ss, as the code screens show the wait.
String otpCountdown(int seconds) => '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
