import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/support/view_model/support_chat_view_model.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

/// Paths where the button would get in the way of money or typing.
const _hiddenOn = ['/help_support', '/chat', '/dispute', '/payment', '/create', '/accept', '/kyc', '/verify_id', '/unlock'];

bool showFloatingAppActions(Uri uri) => !_hiddenOn.any(uri.path.contains);

/// What AVA is told about the current screen: the path with ids removed, and the agreement if one is open.
Map<String, dynamic> avaContextFor(Uri uri) {
  final id = RegExp(r'/agreements/details/([^/]+)').firstMatch(uri.path)?.group(1);
  return {
    'screen': uri.path.replaceAll(RegExp(r'/agreements/details/[^/]+'), '/agreements/details'),
    'agreementId': ?id,
  };
}

/// "Ask AVA" on every signed-in screen.
class AvaButton extends ConsumerWidget {
  const AvaButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uri = GoRouterState.of(context).uri;
    if (ref.watch(guestModeProvider) || !showFloatingAppActions(uri)) return const SizedBox.shrink();
    return FloatingActionButton.small(
      heroTag: 'ava',
      tooltip: tr.askAva,
      backgroundColor: context.color.secondary,
      foregroundColor: context.color.primary,
      onPressed: () {
        ref.read(avaContextProvider.notifier).set(avaContextFor(uri));
        HelpSupportRoute().push(context);
      },
      child: PhosphorIcon(PhosphorIconsFill.sparkle, size: 20),
    );
  }
}
