import 'package:cleer/domain/providers/v6/v6_providers.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';

class SignupDeliverySelector extends StatelessWidget {
  const SignupDeliverySelector({
    super.key,
    required this.value,
    required this.emailReady,
    required this.smsReady,
    required this.whatsappReady,
    required this.onChanged,
  });
  final OtpChannel value;
  final bool emailReady, smsReady, whatsappReady;
  final ValueChanged<OtpChannel> onChanged;
  @override
  Widget build(BuildContext context) {
    Widget option(
      OtpChannel channel,
      String name,
      String description,
      bool ready,
      IconData icon,
    ) => Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: value == channel ? AppColors.successLight : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: value == channel ? AppColors.primary : AppColors.outline,
        ),
      ),
      child: RadioListTile<OtpChannel>(
        value: channel,
        enabled: ready,
        activeColor: AppColors.secondary,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        title: Row(
          children: [
            Icon(
              icon,
              size: 18,
              color: ready ? AppColors.secondary : AppColors.grey500,
            ),
            const SizedBox(width: 8),
            Text(name),
          ],
        ),
        subtitle: Text(
          ready ? description : tr.signupDeliveryUnavailable,
          style: const TextStyle(fontSize: 12, height: 1.4),
        ),
      ),
    );
    return RadioGroup<OtpChannel>(
      groupValue: value,
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr.signupChooseDelivery,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          option(
            OtpChannel.email,
            tr.email,
            tr.signupEmailDeliveryHint,
            emailReady,
            Icons.mail_outline_rounded,
          ),
          option(
            OtpChannel.whatsapp,
            'WhatsApp',
            tr.signupWhatsappDeliveryHint,
            whatsappReady,
            Icons.chat_bubble_outline_rounded,
          ),
          option(
            OtpChannel.sms,
            'SMS',
            tr.signupSmsDeliveryHint,
            smsReady,
            Icons.sms_outlined,
          ),
        ],
      ),
    );
  }
}
