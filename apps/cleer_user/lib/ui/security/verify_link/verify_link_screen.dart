import 'package:cleer/routing/routes.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer_core/config/app_config.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

/// "Verify a link" — paste any link; Cleer says if it's genuine, expired/revoked, or fake.
/// Route: VerifyLinkRoute (/verify_link). Backend: verifyCleerLink(url) query (guest + auth).
enum LinkCheck { genuine, expired, revoked, notFound, notCleer, unavailable }

class VerifyLinkScreen extends HookConsumerWidget {
  const VerifyLinkScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final input = useTextEditingController();
    useListenable(input);
    final result = useState<LinkCheck?>(null);
    final busy = useState(false);

    Future<void> check() async {
      final url = input.text.trim();
      if (url.isEmpty || busy.value) return;
      result.value = null;
      busy.value = true;
      try {
        final r = await runPublic(
          ref.read(growthRepositoryProvider),
          'verifyLink',
          {'url': url},
        );
        if (!context.mounted || input.text.trim() != url) return;
        result.value = switch (r?['status']) {
          'GENUINE' => LinkCheck.genuine,
          'EXPIRED' => LinkCheck.expired,
          'REVOKED' => LinkCheck.revoked,
          'NOT_FOUND' => LinkCheck.notFound,
          'LOOKALIKE' || 'NOT_CLEER' => LinkCheck.notCleer,
          _ => LinkCheck.unavailable,
        };
      } catch (_) {
        if (context.mounted && input.text.trim() == url) {
          result.value = LinkCheck.unavailable;
        }
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    final r = result.value;
    final (bg, fg, icon, title, body) = switch (r) {
      LinkCheck.genuine => (
        context.color.successLight,
        context.color.success,
        PhosphorIconsFill.sealCheck,
        tr.genuineCleerLink,
        tr.scamShieldGenuineHelp,
      ),
      LinkCheck.expired || LinkCheck.revoked => (
        context.color.warningLight,
        context.color.warning,
        PhosphorIconsFill.clockCountdown,
        tr.linkNoLongerActive,
        tr.itWasRealButHasExpired,
      ),
      LinkCheck.notFound => (
        context.color.warningLight,
        context.color.warning,
        PhosphorIconsFill.question,
        tr.weCouldnTFindThisLink,
        tr.scamShieldNotFoundHelp,
      ),
      LinkCheck.notCleer => (
        context.color.errorLight,
        context.color.error,
        PhosphorIconsFill.warningOctagon,
        tr.notACleerLink,
        tr.scamShieldUnsafeHelp,
      ),
      LinkCheck.unavailable => (
        context.color.warningLight,
        context.color.warning,
        PhosphorIconsFill.question,
        tr.scamShieldUnavailable,
        tr.scamShieldUnavailableHelp,
      ),
      null => (
        Colors.transparent,
        Colors.transparent,
        PhosphorIconsRegular.question,
        '',
        '',
      ),
    };

    return Scaffold(
      appBar: AppBar(title: Text(tr.scamShieldTitle)),
      body: ListView(
        padding: Dimens.of(context).edgeInsetsScreenSymmetric,
        children: [
          Text(tr.scamShieldIntro, style: context.typo.bodyMedium),
          const Gap(12),
          TextField(
            controller: input,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => check(),
            decoration: InputDecoration(
              hintText: tr.pasteALink,
              suffixIcon: IconButton(
                tooltip: tr.pasteALink,
                icon: PhosphorIcon(PhosphorIconsRegular.clipboardText),
                onPressed: busy.value
                    ? null
                    : () async {
                        final text = (await Clipboard.getData(
                          'text/plain',
                        ))?.text;
                        if (!context.mounted || busy.value || text == null) {
                          return;
                        }
                        input.text = text;
                        result.value = null;
                      },
              ),
            ),
            onChanged: (_) => result.value = null,
          ),
          const Gap(12),
          FilledButton.icon(
            onPressed: busy.value || input.text.trim().isEmpty ? null : check,
            icon: PhosphorIcon(PhosphorIconsBold.shieldCheck),
            label: Text(busy.value ? tr.checking : tr.checkLink),
          ),
          if (r != null) ...[
            const Gap(16),
            Semantics(
              liveRegion: true,
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: fg.withValues(alpha: .4), width: 2),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PhosphorIcon(icon, color: fg, size: 30),
                    const Gap(12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: context.typo.titleMedium.copyWith(color: fg),
                          ),
                          const Gap(4),
                          Text(
                            body,
                            style: context.typo.bodySmall.copyWith(
                              color: context.color.grey800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const Gap(24),
          Card(
            child: ListTile(
              leading: const PhosphorIcon(PhosphorIconsFill.shieldWarning),
              title: Text(tr.scamShieldTitle),
              subtitle: const Text('Check a person, spot fake alerts, see what protects you'),
              trailing: const Icon(Icons.chevron_right),
              // The full Scam Shield is for signed-in people; a visitor gets the free checker, which needs no account.
              onTap: () => (ref.read(authUseCaseProvider).value?.isAuthenticated ?? false)
                  ? const ScamShieldRoute().push(context)
                  : const ScamCheckRoute().push(context),
            ),
          ),
          const Gap(8),
          Card(
            child: ListTile(
              leading: const PhosphorIcon(PhosphorIconsRegular.shieldCheck),
              title: Text(tr.businessPaymentSafety),
            ),
          ),
          const Gap(16),
          Text(tr.howToSpotARealCleer, style: context.typo.titleSmall),
          Gap(8),
          for (final t in [
            tr.scamShieldOfficialLinks(AppConfig.publicHost),
            tr.theyOpenInTheCleerApp,
            tr.cleerNeverAsksYouToPay,
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(t, style: context.typo.bodySmall),
            ),
        ],
      ),
    );
  }
}
