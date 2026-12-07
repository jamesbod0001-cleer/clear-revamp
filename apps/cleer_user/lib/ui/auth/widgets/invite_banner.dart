import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';

/// "X sent you a payment request. Finish signing up to review it."
class InviteBanner extends StatelessWidget {
  const InviteBanner({super.key, required this.from});

  final String? from;

  @override
  Widget build(BuildContext context) {
    final name = (from ?? '').trim();
    final initials = name.isEmpty ? '?' : name.split(RegExp(r'\s+')).take(2).map((w) => w[0].toUpperCase()).join();
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: context.color.infoLight,
        border: Border.all(color: context.color.blue200),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: context.color.secondary,
            child: Text(initials, style: context.typo.labelSmall.copyWith(color: context.color.white)),
          ),
          const Gap(10),
          Expanded(
            child: Text(
              tr.finishSigningUpToReviewIt(name.isEmpty ? tr.someone : name),
              style: context.typo.bodySmall.copyWith(color: context.color.blue900),
            ),
          ),
        ],
      ),
    );
  }
}
