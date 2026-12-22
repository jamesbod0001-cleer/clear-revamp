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
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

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
    // What the server said about the link (who made it, when, its stage, who it is locked to).
    final info = useState<Map<String, dynamic>>(const {});
    final checkedUrl = useState<String?>(null);
    final reported = useState(false);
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
        info.value = r is Map ? Map<String, dynamic>.from(r) : const {};
        checkedUrl.value = url;
        reported.value = false;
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
      appBar: AppBar(title: Text(tr.ckxVerifyTitle)),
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
          const Gap(8),
          // Try it: links that show what each answer looks like. Each one gets the real check.
          Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(tr.tryLabel, style: context.typo.bodySmall),
            for (final (label, url) in verifySamples())
              ActionChip(
                key: ValueKey('verify-sample-$label'),
                label: Text(label),
                onPressed: busy.value ? null : () { input.text = url; result.value = null; },
              ),
          ]),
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
            if (verifyRows(r, info.value) case final rows when rows.isNotEmpty) ...[
              const Gap(8),
              KitFacts(key: const ValueKey('verify-rows'), fontSize: 13, facts: [for (final (k, v) in rows) KitFact(k, v)]),
            ],
            if (r == LinkCheck.genuine && checkedUrl.value != null && inAppPath(checkedUrl.value!) != null) ...[
              const Gap(12),
              FilledButton.icon(
                key: const ValueKey('verify-open'),
                onPressed: () => context.push(inAppPath(checkedUrl.value!)!),
                icon: PhosphorIcon(PhosphorIconsBold.lockSimpleOpen),
                label: Text(tr.ckxOpenSafely),
              ),
            ],
            if (r == LinkCheck.notCleer) ...[
              const Gap(12),
              OutlinedButton.icon(
                key: const ValueKey('verify-report'),
                style: OutlinedButton.styleFrom(foregroundColor: context.color.error),
                onPressed: reported.value
                    ? null
                    : () async {
                        try {
                          await runPublic(ref.read(growthRepositoryProvider), 'linkReport', {'url': checkedUrl.value});
                          if (!context.mounted) return;
                          reported.value = true;
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.ckxLinkReported)));
                        } catch (e) {
                          if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
                        }
                      },
                icon: PhosphorIcon(reported.value ? PhosphorIconsBold.check : PhosphorIconsBold.flag),
                label: Text(reported.value ? tr.ckxLinkReported : tr.ckxReportLink),
              ),
            ],
          ],
          const Gap(24),
          Card(
            child: ListTile(
              leading: const PhosphorIcon(PhosphorIconsFill.shieldWarning),
              title: Text(tr.scamShieldTitle),
              subtitle: Text(tr.checkAPersonSpotFakeAlerts),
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

/// Links to try on Verify a link. Each gets the real check: a look-alike domain and a shortened link are not Cleer's,
/// and a deal code nobody made is not found.
List<(String, String)> verifySamples() => [
      (tr.ckxSampleFake, 'https://cleer-ng.com/a/K7P2QX'),
      (tr.ckxSampleShort, 'https://bit.ly/cleer-pay'),
      (tr.ckxSampleUnknown, 'https://${AppConfig.publicHost}/a/NOTFOUND0000'),
    ];

/// The facts under a result, from what the server returned. Names are only ever first name and initial, numbers masked.
List<(String, String)> verifyRows(LinkCheck? r, Map<String, dynamic> m) {
  if (r == null || r == LinkCheck.unavailable) return const [];
  if (r == LinkCheck.notCleer) return [(tr.ckxRowCleerRecord, tr.ckxRowNone), (tr.ckxRowAdvice, tr.ckxRowDontPay)];
  if (r == LinkCheck.notFound) return const [];
  final creator = (m['creator'] ?? m['creatorFirstName']) as String?;
  final created = DateTime.tryParse('${m['createdAt']}');
  final stage = switch (m['stage']) {
    'AWAITING_ACCEPTANCE' => tr.ckxStageAccept,
    'AWAITING_PAYMENT' => tr.ckxStagePay,
    'UNDER_WAY' => tr.ckxStageUnderWay,
    _ => null,
  };
  return [
    if (creator != null && creator.isNotEmpty) (tr.ckxRowCreatedBy, m['creatorVerified'] == true ? tr.ckxIdVerified(creator) : creator),
    if (created != null) (tr.ckxRowCreated, DateFormat('d MMM yyyy, h:mm a').format(created.toLocal())),
    if (r == LinkCheck.genuine && stage != null) (tr.ckxRowStatus, stage) else if (r == LinkCheck.expired) (tr.ckxRowStatus, tr.ckxStageExpired) else if (r == LinkCheck.revoked) (tr.ckxRowStatus, tr.ckxStageClosed),
    if (m['lockedToMasked'] is String) (tr.ckxRowLockedTo, m['lockedToMasked'] as String),
  ];
}

/// The in-app place a genuine Cleer link opens (/a/…, /p/…/…, /s/…, /t/…, /r/…), or null for anything else.
String? inAppPath(String raw) {
  final uri = Uri.tryParse(RegExp(r'^[a-z][a-z0-9+.-]*://', caseSensitive: false).hasMatch(raw) ? raw : 'https://$raw');
  if (uri == null) return null;
  final host = uri.host.toLowerCase();
  if (host != AppConfig.publicHost && host != 'www.${AppConfig.publicHost}') return null;
  return RegExp(r'^/(a|p|s|t|r|pod)/').hasMatch(uri.path) ? uri.path : null;
}
