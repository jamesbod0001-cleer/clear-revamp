import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/support/view_model/support_chat_view_model.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show runGrowth;
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'dart:async';
import 'package:cleer_ui/icons/cleer_icons.dart';

/// Paths where the button would get in the way of money or typing, or sit on top of the page's own buttons.
const _hiddenOn = ['/help_support', '/chat', '/dispute', '/payment', '/create', '/accept', '/kyc', '/verify_id', '/unlock',
    '/delivery', '/storefront', '/account_security', '/manage_notifications', '/payout_destination'];

/// How many sheets, dialogs and menus are open inside the tabs. The button is drawn above the tabs,
/// so it would otherwise sit on top of a sheet's own buttons.
final ValueNotifier<int> openPopups = ValueNotifier(0);

/// Counts popups on one tab's navigator. Each navigator needs its own observer; they share [openPopups].
class PopupCountObserver extends NavigatorObserver {
  void _change(Route<dynamic>? route, int by) {
    if (route is PopupRoute) openPopups.value = (openPopups.value + by).clamp(0, 1 << 20);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _change(route, 1);
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _change(route, -1);
  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _change(route, -1);
  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _change(oldRoute, -1);
    _change(newRoute, 1);
  }
}

/// Pushes a full page that has its own bottom buttons (the pay step opened from a deal) and hides the floating
/// button while it is open. Such a page is pushed on top of a tab without changing the path, so the path list
/// below can't hide the button for it.
Future<T?> pushOverAppActions<T>(NavigatorState navigator, Route<T> route) async {
  openPopups.value++;
  try {
    return await navigator.push(route);
  } finally {
    openPopups.value = (openPopups.value - 1).clamp(0, 1 << 20);
  }
}

bool showFloatingAppActions(Uri uri) => !_hiddenOn.any(uri.path.contains);

/// What AVA is told about the current screen: the path with ids removed, and the agreement if one is open.
Map<String, dynamic> avaContextFor(Uri uri) {
  final id = RegExp(r'/agreements/details/([^/]+)').firstMatch(uri.path)?.group(1);
  return {
    'screen': uri.path.replaceAll(RegExp(r'/agreements/details/[^/]+'), '/agreements/details'),
    'agreementId': ?id,
  };
}

/// Archives Ava's current chat on the server. Best effort: a failure leaves the chat as it was.
Future<void> _archiveAvaChat(WidgetRef ref) async {
  try {
    await runGrowth(ref.read(growthRepositoryProvider), 'supportArchive');
  } catch (_) {}
}

/// "Ask AVA" on every signed-in screen.
class AvaButton extends HookConsumerWidget {
  const AvaButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final uri = GoRouterState.of(context).uri;
    if (ref.watch(guestModeProvider) || !showFloatingAppActions(uri)) return const SizedBox.shrink();
    final visible = useState(true);
    final warning = useState(false);
    final idleTimer = useRef<Timer?>(null);
    final closeTimer = useRef<Timer?>(null);

    void resetIdle() {
      idleTimer.value?.cancel();
      closeTimer.value?.cancel();
      visible.value = true;
      warning.value = false;
      idleTimer.value = Timer(const Duration(minutes: 2), () {
        warning.value = true;
        closeTimer.value = Timer(const Duration(seconds: 30), () {
          // The chat itself was used more recently than this button: it is not idle, so it is neither archived nor hidden.
          if (!avaChatIdle(ref.read(avaLastActivityProvider), DateTime.now())) {
            resetIdle();
            return;
          }
          visible.value = false;
          // Prototype: the chat is archived after idle (kept on the record, not shown as the current chat).
          unawaited(_archiveAvaChat(ref));
        });
      });
    }

    ref.listen(avaLastActivityProvider, (_, _) => resetIdle());
    useEffect(() {
      resetIdle();
      return () {
        idleTimer.value?.cancel();
        closeTimer.value?.cancel();
      };
    }, const []);

    if (!visible.value) return const SizedBox.shrink();
    final popupOpen = useValueListenable(openPopups) > 0;
    if (popupOpen) return const SizedBox.shrink();
    return GestureDetector(
      onTapDown: (_) => resetIdle(),
      onPanDown: (_) => resetIdle(),
      child: Stack(
        alignment: Alignment.bottomRight,
        children: [
          FloatingActionButton.small(
            heroTag: 'ava',
            tooltip: tr.askAva,
            backgroundColor: context.color.primary,
            foregroundColor: context.color.secondary,
            onPressed: () {
              resetIdle();
              ref.read(avaContextProvider.notifier).set(avaContextFor(uri));
              HelpSupportRoute().push(context);
            },
            child: PhosphorIcon(PhosphorIconsFill.sparkle, size: 20),
          ),
          if (warning.value)
            Positioned(
              bottom: 52,
              right: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.brandTint,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  l10n.keepChatting,
                  style: context.typo.labelSmall.copyWith(
                    color: AppColors.brandDeep,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
