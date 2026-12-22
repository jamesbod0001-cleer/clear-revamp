import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/widgets/request_failure_view.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';

/// Small pieces shared by the WhatsApp desk screens (ws7–ws12).

Widget wsLoading() => const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator(color: AppColors.brandDeep)));

Widget wsFailed(Object error, VoidCallback retry) => Padding(padding: const EdgeInsets.only(top: 24), child: RequestFailureView(error: error, onRetry: retry));

/// Back: the screen under this one, or [fallback] when the screen was opened on its own (a link, a notification).
VoidCallback wsBack(BuildContext context, String fallback) => () => context.canPop() ? context.pop() : context.go(fallback);

void wsSnack(BuildContext context, String text) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

void wsFailure(BuildContext context, Object e) => wsSnack(context, failureText(e));

/// Nothing to show yet: an icon, a line and what will show here.
class WsEmpty extends StatelessWidget {
  const WsEmpty({super.key, required this.icon, required this.title, required this.body});
  final IconData icon;
  final String title, body;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 24),
        child: Column(children: [
          KitPageHead(icon: icon, title: title, body: body, caution: false),
          const Gap(8),
        ]),
      );
}

/// One line of a menu: an icon, a title and a line under it.
class WsItem extends StatelessWidget {
  const WsItem({super.key, required this.icon, required this.title, required this.subtitle, required this.onTap, this.trailing});
  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: KitOptionTile(icon: icon, title: title, subtitle: subtitle.isEmpty ? null : subtitle, selected: false, onTap: onTap, trailing: trailing ?? const Icon(Icons.chevron_right, color: AppColors.grey600)),
      );
}
