import 'package:cleer/domain/providers/notification_settings_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText, runGrowth;
import 'package:cleer/domain/services/biometric_service.dart';
import 'package:cleer/domain/services/home_privacy.dart';
import 'package:cleer/domain/services/money_check.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/money_move_gate.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Profile → Account & Security → Sharing this phone? What to switch on when family or shop staff use the same
/// phone. Each switch is the real setting: nothing here is remembered only by this page.
class SharedPhoneScreen extends HookConsumerWidget {
  const SharedPhoneScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locked = ref.watch(biometricEnabledProvider).value ?? false;
    final amountsHidden = ref.watch(hideAmountsProvider).value ?? false;
    final askAgain = ref.watch(askBeforeMoneyProvider);
    final notifications = ref.watch(notificationSettingsProvider);
    final busy = useState(false);

    void say(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

    Future<void> setLock(bool on) async {
      final service = ref.read(biometricServiceProvider);
      if (on && !await service.isAvailable()) {
        if (context.mounted) say(tr.biometricsArenTSetUpOn);
        return;
      }
      // Turning it on asks for the fingerprint or face once, so the person switching it on is the one it will open for.
      if (on && !await service.unlock(reason: tr.confirmToTurnOnBiometricUnlock)) return;
      await service.setEnabled(on);
      ref.invalidate(biometricEnabledProvider);
    }

    // Switching it on or off is itself checked, so only the account holder can change what the phone asks for.
    Future<void> setAskAgain(bool on) async {
      if (!await confirmItsYou(context, ref, reason: on ? tr.moneyCheckTurnOnReason : tr.moneyCheckTurnOffReason)) return;
      await ref.read(askBeforeMoneyProvider.notifier).set(on);
    }

    Future<void> setHideDetails(bool hidden) async {
      if (busy.value) return;
      busy.value = true;
      try {
        await runGrowth(ref.read(growthRepositoryProvider), 'notificationPrivacySet', {'hidden': hidden});
        ref.invalidate(notificationSettingsProvider);
        await ref.read(notificationSettingsProvider.future);
      } catch (e) {
        if (context.mounted) say(failureText(e));
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(tr.sharedPhoneTitle), backgroundColor: AppColors.background),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
                  children: [
                    Text(
                      tr.sharedPhoneLead,
                      style: context.typo.bodyMedium.copyWith(fontSize: 14, height: 1.5, fontWeight: FontWeight.w500, color: AppColors.grey800),
                    ),
                    const Gap(12),
                    KitCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          _Setting(
                            switchKey: const Key('shared-lock'),
                            title: tr.sharedLock,
                            subtitle: kIsWeb ? tr.availableInTheCleerApp : tr.sharedLockSub,
                            value: locked && !kIsWeb,
                            onChanged: kIsWeb ? null : setLock,
                          ),
                          const Divider(height: 1, thickness: 1, color: AppColors.surfaceSoft),
                          // Paying and changing a payout bank. Releasing is not on this switch: the server asks
                          // for the password on every release, whatever the phone says (see the note below).
                          _Setting(
                            switchKey: const Key('shared-ask-again'),
                            title: tr.sharedAskAgain,
                            subtitle: tr.sharedAskAgainSwitchSub,
                            value: askAgain.value ?? false,
                            onChanged: askAgain.hasValue ? setAskAgain : null,
                          ),
                          const Divider(height: 1, thickness: 1, color: AppColors.surfaceSoft),
                          _Setting(
                            switchKey: const Key('shared-hide-amounts'),
                            title: tr.sharedHideAmounts,
                            subtitle: tr.sharedHideAmountsSub,
                            value: amountsHidden,
                            onChanged: (on) => ref.read(hideAmountsProvider.notifier).set(on),
                          ),
                          const Divider(height: 1, thickness: 1, color: AppColors.surfaceSoft),
                          _Setting(
                            switchKey: const Key('shared-hide-notifications'),
                            title: tr.sharedHideNotifications,
                            subtitle: tr.sharedHideNotificationsSub,
                            value: notifications.value?.hideDetails ?? false,
                            // Saved on the account, so it waits for the saved settings and for a sign-in.
                            onChanged: busy.value || !notifications.hasValue ? null : (on) => guestGuard(context, ref, () => setHideDetails(on)),
                          ),
                        ],
                      ),
                    ),
                    const Gap(12),
                    KitNote(key: const Key('shared-note'), text: tr.sharedNoteWithRelease, icon: PhosphorIconsFill.lockSimple),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
                child: SizedBox(
                  height: 48,
                  child: TextButton(
                    key: const Key('shared-sign-out'),
                    style: TextButton.styleFrom(foregroundColor: AppColors.error),
                    onPressed: () => guestGuard(context, ref, () async {
                      await ref.read(authUseCaseProvider.notifier).signOut();
                      if (context.mounted) LoginRoute().go(context);
                    }),
                    child: Text(tr.sharedSignOut),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One setting: what it does, a line underneath, and its switch (or a fixed label where it cannot be switched).
class _Setting extends StatelessWidget {
  const _Setting({required this.title, required this.subtitle, this.value = false, this.onChanged, this.switchKey, this.trailing});
  final String title, subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Key? switchKey;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: context.typo.labelMedium.copyWith(fontSize: 14, height: 1.3, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                  Text(subtitle, style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.4, fontWeight: FontWeight.w400, color: AppColors.grey600)),
                ],
              ),
            ),
            const Gap(12),
            trailing ??
                Semantics(
                  label: title,
                  child: Switch.adaptive(key: switchKey, value: value, activeTrackColor: AppColors.brandDeep, onChanged: onChanged),
                ),
          ],
        ),
      );
}
