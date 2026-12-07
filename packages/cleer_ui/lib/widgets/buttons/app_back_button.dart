import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

class AppBackButton extends StatelessWidget {
  const AppBackButton({super.key, this.onPressed});
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      style: IconButton.styleFrom(
        tapTargetSize: .shrinkWrap,
        visualDensity: .compact,
        padding: EdgeInsets.zero,
        minimumSize: Size(0, 0),
      ),
      // A page opened directly (a link, a reload, a redirect) has nothing behind it: go to the start instead.
      onPressed: onPressed ?? () => context.canPop() ? context.pop() : context.go('/'),
      icon: PhosphorIcon(PhosphorIconsRegular.arrowLeft),
    );
  }
}
