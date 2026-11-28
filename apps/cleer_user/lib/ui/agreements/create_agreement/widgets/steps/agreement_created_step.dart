import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/agreements/create_agreement/models/agreement_type.dart';
import 'package:cleer/ui/agreements/create_agreement/view_model/create_agreement_view_model.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:cleer_ui/widgets/status_circle_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

class AgreementCreatedStep extends ConsumerWidget {
  const AgreementCreatedStep({super.key, required this.type});
  final AgreementType type;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;

    final state = ref.watch(createAgreementViewModelProvider(type));
    // final viewModel = ref.read(createAgreementViewModelProvider(type).notifier);

    final agreement = state.value!.agreement!;

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: Dimens.mobile.edgeInsetsScreenHorizontal,
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              Gap(Dimens.spacing.sp35),
              Align(
                alignment: .centerRight,
                child: IconButton(
                  style: IconButton.styleFrom(
                    padding: .zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    minimumSize: Size.zero,
                  ),
                  onPressed: () {
                    context.pop();
                  },
                  icon: PhosphorIcon(
                    PhosphorIconsBold.x,
                    color: context.color.blue200,
                  ),
                ),
              ),
              Gap(Dimens.spacing.sp84),
              StatusCircleIcon(type: .success),
              Gap(Dimens.spacing.sp48),
              Text(
                l10n.agreementCreated,
                style: context.typo.headlineSmall.copyWith(
                  color: context.color.background,
                ),
                textAlign: .center,
              ),
              Gap(Dimens.spacing.sp12),
              Text(
                // A buyer's offer goes to the seller to accept; a seller's request goes to the buyer to pay.
                type.isSend
                    ? tr.shareLinkWithSellerToAccept
                    : l10n.shareThisLinkWithThePersonPayingToAcceptTheAgreement,
                style: context.typo.bodyMedium.copyWith(
                  color: context.color.green050,
                ),
                textAlign: .center,
              ),
              Gap(Dimens.spacing.sp80),
              Text(
                l10n.agreementLink,
                style: context.typo.bodyMedium.copyWith(
                  fontWeight: AppFontWeights.regular,
                  color: context.color.green100,
                ),
              ),
              Gap(Dimens.spacing.sp4),
              Container(
                padding: .fromLTRB(
                  Dimens.padding.p12,
                  Dimens.padding.p8,
                  Dimens.padding.p8,
                  Dimens.padding.p7,
                ),
                decoration: BoxDecoration(
                  color: context.color.green950,
                  borderRadius: BorderRadius.circular(Dimens.radius.r12),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        state.value!.agreement!.shareLink,
                        style: context.typo.labelMedium.copyWith(
                          color: context.color.green050,
                        ),
                        overflow: .ellipsis,
                      ),
                    ),
                    Gap(Dimens.spacing.sp2),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: context.color.green100,
                        padding: .symmetric(
                          horizontal: Dimens.padding.p10,
                          vertical: Dimens.padding.p6,
                        ),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        minimumSize: .zero,
                      ),
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(
                            text: state.value!.agreement!.shareLink,
                          ),
                        );
                      },
                      child: Row(
                        mainAxisSize: .min,
                        children: [
                          PhosphorIcon(
                            PhosphorIconsFill.copySimple,
                            color: context.color.blue700,
                            size: Dimens.size.s16,
                          ),
                          Gap(Dimens.spacing.sp4),
                          Text(
                            l10n.copy,
                            style: context.typo.bodyMedium.copyWith(
                              color: context.color.blue700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ]),
          ),
        ),
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: Dimens.mobile.edgeInsetsScreenHorizontal.copyWith(
              bottom: MediaQuery.of(context).padding.bottom,
            ),
            child: Column(
              mainAxisAlignment: .end,
              children: [
                Gap(Dimens.spacing.sp30),
                PrimaryButton(
                  onPressed: () async {
                    await SharePlus.instance.share(
                      ShareParams(
                        text:
                            tr.hiIVeCreatedOurAgreement('${l10n.nairaSign}', '${NumberFormat('#,###.##').format(agreement.amount)}', '${state.value!.agreement!.shareLink}'),
                      ),
                    );
                  },
                  child: Text(l10n.shareLink),
                ),
                if (type == AgreementType.send)
                  OutlinedButton(
                    onPressed: () async {
                      final message = 'Please open this Cleer link to review and accept our agreement. ${agreement.shareLink}';
                      final url = Uri.https('wa.me', '/', {'text': message});
                      try {
                        if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
                      } catch (_) {
                        // Copy the message if this device cannot open WhatsApp.
                      }
                      await Clipboard.setData(ClipboardData(text: message));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Message copied. Paste it into WhatsApp to share.')),
                        );
                      }
                    },
                    child: const Text('Share on WhatsApp'),
                  ),
                Gap(Dimens.spacing.sp20),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
