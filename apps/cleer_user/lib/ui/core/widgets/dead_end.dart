import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

const _navy = AppColors.secondary;

/// The way out of a page that has nothing else to offer (a bad link, a page that doesn't exist).
/// Someone signed in goes back to their Home; a visitor goes to the start of Cleer, where they can sign up or log in.
class GoToCleerButton extends ConsumerWidget {
  const GoToCleerButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(authUseCaseProvider).value?.isAuthenticated ?? false;
    return TextButton(
      onPressed: () => signedIn ? HomeRoute().go(context) : context.go('/'),
      child: Text(signedIn ? 'Back to Home' : 'Go to Cleer', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: _navy)),
    );
  }
}

/// The main thing to do next on a dead-end page, above [GoToCleerButton].
class DeadEndAction extends StatelessWidget {
  const DeadEndAction({super.key, required this.label, required this.onPressed, this.filled = false});
  final String label;
  final VoidCallback onPressed;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
    return SizedBox(
      width: 260,
      height: 46,
      child: filled
          ? FilledButton(onPressed: onPressed, style: FilledButton.styleFrom(backgroundColor: _navy, foregroundColor: Colors.white, shape: shape), child: Text(label))
          : OutlinedButton(onPressed: onPressed, style: OutlinedButton.styleFrom(foregroundColor: _navy, side: const BorderSide(color: _navy), shape: shape), child: Text(label)),
    );
  }
}

/// Shown for an address the app doesn't have.
class NotFoundScreen extends StatelessWidget {
  const NotFoundScreen({super.key});
  static const path = '/not_found';

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('We can’t find that page', textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                const SizedBox(height: 8),
                const Text('The address may be mistyped, or the page may have moved. If someone sent you a payment link, check it before you pay.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.45, color: AppColors.grey700)),
                const SizedBox(height: 18),
                DeadEndAction(label: 'Check a link', filled: true, onPressed: () => const VerifyLinkRoute().push(context)),
                const SizedBox(height: 6),
                const GoToCleerButton(),
              ]),
            ),
          ),
        ),
      );
}
