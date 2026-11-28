import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

class NavigationConfig {
  static List<NavigationDestination> getDestinations(BuildContext context) {
    final commonDestinations = [
      NavigationDestination(
        icon: PhosphorIcon(PhosphorIconsRegular.house),
        selectedIcon:
            PhosphorIcon(PhosphorIconsFill.house),
        label: tr.home,
      ),
      NavigationDestination(
        icon: PhosphorIcon(PhosphorIconsRegular.handshake),
        selectedIcon: PhosphorIcon(
          PhosphorIconsFill.handshake,
        ),
        label: tr.agreements,
      ),
    ];

    if (context.isMobile) {
      return [
        ...commonDestinations,
        NavigationDestination(
          icon: PhosphorIcon(PhosphorIconsRegular.userCircle),
          selectedIcon: PhosphorIcon(
            PhosphorIconsFill.userCircle,
          ),
          label: tr.profile,
        ),
      ];
    } else {
      return [
        ...commonDestinations,
        NavigationDestination(
          icon: PhosphorIcon(PhosphorIconsRegular.clockCounterClockwise),
          selectedIcon: PhosphorIcon(
            PhosphorIconsFill.clockCounterClockwise,
          ),
          label: tr.activity,
        ),
      ];
    }
  }
}
