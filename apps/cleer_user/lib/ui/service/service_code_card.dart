import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_svc.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText, runGrowth;
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Whether [agreement] is a paid one-off service whose customer [userId] can show a service code (Svc-6). The server
/// checks the same, and more, before it gives a code.
bool showsServiceCode(Agreement agreement, String? userId) =>
    userId != null &&
    (agreement.senderId ?? agreement.sender?.id) == userId &&
    agreement.category == AgreementCategory.servicesWork &&
    agreement.disbursementType == DisbursementType.oneTime &&
    agreement.currency == 'NGN' &&
    agreement.status == AgreementStatus.inProgress &&
    !agreement.shipmentBooked;

/// Svc-6 · the customer's side: their 4-digit service code, given to the seller when they are happy with the work.
/// It is fetched only when they tap Show, and only they are ever sent it (growth-action serviceCode).
class ServiceCodeCard extends HookConsumerWidget {
  const ServiceCodeCard({super.key, required this.agreementId, required this.sellerName});
  final String agreementId;
  final String sellerName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guest = ref.watch(guestModeProvider);
    final code = useState<String?>(null);
    final loading = useState(false);
    final error = useState<String?>(null);

    Future<void> show() async {
      if (guest) {
        code.value = SvcSamples.serviceCode;
        return;
      }
      loading.value = true;
      error.value = null;
      try {
        final r = await runGrowth(ref.read(growthRepositoryProvider), 'serviceCode', {'agreementId': agreementId});
        code.value = '${(r as Map)['code']}';
      } catch (e) {
        if (context.mounted) error.value = failureText(e);
      } finally {
        if (context.mounted) loading.value = false;
      }
    }

    return KitCard(
      key: const Key('service-code-card'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const KitIconBox(PhosphorIconsFill.lockKey, size: 36),
          const Gap(12),
          Expanded(child: Text(tr.svcYourCodeTitle, style: context.typo.titleSmall.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000))),
        ]),
        const Gap(8),
        Text(tr.svcYourCodeHow(sellerName), style: context.typo.bodySmall.copyWith(color: AppColors.grey700, height: 1.4)),
        const Gap(10),
        if (code.value != null)
          Text(code.value!,
              key: const Key('service-code-value'),
              textAlign: TextAlign.center,
              style: context.typo.headlineMedium.copyWith(fontWeight: FontWeight.w800, letterSpacing: 14, color: AppColors.brandDeep))
        else
          OutlinedButton(
            key: const Key('service-code-show'),
            onPressed: loading.value ? null : show,
            child: Text(tr.svcShowMyCode),
          ),
        if (error.value != null) ...[
          const Gap(8),
          KitBanner(tone: KitTone.bad, text: error.value!),
        ],
      ]),
    );
  }
}
