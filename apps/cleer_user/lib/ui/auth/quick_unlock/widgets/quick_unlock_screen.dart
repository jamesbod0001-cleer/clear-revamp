import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/config/assets.gen.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/services/biometric_service.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/auth/log_out/view_model/log_out_view_model.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/utils/keys.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

/// Gap 16 — shown on cold start when a session exists and biometrics are enabled.
/// Route: QuickUnlockRoute (/unlock). Router redirect: signed-in + biometricEnabled + !unlockedThisSession → /unlock.
class QuickUnlockScreen extends HookConsumerWidget {
  const QuickUnlockScreen({super.key, this.redirectTo});
  final String? redirectTo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(userProfileProvider).value;
    final scanning = useState(false);

    Future<void> unlock() async {
      if (scanning.value) return;
      scanning.value = true;
      final ok = await ref.read(biometricServiceProvider).unlock(reason: tr.unlockCleer);
      scanning.value = false;
      if (!ok || !context.mounted) return;
      ref.read(sessionUnlockedProvider.notifier).unlock();
      redirectTo != null ? context.go(redirectTo!) : HomeRoute().go(context);
    }

    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) => unlock());
      return null;
    }, const []);

    final masked = user == null || user.phoneNumber.length < 8
        ? ''
        : '${user.phoneNumber.substring(0, 7)} ••• ${user.phoneNumber.substring(user.phoneNumber.length - 4)}';

    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [AppColors.heroTop, AppColors.surfaceMuted])),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
            child: Column(children: [
              Assets.icons.cleerPrimaryLogo.svg(height: 26, colorFilter: const ColorFilter.mode(AppColors.onHero, BlendMode.srcIn)),
              const Gap(48),
              CircleAvatar(
                radius: 42,
                backgroundColor: Colors.white,
                child: Text(user == null ? '' : '${user.firstName[0]}${user.lastName[0]}',
                    style: context.typo.headlineSmall.copyWith(color: context.color.secondary)),
              ),
              const Gap(18),
              Text(tr.welcomeBack1992e(user?.firstName ?? ''),
                  textAlign: TextAlign.center, style: context.typo.headlineSmall.copyWith(color: AppColors.onHero)),
              const Gap(6),
              Text(masked, style: context.typo.bodyMedium.copyWith(color: AppColors.onHeroSoft)),
              const Spacer(),
              GestureDetector(
                onTap: unlock,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: scanning.value ? AppColors.primary : Colors.white,
                    boxShadow: scanning.value
                        ? [const BoxShadow(color: AppColors.primaryA20, spreadRadius: 14)]
                        : null,
                  ),
                  child: Center(child: PhosphorIcon(PhosphorIconsDuotone.fingerprint, size: 44, color: AppColors.brandDeep)),
                ),
              ),
              const Gap(16),
              Text(scanning.value ? tr.verifying : tr.tapToUnlock,
                  style: context.typo.titleSmall.copyWith(color: context.color.secondary)),
              const Spacer(),
              TextButton(
                onPressed: () => LoginRoute(redirectTo: redirectTo).go(context),
                style: TextButton.styleFrom(foregroundColor: AppColors.brandDeep),
                child: Text(tr.logInWithPassword),
              ),
              // Prototype v2: someone else's phone, or another account: sign this one out and start from the login page.
              if (user != null && user.firstName.trim().isNotEmpty)
                TextButton(
                  key: const ValueKey('quick-unlock-switch-account'),
                  onPressed: () async {
                    await ref.read(logOutViewModelProvider.notifier).logOut();
                    if (context.mounted) LoginRoute().go(context);
                  },
                  style: TextButton.styleFrom(foregroundColor: AppColors.grey600),
                  child: Text(tr.pfxSwitchAccount(user.firstName.trim())),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// In-memory flag: has the user passed biometrics since the app launched?
class SessionUnlocked extends Notifier<bool> {
  @override
  bool build() {
    final listener = AppLifecycleListener(onHide: _onHide, onShow: _onShow);
    ref.onDispose(listener.dispose);
    return false;
  }

  void unlock() => state = true;

  static const _relockAfter = Duration(seconds: 60);
  DateTime? _hiddenAt;

  void _onHide() => _hiddenAt = DateTime.now();

  /// Locks again after time in the background. The router only checks on navigation, so go there directly.
  void _onShow() {
    final hiddenAt = _hiddenAt;
    _hiddenAt = null;
    if (!state || hiddenAt == null || DateTime.now().difference(hiddenAt) < _relockAfter) return;
    state = false;
    final context = cleerNavigatorKey.currentContext;
    if (context == null || ref.read(biometricEnabledProvider).value != true) return;
    final router = GoRouter.of(context);
    router.go(QuickUnlockRoute(redirectTo: router.state.uri.toString()).location);
  }
}

final sessionUnlockedProvider = NotifierProvider<SessionUnlocked, bool>(SessionUnlocked.new);
