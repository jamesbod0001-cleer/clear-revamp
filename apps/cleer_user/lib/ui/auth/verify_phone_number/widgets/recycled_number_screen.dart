import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/cleer_ui.dart';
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
        appBar: AppBar(title: Text(tr.recycledBarTitle), backgroundColor: AppColors.background),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
                      children: [
                        Text(tr.recycledTitle, style: context.typo.headlineSmall),
                        const Gap(8),
                        Text(
                          tr.recycledBody,
                          style: context.typo.bodyMedium.copyWith(height: 1.5, fontWeight: FontWeight.w400, color: AppColors.grey600),
                        ),
                        const Gap(16),
                        KitSteps(
                          heading: tr.recycledStepsHeading,
                          stepKeyPrefix: 'recycled-step',
                          steps: [
                            (tr.recycledStep1, tr.recycledStep1Body),
                            (tr.recycledStep2, tr.recycledStep2Body),
                            (tr.recycledStep3, tr.recycledStep3Body),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 6),
                    child: SizedBox(
                      height: 52,
                      child: FilledButton(
                        key: const Key('recycled-start-fresh'),
                        onPressed: () => Navigator.of(context).pop(true),
                        child: Text(tr.recycledStartFresh),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                    child: TextButton(
                      key: const Key('recycled-my-account'),
                      onPressed: () => Navigator.of(context).pop(false),
                      child: Text(tr.recycledMyAccount, style: const TextStyle(color: AppColors.brandDeep, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}
