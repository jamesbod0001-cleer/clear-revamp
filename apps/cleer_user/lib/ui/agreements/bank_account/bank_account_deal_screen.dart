import 'package:cleer/domain/providers/api/live_sync_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText, runGrowth;
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/common/pickers.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider, sendClientWriteForResult, amplifyAPIProvider;
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer_core/data/nigerian_banks.dart' show NgBank;
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

/// Prototype "Send Funds" to a bank account (rb1–rb2). The buyer names the account; the server checks the name and
/// flags a low-trust, new-user or own account. Like every deal a buyer makes, the account holder accepts first (on
/// Cleer, with this account in this name; they may still have to join) and the buyer pays after that. So this screen
/// creates the deal and hands the buyer the link to send; it never goes to payment.
class BankAccountDealScreen extends ConsumerStatefulWidget {
  const BankAccountDealScreen({super.key, this.initialAmount, this.initialDescription});

  /// What the buyer already typed in the create steps before choosing a bank account.
  final String? initialAmount;
  final String? initialDescription;

  @override
  ConsumerState<BankAccountDealScreen> createState() => _BankAccountDealScreenState();
}

class _BankAccountDealScreenState extends ConsumerState<BankAccountDealScreen> {
  late final _amount = TextEditingController(text: widget.initialAmount);
  final _account = TextEditingController();
  late final _description = TextEditingController(text: widget.initialDescription);
  NgBank? _bank;
  Map<String, dynamic>? _lookup;
  bool _looking = false;
  bool _creating = false;
  bool _review = false;
  /// Goods or a service: decides what "done" means (delivery checked, or work approved).
  bool _goods = true;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _account.dispose();
    _description.dispose();
    super.dispose();
  }

  double get _amountValue => double.tryParse(_amount.text.trim()) ?? 0;

  Future<void> _lookupAccount() async {
    final bank = _bank;
    if (bank?.code == null || _account.text.trim().length != 10) return;
    setState(() {
      _looking = true;
      _lookup = null;
      _error = null;
    });
    try {
      final account = _account.text.trim();
      final r = Map<String, dynamic>.from(await runGrowth(ref.read(growthRepositoryProvider), 'bankRecipientLookup', {'accountNumber': account, 'bankCode': bank!.code}));
      if (!mounted || account != _account.text.trim() || bank.code != _bank?.code) return;
      setState(() => _lookup = r);
    } catch (e) {
      if (mounted) setState(() => _error = failureText(e));
    } finally {
      if (mounted) setState(() => _looking = false);
    }
  }

  Future<void> _create() async {
    final name = _lookup?['accountName'] as String?;
    setState(() {
      _creating = true;
      _error = null;
    });
    try {
      final result = await sendClientWriteForResult(ref.read(amplifyAPIProvider), 'createAgreement', {
        'agreement': {
          'initiatorRole': 'SENDER',
          'amount': _amountValue,
          'disbursementType': 'ONE_TIME',
          'category': _goods ? 'physical_goods' : 'service_work',
          'description': _description.text.trim(),
          'recipientAccountNumber': _account.text.trim(),
          'recipientBankCode': _bank!.code,
          'payoutLocked': true,
          'expectedRecipientName': name,
        },
        'options': <String, dynamic>{},
        'milestones': <Map<String, dynamic>>[],
      });
      // The new deal joins the home and deals lists now, not when the server's push arrives.
      dealTouched('${result['id']}');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.bankDealCreatedToast(name ?? ''))));
      AgreementDetailsRoute(id: result['id'] as String).go(context);
    } catch (e) {
      if (mounted) setState(() => _error = failureText(e));
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final money = NumberFormat('#,##0.##');
    final ownAccount = _lookup?['ownAccount'] == true;
    final accountName = _lookup?['accountName'] as String?;
    final alert = _lookup?['alert'] as String? ?? 'NONE';
    // The same floor as any deal one person starts with another: below it the bank charge can swallow the payout.
    final tooSmall = _amountValue > 0 && _amountValue < CleerRules.minDealAmount;
    final canContinue = _amountValue >= CleerRules.minDealAmount && accountName != null && !ownAccount && !_looking && !_creating;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.bankDealTitle)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: _review ? _reviewChildren(context, l10n, money, accountName!) : [
            CustomTextFormField(labelText: l10n.bankDealAmount, controller: _amount, textInputType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {})),
            if (tooSmall) ...[
              const Gap(6),
              Text(tr.minimumAmountLine('₦${money.format(CleerRules.minDealAmount)}'), key: const Key('bankDealMinimum'), style: context.typo.bodySmall.copyWith(color: AppColors.error)),
            ],
            const Gap(20),
            Text(l10n.bankDealRecipientDetails, style: context.typo.titleSmall),
            const Gap(8),
            CustomTextFormField(labelText: l10n.bankDealAccountNumber, hintText: l10n.bankDealAccountHint, controller: _account, textInputType: TextInputType.number, maxLength: 10, onChanged: (_) => setState(() => _lookup = null)),
            const Gap(8),
            OutlinedButton(
              onPressed: () async {
                final picked = await showBankPicker(context, ref);
                if (picked != null) {
                  setState(() {
                    if (picked.code != _bank?.code) _lookup = null;
                    _bank = picked;
                  });
                }
              },
              child: Text(_bank?.name ?? l10n.bankDealSelectBank),
            ),
            const Gap(8),
            OutlinedButton(
              onPressed: _looking || _bank?.code == null || _account.text.trim().length != 10 ? null : _lookupAccount,
              child: _looking ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(color: AppColors.brandDeep, strokeWidth: 2)) : Text(l10n.bankDealSelectBankHint),
            ),
            if (_error != null) ...[const Gap(12), Text(_error!, style: TextStyle(color: context.color.error))],
            if (accountName != null) ...[
              const Gap(16),
              Text(l10n.bankDealAccountName, style: context.typo.bodySmall),
              Text(accountName, style: context.typo.titleSmall),
            ],
            if (ownAccount) ...[
              const Gap(12),
              _AlertBox(title: l10n.bankDealOwnAccountTitle, body: l10n.bankDealOwnAccountBody),
            ] else if (alert == 'LOW_TRUST') ...[
              const Gap(12),
              _AlertBox(title: l10n.bankDealLowTrustTitle, body: l10n.bankDealLowTrustBody),
            ] else if (alert == 'NEW_USER') ...[
              const Gap(12),
              _AlertBox(title: l10n.bankDealNewUserTitle, body: l10n.bankDealNewUserBody(accountName ?? '')),
            ],
            const Gap(24),
            PrimaryButton(
              onPressed: canContinue ? () => setState(() => _review = true) : null,
              child: Text(l10n.bankDealContinueReview),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _reviewChildren(BuildContext context, AppLocalizations l10n, NumberFormat money, String accountName) => [
        Text(l10n.bankDealReviewTitle, style: context.typo.titleMedium),
        const Gap(12),
        _Row(l10n.bankDealAmountHeld, '₦${money.format(_amountValue)}'),
        _Row(l10n.bankDealAccountName, accountName),
        _Row(l10n.bankDealBank, _bank?.name ?? ''),
        _Row(l10n.bankDealAccount, _account.text.trim()),
        const Gap(6),
        Text(l10n.category, style: context.typo.bodySmall),
        const Gap(6),
        Wrap(spacing: 8, children: [
          ChoiceChip(label: Text(l10n.bankDealGoods), selected: _goods, onSelected: (_) => setState(() => _goods = true)),
          ChoiceChip(label: Text(tr.bankDealService), selected: !_goods, onSelected: (_) => setState(() => _goods = false)),
        ]),
        const Gap(12),
        CustomTextFormField(labelText: l10n.bankDealDescription, hintText: l10n.bankDealDescriptionHint, controller: _description, onChanged: (_) => setState(() {})),
        const Gap(12),
        Text(_goods ? l10n.bankDealHeldBody : tr.bankDealHeldServiceBody, style: context.typo.bodySmall),
        const Gap(6),
        Text(tr.bankDealNextSteps(accountName), style: context.typo.bodySmall),
        if (_error != null) ...[const Gap(12), Text(_error!, style: TextStyle(color: context.color.error))],
        const Gap(24),
        PrimaryButton(
          onPressed: _description.text.trim().isEmpty || _creating ? null : _create,
          child: Text(_creating ? '…' : tr.bankDealCreateButton),
        ),
        TextButton(onPressed: _creating ? null : () => setState(() => _review = false), child: Text(l10n.back)),
      ];
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value);
  final String label, value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(label, style: context.typo.bodySmall),
          Flexible(child: Text(value, textAlign: TextAlign.end, style: context.typo.bodyMedium)),
        ]),
      );
}

class _AlertBox extends StatelessWidget {
  const _AlertBox({required this.title, required this.body});
  final String title, body;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AppColors.amberTint, borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.warning)),
          const SizedBox(height: 3),
          Text(body, style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.warning)),
        ]),
      );
}
