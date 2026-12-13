import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';

/// Shown at sign-up when the code is right but the number is already the sign-in of another Cleer account.
/// Networks hand old numbers to new people, so the person here may be that number's new holder (they start fresh)
/// or the account's own owner who came to sign-up by mistake (they log in). Nothing about the other account is
/// shown: not its name, its deals or its money.
///
/// Pops with true for "start fresh" and false for "that was my account".
class RecycledNumberScreen extends StatelessWidget {
  const RecycledNumberScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Spacer(),
                    KitPageHead(icon: PhosphorIconsDuotone.simCard, title: tr.recycledTitle, body: tr.recycledBody),
                    const Gap(18),
                    KitSteps(
                      heading: tr.recycledStepsHeading,
                      stepKeyPrefix: 'recycled-step',
                      steps: [
                        (tr.recycledStep1, tr.recycledStep1Body),
                        (tr.recycledStep2, tr.recycledStep2Body),
                        (tr.recycledStep3, tr.recycledStep3Body),
                      ],
                    ),
                    const Spacer(),
                    KitPrimaryButton(key: const Key('recycled-start-fresh'), label: tr.recycledStartFresh, onPressed: () => Navigator.of(context).pop(true)),
                    SizedBox(
                      height: 48,
                      child: TextButton(
                        key: const Key('recycled-my-account'),
                        onPressed: () => Navigator.of(context).pop(false),
                        child: Text(tr.recycledMyAccount, style: const TextStyle(fontSize: 16, color: AppColors.brandDeep, fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}
