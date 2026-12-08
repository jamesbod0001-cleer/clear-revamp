import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/generated/assets.gen.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Who an invite link is from, as a signed-out visitor may see it (public lookup `referrer`,
/// amplify/functions/shared/referral-landing.ts): first name and last initial, trust score, completed deals. Null
/// when the code names nobody, and when the lookup can't be reached: the page then invites without naming anyone.
final referrerProvider = FutureProvider.autoDispose.family<Map<String, dynamic>?, String>((ref, code) async {
  final r = await runPublic(ref.read(growthRepositoryProvider), 'referrer', {'code': code});
  return r is Map && r['found'] == true ? Map<String, dynamic>.from(r) : null;
});

/// Referral-Landing: what someone sees when they open an invite link (cleerpayments.com/r/CODE) before they have an
/// account. Who invited them, how Cleer works in three lines, and the two ways on: create an account, or log in.
/// The code is remembered by the route, so the invite counts whichever way they sign up, in Nigeria or abroad.
class ReferralLandingScreen extends ConsumerWidget {
  const ReferralLandingScreen({super.key, required this.code});
  final String code;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final referrer = ref.watch(referrerProvider(code)).value;
    final name = '${referrer?['name'] ?? ''}'.trim();
    final first = name.split(' ').first;
    final trust = (referrer?['trust'] as num?)?.round();
    final completed = (referrer?['completed'] as num?)?.toInt() ?? 0;
    final initials = [for (final part in name.split(' ').take(2)) if (part.isNotEmpty) part.characters.first.toUpperCase()].join();

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Assets.icons.cleerPrimaryLogo.svg(height: 26, colorFilter: const ColorFilter.mode(AppColors.secondary, BlendMode.srcIn)),
                      ),
                      const Gap(28),
                      KitPageHead(
                        key: const Key('ref-land-head'),
                        icon: PhosphorIconsDuotone.gift,
                        title: first.isEmpty ? tr.refLandTitleAnon : tr.refLandTitle(first),
                        body: tr.refLandBody,
                        tileColor: AppColors.successLight,
                        iconColor: AppColors.success,
                      ),
                      const Gap(12),
                      if (name.isNotEmpty) ...[
                        KitCard(
                          key: const Key('ref-land-referrer'),
                          child: Row(
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                decoration: const BoxDecoration(color: AppColors.primaryBlueLight, shape: BoxShape.circle),
                                child: Center(child: Text(initials, style: context.typo.labelSmall.copyWith(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.secondary))),
                              ),
                              const Gap(10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.labelMedium.copyWith(fontSize: 14, height: 1.3, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                                        ),
                                        if (referrer?['verified'] == true) ...[
                                          const Gap(4),
                                          const PhosphorIcon(PhosphorIconsFill.sealCheck, key: Key('ref-land-verified'), size: 14, color: AppColors.green700),
                                        ],
                                      ],
                                    ),
                                    // Someone with no finished deals has no score to show yet.
                                    Text(
                                      trust != null && completed > 0 ? tr.refLandRecord('$trust', completed) : tr.newAccount,
                                      key: const Key('ref-land-record'),
                                      style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.3, fontWeight: FontWeight.w400, color: AppColors.grey600),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Gap(12),
                      ],
                      KitSteps(
                        heading: tr.howItWorks,
                        stepKeyPrefix: 'ref-land-step',
                        steps: [(tr.refLandStep1, ''), (tr.refLandStep2, ''), (tr.refLandStep3, '')],
                      ),
                      const Gap(12),
                      Text(tr.refLandFree, style: context.typo.bodySmall.copyWith(fontSize: 13, height: 1.5, fontWeight: FontWeight.w400, color: AppColors.grey600)),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
                  child: Column(
                    children: [
                      KeyedSubtree(
                        key: const Key('ref-land-create'),
                        child: KitPrimaryButton(label: tr.refLandCreate, onPressed: () => CreateAccountRoute().push<void>(context)),
                      ),
                      const Gap(8),
                      SizedBox(
                        height: 48,
                        width: double.infinity,
                        child: TextButton(
                          key: const Key('ref-land-login'),
                          onPressed: () => LoginRoute().push<void>(context),
                          child: Text(tr.refLandHaveAccount, style: context.typo.labelLarge.copyWith(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.brandDeep)),
                        ),
                      ),
                    ],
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
