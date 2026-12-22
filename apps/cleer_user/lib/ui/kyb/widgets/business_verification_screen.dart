import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

/// The role values the server accepts for each registration type. Only the chip label is translated.
List<String> businessRoleKeys(String type) => type == 'BN' ? const ['proprietor', 'partner'] : const ['director', 'shareholder'];
String businessRoleLabel(String key) => switch (key) {
      'proprietor' => tr.proprietor,
      'partner' => tr.partner,
      'director' => tr.director,
      _ => tr.shareholder,
    };

/// Route: BusinessVerificationRoute (/profile/verify_business). Requires NIN tier.
/// 1 type → 2 number + CAC lookup → 3 role + certificate → 4 status. Approval raises the limit to ₦20m.
class BusinessVerificationScreen extends HookConsumerWidget {
  const BusinessVerificationScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final step = useState(1);
    final type = useState('BN');
    final number = useTextEditingController();
    final businessName = useTextEditingController();
    useListenable(businessName);
    final tin = useTextEditingController();
    final role = useState<String?>(null);
    final lookup = useState<BusinessLookup?>(null);
    final docs = useState<List<XFile>>([]);
    final busy = useState(false);
    final error = useState<String?>(null);
    final submitted = useState<BusinessVerificationInfo?>(null);
    useListenable(number);
    final limit = ref.watch(accountLimitProvider).value;
    final user = ref.watch(userProfileProvider).value;
    final existing = useFuture(useMemoized(() async => user == null ? <BusinessVerificationInfo>[] : (await ref.read(kycRepositoryProvider).myBusinessVerifications(user.id)).getOrElse((_) => []), [user?.id]));

    final latest = submitted.value ?? (existing.data?.isNotEmpty == true ? existing.data!.first : null);
    final needsNin = limit != null && limit.tier == KycTier.phone;
    final isBn = type.value == 'BN';

    Future<void> doLookup() async {
      busy.value = true; error.value = null;
      final r = await ref.read(kycRepositoryProvider).lookupBusiness(type: type.value, number: number.text);
      busy.value = false;
      r.fold((v) { if (!v.found) { error.value = tr.noCacRecordForCheckThe('${type.value}', '${number.text}'); } else { lookup.value = v; step.value = 3; } }, (f) => error.value = failureText(f));
    }

    Future<void> pickDoc() async {
      final res = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png']);
      docs.value = [...docs.value, ...res.map((f) => f.xFile)];
    }

    Future<void> submit() async {
      busy.value = true; error.value = null;
      try {
        final keys = <String>[];
        for (final d in docs.value) { keys.add(await ref.uploadProof(d, folder: 'kyb', scope: 'cac')); }
        final r = (await ref.read(kycRepositoryProvider).submitBusiness(type: type.value, number: number.text, role: role.value!, businessName: businessName.text.trim(), documentKeys: keys, tin: tin.text.trim().isEmpty ? null : tin.text.trim())).getOrThrow();
        submitted.value = r;
        step.value = 4;
      } catch (e) {
        error.value = failureText(e);
      } finally {
        busy.value = false;
      }
    }

    Widget body;
    if (needsNin) {
      body = _Blocker(onTap: () => VerifyIdentityRoute().push(context));
    } else if (limit?.tier == KycTier.business || (latest != null && step.value != 4 && latest.status != BusinessStatus.rejected)) {
      body = _Status(info: latest, approved: limit?.tier == KycTier.business);
    } else {
      body = switch (step.value) {
        1 => ListView(padding: const EdgeInsets.all(16), children: [
            _Hero(),
            const Gap(16),
            Text(tr.whatKindOfBusiness, style: context.typo.titleMedium),
            Gap(10),
            for (final t in [['BN', tr.businessName, tr.soleProprietorOrPartnershipBnNumber], ['RC', tr.limitedCompany, tr.ltdLlcOrPlcRcNumber]])
              Card(
                margin: const EdgeInsets.only(bottom: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: type.value == t[0] ? AppColors.brandDeep : context.color.outline, width: type.value == t[0] ? 2 : 1)),
                child: RadioListTile<String>(value: t[0], groupValue: type.value, onChanged: (v) { type.value = v!; role.value = null; }, title: Text(t[1]), subtitle: Text(t[2])),
              ),
            if (latest?.status == BusinessStatus.rejected) Padding(padding: const EdgeInsets.only(top: 8), child: Text(tr.lastSubmissionWasNotApproved('${latest!.reviewNote ?? tr.documentsUnclear}'), style: context.typo.bodySmall.copyWith(color: Theme.of(context).colorScheme.error))),
            const Gap(12),
            FilledButton(onPressed: () => step.value = 2, child: Text(tr.continueText)),
          ]),
        2 => ListView(padding: const EdgeInsets.all(16), children: [
            Text(isBn ? tr.bnNumber : tr.rcNumber, style: context.typo.headlineSmall),
            const Gap(6),
            Text(tr.itSOnYourCacCertificate, style: context.typo.bodyMedium.copyWith(color: context.color.grey800)),
            const Gap(16),
            TextField(controller: number, autofocus: true, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(8)],
                decoration: InputDecoration(prefixText: '${type.value} ', labelText: isBn ? tr.bnNumber : tr.rcNumber)),
            if (error.value != null) ...[const Gap(10), Text(error.value!, style: context.typo.bodySmall.copyWith(color: Theme.of(context).colorScheme.error))],
            const Gap(16),
            FilledButton(onPressed: number.text.length >= 4 && !busy.value ? doLookup : null, child: busy.value ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: AppColors.brandDeep, strokeWidth: 2)) : Text(tr.findMyBusiness)),
          ]),
        3 => ListView(padding: const EdgeInsets.all(16), children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: context.color.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: context.color.outline)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr.registeredName, style: context.typo.bodySmall), Text(lookup.value?.registeredName ?? '', style: context.typo.titleMedium),
                const Gap(8), Text('${type.value} ${number.text} · ${lookup.value?.registryStatus ?? ''}', style: context.typo.bodySmall),
                if (lookup.value?.nameOnRecord == false) ...[const Gap(8), Text(tr.yourNameWasnTFoundAmong('${isBn ? 'proprietors' : 'directors'}'), style: context.typo.bodySmall.copyWith(color: context.color.secondary))],
              ]),
            ),
            const Gap(16),
            TextField(controller: businessName, enabled: !busy.value,
                decoration: InputDecoration(labelText: tr.registeredName)),
            const Gap(16),
            // Prototype v2: "Tax ID (TIN) · optional".
            TextField(key: const ValueKey('kyb-tin'), controller: tin, enabled: !busy.value, keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9-]')), LengthLimitingTextInputFormatter(14)],
                decoration: InputDecoration(labelText: tr.pfxKybTin, hintText: '12345678-0001')),
            const Gap(16),
            Text(tr.yourRole, style: context.typo.titleSmall),
            const Gap(8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final r in businessRoleKeys(type.value))
                ChoiceChip(label: Text(businessRoleLabel(r)), selected: role.value == r, onSelected: (_) => role.value = r),
            ]),
            const Gap(16),
            Text(tr.cacCertificate, style: context.typo.titleSmall),
            const Gap(8),
            for (final d in docs.value) ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.description_outlined), title: Text(d.name), trailing: IconButton(icon: const Icon(Icons.close), onPressed: () => docs.value = [...docs.value]..remove(d))),
            OutlinedButton.icon(onPressed: pickDoc, icon: PhosphorIcon(PhosphorIconsBold.upload), label: Text(tr.uploadPdfOrPhoto)),
            if (error.value != null) ...[const Gap(10), Text(error.value!, style: context.typo.bodySmall.copyWith(color: Theme.of(context).colorScheme.error))],
            const Gap(16),
            FilledButton(onPressed: role.value != null && businessName.text.trim().length >= 2 && docs.value.isNotEmpty && !busy.value ? submit : null, child: busy.value ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: AppColors.brandDeep, strokeWidth: 2)) : Text(tr.submitForReview)),
          ]),
        _ => _Status(info: submitted.value, approved: false),
      };
    }

    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(
        title: Text(tr.businessVerification),
        backgroundColor: AppColors.surfaceMuted,
        leading: step.value > 1 && step.value < 4 ? BackButton(onPressed: () => step.value -= 1) : null,
      ),
      body: SafeArea(child: body),
    );
  }
}

class _Hero extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(20),
        decoration: HeroCard.decoration(radius: 20),
        child: OnMint(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          PhosphorIcon(PhosphorIconsDuotone.buildings, size: 34, color: AppColors.onHero),
          const Gap(10),
          Text(tr.sellAsARegisteredBusiness, style: context.typo.titleLarge.copyWith(color: AppColors.onHero)),
          const Gap(6),
          Text(tr.showARegisteredBusinessBadgeOn(naira(CleerRules.limitBusiness)),
              style: context.typo.bodySmall.copyWith(color: AppColors.onHeroSoft)),
        ])),
      );
}

class _Status extends StatelessWidget {
  const _Status({required this.info, required this.approved});
  final BusinessVerificationInfo? info;
  final bool approved;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(children: [
          const Spacer(),
          PhosphorIcon(approved ? PhosphorIconsFill.buildings : PhosphorIconsDuotone.hourglass, size: 72, color: approved ? AppColors.brandDeep : context.color.secondary),
          const Gap(16),
          Text(approved ? tr.businessVerified : tr.underReview, style: context.typo.headlineSmall),
          const Gap(8),
          Text(approved ? tr.yourRegisteredBusinessBadgeIsLive(naira(CleerRules.limitBusiness))
              : tr.ourComplianceTeamIsCheckingAgainst('${info?.registeredName ?? tr.yourDocuments}'),
              textAlign: TextAlign.center, style: context.typo.bodyMedium.copyWith(color: context.color.grey800)),
          const Spacer(),
          SizedBox(width: double.infinity, child: FilledButton(onPressed: () => approved ? StorefrontRoute().push(context) : Navigator.of(context).pop(), child: Text(approved ? tr.viewMyStorefront : tr.done))),
        ]),
      );
}

class _Blocker extends StatelessWidget {
  const _Blocker({required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          PhosphorIcon(PhosphorIconsDuotone.identificationCard, size: 56, color: context.color.secondary),
          const Gap(12),
          Text(tr.verifyYourNinFirst, style: context.typo.titleLarge),
          const Gap(6),
          Text(tr.weMatchYourLegalNameWith, style: context.typo.bodyMedium, textAlign: TextAlign.center),
          const Gap(20),
          FilledButton(onPressed: onTap, child: Text(tr.verifyNin)),
        ]),
      );
}
