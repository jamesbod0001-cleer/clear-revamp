import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/core/widgets/dead_end.dart';
import 'package:cleer/ui/agreements/accept_agreement/view_model/accept_agreement_view_model.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/core/widgets/request_failure_view.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show runPublic;
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/config/app_config.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';

final riderPodEligibilityProvider = FutureProvider.autoDispose
    .family<bool, String>((ref, shortCode) async {
  final result = await runPublic(
    ref.watch(growthRepositoryProvider),
    'verifyLink',
    {'url': '${AppConfig.publicBaseUrl}/pod/${shortCode.toUpperCase()}'},
  );
  return result is Map && result['status'] == 'GENUINE';
});

class RiderEscrowConfirmationScreen extends ConsumerWidget {
  const RiderEscrowConfirmationScreen({super.key, required this.shortCode});

  final String shortCode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final eligibility = ref.watch(riderPodEligibilityProvider(shortCode));
    if (eligibility.isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator(color: AppColors.brandDeep)));
    }
    if (eligibility.hasError) {
      return Scaffold(
        body: SafeArea(
          child: RequestFailureView(
            error: eligibility.error!,
            onRetry: () => ref.invalidate(riderPodEligibilityProvider(shortCode)),
            wayOut: true,
          ),
        ),
      );
    }
    if (eligibility.value != true) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(l10n.linkNoLongerActive, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Text(tr.itMayHaveBeenUsedAlready, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.45, color: AppColors.grey700)),
                const SizedBox(height: 16),
                DeadEndAction(label: l10n.verifyADifferentLink, filled: true, onPressed: () => const VerifyLinkRoute().push(context)),
                const SizedBox(height: 6),
                const GoToCleerButton(),
              ]),
            ),
          ),
        ),
      );
    }

    final state = ref.watch(acceptAgreementViewModelProvider(shortCode));

    if (state.isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator(color: AppColors.brandDeep)));
    }
    if (state.hasError) {
      return Scaffold(
        body: SafeArea(
          child: RequestFailureView(
            error: state.error!,
            onRetry:
                () => ref.invalidate(acceptAgreementViewModelProvider(shortCode)),
            wayOut: true,
          ),
        ),
      );
    }

    final preview = state.value?.agreementPreview;
    if (preview == null) {
      return const Scaffold(body: SizedBox.shrink());
    }

    final locale = Localizations.localeOf(context).toString();
    final amount = NumberFormat.simpleCurrency(
      name: preview.currency,
      locale: locale,
    ).format(preview.amount);
    final paymentUrl = '${AppConfig.appBaseUrl}/pod/${shortCode.toUpperCase()}';

    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    l10n.riderEscrowConfirmation,
                    style: Theme.of(context).textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${l10n.orderNumber(shortCode)}${preview.isInvitee && preview.description.isNotEmpty ? ' · ${preview.description}' : ''}',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      children: [
                        if (preview.isInvitee) ...[
                          Text(
                            l10n.fundsSecured,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 16),
                          QrImageView(
                            data: paymentUrl,
                            size: 220,
                            backgroundColor: Colors.white,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            l10n.scanRidersCleerQr,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            amount,
                            style: Theme.of(context).textTheme.headlineMedium,
                          ),
                        ] else
                          Text(
                            l10n.fundsSecured,
                            textAlign: TextAlign.center,
                          ),
                      ],
                    ),
                  ),
                  if (preview.isInvitee) ...[
                    const SizedBox(height: 12),
                    Text(
                      l10n.neverGiveRiderCash,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
