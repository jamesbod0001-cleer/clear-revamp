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
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// "Verify a link" — paste any link; Cleer says if it's genuine, expired/revoked, or fake.
/// Route: VerifyLinkRoute (/verify_link). Backend: verifyCleerLink(url) query (guest + auth).
enum LinkCheck { genuine, expired, revoked, notFound, notCleer }

final _cleerHost = RegExp('^(https?://)?(www\\.)?${RegExp.escape(AppConfig.publicHost)}/(a|p|s)/', caseSensitive: false);

class VerifyLinkScreen extends HookConsumerWidget {
  const VerifyLinkScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final input = useTextEditingController();
    final result = useState<LinkCheck?>(null);
    final busy = useState(false);

    Future<void> check() async {
      final url = input.text.trim();
      if (url.isEmpty) return;
      // Fast local check first: anything not on cleer.ng is never genuine (catches look-alikes and shorteners).
      if (!_cleerHost.hasMatch(url)) {
        result.value = LinkCheck.notCleer;
        return;
      }
      busy.value = true;
      try {
        final r = await runPublic(ref.read(growthRepositoryProvider), 'verifyLink', {'url': url});
        result.value = switch (r?['status']) { 'GENUINE' => LinkCheck.genuine, 'EXPIRED' => LinkCheck.expired, 'REVOKED' => LinkCheck.revoked, 'NOT_FOUND' => LinkCheck.notFound, _ => LinkCheck.notCleer };
      } catch (_) {
        result.value = LinkCheck.notFound;
      } finally {
        busy.value = false;
      }
    }

    final r = result.value;
    final (bg, fg, icon, title, body) = switch (r) {
      LinkCheck.genuine => (context.color.successLight, context.color.success, PhosphorIcons.sealCheck(PhosphorIconsStyle.fill), tr.genuineCleerLink, tr.createdByACleerUserOpen),
      LinkCheck.expired || LinkCheck.revoked => (context.color.warningLight, context.color.warning, PhosphorIcons.clockCountdown(PhosphorIconsStyle.fill), tr.linkNoLongerActive, tr.itWasRealButHasExpired),
      LinkCheck.notFound => (context.color.warningLight, context.color.warning, PhosphorIcons.question(PhosphorIconsStyle.fill), tr.weCouldnTFindThisLink, tr.checkForTyposRealCodesLook),
      LinkCheck.notCleer => (context.color.errorLight, context.color.error, PhosphorIcons.warningOctagon(PhosphorIconsStyle.fill), tr.notACleerLink, tr.thisIsnTCleerNgIt),
      null => (Colors.transparent, Colors.transparent, PhosphorIcons.question(), '', ''),
    };

    return Scaffold(
      appBar: AppBar(title: Text(tr.verifyALink)),
      body: ListView(padding: Dimens.of(context).edgeInsetsScreenSymmetric, children: [
        TextField(
          controller: input,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(
            hintText: tr.pasteALink,
            suffixIcon: IconButton(
              icon: PhosphorIcon(PhosphorIcons.clipboardText()),
              onPressed: () async => input.text = (await Clipboard.getData('text/plain'))?.text ?? '',
            ),
          ),
          onChanged: (_) => result.value = null,
        ),
        const Gap(12),
        FilledButton.icon(
          onPressed: busy.value ? null : check,
          icon: PhosphorIcon(PhosphorIcons.shieldCheck(PhosphorIconsStyle.bold)),
          label: Text(busy.value ? tr.checking : tr.checkLink),
        ),
        if (r != null) ...[
          const Gap(16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(18), border: Border.all(color: fg.withValues(alpha: .4), width: 2)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              PhosphorIcon(icon, color: fg, size: 30),
              const Gap(12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: context.typo.titleMedium.copyWith(color: fg)),
                  const Gap(4),
                  Text(body, style: context.typo.bodySmall.copyWith(color: context.color.grey800)),
                ]),
              ),
            ]),
          ),
        ],
        const Gap(24),
        Text(tr.howToSpotARealCleer, style: context.typo.titleSmall),
        Gap(8),
        for (final t in [
          tr.realLinksStartWithCleerNg,
          tr.theyOpenInTheCleerApp,
          tr.cleerNeverAsksYouToPay,
        ])
          Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(t, style: context.typo.bodySmall)),
      ]),
    );
  }
}
