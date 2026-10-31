import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'dart:ui' as ui;

import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/kyc/widgets/limit_gate.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

enum _Step { intro, enter, selfie, submitting, result }

/// Route: VerifyIdentityRoute (/profile/verify_id). NIN + selfie → tier NIN (₦1m account limit).
class VerifyIdentityScreen extends HookConsumerWidget {
  const VerifyIdentityScreen({super.key, this.redirectTo});
  final String? redirectTo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final step = useState(_Step.intro);
    final nin = useTextEditingController();
    final consent = useState(false);
    final idType = useState('NIN'); // v6: NIN (NIMC) or BVN (NIBSS), customer's choice
    final isBvn = idType.value == 'BVN';
    final selfie = useState<XFile?>(null);
    final result = useState<IdentityResult?>(null);
    final error = useState<String?>(null);
    useListenable(nin);
    final limit = ref.watch(accountLimitProvider);
    final user = ref.watch(userProfileProvider).value;

    Future<void> takeSelfie() async {
      final f = await ImagePicker().pickImage(source: ImageSource.camera, preferredCameraDevice: CameraDevice.front, maxWidth: 1080, imageQuality: 85);
      if (f != null) selfie.value = f;
    }

    Future<void> submit() async {
      if (selfie.value == null) return;
      step.value = _Step.submitting;
      error.value = null;
      try {
        final key = await ref.uploadProof(selfie.value!, folder: 'kyc', scope: 'selfie');
        final r = (await ref.read(kycRepositoryProvider).verifyIdentity(nin: nin.text, selfieKey: key, idType: idType.value)).getOrThrow();
        result.value = r;
        ref.invalidate(accountLimitProvider);
        ref.invalidate(userProfileProvider);
        step.value = _Step.result;
      } catch (e) {
        error.value = failureText(e);
        step.value = _Step.selfie;
      }
    }

    final verified = limit.value?.tier != null && limit.value!.tier != KycTier.phone;
    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(title: Text(tr.verifyYourId), backgroundColor: AppColors.surfaceMuted),
      body: SafeArea(
        child: switch (step.value) {
          _Step.intro => ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
              _Tiers(current: limit.value?.tier ?? KycTier.phone, used: limit.value?.used),
              const Gap(16),
              if (verified)
                _Info(icon: PhosphorIcons.sealCheck(PhosphorIconsStyle.fill), title: tr.idVerified, body: tr.yourLegalNameIsLockedTo('${user?.firstName ?? ''}', '${user?.lastName ?? ''}'))
              else ...[
                _Info(icon: PhosphorIcons.lockKey(PhosphorIconsStyle.duotone), title: tr.whyWeAsk, body: tr.nigerianLawRequiresUsToVerify),
                const Gap(16),
                FilledButton(onPressed: () => step.value = _Step.enter, child: Text(tr.startAbout2Minutes)),
              ],
              if (limit.value?.tier == KycTier.nin) ...[
                const Gap(12),
                OutlinedButton(onPressed: () => BusinessVerificationRoute().push(context), child: Text(tr.addYourBusinessCac20mLimit)),
              ],
            ]),
          _Step.enter => ListView(padding: const EdgeInsets.all(16), children: [
              _Progress(1),
              Text(tr.verifyWithNinOrBvn, style: context.typo.headlineSmall),
              Gap(6),
              Text(tr.useWhicheverYouPreferYourLegal('${isBvn ? 'NIBSS' : 'NIMC'}'), style: context.typo.bodyMedium.copyWith(color: context.color.grey800)),
              Gap(16),
              SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: 'NIN', label: Text(tr.idTypeNin), tooltip: tr.fromNimc),
                  ButtonSegment(value: 'BVN', label: Text(tr.idTypeBvn), tooltip: tr.fromYourBank),
                ],
                selected: {idType.value},
                showSelectedIcon: false,
                onSelectionChanged: (s) { idType.value = s.first; nin.clear(); consent.value = false; },
              ),
              const Gap(16),
              TextField(
                controller: nin, keyboardType: TextInputType.number, autofocus: true, maxLength: 11,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: isBvn ? tr.bankVerificationNumberBvn : tr.nationalIdentificationNumberNin, counterText: '',
                  helperText: isBvn ? tr.donTKnowItDial565 : tr.donTKnowItDial346,
                ),
                style: context.typo.titleLarge.copyWith(letterSpacing: 2),
              ),
              const Gap(12),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero, value: consent.value, onChanged: (v) => consent.value = v ?? false,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(tr.iAgreeThatCleerCanCheck('${isBvn ? 'BVN' : 'NIN'}', '${isBvn ? 'NIBSS' : 'NIMC'}'), style: context.typo.bodySmall),
              ),
              const Gap(12),
              FilledButton(onPressed: nin.text.length == 11 && consent.value ? () => step.value = _Step.selfie : null, child: Text(tr.continueText)),
            ]),
          _Step.selfie || _Step.submitting => ListView(padding: const EdgeInsets.all(16), children: [
              const _Progress(2),
              Text(tr.takeASelfie, style: context.typo.headlineSmall),
              const Gap(6),
              Text(tr.goodLightFaceTheCameraNo, style: context.typo.bodyMedium.copyWith(color: context.color.grey800)),
              const Gap(16),
              AspectRatio(
                aspectRatio: 1,
                child: InkWell(
                  onTap: step.value == _Step.submitting ? null : takeSelfie,
                  borderRadius: BorderRadius.circular(200),
                  child: Container(
                    decoration: BoxDecoration(shape: BoxShape.circle, color: context.color.grayComponent, border: Border.all(color: context.color.secondary, width: 3)),
                    clipBehavior: Clip.antiAlias,
                    child: selfie.value == null
                        ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [PhosphorIcon(PhosphorIcons.camera(PhosphorIconsStyle.duotone), size: 48), const Gap(8), Text(tr.tapToOpenCamera)]))
                        : Image(image: XFileImage(selfie.value!), fit: BoxFit.cover),
                  ),
                ),
              ),
              if (error.value != null) ...[const Gap(12), Text(error.value!, style: context.typo.bodySmall.copyWith(color: Theme.of(context).colorScheme.error))],
              const Gap(16),
              FilledButton(
                onPressed: selfie.value == null || step.value == _Step.submitting ? null : submit,
                child: step.value == _Step.submitting ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Text(tr.verify),
              ),
              if (selfie.value != null && step.value != _Step.submitting) TextButton(onPressed: takeSelfie, child: Text(tr.retake)),
            ]),
          _Step.result => _Result(
              r: result.value!,
              onRetry: () { selfie.value = null; step.value = (result.value!.reason == 'NIN_NOT_FOUND') ? _Step.enter : _Step.selfie; },
              onDone: () => redirectTo != null ? context.go(redirectTo!) : Navigator.of(context).pop(),
            ),
        },
      ),
    );
  }
}

class _Result extends StatelessWidget {
  const _Result({required this.r, required this.onRetry, required this.onDone});
  final IdentityResult r;
  final VoidCallback onRetry, onDone;
  @override
  Widget build(BuildContext context) {
    final ok = r.status == IdentityStatus.verified, review = r.status == IdentityStatus.manualReview;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(children: [
        const Spacer(),
        PhosphorIcon(ok ? PhosphorIcons.sealCheck(PhosphorIconsStyle.fill) : review ? PhosphorIcons.hourglass(PhosphorIconsStyle.duotone) : PhosphorIcons.warningCircle(PhosphorIconsStyle.duotone),
            size: 72, color: ok ? context.color.primary : review ? context.color.secondary : Theme.of(context).colorScheme.error),
        const Gap(16),
        Text(ok ? tr.youReVerified : review ? tr.weReReviewingIt : tr.notVerifiedYet, style: context.typo.headlineSmall, textAlign: TextAlign.center),
        const Gap(8),
        Text(
          ok ? tr.yourAccountLimitIsNow1('${r.legalFirstName}', '${r.legalLastName}')
              : review ? tr.aCleerAgentWillCheckYour : r.reasonText,
          textAlign: TextAlign.center, style: context.typo.bodyMedium.copyWith(color: context.color.grey800),
        ),
        if (!ok && !review && (r.attemptsLeft ?? 0) > 0) ...[const Gap(8), Text(tr.attemptLeftToday('${r.attemptsLeft}', '${r.attemptsLeft == 1 ? '' : 's'}'), style: context.typo.bodySmall)],
        const Spacer(),
        if (!ok && !review && (r.attemptsLeft ?? 0) > 0) SizedBox(width: double.infinity, child: FilledButton(onPressed: onRetry, child: Text(tr.tryAgain))),
        if (!ok && !review) TextButton(onPressed: () => HelpSupportRoute().push(context), child: Text(tr.contactSupport)),
        SizedBox(width: double.infinity, child: ok || review ? FilledButton(onPressed: onDone, child: Text(tr.done)) : OutlinedButton(onPressed: onDone, child: Text(tr.notNow))),
      ]),
    );
  }
}

class _Tiers extends StatelessWidget {
  const _Tiers({required this.current, this.used});
  final KycTier current;
  final double? used;
  @override
  Widget build(BuildContext context) => Material(
        color: context.color.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: context.color.outline)),
        child: Column(children: [
          for (final t in TierSpec.all)
            ListTile(
              onTap: t.tier == KycTier.business && current != KycTier.business ? () => BusinessVerificationRoute().push(context) : null,
              leading: PhosphorIcon(switch (t.tier) { KycTier.phone => PhosphorIcons.phone(PhosphorIconsStyle.fill), KycTier.nin => PhosphorIcons.identificationCard(PhosphorIconsStyle.fill), KycTier.business => PhosphorIcons.buildings(PhosphorIconsStyle.fill) },
                  color: t.tier.index <= current.index ? context.color.primary : context.color.secondary),
              title: Text(t.title, style: context.typo.titleSmall),
              subtitle: Text(t.tier == current ? tr.yourCurrentLevel('${used != null ? tr.used('${naira(used!)}') : ''}') : t.requirement),
              trailing: Text('${naira(t.limit).replaceAll(',000,000', 'm').replaceAll(',000', 'k')} limit', style: context.typo.labelLarge),
            ),
        ]),
      );
}

class _Info extends StatelessWidget {
  const _Info({required this.icon, required this.title, required this.body});
  final IconData icon;
  final String title, body;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: context.color.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: context.color.outline)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          PhosphorIcon(icon, color: context.color.secondary),
          const Gap(12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: context.typo.titleSmall), const Gap(4), Text(body, style: context.typo.bodySmall.copyWith(color: context.color.grey800))])),
        ]),
      );
}

class _Progress extends StatelessWidget {
  const _Progress(this.step);
  final int step;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: Row(children: [for (var i = 1; i <= 2; i++) Expanded(child: Container(height: 4, margin: const EdgeInsets.only(right: 6), decoration: BoxDecoration(borderRadius: BorderRadius.circular(2), color: i <= step ? context.color.secondary : context.color.grayComponent)))]),
      );
}

/// Renders an XFile on all platforms (web needs bytes).
class XFileImage extends ImageProvider<XFileImage> {
  const XFileImage(this.file);
  final XFile file;
  @override
  Future<XFileImage> obtainKey(ImageConfiguration configuration) async => this;
  @override
  ImageStreamCompleter loadImage(XFileImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: file.readAsBytes().then((b) => ui.ImmutableBuffer.fromUint8List(b)).then(decode), scale: 1);
}
