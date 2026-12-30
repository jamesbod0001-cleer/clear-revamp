import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureCode, failureText;
import 'package:cleer/domain/providers/whatsapp/whatsapp_link_provider.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/business/tools/proto_kit.dart' show pt, w7;
import 'package:cleer/ui/common/proto_page.dart' show PP;
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

/// The green "Cleer on WhatsApp" banner with what connecting gives you, shared by the connect screen and settings.
class WhatsAppHero extends StatelessWidget {
  const WhatsAppHero({super.key, this.footer});
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    Widget perk(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(children: [
        Container(
          width: 30, height: 30,
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: .16), borderRadius: BorderRadius.circular(9)),
          child: Center(child: PhosphorIcon(icon, size: 16, color: PP.mint)),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: pt(13.5, c: Colors.white, h: 1.35))),
      ]),
    );
    return Container(
      key: const ValueKey('whatsapp-hero'),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [PP.greenDark, AppColors.green800]),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 46, height: 46,
            decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
            child: const Center(child: PhosphorIcon(PhosphorIconsFill.whatsappLogo, size: 28, color: AppColors.whatsapp)),
          ),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr.whatsAppHeroTitle, style: pt(19, w: w7, c: Colors.white, ls: -.01)),
            Text(tr.whatsAppHeroSubtitle, style: pt(13, c: PP.mint)),
          ])),
        ]),
        const SizedBox(height: 6),
        perk(PhosphorIconsBold.listChecks, tr.whatsAppPerkDeals),
        perk(PhosphorIconsBold.handshake, tr.whatsAppPerkStart),
        perk(PhosphorIconsBold.bellRinging, tr.whatsAppPerkUpdates),
        perk(PhosphorIconsBold.shieldCheck, tr.whatsAppPerkSafe),
        if (footer != null) ...[const SizedBox(height: 16), footer!],
      ]),
    );
  }
}

/// A big white button on the green banner.
Widget _heroButton({Key? key, required String label, required VoidCallback? onPressed, Widget? child}) => SizedBox(
  width: double.infinity,
  child: FilledButton(
    key: key,
    style: FilledButton.styleFrom(
      backgroundColor: Colors.white, foregroundColor: PP.greenDark, disabledBackgroundColor: Colors.white70,
      padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    onPressed: onPressed,
    child: child ?? Text(label),
  ),
);

/// Opened from the one-tap link Cleer sends on WhatsApp. Connecting needs the person signed in to Cleer,
/// so it proves they hold both the WhatsApp number and the Cleer account.
class ConnectWhatsAppScreen extends HookConsumerWidget {
  const ConnectWhatsAppScreen({super.key, required this.token});
  final String token;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(authUseCaseProvider).value?.isAuthenticated ?? false;
    final connected = useState(false);
    final busy = useState(false);
    final error = useState<String?>(null);
    // A wrong number spends the link on the server; the form then goes, leaving how to get a new one.
    final spent = useState(false);
    final typed = useTextEditingController();
    useListenable(typed);

    Widget page(List<Widget> children) => Scaffold(
      appBar: AppBar(title: Text(tr.whatsAppConnectTitle)),
      body: SafeArea(child: ListView(padding: const EdgeInsets.all(24), children: children)),
    );
    Widget icon(IconData i, Color c) => Padding(padding: const EdgeInsets.only(bottom: 16), child: Icon(i, size: 48, color: c));
    final theme = Theme.of(context);

    if (!signedIn) {
      return page([
        WhatsAppHero(
          footer: _heroButton(
            key: const ValueKey('whatsapp-sign-in'),
            label: tr.whatsAppSignInToConnect,
            onPressed: () => LoginRoute(redirectTo: '/w/$token').go(context),
          ),
        ),
      ]);
    }

    if (connected.value) {
      return page([
        icon(Icons.check_circle, PP.green),
        Text(tr.whatsAppConnectedDone, style: theme.textTheme.titleMedium),
        const SizedBox(height: 24),
        OutlinedButton(onPressed: () => HomeRoute().go(context), child: Text(tr.done)),
      ]);
    }

    final preview = ref.watch(whatsAppLinkPreviewProvider(token));
    return preview.when(
      loading: () => Scaffold(appBar: AppBar(title: Text(tr.whatsAppConnectTitle)), body: const Center(child: CircularProgressIndicator(color: AppColors.brandDeep))),
      error: (e, _) {
        final expired = failureCode(e) == 'NOT_AVAILABLE';
        return page([
          icon(expired ? Icons.link_off : Icons.error_outline, theme.colorScheme.error),
          Text(expired ? tr.whatsAppLinkExpired : failureText(e), style: theme.textTheme.bodyLarge),
          const SizedBox(height: 24),
          if (!expired) TextButton(onPressed: () => ref.invalidate(whatsAppLinkPreviewProvider(token)), child: Text(tr.tryAgain)),
          OutlinedButton(onPressed: () => HomeRoute().go(context), child: Text(tr.done)),
        ]);
      },
      data: (p) {
        final number = p['maskedNumber'] as String? ?? '';
        if (p['alreadyLinkedToYou'] == true) {
          return page([
            icon(Icons.check_circle_outline, AppColors.success),
            Text(tr.whatsAppAlreadyConnected, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(tr.whatsAppConnectedDone),
            const SizedBox(height: 24),
            OutlinedButton(onPressed: () => HomeRoute().go(context), child: Text(tr.done)),
          ]);
        }
        final user = ref.watch(userProfileProvider).value;
        final name = '${user?.firstName ?? ''} ${user?.lastName ?? ''}'.trim();
        // Any number other than the account's verified phone is typed in full before it connects: someone who opened a
        // link a scammer forwarded can't connect the scammer's WhatsApp with one tap.
        final mustType = p['confirmNumberNeeded'] == true || (p['confirmNumberNeeded'] == null && p['matchesVerifiedPhone'] != true);
        Future<void> connect() async {
          busy.value = true;
          error.value = null;
          try {
            await linkWhatsApp(ref, token, confirmNumber: mustType ? typed.text.trim() : null);
            connected.value = true;
          } catch (e) {
            final code = failureCode(e);
            if (code == 'NUMBER_MISMATCH') spent.value = true;
            error.value = code == 'NOT_AVAILABLE' ? tr.whatsAppLinkExpired : failureText(e);
          } finally {
            if (context.mounted) busy.value = false;
          }
        }

        final initials = [user?.firstName, user?.lastName].whereType<String>().where((x) => x.trim().isNotEmpty).map((x) => x.trim()[0].toUpperCase()).join();
        // WA-Connect: the question, then whose Cleer account this is, so someone who opened another person's link can see it.
        return page([
          Semantics(header: true, child: Text(tr.whatsAppConnectQuestion(number), style: theme.textTheme.titleLarge)),
          const SizedBox(height: 16),
          Container(
            key: const ValueKey('whatsapp-account-card'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
            child: Row(children: [
              ExcludeSemantics(
                child: CircleAvatar(
                  radius: 22,
                  backgroundColor: AppColors.brandTint,
                  child: initials.isEmpty
                      ? const PhosphorIcon(PhosphorIconsFill.user, size: 20, color: AppColors.secondary)
                      : Text(initials, style: pt(15, w: w7, c: AppColors.secondary)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (name.isNotEmpty) Text(tr.whatsAppConnectAccount(name), style: pt(15, w: w7)),
                if (p['matchesVerifiedPhone'] == true) ...[
                  if (name.isNotEmpty) const SizedBox(height: 4),
                  Row(children: [
                    const Icon(Icons.verified_outlined, size: 16, color: AppColors.success),
                    const SizedBox(width: 6),
                    Expanded(child: Text(tr.whatsAppVerifiedNumber, style: pt(13, c: AppColors.success))),
                  ]),
                ],
              ])),
            ]),
          ),
          const SizedBox(height: 16),
          Text(tr.whatsAppConnectExplain, style: theme.textTheme.bodyMedium?.copyWith(height: 1.45)),
          if (mustType) ...[
            const SizedBox(height: 12),
            Container(
              key: const ValueKey('whatsapp-other-number-warning'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: theme.colorScheme.errorContainer, borderRadius: BorderRadius.circular(12)),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.warning_amber_rounded, size: 20, color: theme.colorScheme.onErrorContainer),
                const SizedBox(width: 8),
                Expanded(child: Text(tr.whatsAppOtherNumberWarning, style: TextStyle(color: theme.colorScheme.onErrorContainer, height: 1.4))),
              ]),
            ),
            if (!spent.value) ...[
              const SizedBox(height: 16),
              TextField(
                key: const ValueKey('whatsapp-confirm-number'),
                controller: typed,
                enabled: !busy.value,
                keyboardType: TextInputType.phone,
                autofillHints: const <String>[],
                decoration: InputDecoration(labelText: tr.whatsAppTypeNumberLabel, hintText: tr.whatsAppTypeNumberHint),
              ),
            ],
          ],
          if (error.value != null) ...[
            const SizedBox(height: 16),
            Text(error.value!, style: TextStyle(color: theme.colorScheme.error)),
          ],
          if (spent.value) ...[
            const SizedBox(height: 16),
            Text(tr.whatsAppLinkSpent, key: const ValueKey('whatsapp-link-spent'), style: theme.textTheme.bodyMedium),
            const SizedBox(height: 24),
            OutlinedButton(onPressed: () => HomeRoute().go(context), child: Text(tr.done)),
          ] else ...[
          const SizedBox(height: 24),
          FilledButton(
            key: const ValueKey('whatsapp-connect'),
            style: FilledButton.styleFrom(
              backgroundColor: PP.greenDark, foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: busy.value || (mustType && typed.text.trim().length < 8) ? null : connect,
            child: busy.value
                ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(color: AppColors.brandDeep, strokeWidth: 2))
                : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    const PhosphorIcon(PhosphorIconsFill.whatsappLogo, size: 20, color: Colors.white),
                    const SizedBox(width: 8),
                    Text(tr.whatsAppConnectButton),
                  ]),
          ),
          const SizedBox(height: 8),
          // "Not me" connects nothing and goes to Profile, where they can see which account is signed in.
          TextButton(
            key: const ValueKey('whatsapp-not-me'),
            onPressed: busy.value ? null : () => ProfileRoute().go(context),
            child: Text(tr.whatsAppNotMe),
          ),
          ],
        ]);
      },
    );
  }
}

/// The WhatsApp row in settings: who it is connected to, and a way to disconnect.
class WhatsAppConnectionTile extends HookConsumerWidget {
  const WhatsAppConnectionTile({super.key, this.withHero = false});

  /// On the Cleer on WhatsApp page the banner always shows; in settings only while inviting someone to connect.
  final bool withHero;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(whatsAppStatusProvider);
    final busy = useState(false);
    final linked = status.value?['linked'] == true;
    final number = status.value?['maskedNumber'] as String? ?? '';
    final chatNumber = status.value?['chatNumber'] as String?;

    Future<void> disconnect() async {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(tr.whatsAppDisconnect),
          content: Text(tr.whatsAppDisconnectConfirm),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr.cancel)),
            TextButton(onPressed: () => Navigator.pop(c, true), child: Text(tr.whatsAppDisconnect)),
          ],
        ),
      );
      if (ok != true) return;
      busy.value = true;
      try {
        await unlinkWhatsApp(ref);
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    // Not connected yet and Cleer's number is known: invite them to start the chat, which sends the connect link.
    if (!linked && !status.isLoading && !status.hasError && chatNumber != null) {
      return Column(key: const ValueKey('whatsapp-connection'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        WhatsAppHero(
          footer: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr.whatsAppNotConnected, key: const ValueKey('whatsapp-status-line'), style: pt(13, c: PP.mint)),
            const SizedBox(height: 12),
            _heroButton(
            key: const ValueKey('whatsapp-open-chat'),
            label: tr.whatsAppOpenChat,
            onPressed: () => launchUrl(Uri.https('wa.me', '/$chatNumber', {'text': tr.whatsAppChatHello}), mode: LaunchMode.externalApplication),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              const PhosphorIcon(PhosphorIconsFill.whatsappLogo, size: 20, color: PP.greenDark),
              const SizedBox(width: 8),
              Text(tr.whatsAppOpenChat),
            ]),
          ),
          ]),
        ),
        const SizedBox(height: 8),
        Text(tr.whatsAppFree, textAlign: TextAlign.center, style: pt(12, c: PP.grey)),
      ]);
    }

    final row = ListTile(
      key: const ValueKey('whatsapp-connection'),
      contentPadding: EdgeInsets.zero,
      leading: PhosphorIcon(PhosphorIconsFill.whatsappLogo, color: linked ? AppColors.whatsapp : PP.grey),
      title: Text(tr.whatsAppRowTitle),
      // An error shows even while a retry is under way, so an offline customer isn't left looking at "…".
      subtitle: Text(status.hasError
          ? failureText(status.error!)
          : status.isLoading
          ? '…'
          : linked
          ? tr.whatsAppConnectedStatus(number)
          : tr.whatsAppNotConnected),
      // Offline or a failed read: say so and let them try again, rather than a dead row (or a stale Disconnect).
      trailing: status.hasError
          ? TextButton(
              key: const ValueKey('whatsapp-status-retry'),
              style: TextButton.styleFrom(minimumSize: const Size(0, 40)),
              onPressed: () => ref.invalidate(whatsAppStatusProvider),
              child: Text(tr.tryAgain),
            )
          : linked
          ? TextButton(
              // The app theme makes buttons full width, which a ListTile's trailing slot can't hold.
              style: TextButton.styleFrom(minimumSize: const Size(0, 40)),
              onPressed: busy.value ? null : disconnect,
              child: Text(tr.whatsAppDisconnect),
            )
          : null,
    );
    return withHero ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [const WhatsAppHero(), const SizedBox(height: 16), row]) : row;
  }
}

/// WA-Hero: "Cleer on WhatsApp", opened from Profile. Not connected: the banner, the status and Open WhatsApp.
/// Connected: the banner and the connected number with Disconnect.
class WhatsAppScreen extends StatelessWidget {
  const WhatsAppScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr.whatsAppHeroTitle)),
    body: SafeArea(child: ListView(padding: const EdgeInsets.all(20), children: const [WhatsAppConnectionTile(withHero: true)])),
  );
}
