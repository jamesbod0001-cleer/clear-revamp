import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/generated/assets.gen.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:flutter/material.dart';

/// Defines the visual variant styles for the primary application button.
enum PrimaryButtonVariant { primary, error }

class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.minimumSize,
    this.padding,
  }) : variant = PrimaryButtonVariant.primary;

  /// Named constructor specifically tailored for dangerous or error actions.
  const PrimaryButton.error({
    super.key,
    required this.onPressed,
    required this.child,
    this.minimumSize,
    this.padding,
  }) : variant = PrimaryButtonVariant.error;

  final Widget child;
  final VoidCallback? onPressed;
  final PrimaryButtonVariant variant;
  final Size? minimumSize;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    final isError = variant == PrimaryButtonVariant.error;

    final resolvedFallbackBg = isError
        ? context.color.error
        : context.color.primary;
    final resolvedForegroundColor = isError
        ? context.color.background
        : context.color.secondary;

    final resolvedAssetPath = isError
        ? Assets.images.liquidGlassButtonError
        : Assets.images.liquidGlassButtonPrimary;

    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        foregroundColor: resolvedForegroundColor,
        backgroundColor: Colors.transparent,
        disabledForegroundColor: context.color.grey600,
        disabledBackgroundColor: AppColors.cFFE4E7EC,
        padding: padding,
        minimumSize: minimumSize,
        backgroundBuilder: (context, states, internalChild) {
          final bool isDisabled = states.contains(WidgetState.disabled);
          return SizedBox.fromSize(
            size: minimumSize ?? Dimens.mobile.buttonMinimumSize,
            child: Container(
              clipBehavior: .antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(Dimens.radius.r8),
                // Gloss (owner, 19 Dec 2026): a soft shadow in the button's own colour. No pictures and no blur.
                boxShadow: isDisabled ? null : [BoxShadow(color: resolvedFallbackBg.withValues(alpha: 0.30), blurRadius: 14, offset: const Offset(0, 5))],
              ),

              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (isDisabled)
                    Container(color: AppColors.cFFE4E7EC)
                  else ...[
                    // The brand colour sits under the picture, so the button is never see-through
                    // while the picture loads or if it fails to load.
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color.lerp(resolvedFallbackBg, Colors.white, 0.28)!, resolvedFallbackBg],
                            stops: const [0, 0.62],
                          ),
                        ),
                      ),
                    ),
                    // The glass picture is drawn for the red button only: the main button has the gradient above.
                    if (isError) resolvedAssetPath.image(
                      fit: .none,
                      width: double.infinity,
                      height: double.infinity,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      frameBuilder:
                          (context, frameChild, frame, wasSynchronouslyLoaded) {
                            if (wasSynchronouslyLoaded || frame != null) {
                              return frameChild;
                            }
                            return AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              color: resolvedFallbackBg,
                            );
                          },
                    ),
                  ],
                  ?internalChild,
                ],
              ),
            ),
          );
        },
      ),
      child: child,
    );
  }
}
