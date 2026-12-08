import 'package:cleer/ui/auth/auth_state.dart';
import 'dart:ui' as ui;

import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/domain/providers/v6/v6_providers.dart'
    show abroadSignupProvider;
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/auth/widgets/signup_step_header.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/kyc/widgets/limit_gate.dart';
import 'package:cleer/ui/kyc/widgets/pick_selfie.dart'
    if (dart.library.js_interop) 'package:cleer/ui/kyc/widgets/pick_selfie_web.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/widgets/buttons/app_back_button.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:cleer/ui/kyc/kyc_text.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

enum _Step { intro, enter, selfie, submitting, found, blocked }

enum _Block { dup, noMatch, notMe, review, other }

/// NIN or BVN + selfie → tier NIN. Used as sign-up step 4 (/signup/verify_id)
/// and from Profile (/profile/verify_id).
class VerifyIdentityScreen extends HookConsumerWidget {
  const VerifyIdentityScreen({
    super.key,
    this.redirectTo,
    this.signup = false,
    this.initialResult,
  });

  final String? redirectTo;
  final bool signup;

  /// Lets screenshots and tests open the screen on a result without the backend.
  final IdentityResult? initialResult;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final result = useState<IdentityResult?>(initialResult);
    final step = useState(
      initialResult != null
          ? (initialResult!.status == IdentityStatus.verified
                ? _Step.found
                : _Step.blocked)
          : signup
          ? _Step.enter
          : _Step.intro,
    );
    final block = useState(
      initialResult == null ? null : _blockFor(initialResult!),
    );
    final nin = useTextEditingController();
    final consent = useState(false);
    final idType = useState('NIN');
    final isBvn = idType.value == 'BVN';
    final idName = isBvn ? tr.idTypeBvn : tr.idTypeNin;
    final source = isBvn ? 'NIBSS' : 'NIMC';
    final selfie = useState<Uint8List?>(null);
    final preparing = useState(false);
    final uploadedSelfieKey = useState<String?>(null);
    final error = useState<String?>(null);
    useListenable(nin);
    final limit = ref.watch(accountLimitProvider);
    final user = ref.watch(userProfileProvider).value;
    final verified =
        limit.value?.tier != null && limit.value!.tier != KycTier.phone;

    void done() {
      if (signup) {
        final abroad = ref.read(abroadSignupProvider);
        if (abroad != null) {
          BankCheckRoute(redirectTo: redirectTo).go(context);
        } else {
          CreatePasswordRoute(
            phoneNumber: user?.phoneNumber ?? '',
            redirectTo: redirectTo,
          ).go(context);
        }
      } else if (redirectTo != null) {
        context.go(redirectTo!);
      } else {
        Navigator.of(context).pop();
      }
    }

    Future<void> takeSelfie({bool upload = false}) async {
      if (preparing.value || step.value == _Step.submitting) return;
      preparing.value = true;
      error.value = null;
      try {
        final prepared = await pickSelfie(upload: upload);
        if (prepared == null) return;
        if (context.mounted) {
          uploadedSelfieKey.value = null;
          selfie.value = prepared;
        }
      } catch (_) {
        if (context.mounted) {
          selfie.value = null;
          uploadedSelfieKey.value = null;
          error.value = tr.selfieReadFailed;
        }
      } finally {
        if (context.mounted) preparing.value = false;
      }
    }

    Future<void> submit() async {
      final jpeg = selfie.value;
      if (jpeg == null || preparing.value || step.value == _Step.submitting)
        return;
      step.value = _Step.submitting;
      error.value = null;
      var uploaded = false;
      try {
        final key =
            uploadedSelfieKey.value ??
            await ref.uploadProof(
              XFile.fromData(jpeg, name: 'selfie.jpg', mimeType: 'image/jpeg'),
              folder: 'kyc',
              scope: 'selfie',
            );
        if (!context.mounted) return;
        uploadedSelfieKey.value = key;
        uploaded = true;
        final r =
            (await ref
                    .read(kycRepositoryProvider)
                    .verifyIdentity(
                      nin: nin.text,
                      selfieKey: key,
                      idType: idType.value,
                    ))
                .getOrThrow();
        if (!context.mounted) return;
        result.value = r;
        ref.invalidate(accountLimitProvider);
        ref.invalidate(userProfileProvider);
        if (r.status == IdentityStatus.verified) {
          step.value = _Step.found;
        } else {
          block.value = _blockFor(r);
          step.value = _Step.blocked;
        }
      } catch (e) {
        if (!context.mounted) return;
        error.value = uploaded ? failureText(e) : tr.selfieUploadFailed;
        step.value = _Step.selfie;
      }
    }

    void reEnter() {
      nin.clear();
      consent.value = false;
      selfie.value = null;
      uploadedSelfieKey.value = null;
      step.value = _Step.enter;
    }

    final header = signup
        ? SignupStepHeader(
            step: 3,
            onBack: step.value == _Step.enter || step.value == _Step.intro
                ? () {
                    final phone =
                        ref
                            .read(authUseCaseProvider)
                            .value
                            ?.currentUserAuthIdentity
                            ?.phoneNumber ??
                        '';
                    CreatePasswordRoute(
                      phoneNumber: phone,
                      redirectTo: redirectTo,
                    ).go(context);
                  }
                : reEnter,
          )
        : Row(
            children: [
              AppBackButton(
                onPressed:
                    step.value == _Step.enter || step.value == _Step.intro
                    ? null
                    : reEnter,
              ),
            ],
          );

    final body = switch (step.value) {
      _Step.intro => _Intro(
        limit: limit.value,
        verified: verified,
        user: user,
        onStart: () => step.value = _Step.enter,
      ),
      _Step.enter => _Enter(
        idName: idName,
        source: source,
        isBvn: isBvn,
        nin: nin,
        consent: consent.value,
        phone:
            ref
                    .watch(authUseCaseProvider)
                    .value
                    ?.currentUserAuthIdentity
                    ?.isPhoneVerified ==
                true
            ? user?.phoneNumber
            : null,
        onIdType: (v) {
          idType.value = v;
          nin.clear();
          consent.value = false;
        },
        onConsent: (v) => consent.value = v,
        onContinue: nin.text.length == 11 && consent.value
            ? () => step.value = _Step.selfie
            : null,
      ),
      _Step.selfie || _Step.submitting => _Selfie(
        idName: idName,
        selfie: selfie.value,
        busy: preparing.value || step.value == _Step.submitting,
        error: error.value,
        onTake: takeSelfie,
        onUpload: kIsWeb ? () => takeSelfie(upload: true) : null,
        onSubmit: selfie.value == null ? null : submit,
      ),
      _Step.found => _Found(
        r: result.value!,
        idName: idName,
        source: source,
        nin: nin.text,
        phone: user?.phoneNumber,
        onYes: done,
        onNotMe: () {
          block.value = _Block.notMe;
          step.value = _Step.blocked;
        },
      ),
      _Step.blocked => _Blocked(
        kind: block.value ?? _Block.other,
        r: result.value,
        idName: idName,
        onReEnter: reEnter,
        onRetrySelfie: () {
          selfie.value = null;
          uploadedSelfieKey.value = null;
          step.value = _Step.selfie;
        },
        onContinue: done,
        onLogin: () async {
          await ref.read(authUseCaseProvider.notifier).signOut();
          if (context.mounted) LoginRoute().go(context);
        },
        onSupport: () => HelpSupportRoute().push(context),
      ),
    };

    return Scaffold(
      backgroundColor: context.color.background,
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(18, context.isMobile ? 16 : 56, 18, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              header,
              const Gap(20),
              Expanded(child: body),
              if (signup &&
                  !verified &&
                  ref.read(abroadSignupProvider) == null &&
                  step.value != _Step.submitting)
                TextButton(
                  onPressed: () => CreatePasswordRoute(
                    phoneNumber: user?.phoneNumber ?? '',
                    redirectTo: redirectTo,
                  ).go(context),
                  child: Text(tr.kycVerifyLater),
                ),
              if (signup) const Gap(12),
            ],
          ),
        ),
      ),
    );
  }
}

_Block _blockFor(IdentityResult r) => switch (r.status) {
  IdentityStatus.manualReview => _Block.review,
  _ => switch (r.reason) {
    'NIN_IN_USE' || 'BVN_IN_USE' || 'IDENTITY_IN_USE' => _Block.dup,
    'FACE_MISMATCH' ||
    'LIVENESS_FAILED' ||
    'FACE_NOT_DETECTED' ||
    'MULTIPLE_FACES' => _Block.noMatch,
    'NIN_NOT_FOUND' || 'BVN_NOT_FOUND' => _Block.notMe,
    _ => _Block.other,
  },
};

String _fmtPhone(String? e164) {
  if (e164 == null) return '';
  final d = e164.replaceAll(RegExp(r'\D'), '');
  if (d.startsWith('234') && d.length == 13) {
    return '+234 ${d.substring(3, 6)} ${d.substring(6, 9)} ${d.substring(9)}';
  }
  return e164;
}

class _Title extends StatelessWidget {
  const _Title(this.title, this.sub);
  final String title, sub;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: context.typo.headlineSmall),
      const Gap(8),
      Text(
        sub,
        style: context.typo.bodyMedium.copyWith(
          color: context.color.grey600,
          fontWeight: FontWeight.w400,
        ),
      ),
    ],
  );
}

class _Enter extends StatelessWidget {
  const _Enter({
    required this.idName,
    required this.source,
    required this.isBvn,
    required this.nin,
    required this.consent,
    required this.phone,
    required this.onIdType,
    required this.onConsent,
    required this.onContinue,
  });
  final String idName, source;
  final bool isBvn, consent;
  final TextEditingController nin;
  final String? phone;
  final ValueChanged<String> onIdType;
  final ValueChanged<bool> onConsent;
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context) {
    final why = [
      (
        PhosphorIconsFill.shieldCheck,
        tr.oneRealPersonPerAccount,
        tr.stopsFakeNamesBurnerAccounts,
      ),
      (
        PhosphorIconsFill.bank,
        tr.payoutsAlwaysReachYou,
        tr.yourBankNameMustMatchYourIdName(idName),
      ),
      (
        PhosphorIconsFill.scales,
        tr.requiredByCbn,
        tr.nigerianFintechsMustVerifyEveryAccount,
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              _Title(
                tr.verifyYourIdentity,
                tr.enterYour11DigitNinOrBvn(source),
              ),
              const Gap(16),
              if (phone != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: context.color.successLight,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        PhosphorIcon(
                          PhosphorIconsFill.checkCircle,
                          size: 14,
                          color: context.color.success,
                        ),
                        const Gap(6),
                        Text(
                          tr.phoneVerifiedPill(_fmtPhone(phone)),
                          style: context.typo.labelSmall.copyWith(
                            color: context.color.success,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              const Gap(16),
              _IdTypeSwitch(isBvn: isBvn, onChanged: onIdType),
              const Gap(16),
              Text(
                isBvn
                    ? tr.bankVerificationNumberBvn
                    : tr.nationalIdentificationNumberNin,
                style: context.typo.labelMedium.copyWith(
                  color: context.color.grey800,
                ),
              ),
              const Gap(6),
              TextField(
                controller: nin,
                autofocus: true,
                keyboardType: TextInputType.number,
                maxLength: 11,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  hintText: '000 0000 0000',
                  counterText: '',
                ),
                style: context.typo.titleMedium.copyWith(letterSpacing: 2),
              ),
              const Gap(6),
              Text(
                isBvn ? tr.donTKnowItDial565 : tr.donTKnowItDial346,
                style: context.typo.bodySmall.copyWith(
                  color: context.color.grey500,
                ),
              ),
              const Gap(12),
              InkWell(
                onTap: () => onConsent(!consent),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PhosphorIcon(
                      consent
                          ? PhosphorIconsFill.checkSquare
                          : PhosphorIconsRegular.square,
                      size: 20,
                      color: consent
                          ? context.color.secondary
                          : context.color.grey500,
                    ),
                    const Gap(10),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text:
                                  '${tr.iAgreeThatCleerCanCheck(idName, source)} ',
                            ),
                            TextSpan(
                              text: tr.privacy,
                              style: TextStyle(
                                color: AppColors.brandDeep,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        style: context.typo.bodySmall.copyWith(
                          color: context.color.grey800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Gap(16),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: context.color.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: context.color.outline),
                ),
                child: Column(
                  children: [
                    for (final (i, w) in why.indexed)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          border: i == 0
                              ? null
                              : Border(
                                  top: BorderSide(
                                    color: context.color.grayComponent,
                                  ),
                                ),
                        ),
                        child: Row(
                          children: [
                            PhosphorIcon(
                              w.$1,
                              size: 20,
                              color: context.color.green700,
                            ),
                            const Gap(10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(w.$2, style: context.typo.labelMedium),
                                  Text(
                                    w.$3,
                                    style: context.typo.bodySmall.copyWith(
                                      color: context.color.grey600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const Gap(16),
            ],
          ),
        ),
        PrimaryButton(onPressed: onContinue, child: Text(tr.verifyId(idName))),
        if (onContinue == null) ...[
          const Gap(6),
          Center(
            child: Text(
              tr.enterYour11DigitsAndTick,
              style: context.typo.bodySmall.copyWith(
                color: context.color.grey500,
              ),
            ),
          ),
        ],
        const Gap(14),
      ],
    );
  }
}

class _IdTypeSwitch extends StatelessWidget {
  const _IdTypeSwitch({required this.isBvn, required this.onChanged});
  final bool isBvn;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) {
    Widget opt(String key, String title, String sub) {
      final on = (key == 'BVN') == isBvn;
      return Expanded(
        child: GestureDetector(
          onTap: () => onChanged(key),
          child: Container(
            height: 40,
            decoration: BoxDecoration(
              color: on ? context.color.white : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
              boxShadow: on
                  ? [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: .08),
                        blurRadius: 2,
                        offset: const Offset(0, 1),
                      ),
                    ]
                  : null,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  title,
                  style: context.typo.labelMedium.copyWith(
                    color: on ? context.color.secondary : context.color.grey600,
                  ),
                ),
                Text(
                  sub,
                  style: context.typo.labelSmall.copyWith(
                    fontSize: 10,
                    color: context.color.grey600,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: context.color.grayComponent,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          opt('NIN', tr.idTypeNin, tr.fromNimc),
          const Gap(4),
          opt('BVN', tr.idTypeBvn, tr.fromYourBank),
        ],
      ),
    );
  }
}

class _Selfie extends StatelessWidget {
  const _Selfie({
    required this.idName,
    required this.selfie,
    required this.busy,
    required this.error,
    required this.onTake,
    this.onUpload,
    required this.onSubmit,
  });
  final String idName;
  final Uint8List? selfie;
  final bool busy;
  final String? error;
  final VoidCallback onTake;
  final VoidCallback? onUpload;
  final VoidCallback? onSubmit;

  @override
  Widget build(BuildContext context) {
    final ring = busy
        ? context.color.primaryBlue
        : selfie != null
        ? context.color.green700
        : context.color.grey800;
    return CustomScrollView(
      slivers: [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Title(tr.quickSelfie, tr.weCompareItWithYourIdPhoto(idName)),
              const Gap(16),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.brandTint,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.light_mode_outlined,
                        color: context.color.primaryBlue,
                      ),
                      const Gap(10),
                      Expanded(
                        child: Text(
                          selfie == null
                              ? tr.selfieCaptureGuide
                              : tr.selfieReviewGuide,
                          style: context.typo.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Gap(20),
              Center(
                child: InkWell(
                  onTap: busy ? null : onTake,
                  borderRadius: BorderRadius.circular(24),
                  child: Container(
                    width: 190,
                    height: 210,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      color: AppColors.brandTint,
                      border: Border.all(color: ring, width: 4),
                    ),
                    child: selfie == null
                        ? Center(
                            child: PhosphorIcon(
                              PhosphorIconsDuotone.userFocus,
                              size: 64,
                              color: context.color.blue300,
                            ),
                          )
                        : Image.memory(selfie!, fit: BoxFit.contain),
                  ),
                ),
              ),
              const Gap(14),
              Center(
                child: Text(
                  error ??
                      (busy
                          ? tr.holdStillCheckingItsReallyYou
                          : selfie != null
                          ? tr.selfieReadyToCheck
                          : tr.selfieCameraHint),
                  textAlign: TextAlign.center,
                  style: context.typo.labelMedium.copyWith(
                    color: error != null
                        ? context.color.error
                        : context.color.grey800,
                  ),
                ),
              ),
              const Gap(16),
              const Spacer(),
              if (selfie == null)
                PrimaryButton(
                  onPressed: busy ? null : onTake,
                  child: Text(tr.takeSelfie),
                )
              else
                PrimaryButton(
                  onPressed: busy ? null : onSubmit,
                  child: busy
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(color: AppColors.brandDeep, strokeWidth: 2),
                        )
                      : Text(error == null ? tr.checkItsReallyMe : tr.tryAgain),
                ),
              if (selfie != null && !busy)
                Center(
                  child: TextButton(onPressed: onTake, child: Text(tr.retake)),
                ),
              if (onUpload != null && !busy) ...[
                Center(
                  child: TextButton(
                    onPressed: onUpload,
                    child: Text(tr.uploadAPhotoInstead),
                  ),
                ),
                Center(
                  child: Text(
                    tr.selfieUploadHint,
                    textAlign: TextAlign.center,
                    style: context.typo.bodySmall.copyWith(
                      color: context.color.grey500,
                    ),
                  ),
                ),
              ],
              const Gap(20),
            ],
          ),
        ),
      ],
    );
  }
}

class _Found extends StatelessWidget {
  const _Found({
    required this.r,
    required this.idName,
    required this.source,
    required this.nin,
    required this.phone,
    required this.onYes,
    required this.onNotMe,
  });
  final IdentityResult r;
  final String idName, source, nin;
  final String? phone;
  final VoidCallback onYes, onNotMe;

  @override
  Widget build(BuildContext context) {
    final name = '${r.legalFirstName ?? ''} ${r.legalLastName ?? ''}'
        .trim()
        .toUpperCase();
    final initials = name
        .split(' ')
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w[0])
        .join();
    final last3 = nin.length >= 3 ? nin.substring(nin.length - 3) : nin;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Title(tr.isThisYou, tr.weFoundThisRecordWith(source)),
        const Gap(16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: HeroCard.decoration(radius: 18),
          child: Row(
            children: [
              Container(
                width: 64,
                height: 76,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: context.color.white,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  initials,
                  style: context.typo.titleLarge.copyWith(
                    color: context.color.secondary,
                  ),
                ),
              ),
              const Gap(14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr.legalNameLabel,
                      style: context.typo.labelSmall.copyWith(
                        color: AppColors.onHeroSoft,
                        letterSpacing: .6,
                      ),
                    ),
                    const Gap(3),
                    Text(
                      name,
                      style: context.typo.titleMedium.copyWith(
                        color: AppColors.onHero,
                      ),
                    ),
                    const Gap(3),
                    Row(
                      children: [
                        PhosphorIcon(
                          PhosphorIconsFill.sealCheck,
                          size: 12,
                          color: AppColors.onHero,
                        ),
                        const Gap(4),
                        Expanded(
                          child: Text(
                            tr.idMatchedTo(idName, last3, _fmtPhone(phone)),
                            style: context.typo.bodySmall.copyWith(
                              color: AppColors.onHeroSoft,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Gap(12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.cFFFBF6EF,
            border: Border.all(color: AppColors.warningLight),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PhosphorIcon(
                PhosphorIconsFill.lockKey,
                size: 16,
                color: context.color.warning,
              ),
              const Gap(10),
              Expanded(
                child: Text(
                  tr.thisBecomesYourNameOnCleer,
                  style: context.typo.bodySmall.copyWith(
                    color: context.color.warning,
                  ),
                ),
              ),
            ],
          ),
        ),
        const Spacer(),
        PrimaryButton(onPressed: onYes, child: Text(tr.yesThatsMe)),
        Center(
          child: TextButton(
            onPressed: onNotMe,
            child: Text(
              tr.thisIsntMe,
              style: context.typo.titleSmall.copyWith(
                color: AppColors.brandDeep,
              ),
            ),
          ),
        ),
        const Gap(12),
      ],
    );
  }
}

class _Blocked extends StatelessWidget {
  const _Blocked({
    required this.kind,
    required this.r,
    required this.idName,
    required this.onReEnter,
    required this.onRetrySelfie,
    required this.onContinue,
    required this.onLogin,
    required this.onSupport,
  });
  final _Block kind;
  final IdentityResult? r;
  final String idName;
  final VoidCallback onReEnter, onRetrySelfie, onContinue, onLogin, onSupport;

  @override
  Widget build(BuildContext context) {
    final c = context.color;
    final verified = r?.status == IdentityStatus.verified;
    final (
      icon,
      bg,
      fg,
      title,
      body,
      primary,
      onPrimary,
      secondary,
      onSecondary,
    ) = switch (kind) {
      _Block.dup => (
        PhosphorIconsFill.userSwitch,
        AppColors.brandTint,
        c.secondary,
        tr.thisIdAlreadyHasAnAccount(idName),
        tr.onePersonOneCleerAccount,
        tr.logInInstead,
        onLogin,
        tr.iChangedMyNumber,
        onSupport,
      ),
      _Block.noMatch => (
        PhosphorIconsFill.xCircle,
        c.errorLight,
        c.error,
        tr.idSelfieNoMatchTitle,
        switch (r?.reason) {
          'MULTIPLE_FACES' => tr.kycSelfieMultipleFaces,
          'FACE_NOT_DETECTED' => tr.kycSelfieNoFace,
          'LIVENESS_FAILED' => tr.kycSelfieLiveness,
          _ => tr.idSelfieNoMatchBody,
        },
        tr.tryAgain,
        onRetrySelfie,
        tr.contactSupport,
        onSupport,
      ),
      // Once the ID is verified the name is set; entering the number again only returns the same record.
      _Block.notMe when verified => (
        PhosphorIconsFill.warningOctagon,
        c.errorLight,
        c.error,
        tr.letsCheckThatId(idName),
        tr.idAlreadyVerifiedReportIt(idName),
        tr.reportAProblem,
        onSupport,
        tr.continueText,
        onContinue,
      ),
      _Block.notMe => (
        PhosphorIconsFill.warningOctagon,
        c.errorLight,
        c.error,
        tr.letsCheckThatId(idName),
        r?.reason == 'NIN_NOT_FOUND'
            ? tr.kycNinNotFoundRetry
            : tr.ifThisIsntYourRecord(idName),
        tr.reEnterId(idName),
        onReEnter,
        tr.reportAProblem,
        onSupport,
      ),
      _Block.review => (
        PhosphorIconsDuotone.hourglass,
        AppColors.brandTint,
        c.secondary,
        tr.weReReviewingIt,
        tr.aCleerAgentWillCheckYour,
        tr.continueText,
        onContinue,
        tr.chatWithSupport,
        onSupport,
      ),
      _Block.other => (
        PhosphorIconsFill.warningCircle,
        c.errorLight,
        c.error,
        tr.verificationDidntGoThrough,
        r == null ? '' : identityReasonText(r?.reason),
        tr.tryAgain,
        onReEnter,
        tr.chatWithSupport,
        onSupport,
      ),
    };
    final left = r?.attemptsLeft;
    return Column(
      children: [
        const Spacer(),
        Container(
          width: 96,
          height: 96,
          decoration: BoxDecoration(shape: BoxShape.circle, color: bg),
          child: Center(child: PhosphorIcon(icon, size: 42, color: fg)),
        ),
        const Gap(14),
        Text(
          title,
          textAlign: TextAlign.center,
          style: context.typo.headlineSmall.copyWith(fontSize: 24),
        ),
        const Gap(8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            body,
            textAlign: TextAlign.center,
            style: context.typo.bodyMedium.copyWith(color: c.grey600),
          ),
        ),
        if (left != null && !verified && kind != _Block.review && kind != _Block.dup) ...[
          const Gap(8),
          Text(
            tr.attemptsLeftToday('$left'),
            style: context.typo.bodySmall.copyWith(color: c.grey500),
          ),
        ],
        // A failed match changes nothing on the account; say so before they try again.
        if (kind == _Block.noMatch) ...[
          const Gap(20),
          KitNote(key: const Key('id-nothing-changed'), text: tr.idNothingChanged, icon: PhosphorIconsFill.lockSimple),
        ],
        const Spacer(),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: c.primary,
              foregroundColor: c.secondary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: onPrimary,
            child: Text(primary),
          ),
        ),
        TextButton(
          onPressed: onSecondary,
          child: Text(
            secondary,
            style: TextStyle(color: AppColors.brandDeep, fontWeight: FontWeight.w600),
          ),
        ),
        const Gap(12),
      ],
    );
  }
}

class _Intro extends StatelessWidget {
  const _Intro({
    required this.limit,
    required this.verified,
    required this.user,
    required this.onStart,
  });
  final AccountLimit? limit;
  final bool verified;
  final dynamic user;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.only(bottom: 32),
    children: [
      Text(tr.verifyYourId, style: context.typo.headlineSmall),
      const Gap(16),
      _Tiers(current: limit?.tier ?? KycTier.phone, used: limit?.used),
      const Gap(16),
      if (verified)
        _Info(
          icon: PhosphorIconsFill.sealCheck,
          title: tr.idVerified,
          body: tr.yourLegalNameIsLockedTo(
            '${user?.firstName ?? ''}',
            '${user?.lastName ?? ''}',
          ),
        )
      else ...[
        _Info(
          icon: PhosphorIconsDuotone.lockKey,
          title: tr.whyWeAsk,
          body: tr.nigerianLawRequiresUsToVerify,
        ),
        const Gap(16),
        PrimaryButton(onPressed: onStart, child: Text(tr.startAbout2Minutes)),
      ],
      if (limit?.tier == KycTier.nin) ...[
        const Gap(12),
        OutlinedButton(
          onPressed: () => BusinessVerificationRoute().push(context),
          child: Text(tr.addYourBusinessCac20mLimit),
        ),
      ],
    ],
  );
}

class _Tiers extends StatelessWidget {
  const _Tiers({required this.current, this.used});
  final KycTier current;
  final double? used;
  @override
  Widget build(BuildContext context) => Material(
    color: context.color.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: context.color.outline),
    ),
    child: Column(
      children: [
        for (final t in TierSpec.all)
          ListTile(
            onTap: t.tier == KycTier.business && current != KycTier.business
                ? () => BusinessVerificationRoute().push(context)
                : null,
            leading: PhosphorIcon(
              switch (t.tier) {
                KycTier.phone => PhosphorIconsFill.phone,
                KycTier.nin => PhosphorIconsFill.identificationCard,
                KycTier.business => PhosphorIconsFill.buildings,
              },
              color: t.tier.index <= current.index
                  ? context.color.primary
                  : context.color.secondary,
            ),
            title: Text(tierTitle(t.tier), style: context.typo.titleSmall),
            subtitle: Text(
              t.tier == current
                  ? tr.yourCurrentLevel(
                      '${used != null ? tr.used('${naira(used!)}') : ''}',
                    )
                  : tierRequirement(t.tier),
            ),
            trailing: Text(
              tr.kycTierLimit(naira(t.limit).replaceAll(',000,000', 'm').replaceAll(',000', 'k')),
              style: context.typo.labelLarge,
            ),
          ),
      ],
    ),
  );
}

class _Info extends StatelessWidget {
  const _Info({required this.icon, required this.title, required this.body});
  final IconData icon;
  final String title, body;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: context.color.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: context.color.outline),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PhosphorIcon(icon, color: context.color.secondary),
        const Gap(12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: context.typo.titleSmall),
              const Gap(4),
              Text(
                body,
                style: context.typo.bodyMedium.copyWith(
                  color: context.color.grey800,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class XFileImage extends ImageProvider<XFileImage> {
  const XFileImage(this.file);
  final XFile file;
  @override
  Future<XFileImage> obtainKey(ImageConfiguration configuration) async => this;
  @override
  ImageStreamCompleter loadImage(XFileImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(
        codec: file
            .readAsBytes()
            .then((b) => ui.ImmutableBuffer.fromUint8List(b))
            .then(decode),
        scale: 1,
      );
}
