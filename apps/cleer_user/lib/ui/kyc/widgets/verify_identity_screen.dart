import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/auth/add_email_address/view_model/add_email_address_view_model.dart';
import 'dart:ui' as ui;

import 'package:cleer/domain/providers/account_recovery_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/domain/providers/v6/v6_providers.dart'
    show abroadSignupProvider;
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/auth/create_password/widgets/password_validation_checklist.dart';
import 'package:cleer/ui/auth/widgets/signup_step_header.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/kyc/widgets/limit_gate.dart';
import 'package:cleer/ui/kyc/widgets/pick_selfie.dart'
    if (dart.library.js_interop) 'package:cleer/ui/kyc/widgets/pick_selfie_web.dart';
// The camera and the photo check are large and only needed at the selfie step, so the web app fetches them then.
import 'package:cleer/ui/kyc/widgets/selfie_camera.dart' deferred as capture;
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/config/cleer_rules.dart';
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
import 'package:intl/intl.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

enum _Step { intro, enter, confirm, selfie, submitting, found, blocked }

enum _Block { dup, ownDup, recovered, noMatch, notMe, review, underage, other }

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
    final recovering = useState(false);
    final recoveredPhone = useState<String?>(null);
    final recoveredWithPassword = useState(true);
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
    // The live camera is open; after it fails once the phone's own camera is used instead.
    final cameraOn = useState(false);
    final systemCamera = useState(false);
    final checking = useState(false);
    // Photos the quality check refused in a row. The third is let through: the check is advice, not a wall.
    final rejects = useState(0);
    // "Is this you?" (P008): the record behind the number, masked, asked once per number before the selfie.
    final preview = useState<IdentityPreview?>(null);
    final previewedFor = useState<String?>(null);
    final previewing = useState(false);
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

    /// Checks the light and sharpness of a photo before it is sent for the paid ID check. A refused photo is
    /// dropped with advice for the next one; nothing is uploaded or charged.
    Future<void> accept(Uint8List jpeg) async {
      checking.value = true;
      try {
        await capture.loadLibrary();
        final issue = await capture.checkSelfie(jpeg);
        if (!context.mounted) return;
        if (issue != null && rejects.value < 2) {
          rejects.value++;
          selfie.value = null;
          error.value = capture.selfieIssueText(issue);
          return;
        }
      } catch (_) {
        // The check only gives advice; if it cannot run, the photo goes on to the ID check.
      } finally {
        if (context.mounted) checking.value = false;
      }
      if (!context.mounted) return;
      rejects.value = 0;
      error.value = null;
      uploadedSelfieKey.value = null;
      selfie.value = jpeg;
      cameraOn.value = false;
    }

    Future<void> takeSelfie({bool upload = false}) async {
      if (preparing.value || step.value == _Step.submitting) return;
      preparing.value = true;
      error.value = null;
      try {
        final prepared = await pickSelfie(upload: upload);
        if (prepared == null) return;
        if (context.mounted) await accept(prepared);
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

    /// Opens the live camera in the oval; the phone's own camera when it cannot open here.
    Future<void> startCamera() async {
      if (preparing.value || step.value == _Step.submitting) return;
      error.value = null;
      if (systemCamera.value) return takeSelfie();
      preparing.value = true;
      try {
        await capture.loadLibrary();
      } catch (_) {
        if (context.mounted) {
          preparing.value = false;
          systemCamera.value = true;
          await takeSelfie();
        }
        return;
      }
      if (!context.mounted) return;
      preparing.value = false;
      selfie.value = null;
      uploadedSelfieKey.value = null;
      cameraOn.value = true;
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
      cameraOn.value = false;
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
        : step.value == _Step.found ||
              (step.value == _Step.blocked && (block.value == _Block.review || block.value == _Block.recovered))
        // A finished check has nothing to go back to.
        ? const SizedBox.shrink()
        : Row(
            children: [
              AppBackButton(
                onPressed:
                    step.value == _Step.enter || step.value == _Step.intro
                    ? null
                    : reEnter,
              ),
              if (step.value != _Step.blocked) ...[
                const Gap(8),
                Text(
                  tr.verifyIdLabel,
                  style: context.typo.titleMedium.copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: AppColors.secondary,
                  ),
                ),
              ],
            ],
          );

    final verifiedPhone =
        ref
                .watch(authUseCaseProvider)
                .value
                ?.currentUserAuthIdentity
                ?.isPhoneVerified ==
            true
        ? user?.phoneNumber
        : null;
    void changeIdType(String v) {
      idType.value = v;
      nin.clear();
      consent.value = false;
    }

    /// Shows the masked record first when the server has one. Each lookup is paid and capped, so a number is asked
    /// about once; any refusal or failure goes straight on to the selfie, which never depends on this.
    Future<void> continueToCheck() async {
      if (previewing.value) return;
      final asked = '${idType.value}:${nin.text}';
      if (previewedFor.value != asked) {
        previewing.value = true;
        IdentityPreview? found;
        try {
          found = (await ref
                  .read(kycRepositoryProvider)
                  .previewIdentity(nin: nin.text, idType: idType.value))
              .getOrNull();
        } catch (_) {
          found = null;
        }
        if (!context.mounted) return;
        previewing.value = false;
        preview.value = found;
        previewedFor.value = asked;
      }
      step.value =
          preview.value?.showable == true ? _Step.confirm : _Step.selfie;
    }

    final toSelfie = nin.text.length == 11 && consent.value && !previewing.value
        ? continueToCheck
        : null;
    // From Profile: one page to enter the number, as designed. Someone already verified sees their level instead.
    Future<void> logInToOther() async {
      await ref.read(authUseCaseProvider.notifier).signOut();
      if (context.mounted) LoginRoute().go(context);
    }

    // Moving the older account onto this number is offered only where the server has it switched on. Asked when
    // the button is tapped, so the page itself needs nothing from the network.
    Future<bool> canRecover() async {
      try {
        return (await ref.read(paymentConfigurationProvider.future))['numberRecoveryEnabled'] == true;
      } catch (_) {
        return false;
      }
    }
    Future<void> recover(String password) async {
      if (recovering.value) return;
      recovering.value = true;
      try {
        final out = await ref.read(accountRecoveryProvider)(password);
        if (!context.mounted) return;
        recoveredPhone.value = '${out['maskedPhone'] ?? ''}';
        recoveredWithPassword.value = out['passwordSet'] == true;
        block.value = _Block.recovered;
      } catch (e) {
        if (!context.mounted) return;
        // Anything the page cannot do itself goes to a person: the account is never left half-moved.
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        if (context.mounted) recovering.value = false;
      }
    }

    Future<void> confirmRecover() async {
      // The new password is chosen here, so no reset code has to reach an old email or a number we cannot text.
      final password = await showDialog<String>(
        context: context,
        builder: (_) => _RecoverDialog(phone: _fmtPhone(user?.phoneNumber)),
      );
      if (password != null) await recover(password);
    }

    final entry = _EnterFromProfile(
      limit: limit.value,
      idName: idName,
      source: source,
      isBvn: isBvn,
      nin: nin,
      consent: consent.value,
      onIdType: changeIdType,
      onConsent: (v) => consent.value = v,
      onContinue: toSelfie,
    );

    final body = switch (step.value) {
      _Step.intro when verified => _Intro(
        limit: limit.value,
        verified: verified,
        user: user,
        onStart: () => step.value = _Step.enter,
      ),
      _Step.intro when limit.isLoading => const Center(
        child: CircularProgressIndicator(color: AppColors.brandDeep),
      ),
      _Step.intro => entry,
      _Step.enter when !signup => entry,
      _Step.enter => _Enter(
        idName: idName,
        source: source,
        isBvn: isBvn,
        nin: nin,
        consent: consent.value,
        phone: verifiedPhone,
        onIdType: changeIdType,
        onConsent: (v) => consent.value = v,
        onContinue: toSelfie,
      ),
      _Step.confirm => _Confirm(
        preview: preview.value!,
        idName: idName,
        // Prototype v2 (sign-up): an optional email "for receipts, and codes when you travel abroad".
        askEmail: signup && (ref.watch(userProfileProvider).value?.email?.isEmpty ?? true),
        onEmail: (email) => ref.read(addEmailAddressViewModelProvider.notifier).addEmailAddress(email),
        onYes: () => step.value = _Step.selfie,
        // Back to the number, as typed, to correct it.
        onNotMe: () => step.value = _Step.enter,
      ),
      _Step.selfie || _Step.submitting => _Selfie(
        idName: idName,
        selfie: selfie.value,
        busy: preparing.value || checking.value || step.value == _Step.submitting,
        submitting: step.value == _Step.submitting,
        error: error.value,
        camera: cameraOn.value && step.value == _Step.selfie
            ? capture.SelfieCamera(
                onCaptured: accept,
                message: error.value,
                checking: checking.value,
                onUnavailable: () {
                  cameraOn.value = false;
                  systemCamera.value = true;
                  takeSelfie();
                },
              )
            : null,
        onStart: startCamera,
        onUpload: kIsWeb ? () => takeSelfie(upload: true) : null,
        onSubmit: selfie.value == null ? null : submit,
      ),
      _Step.found => _Found(
        r: result.value!,
        idName: idName,
        source: source,
        nin: nin.text,
        signup: signup,
        onYes: done,
        onNotMe: () {
          block.value = _Block.notMe;
          step.value = _Step.blocked;
        },
      ),
      _Step.blocked when block.value == _Block.review => _Review(
        r: result.value,
        idName: idName,
        cleerName: '${user?.firstName ?? ''} ${user?.lastName ?? ''}'.trim(),
        currentLimit: limit.value?.limit,
        onDone: done,
        onSupport: () => HelpSupportRoute().push(context),
      ),
      _Step.blocked when block.value == _Block.ownDup => _OwnDuplicate(
        r: result.value!,
        busy: recovering.value,
        // On the same number the old account can no longer be reached by logging in, so it is recovered instead.
        onLogin: () async {
          if (result.value!.otherAccountSameNumber && await canRecover()) {
            await confirmRecover();
          } else {
            await logInToOther();
          }
        },
        onLostNumber: result.value!.otherAccountSameNumber
            ? null
            : () async {
                if (await canRecover()) {
                  await confirmRecover();
                } else if (context.mounted) {
                  HelpSupportRoute().push(context);
                }
              },
      ),
      // Edge-ID-NIN-Used: the ID is on an account that was not shown to be this person's.
      // The server says which ID it found in use; the one the person chose is the fallback.
      _Step.blocked when block.value == _Block.dup => () {
          final usedBvn = switch (result.value?.reason) { 'BVN_IN_USE' => true, 'NIN_IN_USE' => false, _ => isBvn };
          return _IdInUse(
            idName: usedBvn ? tr.idTypeBvn : tr.idTypeNin,
            otherIdName: usedBvn ? tr.idTypeNin : tr.idTypeBvn,
            onHelp: () => HelpSupportRoute().push(context),
            onUseOther: () {
              changeIdType(usedBvn ? 'NIN' : 'BVN');
              reEnter();
            },
          );
        }(),
      _Step.blocked when block.value == _Block.recovered => _Recovered(
        phone: recoveredPhone.value ?? '',
        passwordSet: recoveredWithPassword.value,
        onContinue: () async {
          await ref.read(authUseCaseProvider.notifier).signOut();
          if (!context.mounted) return;
          // With the password already set they log in; only if that step failed do they reset it with a code.
          if (recoveredWithPassword.value) {
            LoginRoute().go(context);
          } else {
            ForgotPasswordRoute().go(context);
          }
        },
      ),
      _Step.blocked => _Blocked(
        kind: block.value ?? _Block.other,
        r: result.value,
        idName: idName,
        onReEnter: reEnter,
        onRetrySelfie: () {
          cameraOn.value = false;
          error.value = null;
          selfie.value = null;
          uploadedSelfieKey.value = null;
          step.value = _Step.selfie;
        },
        onContinue: done,
        onLogin: logInToOther,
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
                  child: Text(limit.value?.idRequired == true
                      ? tr.kycVerifyLaterRequired
                      : tr.kycVerifyLaterBelow(naira(limit.value?.limit ?? CleerRules.limitPhone))),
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
    // Shown to be the ID's holder (the server sends the other account only then): their own second account.
    'NIN_IN_USE' || 'BVN_IN_USE' || 'IDENTITY_IN_USE' => r.ownsOtherAccount ? _Block.ownDup : _Block.dup,
    'FACE_MISMATCH' ||
    'LIVENESS_FAILED' ||
    'FACE_NOT_DETECTED' ||
    'MULTIPLE_FACES' => _Block.noMatch,
    'NIN_NOT_FOUND' || 'BVN_NOT_FOUND' => _Block.notMe,
    'UNDERAGE' => _Block.underage,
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

/// Profile → Verify ID. One page: which ID, its number, what Cleer does with it and what it unlocks.
class _EnterFromProfile extends StatelessWidget {
  const _EnterFromProfile({
    required this.limit,
    required this.idName,
    required this.source,
    required this.isBvn,
    required this.nin,
    required this.consent,
    required this.onIdType,
    required this.onConsent,
    required this.onContinue,
  });
  /// What the server allows this account now and after the check; the shared rules stand in until it answers.
  final AccountLimit? limit;
  final String idName, source;
  final bool isBvn, consent;
  final TextEditingController nin;
  final ValueChanged<String> onIdType;
  final ValueChanged<bool> onConsent;
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context) {
    final phoneOnly = limit?.tier == KycTier.phone ? limit : null;
    final raised = naira(phoneOnly?.nextLimit ?? CleerRules.limitId);
    final now = naira(phoneOnly?.limit ?? CleerRules.limitPhone);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              _Title(
                isBvn ? tr.verifyWithNinOrBvn : tr.verifyYourNIN,
                isBvn ? tr.idBvnLead(raised) : tr.idNinLead(raised),
              ),
              const Gap(16),
              _IdTypeSwitch(
                isBvn: isBvn,
                onChanged: onIdType,
                showSource: false,
              ),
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
                key: const Key('id-number'),
                controller: nin,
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
              KitNote(
                key: const Key('id-privacy-note'),
                text: isBvn ? tr.idBvnNote : tr.idNinNote,
                icon: PhosphorIconsFill.lockSimple,
              ),
              const Gap(12),
              // The law asks for this agreement before the register is checked, so it stays although the design
              // does not draw it.
              InkWell(
                key: const Key('id-consent'),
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
                      child: Text(
                        tr.iAgreeThatCleerCanCheck(idName, source),
                        style: context.typo.bodySmall.copyWith(
                          color: context.color.grey800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Gap(14),
              if (isBvn) ...[
                KitSteps(
                  heading: tr.idWhatHappensNext,
                  stepKeyPrefix: 'id-next',
                  steps: [
                    (tr.idNext1, tr.idNext1Body(idName)),
                    (tr.idNext2, tr.idNext2Body(idName)),
                    (tr.idNext3, tr.idNext3Body),
                  ],
                ),
                const Gap(12),
                Text(
                  tr.idBvnFallback,
                  style: context.typo.bodySmall.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: AppColors.grey600,
                  ),
                ),
              ] else
                // What each level allows, from the same figures the server enforces.
                KitFacts(
                  key: const Key('id-limit-ladder'),
                  fontSize: 13,
                  facts: [
                    KitFact(tr.idLadderNow, now),
                    KitFact(tr.idLadderAfterId, raised, highlight: true),
                    KitFact(
                      tr.idLadderBusiness,
                      naira(CleerRules.limitBusiness),
                    ),
                  ],
                ),
              const Gap(16),
            ],
          ),
        ),
        PrimaryButton(onPressed: onContinue, child: Text(tr.continueText)),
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
  const _IdTypeSwitch({
    required this.isBvn,
    required this.onChanged,
    this.showSource = true,
  });
  final bool isBvn;

  /// Whether each choice says where the number comes from underneath.
  final bool showSource;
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
                if (showSource)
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
    required this.submitting,
    required this.error,
    required this.camera,
    required this.onStart,
    this.onUpload,
    required this.onSubmit,
  });
  final String idName;
  final Uint8List? selfie;
  final bool busy, submitting;
  final String? error;

  /// The live camera in its oval, while it is open.
  final Widget? camera;
  final VoidCallback onStart;
  final VoidCallback? onUpload;
  final VoidCallback? onSubmit;

  @override
  Widget build(BuildContext context) {
    final ring = submitting
        ? AppColors.primaryBlue
        : selfie != null
        ? AppColors.green700
        : AppColors.blue300;
    // Smaller before the camera opens, so the tips and the button fit on a phone screen.
    final idle = selfie == null;
    final oval = Container(
      key: const Key('selfie-oval'),
      width: idle ? 150 : 220,
      height: idle ? 178 : 260,
      padding: const EdgeInsets.all(4),
      decoration: ShapeDecoration(
        shape: OvalBorder(side: BorderSide(color: ring, width: 4)),
        color: AppColors.cFF0B0D1A,
      ),
      child: ClipOval(
        child: selfie == null
            ? Center(
                child: PhosphorIcon(
                  PhosphorIconsDuotone.userFocus,
                  size: 52,
                  color: AppColors.blue500,
                ),
              )
            : Image.memory(selfie!, fit: BoxFit.cover),
      ),
    );
    final note = error ??
        (submitting
            ? tr.holdStillCheckingItsReallyYou
            : selfie != null
            ? tr.selfieReadyToCheck
            : tr.selfieOvalHint);
    return CustomScrollView(
      slivers: [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Title(
                tr.takeASelfie,
                camera != null
                    ? tr.selfieCaptureGuide
                    : selfie == null
                    ? tr.weCompareItWithYourIdPhoto(idName)
                    : tr.selfieReviewGuide,
              ),
              const Gap(16),
              if (camera != null)
                Center(child: camera!)
              else ...[
                Center(child: oval),
                const Gap(14),
                Center(
                  child: Text(
                    note,
                    key: const Key('selfie-note'),
                    textAlign: TextAlign.center,
                    style: context.typo.labelMedium.copyWith(
                      fontWeight: FontWeight.w600,
                      color: error != null
                          ? context.color.error
                          : selfie != null
                          ? AppColors.green700
                          : context.color.grey800,
                    ),
                  ),
                ),
                if (selfie == null) ...[
                  const Gap(14),
                  const _SelfieTips(),
                ],
              ],
              const Gap(16),
              const Spacer(),
              if (camera == null) ...[
                if (selfie == null)
                  PrimaryButton(
                    key: const Key('selfie-start'),
                    onPressed: busy ? null : onStart,
                    child: busy
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(color: AppColors.brandDeep, strokeWidth: 2),
                          )
                        : Text(tr.selfieStart),
                  )
                else
                  PrimaryButton(
                    onPressed: busy ? null : onSubmit,
                    child: submitting
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(color: AppColors.brandDeep, strokeWidth: 2),
                          )
                        : Text(error == null ? tr.checkItsReallyMe : tr.tryAgain),
                  ),
                if (selfie != null && !busy)
                  Center(
                    child: TextButton(onPressed: onStart, child: Text(tr.retake)),
                  ),
              ],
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

/// How to take a selfie that passes first time, shown before the camera opens.
class _SelfieTips extends StatelessWidget {
  const _SelfieTips();

  @override
  Widget build(BuildContext context) {
    final tips = [
      (PhosphorIconsDuotone.sun, tr.selfieTipLight),
      (PhosphorIconsDuotone.eyeglasses, tr.selfieTipNoCover),
      (PhosphorIconsDuotone.wall, tr.selfieTipBackground),
      (PhosphorIconsDuotone.deviceMobileCamera, tr.selfieTipEyeLevel),
      (PhosphorIconsDuotone.user, tr.selfieTipOnlyYou),
      (PhosphorIconsDuotone.prohibit, tr.selfieTipNoScreen),
    ];
    return Container(
      key: const Key('selfie-tips'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.brandTint,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr.selfieTipsTitle,
            style: context.typo.labelMedium.copyWith(fontWeight: FontWeight.w700, color: AppColors.secondary),
          ),
          for (final (icon, text) in tips) ...[
            const Gap(6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PhosphorIcon(icon, size: 20, color: AppColors.brandDeep),
                const Gap(10),
                Expanded(
                  child: Text(
                    text,
                    style: context.typo.bodySmall.copyWith(color: context.color.grey800, height: 1.4),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// "Is this you?" before the selfie: the record masked (initials, age band, state, last digits). The full name is
/// shown only after the face match, in [_Found].
/// Something that looks like an email address. The sign-in service checks it properly when the code is sent.
bool looksLikeEmail(String v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]{2,}$').hasMatch(v.trim());

class _Confirm extends HookWidget {
  const _Confirm({
    required this.preview,
    required this.idName,
    required this.onYes,
    required this.onNotMe,
    this.askEmail = false,
    this.onEmail,
  });
  final IdentityPreview preview;
  final String idName;
  final VoidCallback onYes, onNotMe;
  final bool askEmail;
  /// Adds the email to the account; the code to verify it is emailed, and Profile asks for it later.
  final Future<void> Function(String email)? onEmail;

  @override
  Widget build(BuildContext context) {
    final email = useTextEditingController();
    useListenable(email);
    final typed = email.text.trim();
    final emailBad = typed.isNotEmpty && !looksLikeEmail(typed);
    final details = [
      if (preview.ageBand?.isNotEmpty ?? false) tr.idPreviewAge(preview.ageBand!),
      if (preview.state?.isNotEmpty ?? false) preview.state!,
      if (preview.idLast3?.isNotEmpty ?? false) '••••••••${preview.idLast3}',
    ].join(' · ');
    final text = context.typo.bodyMedium.copyWith(
      fontSize: 14,
      height: 1.5,
      fontWeight: FontWeight.w500,
      color: AppColors.grey800,
    );
    return Column(
      key: const Key('id-preview'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: ListView(
            children: [
              Text(
                tr.isThisYou,
                style: context.typo.headlineSmall.copyWith(
                  fontSize: 24,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                  color: AppColors.secondary,
                ),
              ),
              const Gap(8),
              Text(tr.idPreviewFoundWith(idName), style: text),
              const Gap(20),
              KitCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr.legalNameLabel,
                      style: context.typo.bodySmall.copyWith(
                        fontSize: 12,
                        letterSpacing: 0.6,
                        fontWeight: FontWeight.w600,
                        color: AppColors.grey600,
                      ),
                    ),
                    const Gap(6),
                    Text(
                      preview.maskedName!,
                      key: const Key('id-preview-name'),
                      style: context.typo.titleLarge.copyWith(
                        fontSize: 22,
                        letterSpacing: 1.2,
                        fontWeight: FontWeight.w700,
                        color: AppColors.grey1000,
                      ),
                    ),
                    if (details.isNotEmpty) ...[
                      const Gap(6),
                      Text(
                        details,
                        style: context.typo.bodySmall.copyWith(
                          fontSize: 13,
                          color: AppColors.grey600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const Gap(16),
              Text(tr.idPreviewNameNote, style: text),
              if (askEmail) ...[
                const Gap(18),
                TextField(
                  key: const Key('id-preview-email'),
                  controller: email,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  decoration: InputDecoration(labelText: tr.pfxSignupEmailLabel, hintText: 'you@example.com', errorText: emailBad ? tr.pfxSignupEmailBad : null),
                ),
                const Gap(6),
                Text(tr.pfxSignupEmailHelp, style: context.typo.bodySmall.copyWith(color: AppColors.grey600, height: 1.4)),
              ],
            ],
          ),
        ),
        PrimaryButton(
          onPressed: emailBad
              ? null
              : () {
                  // Saving the email never holds up sign-up: a failure leaves it for Profile.
                  if (askEmail && typed.isNotEmpty && onEmail != null) onEmail!(typed).catchError((_) {});
                  onYes();
                },
          child: Text(tr.idPreviewYes),
        ),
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

/// The check passed: whose name the account now carries and the new limit.
class _Found extends StatelessWidget {
  const _Found({
    required this.r,
    required this.idName,
    required this.source,
    required this.nin,
    required this.signup,
    required this.onYes,
    required this.onNotMe,
  });
  final IdentityResult r;
  final String idName, source, nin;
  final bool signup;
  final VoidCallback onYes, onNotMe;

  @override
  Widget build(BuildContext context) {
    final name = '${r.legalFirstName ?? ''} ${r.legalLastName ?? ''}'
        .trim()
        .toUpperCase();
    return Column(
      children: [
        const Spacer(),
        PhosphorIcon(
          PhosphorIconsFill.sealCheck,
          size: 72,
          color: AppColors.success,
        ),
        const Gap(16),
        Text(
          tr.idVerifiedTitle(idName),
          textAlign: TextAlign.center,
          style: context.typo.headlineSmall.copyWith(
            fontSize: 24,
            height: 1.4,
            fontWeight: FontWeight.w600,
            color: AppColors.secondary,
          ),
        ),
        const Gap(8),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 300),
          child: Text(
            tr.idVerifiedBody,
            textAlign: TextAlign.center,
            style: context.typo.bodyMedium.copyWith(
              fontSize: 14,
              height: 1.5,
              fontWeight: FontWeight.w500,
              color: AppColors.grey800,
            ),
          ),
        ),
        const Gap(20),
        KitFacts(
          key: const Key('id-result-facts'),
          facts: [
            if (name.isNotEmpty) KitFact(tr.idLegalNameFrom(idName), name),
            KitFact(
              tr.idAccountLimit,
              naira(CleerRules.limitId),
              goodValue: true,
            ),
          ],
        ),
        const Spacer(),
        PrimaryButton(
          onPressed: onYes,
          child: Text(signup ? tr.continueText : tr.done),
        ),
        // The record is already set, so this opens a report rather than another try.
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

/// A person is checking the details by hand: what did not match, and what the account can do meanwhile.
class _Review extends StatelessWidget {
  const _Review({
    required this.r,
    required this.idName,
    required this.cleerName,
    required this.currentLimit,
    required this.onDone,
    required this.onSupport,
  });
  final IdentityResult? r;
  final String idName, cleerName;
  final num? currentLimit;
  final VoidCallback onDone, onSupport;

  @override
  Widget build(BuildContext context) {
    final nameOnId = '${r?.legalFirstName ?? ''} ${r?.legalLastName ?? ''}'
        .trim()
        .toUpperCase();
    final reason = r?.reason;
    final text = context.typo.bodyMedium.copyWith(
      fontSize: 14,
      height: 1.5,
      fontWeight: FontWeight.w500,
      color: AppColors.grey800,
    );
    final facts = [
      if (nameOnId.isNotEmpty) KitFact(tr.idReviewNameOnId(idName), nameOnId),
      if (cleerName.isNotEmpty) KitFact(tr.idReviewNameOnCleer, cleerName),
      if (currentLimit != null) KitFact(tr.idReviewLimit, naira(currentLimit!)),
    ];
    return Column(
      children: [
        const Spacer(),
        PhosphorIcon(
          PhosphorIconsFill.hourglassMedium,
          size: 72,
          color: AppColors.brand,
        ),
        const Gap(16),
        Text(
          tr.underReview,
          textAlign: TextAlign.center,
          style: context.typo.headlineSmall.copyWith(
            fontSize: 24,
            height: 1.4,
            fontWeight: FontWeight.w600,
            color: AppColors.secondary,
          ),
        ),
        const Gap(8),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 310),
          child: Column(
            children: [
              if (reason != null) ...[
                Text(
                  identityReasonText(reason),
                  textAlign: TextAlign.center,
                  style: text,
                ),
                const Gap(6),
              ],
              if (!const {'ATTEMPT_LIMIT', 'POSSIBLE_DUPLICATE', 'FACE_CHECK_UNAVAILABLE'}.contains(reason))
                Text(
                  tr.idReviewNotify,
                  textAlign: TextAlign.center,
                  style: text,
                ),
            ],
          ),
        ),
        if (facts.isNotEmpty) ...[
          const Gap(20),
          KitFacts(key: const Key('id-review-facts'), facts: facts),
        ],
        const Gap(12),
        KitNote(text: tr.idReviewSafe, icon: PhosphorIconsFill.lockSimple),
        const Spacer(),
        PrimaryButton(onPressed: onDone, child: Text(tr.done)),
        Center(
          child: TextButton(
            onPressed: onSupport,
            child: Text(
              tr.contactSupport,
              style: TextStyle(
                color: AppColors.brandDeep,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        const Gap(12),
      ],
    );
  }
}

/// "You already have a Cleer account": for someone whose selfie matched an ID another account is verified with.
/// The other account is theirs, so they may see its masked number and when it opened.
class _OwnDuplicate extends StatelessWidget {
  const _OwnDuplicate({required this.r, required this.busy, required this.onLogin, required this.onLostNumber});
  final IdentityResult r;
  final bool busy;
  final VoidCallback onLogin;
  /// Null when the other account is on this same number: there is no other number to have lost.
  final VoidCallback? onLostNumber;

  @override
  Widget build(BuildContext context) {
    final phone = r.otherAccountPhone ?? '';
    final digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
    final since = r.otherAccountSince;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Spacer(),
        KitPageHead(
          icon: PhosphorIconsDuotone.users,
          title: tr.idDupTitle,
          body: tr.idDupBody(digits.length >= 4 ? digits.substring(digits.length - 4) : digits),
        ),
        const Gap(18),
        KitFacts(
          key: const Key('id-dup-facts'),
          fontSize: 13,
          facts: [
            KitFact(tr.idDupOtherAccount, phone),
            if (since != null) KitFact(tr.idDupOpened, DateFormat.yMMMM().format(since)),
          ],
        ),
        const Gap(18),
        KitNote(key: const Key('id-dup-note'), text: tr.idDupNothingLost, icon: PhosphorIconsFill.lockSimple),
        const Spacer(),
        KitPrimaryButton(key: const Key('id-dup-login'), label: tr.idDupLogin, busy: busy, onPressed: onLogin),
        if (onLostNumber != null)
          SizedBox(
            height: 48,
            child: TextButton(
              key: const Key('id-dup-lost-number'),
              onPressed: busy ? null : onLostNumber,
              child: Text(tr.idDupLostNumber, style: const TextStyle(fontSize: 16, color: AppColors.brandDeep, fontWeight: FontWeight.w600)),
            ),
          ),
        const Gap(12),
      ],
    );
  }
}

/// Edge-ID-NIN-Used: this NIN (or BVN) is already on a Cleer account that is not this person's to open. They can ask
/// Cleer Support to look into it, or verify with their other ID. What support does is said as it is today: a person
/// checks both accounts and can freeze the other one.
class _IdInUse extends StatelessWidget {
  const _IdInUse({required this.idName, required this.otherIdName, required this.onHelp, required this.onUseOther});
  final String idName, otherIdName;
  final VoidCallback onHelp, onUseOther;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Spacer(),
          KitPageHead(
            key: const Key('id-used-head'),
            icon: PhosphorIconsDuotone.identificationCard,
            title: tr.idUsedTitle(idName),
            body: tr.idUsedBody(idName),
            tileColor: AppColors.errorLight,
            iconColor: AppColors.error,
          ),
          const Gap(18),
          KitNote(key: const Key('id-used-note'), text: tr.idUsedNote(idName), icon: PhosphorIconsFill.shieldCheck, caution: true),
          const Spacer(),
          KitPrimaryButton(key: const Key('id-used-help'), label: tr.idUsedHelp(idName), onPressed: onHelp),
          SizedBox(
            height: 48,
            child: TextButton(
              key: const Key('id-used-other'),
              onPressed: onUseOther,
              child: Text(tr.idUsedOther(otherIdName), style: const TextStyle(fontSize: 16, color: AppColors.brandDeep, fontWeight: FontWeight.w600)),
            ),
          ),
          const Gap(12),
        ],
      );
}

/// "Move your account to this number?": says what will happen and takes the password the older account will have.
/// Pops with that password, or null when the person backs out.
class _RecoverDialog extends HookWidget {
  const _RecoverDialog({required this.phone});
  final String phone;

  @override
  Widget build(BuildContext context) {
    final password = useTextEditingController();
    final valid = useState(false);
    return AlertDialog(
      key: const Key('id-recover-confirm'),
      title: Text(tr.idRecoverTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr.idRecoverBodyPassword(phone)),
            const Gap(16),
            CustomTextFormField(key: const Key('id-recover-password'), controller: password, labelText: tr.idRecoverPasswordLabel, isPassword: true),
            const Gap(12),
            PasswordValidationChecklist(passwordController: password, isPasswordValid: (ok) => valid.value = ok),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr.cancel)),
        FilledButton(
          key: const Key('id-recover-yes'),
          onPressed: valid.value ? () => Navigator.pop(context, password.text) : null,
          child: Text(tr.idRecoverYes),
        ),
      ],
    );
  }
}

/// After the older account has been moved onto this number: one thing left to do, which is to set a password for it.
class _Recovered extends StatelessWidget {
  const _Recovered({required this.phone, required this.passwordSet, required this.onContinue});
  final String phone;
  final bool passwordSet;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Spacer(),
          KitPageHead(icon: PhosphorIconsFill.sealCheck, caution: false, title: tr.idRecoveredTitle, body: passwordSet ? tr.idRecoveredBodyLogin(phone) : tr.idRecoveredBody(phone)),
          const Gap(18),
          KitNote(key: const Key('id-recovered-note'), text: tr.idRecoveredNote(CleerRules.passwordResetReleaseWait.inHours), icon: PhosphorIconsFill.lockSimple),
          const Spacer(),
          KitPrimaryButton(key: const Key('id-recovered-continue'), label: passwordSet ? tr.idRecoveredLogIn : tr.idRecoveredSetPassword, onPressed: onContinue),
          const Gap(12),
        ],
      );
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
    // The photo itself was the problem, not the person: retake it with the tips.
    final photoProblem = const {'FACE_NOT_DETECTED', 'MULTIPLE_FACES', 'LIVENESS_FAILED'}.contains(r?.reason);
    // No face, or more than one, uses no attempt.
    final freeRetake = r?.reason == 'FACE_NOT_DETECTED' || r?.reason == 'MULTIPLE_FACES';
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
      // The last two have pages of their own (_OwnDuplicate, _Recovered) and never reach this one.
      _Block.dup || _Block.ownDup || _Block.recovered => (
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
        photoProblem ? tr.selfieRetakeTitle : tr.idSelfieNoMatchTitle,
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
      // Nothing to try again: the date of birth comes from the register and only the register can change it.
      _Block.underage => (
        PhosphorIconsFill.handPalm,
        c.grayComponent,
        c.grey800,
        tr.idUnderageTitle,
        tr.idUnderageBody(idName),
        tr.close,
        onContinue,
        tr.idUnderageWrongDob,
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
        if (left != null && !verified && !freeRetake && kind != _Block.review && kind != _Block.dup && kind != _Block.underage) ...[
          const Gap(8),
          Text(
            tr.attemptsLeftToday('$left'),
            style: context.typo.bodySmall.copyWith(color: c.grey500),
          ),
        ],
        if (kind == _Block.underage) ...[
          const Gap(20),
          KitNote(
            key: const Key('id-underage-note'),
            text: idName == tr.idTypeBvn ? tr.idUnderageNoteBvn : tr.idUnderageNoteNin,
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
      _Tiers(current: limit?.tier ?? KycTier.phone, used: limit?.used, limit: limit),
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
          child: Text(tr.addYourBusinessCac20mLimit(naira(CleerRules.limitBusiness))),
        ),
      ],
    ],
  );
}

class _Tiers extends StatelessWidget {
  const _Tiers({required this.current, this.used, this.limit});
  final KycTier current;
  final double? used;
  final AccountLimit? limit;
  /// The server's figure for this account's level and the next one; the shared rule for the rest.
  num _limitOf(TierSpec t) => t.tier == limit?.tier
      ? limit!.limit
      : t.tier == limit?.nextTier && limit?.nextLimit != null
          ? limit!.nextLimit!
          : t.limit;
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
              tr.kycTierLimit(naira(_limitOf(t)).replaceAll(',000,000', 'm').replaceAll(',000', 'k')),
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
