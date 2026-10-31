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
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// Route: BusinessVerificationRoute (/profile/verify_business). Requires NIN tier.
/// 1 type → 2 number + CAC lookup → 3 role + certificate → 4 status. Approval raises the limit to ₦20m.
class BusinessVerificationScreen extends HookConsumerWidget {
  const BusinessVerificationScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final step = useState(1);
    final type = useState('BN');
    final number = useTextEditingController();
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
      r.fold((v) { if (!v.found) { error.value = 'No CAC record for ${type.value} ${number.text}. Check the number on your certificate.'; } else { lookup.value = v; step.value = 3; } }, (f) => error.value = failureText(f));
    }

    Future<void> pickDoc() async {
      final res = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'], allowMultiple: true, withData: true);
      if (res != null) docs.value = [...docs.value, ...res.files.map((f) => f.xFile)];
    }

    Future<void> submit() async {
      busy.value = true; error.value = null;
      try {
        final keys = <String>[];
        for (final d in docs.value) { keys.add(await ref.uploadProof(d, folder: 'kyb', scope: 'cac')); }
        final r = (await ref.read(kycRepositoryProvider).submitBusiness(type: type.value, number: number.text, role: role.value!, documentKeys: keys)).getOrThrow();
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
            Text('What kind of business?', style: context.typo.titleMedium),
            const Gap(10),
            for (final t in const [['BN', 'Business name', 'Sole proprietor or partnership · BN number'], ['RC', 'Limited company', 'Ltd, LLC or PLC · RC number']])
              Card(
                margin: const EdgeInsets.only(bottom: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: type.value == t[0] ? context.color.secondary : context.color.outline, width: type.value == t[0] ? 2 : 1)),
                child: RadioListTile<String>(value: t[0], groupValue: type.value, onChanged: (v) => type.value = v!, title: Text(t[1]), subtitle: Text(t[2])),
              ),
            if (latest?.status == BusinessStatus.rejected) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Last submission was not approved: ${latest!.reviewNote ?? 'documents unclear'}', style: context.typo.bodySmall.copyWith(color: Theme.of(context).colorScheme.error))),
            const Gap(12),
            FilledButton(onPressed: () => step.value = 2, child: const Text('Continue')),
          ]),
        2 => ListView(padding: const EdgeInsets.all(16), children: [
            Text(isBn ? 'BN number' : 'RC number', style: context.typo.headlineSmall),
            const Gap(6),
            Text('It’s on your CAC certificate. We look it up on the CAC register.', style: context.typo.bodyMedium.copyWith(color: context.color.grey800)),
            const Gap(16),
            TextField(controller: number, autofocus: true, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(8)],
                decoration: InputDecoration(prefixText: '${type.value} ', labelText: isBn ? 'BN number' : 'RC number')),
            if (error.value != null) ...[const Gap(10), Text(error.value!, style: context.typo.bodySmall.copyWith(color: Theme.of(context).colorScheme.error))],
            const Gap(16),
            FilledButton(onPressed: number.text.length >= 4 && !busy.value ? doLookup : null, child: busy.value ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Find my business')),
          ]),
        3 => ListView(padding: const EdgeInsets.all(16), children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: context.color.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: context.color.outline)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Registered name', style: context.typo.bodySmall), Text(lookup.value?.registeredName ?? '', style: context.typo.titleMedium),
                const Gap(8), Text('${type.value} ${number.text} · ${lookup.value?.registryStatus ?? ''}', style: context.typo.bodySmall),
                if (lookup.value?.nameOnRecord == false) ...[const Gap(8), Text('Your name wasn’t found among the ${isBn ? 'proprietors' : 'directors'}. We’ll review your documents manually.', style: context.typo.bodySmall.copyWith(color: context.color.secondary))],
              ]),
            ),
            const Gap(16),
            Text('Your role', style: context.typo.titleSmall),
            const Gap(8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final r in isBn ? ['Proprietor', 'Partner'] : ['Director', 'Shareholder'])
                ChoiceChip(label: Text(r), selected: role.value == r.toLowerCase(), onSelected: (_) => role.value = r.toLowerCase()),
            ]),
            const Gap(16),
            Text('CAC certificate', style: context.typo.titleSmall),
            const Gap(8),
            for (final d in docs.value) ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.description_outlined), title: Text(d.name), trailing: IconButton(icon: const Icon(Icons.close), onPressed: () => docs.value = [...docs.value]..remove(d))),
            OutlinedButton.icon(onPressed: pickDoc, icon: PhosphorIcon(PhosphorIcons.upload(PhosphorIconsStyle.bold)), label: const Text('Upload PDF or photo')),
            if (error.value != null) ...[const Gap(10), Text(error.value!, style: context.typo.bodySmall.copyWith(color: Theme.of(context).colorScheme.error))],
            const Gap(16),
            FilledButton(onPressed: role.value != null && docs.value.isNotEmpty && !busy.value ? submit : null, child: busy.value ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Submit for review')),
          ]),
        _ => _Status(info: submitted.value, approved: false),
      };
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),
      appBar: AppBar(
        title: const Text('Business verification'),
        backgroundColor: const Color(0xFFF6F7F9),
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
        decoration: BoxDecoration(color: context.color.secondary, borderRadius: BorderRadius.circular(20)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          PhosphorIcon(PhosphorIcons.buildings(PhosphorIconsStyle.duotone), size: 34, color: context.color.white),
          const Gap(10),
          Text('Sell as a registered business', style: context.typo.titleLarge.copyWith(color: context.color.white)),
          const Gap(6),
          Text('Show a “Registered business” badge on your storefront and links, raise your account limit to ₦20m and receive payouts to a business account.',
              style: context.typo.bodySmall.copyWith(color: context.color.white)),
        ]),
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
          PhosphorIcon(approved ? PhosphorIcons.buildings(PhosphorIconsStyle.fill) : PhosphorIcons.hourglass(PhosphorIconsStyle.duotone), size: 72, color: approved ? context.color.primary : context.color.secondary),
          const Gap(16),
          Text(approved ? 'Business verified' : 'Under review', style: context.typo.headlineSmall),
          const Gap(8),
          Text(approved ? 'Your “Registered business” badge is live on your storefront and payment links. Account limit: ₦20m.'
              : 'Our compliance team is checking ${info?.registeredName ?? 'your documents'} against the CAC register. This usually takes 1 working day.',
              textAlign: TextAlign.center, style: context.typo.bodyMedium.copyWith(color: context.color.grey800)),
          const Spacer(),
          SizedBox(width: double.infinity, child: FilledButton(onPressed: () => approved ? StorefrontRoute().push(context) : Navigator.of(context).pop(), child: Text(approved ? 'View my storefront' : 'Done'))),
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
          PhosphorIcon(PhosphorIcons.identificationCard(PhosphorIconsStyle.duotone), size: 56, color: context.color.secondary),
          const Gap(12),
          Text('Verify your NIN first', style: context.typo.titleLarge),
          const Gap(6),
          Text('We match your legal name with the CAC record.', style: context.typo.bodyMedium, textAlign: TextAlign.center),
          const Gap(20),
          FilledButton(onPressed: onTap, child: const Text('Verify NIN')),
        ]),
      );
}
