import 'dart:typed_data';

import 'package:cleer/domain/providers/security_lock_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show ProofUpload, failureText;
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/auth/create_password/widgets/password_validation_checklist.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/home/reminders/reminders_screen.dart' show dayText;
import 'package:cleer/ui/kyc/widgets/pick_selfie.dart' if (dart.library.js_interop) 'package:cleer/ui/kyc/widgets/pick_selfie_web.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:image_picker/image_picker.dart';

/// Edge-ID-Takeover and the pages it leads to. The server decides everything (takeover-lock.ts): which phone may
/// lift the lock with the password, and that the phone that set it off can only do so with a selfie that matches
/// the account's ID. No place is shown: the app does not know one.

/// Every lock page is pushed under this name, so they can all be closed together and nothing else is.
const _lockRoute = RouteSettings(name: 'takeover-lock');

Future<void> _push(BuildContext context, Widget page) =>
    Navigator.of(context).push<void>(MaterialPageRoute<void>(settings: _lockRoute, builder: (_) => page));

/// Closes every lock page that is open, leaving whatever was underneath.
void _closeLockPages(BuildContext context) => Navigator.of(context).popUntil((route) => route.settings.name != _lockRoute.name);

/// A page of this group: a back arrow when [canGoBack], the content, and the buttons at the bottom.
class _LockPage extends StatelessWidget {
  const _LockPage({required this.children, required this.buttons, this.canGoBack = true});
  final List<Widget> children, buttons;
  final bool canGoBack;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 56,
                    child: canGoBack
                        ? Align(
                            alignment: Alignment.centerLeft,
                            child: Padding(
                              padding: const EdgeInsets.only(left: 10),
                              child: IconButton(
                                tooltip: tr.back,
                                onPressed: () => Navigator.of(context).maybePop(),
                                icon: const PhosphorIcon(PhosphorIconsBold.arrowLeft, size: 20, color: AppColors.secondary),
                              ),
                            ),
                          )
                        : null,
                  ),
                  Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(18, 12, 18, 28), children: children)),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: buttons),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

/// "We locked your account to protect it": what happened, and the two answers.
class TakeoverScreen extends ConsumerWidget {
  const TakeoverScreen({super.key, required this.lock});
  final SecurityLock lock;

  /// Opens over whatever is on screen and stays until the account is unlocked.
  static Future<void> open(BuildContext context, SecurityLock lock) =>
      Navigator.of(context, rootNavigator: true).push<void>(
        MaterialPageRoute<void>(settings: _lockRoute, fullscreenDialog: true, builder: (_) => PopScope(canPop: false, child: TakeoverScreen(lock: lock))),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final at = lock.lockedAt;
    final name = (lock.deviceName ?? '').trim();

    /// Unlocked: tell the person and close every lock page.
    void unlocked() {
      ref.invalidate(securityLockProvider);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.lockUnlocked)));
      _closeLockPages(context);
    }

    return _LockPage(
      canGoBack: false,
      buttons: [
        KitPrimaryButton(
          key: const Key('lock-it-was-me'),
          label: tr.lockItWasMe,
          onPressed: () => _push(context, lock.thisDevice ? FaceProofScreen(onUnlocked: unlocked) : LockPasswordScreen(onUnlocked: unlocked)),
        ),
        if (!lock.thisDevice) ...[
          const Gap(8),
          SizedBox(
            height: 48,
            child: OutlinedButton(
              key: const Key('lock-not-me'),
              onPressed: () => _push(context, const SecureAccountScreen()),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.brandDeep,
                side: const BorderSide(color: AppColors.brandDeep),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              child: Text(tr.lockNotMe, style: context.typo.labelLarge.copyWith(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.brandDeep)),
            ),
          ),
        ],
      ],
      children: [
        const Gap(8),
        KitPageHead(
          key: const Key('lock-head'),
          icon: PhosphorIconsDuotone.warning,
          title: tr.lockTitle,
          body: lock.thisDevice ? tr.lockBodyThisPhone : tr.lockBody,
          tileColor: AppColors.errorLight,
          iconColor: AppColors.error,
        ),
        const Gap(18),
        KitFacts(
          key: const Key('lock-facts'),
          fontSize: 13,
          facts: [
            if (name.isNotEmpty) KitFact(tr.lockNewDevice, name),
            if (at != null) KitFact(tr.lockWhen, dayText(at, DateTime.now(), withTime: true)),
            KitFact(tr.lockTriedTo, tr.lockTriedBank),
            KitFact(tr.lockMoneyMoved, tr.lockNone, goodValue: true),
          ],
        ),
        const Gap(18),
        KitNote(key: const Key('lock-note'), text: tr.lockNote, icon: PhosphorIconsFill.lockSimple),
        if (lock.thisDevice) ...[
          const Gap(12),
          KitNote(key: const Key('lock-known-phone'), text: tr.lockUseKnownPhone, caution: true),
        ],
      ],
    );
  }
}

/// A password field with its label above it.
class _PasswordField extends StatelessWidget {
  const _PasswordField({super.key, required this.label, required this.controller, this.hint});
  final String label;
  final String? hint;
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: context.typo.labelMedium.copyWith(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
          const Gap(6),
          TextField(controller: controller, obscureText: true, autocorrect: false, enableSuggestions: false, decoration: InputDecoration(hintText: hint)),
        ],
      );
}

/// "It was me", on a phone the account has long used: the password unlocks.
class LockPasswordScreen extends HookConsumerWidget {
  const LockPasswordScreen({super.key, required this.onUnlocked});
  final VoidCallback onUnlocked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final password = useTextEditingController();
    useListenable(password);
    final busy = useState(false);
    final error = useState<String?>(null);

    Future<void> submit() async {
      if (busy.value || password.text.isEmpty) return;
      busy.value = true;
      error.value = null;
      try {
        await ref.read(securityLockActionsProvider).itWasMe(password.text);
        if (context.mounted) onUnlocked();
      } catch (e) {
        if (context.mounted) error.value = failureText(e);
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    return _LockPage(
      buttons: [KitPrimaryButton(key: const Key('lock-password-submit'), label: tr.lockUnlock, busy: busy.value, onPressed: password.text.isEmpty ? null : submit)],
      children: [
        Text(tr.lockPasswordTitle, style: context.typo.headlineSmall.copyWith(fontSize: 24, height: 1.35, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
        const Gap(8),
        Text(tr.lockPasswordBody, style: context.typo.bodyMedium.copyWith(fontSize: 14, height: 1.5, fontWeight: FontWeight.w500, color: AppColors.grey800)),
        const Gap(18),
        _PasswordField(key: const Key('lock-password'), label: tr.password, controller: password),
        if (error.value != null) ...[const Gap(12), KitBanner(key: const Key('lock-error'), tone: KitTone.warn, text: error.value!)],
      ],
    );
  }
}

/// Signs this phone out once the account has been secured. Stood in for by tests.
final lockSignOutProvider = Provider<Future<void> Function()>((ref) => () async => ref.read(authUseCaseProvider.notifier).signOut());

/// "It wasn't me": a new password. The server signs every phone out and removes the new one; this phone then signs
/// out too, and the person logs in with the new password.
class SecureAccountScreen extends HookConsumerWidget {
  const SecureAccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = useTextEditingController(), next = useTextEditingController();
    useListenable(current);
    useListenable(next);
    final busy = useState(false);
    final error = useState<String?>(null);
    // The same rules, shown the same way, as everywhere else a password is chosen.
    final rulesMet = useState(false);
    final ready = current.text.isNotEmpty && rulesMet.value && next.text != current.text;

    Future<void> submit() async {
      if (busy.value || !ready) return;
      busy.value = true;
      error.value = null;
      try {
        await ref.read(securityLockActionsProvider).secure(current.text, next.text);
        if (!context.mounted) return;
        final router = GoRouter.of(context);
        try {
          await ref.read(lockSignOutProvider)();
        } catch (_) {
          // The server has already signed every phone out; logging in again is next either way.
        }
        if (!context.mounted) return;
        _closeLockPages(context);
        router.go(LoginRoute().location);
      } catch (e) {
        if (context.mounted) error.value = failureText(e);
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    return _LockPage(
      buttons: [KitPrimaryButton(key: const Key('lock-secure-submit'), label: tr.lockSecureButton, busy: busy.value, onPressed: ready ? submit : null)],
      children: [
        Text(tr.lockSecureTitle, style: context.typo.headlineSmall.copyWith(fontSize: 24, height: 1.35, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
        const Gap(8),
        Text(tr.lockSecureBody, style: context.typo.bodyMedium.copyWith(fontSize: 14, height: 1.5, fontWeight: FontWeight.w500, color: AppColors.grey800)),
        const Gap(18),
        _PasswordField(key: const Key('lock-current-password'), label: tr.lockCurrentPassword, controller: current),
        const Gap(14),
        _PasswordField(key: const Key('lock-new-password'), label: tr.lockNewPassword, controller: next, hint: tr.lockNewPasswordHint),
        const Gap(12),
        PasswordValidationChecklist(passwordController: next, isPasswordValid: (met) => rulesMet.value = met),
        if (error.value != null) ...[const Gap(12), KitBanner(key: const Key('lock-error'), tone: KitTone.warn, text: error.value!)],
      ],
    );
  }
}

/// What the page says for the server's reason when the proof did not pass.
String faceProofFailure(String? reason) => switch (reason) {
      'NOT_YOUR_ID' => tr.lockFaceNotYours,
      'FACE_MISMATCH' || 'LIVENESS_FAILED' || 'FACE_NOT_DETECTED' || 'MULTIPLE_FACES' => tr.lockFaceNoMatch,
      _ => tr.lockFaceOther,
    };

/// Takes the selfie for [FaceProofScreen]. Stood in for by tests.
final selfiePickerProvider = Provider<Future<Uint8List?> Function()>((ref) => () => pickSelfie(upload: false));

/// Uploads the selfie and answers with where it is kept. Stood in for by tests.
final selfieUploadProvider = Provider<Future<String> Function(WidgetRef ref, Uint8List jpeg)>(
  (_) => (ref, jpeg) => ref.uploadProof(XFile.fromData(jpeg, name: 'selfie.jpg', mimeType: 'image/jpeg'), folder: 'kyc', scope: 'selfie'),
);

/// "It was me", on the phone that set the lock off: the NIN or BVN this account is verified with, and a selfie.
/// With [forBankChange] it is asked before a payout bank change from a phone the server can't identify instead, and
/// [onUnlocked] runs once the change may go through.
class FaceProofScreen extends HookConsumerWidget {
  const FaceProofScreen({super.key, required this.onUnlocked, this.forBankChange = false});
  final VoidCallback onUnlocked;
  final bool forBankChange;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final idType = useState('NIN');
    final number = useTextEditingController();
    useListenable(number);
    final selfie = useState<Uint8List?>(null);
    final busy = useState(false);
    final error = useState<String?>(null);
    final ready = number.text.length == 11 && selfie.value != null;
    final idName = idType.value == 'BVN' ? tr.idTypeBvn : tr.idTypeNin;

    Future<void> take() async {
      if (busy.value) return;
      error.value = null;
      try {
        final picked = await ref.read(selfiePickerProvider)();
        if (picked != null && context.mounted) selfie.value = picked;
      } catch (_) {
        if (context.mounted) error.value = tr.selfieReadFailed;
      }
    }

    Future<void> submit() async {
      final jpeg = selfie.value;
      if (busy.value || !ready || jpeg == null) return;
      busy.value = true;
      error.value = null;
      try {
        final String key;
        try {
          key = await ref.read(selfieUploadProvider)(ref, jpeg);
        } catch (_) {
          if (context.mounted) error.value = tr.selfieUploadFailed;
          return;
        }
        final r = await ref.read(securityLockActionsProvider).proveByFace(number: number.text, idType: idType.value, selfieKey: key, purpose: forBankChange ? 'BANK_CHANGE' : 'UNLOCK');
        if (!context.mounted) return;
        if (r['status'] == 'VERIFIED') {
          onUnlocked();
          return;
        }
        // The day's last try for a bank change locked the account: back to the bank form, which shows the lock.
        if (r['locked'] == true) {
          _closeLockPages(context);
          return;
        }
        final left = (r['attemptsLeft'] as num?)?.toInt();
        error.value = [faceProofFailure(r['reason'] as String?), if (left != null) tr.lockFaceTriesLeft(left)].join(' ');
        // A selfie that did not pass is not sent twice.
        selfie.value = null;
      } catch (e) {
        if (context.mounted) error.value = failureText(e);
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    return _LockPage(
      buttons: [KitPrimaryButton(key: const Key('lock-face-submit'), label: forBankChange ? tr.bankIdCheckSubmit : tr.lockFaceSubmit, busy: busy.value, onPressed: ready ? submit : null)],
      children: [
        Text(forBankChange ? tr.bankIdCheckTitle : tr.lockFaceTitle, style: context.typo.headlineSmall.copyWith(fontSize: 24, height: 1.35, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
        const Gap(8),
        Text(forBankChange ? tr.bankIdCheckBody : tr.lockFaceBody, style: context.typo.bodyMedium.copyWith(fontSize: 14, height: 1.5, fontWeight: FontWeight.w500, color: AppColors.grey800)),
        const Gap(18),
        KitSegments<String>(
          items: [('NIN', tr.idTypeNin, null), ('BVN', tr.idTypeBvn, null)],
          value: idType.value,
          onChanged: (v) => idType.value = v,
        ),
        const Gap(14),
        Text(tr.lockFaceNumber(idName), style: context.typo.labelMedium.copyWith(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
        const Gap(6),
        TextField(
          key: const Key('lock-face-number'),
          controller: number,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(11)],
        ),
        const Gap(14),
        KitCard(
          key: const Key('lock-face-selfie'),
          onTap: busy.value ? null : take,
          child: Row(
            children: [
              KitIconBox(selfie.value == null ? PhosphorIconsDuotone.camera : PhosphorIconsFill.checkCircle, fg: selfie.value == null ? AppColors.brandDeep : AppColors.success, bg: selfie.value == null ? AppColors.brandTint : AppColors.successLight),
              const Gap(12),
              Expanded(
                child: Text(selfie.value == null ? tr.lockFaceTakeSelfie : tr.lockFaceSelfieReady, style: context.typo.labelMedium.copyWith(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
              ),
              if (selfie.value != null) Text(tr.lockFaceRetake, style: context.typo.bodySmall.copyWith(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.brandDeep)),
            ],
          ),
        ),
        if (error.value != null) ...[const Gap(12), KitBanner(key: const Key('lock-error'), tone: KitTone.warn, text: error.value!)],
      ],
    );
  }
}

/// Before a payout bank change from a phone the server can't identify: the account's ID and a selfie. True once the
/// change may go through; false when the person backs out or the check doesn't pass.
Future<bool> proveForBankChange(BuildContext context, WidgetRef ref) async {
  var passed = false;
  await _push(context, FaceProofScreen(forBankChange: true, onUnlocked: () {
    passed = true;
    _closeLockPages(context);
  }));
  return passed;
}

/// Run once Home is on screen, and before a bank is added: shows the lock page when the account is locked.
/// True when it did, so the caller stops what it was about to do.
Future<bool> showLockIfLocked(BuildContext context, WidgetRef ref, {SecurityLock? known}) async {
  SecurityLock lock;
  try {
    lock = known ?? await ref.read(securityLockProvider.future);
  } catch (_) {
    return false; // Can't be read: every money path is still refused by the server while an account is locked.
  }
  if (!lock.locked || !context.mounted) return false;
  await TakeoverScreen.open(context, lock);
  return true;
}
