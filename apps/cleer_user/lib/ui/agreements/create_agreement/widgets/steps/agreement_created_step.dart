import 'package:cleer/ui/core/widgets/share_text.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/cleer_core.dart' show Agreement;
import 'package:cleer/ui/agreements/create_agreement/models/agreement_type.dart';
import 'package:cleer/ui/agreements/create_agreement/view_model/create_agreement_view_model.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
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
import 'package:url_launcher/url_launcher.dart';

class AgreementCreatedStep extends ConsumerWidget {
  const AgreementCreatedStep({super.key, required this.type});
  final AgreementType type;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;

    final state = ref.watch(createAgreementViewModelProvider(type));

    final agreement = state.value!.agreement!;
    // A Send funds deal to a phone number: WhatsApp opens straight to that chat. From Find a product it is a reply
    // in the chat the buyer already started with the shop.
    final invitedPhone = RegExp(r'^\+234\d{10}$').hasMatch(state.value!.formData.invitedPhone) ? state.value!.formData.invitedPhone : null;
    final shopReply = ref.read(createAgreementViewModelProvider(type).notifier).prefill != null;

    Future<void> shareOnWhatsApp() async {
      final message = agreementShareText(type, agreement, shopReply: shopReply);
      final url = Uri.https('wa.me', invitedPhone == null ? '/' : '/${invitedPhone.substring(1)}', {'text': message});
      try {
        if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
      } catch (_) {
        // Copy the message if this device cannot open WhatsApp.
      }
      await Clipboard.setData(ClipboardData(text: message));
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.waMessageCopied)));
      }
    }

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: Dimens.mobile.edgeInsetsScreenHorizontal,
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              Gap(Dimens.spacing.sp24),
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
                  icon: const PhosphorIcon(PhosphorIconsBold.x, color: AppColors.grey700),
                ),
              ),
              Gap(Dimens.spacing.sp48),
              const Center(child: StatusCircleIcon(type: .success)),
              Gap(Dimens.spacing.sp24),
              Text(
                tr.linkReadyTitle,
                style: context.typo.headlineSmall.copyWith(color: AppColors.secondary),
                textAlign: .center,
              ),
              Gap(Dimens.spacing.sp8),
              Text(
                // A buyer's deal goes to the seller to accept; a seller's request goes to the buyer to pay.
                type.isSend ? tr.shareLinkWithSellerToAccept : tr.sendLinkToBuyerToPay,
                style: context.typo.bodyMedium.copyWith(color: AppColors.grey700),
                textAlign: .center,
              ),
              Gap(Dimens.spacing.sp32),
              Container(
                padding: const EdgeInsets.only(left: 14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(Dimens.radius.r12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        agreement.shareLink,
                        style: context.typo.labelMedium.copyWith(color: AppColors.grey1000),
                        overflow: .ellipsis,
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('copyDealLink'),
                      tooltip: l10n.copyLink,
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: agreement.shareLink));
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.linkCopied)));
                        }
                      },
                      icon: const PhosphorIcon(PhosphorIconsRegular.copySimple, size: 20, color: AppColors.brandDeep),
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
                PrimaryButton(onPressed: shareOnWhatsApp, child: Text(tr.shareOnWhatsApp)),
                Gap(Dimens.spacing.sp8),
                OutlinedButton(
                  onPressed: () async {
                    await shareText(context, agreementShareText(type, agreement, shopReply: shopReply));
                  },
                  child: Text(tr.shareAnotherWay),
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

/// The message sent with the link. Send funds: the receiver is the seller, who accepts first; the buyer pays after.
/// It names the item when the description is a short one, so a seller who gets a link from a stranger can see it is a
/// real order for something they sell. [shopReply]: a reply in a chat the buyer already started from Find a product.
/// Request funds: the receiver is the buyer, who pays into escrow.
String agreementShareText(AgreementType type, Agreement agreement, {bool shopReply = false}) {
  final amount = '₦${NumberFormat('#,##0.##').format(agreement.amount)}';
  if (!type.isSend) return tr.shareRequestFunds(amount, agreement.shareLink);
  final item = agreement.description.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (item.length < 2 || item.length > 100) return tr.shareSendFunds(amount, agreement.shareLink);
  return shopReply ? tr.shareSendFundsShopReply(item, amount, agreement.shareLink) : tr.shareSendFundsItem(item, amount, agreement.shareLink);
}
