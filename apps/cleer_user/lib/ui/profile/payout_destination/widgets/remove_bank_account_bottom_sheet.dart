import 'package:cleer/ui/common/money_move_gate.dart';
import 'package:cleer/ui/common/payout_move_secret.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_core/models/payout_destination/payout_destination.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:cleer_ui/widgets/status_circle_icon.dart';
import 'package:cleer/ui/profile/payout_destination/view_model/payout_destination_view_model.dart';
import 'package:cleer/ui/profile/payout_destination/widgets/payout_destination_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:listen_it/listen_it.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/ui/agreements/create_agreement/widgets/linked_bank_accounts_bottom_sheet.dart';

class RemoveBankAccountBottomSheet extends HookConsumerWidget {
  const RemoveBankAccountBottomSheet({
    super.key,
    required this.payoutDestination,
  });
  final PayoutDestination payoutDestination;

  static Future<void> show(
    BuildContext context,
    PayoutDestination payoutDestination,
  ) => CustomBottomSheet.show<void>(
    context: context,
    scrollable: true,
    isDismissible: true,
    child: RemoveBankAccountBottomSheet(payoutDestination: payoutDestination),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;

    ref.watch(payoutDestinationViewModelProvider);
    final viewModel = ref.read(payoutDestinationViewModelProvider.notifier);

    final deletePayoutDestinationCommand =
        viewModel.deletePayoutDestinationCommand;
    // Set when the server kept the account because open deals still pay into it.
    final inUse = useState<PayoutAccountInUse?>(null);
    final error = useState<String?>(null);

    useEffect(() {
      deletePayoutDestinationCommand.clearErrors();
      deletePayoutDestinationCommand.value = null;
      return null;
    }, []);

    useEffect(() {
      final sub = deletePayoutDestinationCommand.listen((
        PayoutDestination? payoutDestination,
        _,
      ) {
        if (payoutDestination != null) {
          if (context.mounted) {
            context.pop();
          }
        }
      });
      void onError() {
        final e = deletePayoutDestinationCommand.errors.value?.error;
        if (e == null) return;
        if (e is PayoutAccountInUse) {
          inUse.value = e;
          error.value = null;
        } else {
          error.value = failureText(e);
        }
      }
      deletePayoutDestinationCommand.errors.addListener(onError);
      return () {
        sub.cancel();
        deletePayoutDestinationCommand.errors.removeListener(onError);
      };
    }, [deletePayoutDestinationCommand]);

    Future<void> moveDealsAndRemove() async {
      final to = await LinkedBankAccountsBottomSheet.show(context);
      if (to == null || !context.mounted) return;
      if (to.accountNumber == payoutDestination.accountNumber && to.bankCode == payoutDestination.bankCode) {
        error.value = l10n.removeAccountPickAnother;
        return;
      }
      error.value = null;
      if (!await confirmMoneyMove(context, ref, reason: tr.moneyCheckBankReason)) return;
      // Moving the deals sends their money to another account: the server wants the PIN or password for that.
      if (!context.mounted) return;
      final secret = await askPayoutMoveSecret(context);
      if (secret == null) return;
      deletePayoutDestinationCommand.run((account: payoutDestination, moveTo: to, secret: secret));
    }

    final blocked = inUse.value;
    return Stack(
      children: [
        Column(
          mainAxisSize: .min,
          children: [
            StatusCircleIcon(type: blocked == null ? .error : .warning),
            Gap(Dimens.spacing.sp48),
            Text(
              blocked == null ? '${l10n.removeBankAccount}?' : l10n.removeAccountInUseTitle,
              style: context.typo.headlineSmall,
              textAlign: .center,
            ),
            Gap(Dimens.spacing.sp12),
            Text(
              blocked == null
                  ? l10n.thisWillRemoveThisBankAccountsAsYourPayoutDestination
                  : l10n.removeAccountInUseBody(blocked.openDeals, naira(blocked.amount)),
              style: context.typo.bodyMedium.copyWith(
                color: context.color.grey600,
              ),
              textAlign: .center,
            ),
            Gap(Dimens.spacing.sp12),
            PayoutDestinationCard(
              payoutDestination: payoutDestination,
              showRemove: false,
            ),
            if (error.value != null) ...[
              Gap(Dimens.spacing.sp12),
              Text(error.value!, textAlign: .center, style: context.typo.bodyMedium.copyWith(color: context.color.error)),
            ],
            Gap(Dimens.spacing.sp24),
            if (blocked == null)
              PrimaryButton.error(
                // Removing a payout bank changes where money goes: a shared phone asks again first.
                onPressed: () async {
                  if (!await confirmMoneyMove(context, ref, reason: tr.moneyCheckBankReason)) return;
                  deletePayoutDestinationCommand.run((account: payoutDestination, moveTo: null, secret: null));
                },
                child: Text(l10n.removeAccount),
              )
            else
              PrimaryButton(
                onPressed: moveDealsAndRemove,
                child: Text(l10n.removeAccountMoveDeals),
              ),
            Gap(Dimens.spacing.sp12),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: blocked == null ? context.color.error : context.color.grey800),
              onPressed: () => context.pop(),
              child: Text(blocked == null ? l10n.cancel : l10n.removeAccountKeepIt),
            ),
            Gap(Dimens.spacing.sp20),
          ],
        ),
        ValueListenableBuilder(
          valueListenable: deletePayoutDestinationCommand.isRunning,
          builder: (BuildContext context, bool isRunning, Widget? child) {
            if (isRunning) {
              return Positioned.fill(
                child: Material(
                  color: context.color.background,
                  child: Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
                ),
              );
            }
            return const SizedBox.shrink();
          },
        ),
      ],
    );
  }
}
