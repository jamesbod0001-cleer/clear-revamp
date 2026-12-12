import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/localization/user_error.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Recoverable failures must not fall through to widgets requiring loaded data.
class RequestFailureView extends StatelessWidget {
  const RequestFailureView({
    super.key,
    required this.error,
    required this.onRetry,
    this.note,
    this.wayOut = false,
  });
  final Object error;
  final VoidCallback onRetry;
  final String? note;

  /// For a failure that fills a whole page with no bar or back arrow of its own: adds "Back" (or "Go to home" when
  /// there is nothing to go back to), so a problem "Try again" cannot fix is never a dead end.
  final bool wayOut;
  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.cloud_off_rounded,
              size: 40,
              color: AppColors.secondary,
            ),
            const SizedBox(height: 16),
            Text(userErrorText(error), textAlign: TextAlign.center),
            if (note != null) ...[
              const SizedBox(height: 12),
              Text(note!, textAlign: TextAlign.center),
            ],
            const SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: Text(tr.tryAgain),
            ),
            if (wayOut) ...[
              const SizedBox(height: 8),
              TextButton(
                key: const Key('failureWayOut'),
                onPressed: () => context.canPop() ? context.pop() : context.go('/home'),
                child: Text(context.canPop() ? tr.back : tr.goToHome),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
