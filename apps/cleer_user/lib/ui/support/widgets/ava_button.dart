import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/routing/router.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/support/view_model/support_chat_view_model.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show runGrowth;
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'dart:async';
import 'package:cleer_ui/icons/cleer_icons.dart';

/// Where Ava's tab is not shown: her own chat, and the screens before someone is signed in (or while the app is
/// locked). Everywhere else she sits on the right edge, inside the page's margin, so she covers nothing
/// (CEO, prototype v2, 22 Dec 2026).
const _hiddenOn = ['/help_support', '/splash', '/onboarding', '/unlock'];

/// How many sheets, dialogs and menus are open. Ava's tab is drawn above every page, so it steps aside for them.
final ValueNotifier<int> openPopups = ValueNotifier(0);

/// Counts popups on one navigator. Each navigator needs its own observer; they share [openPopups].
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

/// Pushes a full page that has its own bottom buttons. Ava's tab used to hide over such pages; as a slim tab in the
/// margin she no longer covers their buttons, so this is now a plain push, kept for the places that call it.
Future<T?> pushOverAppActions<T>(NavigatorState navigator, Route<T> route) => navigator.push(route);

/// Whether Ava's tab belongs on this page.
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

/// The tab's size: [handleWidth] is drawn, [touchWidth] takes taps (both fit in a page's 16 px side margin).
const double handleWidth = 14, handleHeight = 64, touchWidth = 18;

/// Where the tab starts, measured up from the bottom of the screen, and how close to the top and bottom it may go.
const double handleStartFromBottom = 196, handleMinFromBottom = 96, handleTopGap = 160;

/// The tab's distance from the bottom after a drag, kept on screen.
double clampHandle(double fromBottom, double screenHeight) =>
    fromBottom.clamp(handleMinFromBottom, (screenHeight - handleTopGap).clamp(handleMinFromBottom, double.infinity)).toDouble();

/// "Ask Ava" on every signed-in page: a slim tab on the right edge that can be dragged up or down. Tapping it opens her
/// chat about the page. Placed once above the whole app (app.dart), so pages opened on top of the tabs have it too.
///
/// A chat left unused is archived after [avaIdleLimit] (a "Keep chatting" note shows shortly before); the tab itself
/// never goes away. (It used to vanish for the rest of the session after two and a half minutes on any page.)
class AvaEdgeHandle extends HookConsumerWidget {
  const AvaEdgeHandle({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    useListenable(router.routerDelegate);
    final uri = router.routerDelegate.currentConfiguration.uri;
    final signedIn = ref.watch(userProfileProvider.select((u) => u.value != null));
    final guest = ref.watch(guestModeProvider);
    final popupOpen = useValueListenable(openPopups) > 0;
    final fromBottom = useState(handleStartFromBottom);
    final warning = useState(false);
    final lastChat = ref.watch(avaLastActivityProvider);

    // Only a chat that was used can go idle: a warning a little before the limit, then it is archived.
    useEffect(() {
      warning.value = false;
      if (lastChat == null) return null;
      final left = avaIdleLimit - DateTime.now().difference(lastChat);
      final warn = Timer(left - const Duration(seconds: 30) < Duration.zero ? Duration.zero : left - const Duration(seconds: 30), () => warning.value = true);
      final archive = Timer(left < Duration.zero ? Duration.zero : left, () {
        if (!avaChatIdle(ref.read(avaLastActivityProvider), DateTime.now())) return;
        warning.value = false;
        unawaited(_archiveAvaChat(ref));
        ref.read(avaLastActivityProvider.notifier).clear();
      });
      return () {
        warn.cancel();
        archive.cancel();
      };
    }, [lastChat]);

    if (!signedIn || guest || popupOpen || !showFloatingAppActions(uri)) return const SizedBox.shrink();
    final height = MediaQuery.sizeOf(context).height;
    final bottom = clampHandle(fromBottom.value, height);

    void open() {
      ref.read(avaContextProvider.notifier).set(avaContextFor(uri));
      router.push(HelpSupportRoute().location);
    }

    return Stack(children: [
      if (warning.value)
        Positioned(
          right: touchWidth + 4,
          bottom: bottom + handleHeight / 2 - 14,
          child: GestureDetector(
            onTap: () => ref.read(avaLastActivityProvider.notifier).touch(),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(12)),
              child: Text(tr.keepChatting, style: context.typo.labelSmall.copyWith(color: AppColors.brandDeep)),
            ),
          ),
        ),
      Positioned(
        right: 0,
        bottom: bottom,
        child: Semantics(
          button: true,
          label: tr.askAva,
          hint: tr.avaHandleHint,
          excludeSemantics: true,
          child: Tooltip(
            message: tr.avaHandleHint,
            child: GestureDetector(
              key: const ValueKey('ava-edge-handle'),
              behavior: HitTestBehavior.opaque,
              onTap: open,
              onVerticalDragUpdate: (d) => fromBottom.value = clampHandle(fromBottom.value - d.delta.dy, height),
              child: SizedBox(
                width: touchWidth,
                height: handleHeight,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Container(
                    width: handleWidth,
                    height: handleHeight,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: AppColors.brandDeep,
                      borderRadius: BorderRadius.horizontal(left: Radius.circular(10)),
                      boxShadow: [BoxShadow(color: AppColors.heroShadow, blurRadius: 12, offset: Offset(-2, 4))],
                    ),
                    child: const PhosphorIcon(PhosphorIconsFill.sparkle, size: 11, color: AppColors.primary),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}
