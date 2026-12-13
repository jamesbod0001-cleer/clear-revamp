import 'package:cleer_core/config/app_config.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/routing/pending_route_provider.dart';
import 'package:cleer/ui/auth/registration_success/view_model/registration_success_view_model.dart';
import 'package:cleer/ui/auth/widgets/auth_responsive_layout.dart';
import 'package:cleer/ui/home/home/widgets/setup_checklist_card.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/generated/assets.gen.dart' as ui_assets;
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

/// Gaps 14 + 15 — personal welcome, setup checklist, and the invite that
/// brought the user here (pendingRouteProvider holds the /a/:shortCode link).
class RegistrationSuccessScreen extends HookConsumerWidget {
  const RegistrationSuccessScreen({super.key, this.referralCode});
  final String? referralCode; // from /create_account?ref=CODE or the r/ deep link

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // v5: one-time onboarding — referral attribution (server is idempotent). No fee-free first deal: Cleer never pays a fee.
    useEffect(() {
      final code = referralCode ?? ref.read(pendingReferralCodeProvider);
      runGrowth(ref.read(growthRepositoryProvider), 'onboard', {'referralCode': ?code})
          .then((_) => ref.read(pendingReferralCodeProvider.notifier).set(null))
          .catchError((_) => null);
      return null;
    }, const []);
    final user = ref.watch(userProfileProvider).value;
    final pending = ref.watch(pendingRouteProvider);
    final hasInvite = pending != null && pending.startsWith('/a/');

    return AuthResponsiveLayout(
      child: SafeArea(
        child: ListView(
          padding: Dimens.of(context).edgeInsetsScreenHorizontal.copyWith(top: 48, bottom: 24),
          children: [
            Center(
              child: Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: context.color.white,
                  border: Border.all(color: context.color.green700.withValues(alpha: .12), width: 2),
                ),
                child: Center(child: ui_assets.Assets.images.shield.image(width: 52)),
              ),
            ),
            const Gap(28),
            Text(tr.youReCleer(user?.firstName ?? ''),
                textAlign: TextAlign.center, style: context.typo.headlineSmall),
            const Gap(8),
            Text(tr.yourAccountIsSecuredPaymentsYou,
                textAlign: TextAlign.center, style: context.typo.bodyMedium.copyWith(color: context.color.grey600)),
            const Gap(24),
            if (hasInvite) ...[
              _InviteCard(path: pending, onReview: () {
                ref.read(pendingRouteProvider.notifier).consume();
                // Setup counts as finished from here: until it does, every page but this one is sent straight back.
                ref.read(registrationSuccessViewModelProvider.notifier).finish();
                context.go(pending);
              }),
              const Gap(16),
            ],
            const SetupChecklistCard(),
            const Gap(24),
            hasInvite
                ? TextButton(
                    onPressed: () => ref.read(registrationSuccessViewModelProvider.notifier).finish(),
                    child: Text(tr.exploreCleerFirst),
                  )
                : FilledButton(
                    
                    onPressed: () => ref.read(registrationSuccessViewModelProvider.notifier).finish(),
                    child: Text(tr.goToHome),
                  ),
          ],
        ),
      ),
    );
  }
}

class _InviteCard extends StatelessWidget {
  const _InviteCard({required this.path, required this.onReview});
  final String path;
  final VoidCallback onReview;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: HeroCard.decoration(radius: 16),
        child: OnMint(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr.waitingForYou, style: context.typo.bodySmall.copyWith(color: AppColors.onHeroSoft)),
          const Gap(4),
          Consumer(builder: (context, ref, _) {
            final who = ref.watch(_inviteFromProvider(path)).value;
            return Text(who == null ? tr.someoneSentYouAPaymentAgreement : tr.sentYouAPaymentAgreement(who), style: context.typo.titleMedium.copyWith(color: AppColors.onHero));
          }),
          const Gap(12),
          FilledButton(onPressed: onReview, child: Text(tr.reviewIt)),
        ])),
      );
}


/// Creator's first name for the pending /a/:code invite (public, non-sensitive).
final _inviteFromProvider = FutureProvider.autoDispose.family<String?, String>((ref, path) async {
  final r = await runPublic(ref.watch(growthRepositoryProvider), 'verifyLink', {'url': '${AppConfig.publicBaseUrl}$path'});
  return r?['status'] == 'GENUINE' ? r['creatorFirstName'] as String? : null;
});
