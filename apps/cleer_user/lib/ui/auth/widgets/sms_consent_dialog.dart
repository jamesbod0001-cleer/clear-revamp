import 'package:cleer_core/cleer_core.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:url_launcher/url_launcher.dart';

Future<bool> withSmsConsent(
  BuildContext context,
  Future<void> Function() send,
) async {
  final accepted = await showDialog<bool>(
    context: context,
    builder: (_) => const SmsConsentDialog(),
  );
  if (accepted != true || !context.mounted) return false;
  await SmsConsentContext.run(send);
  return true;
}

/// The SMS terms and privacy pages ship with the web app, so they are read on the site this build belongs to.
Uri smsProgramPage(String name, {String? siteOrigin}) => Uri.parse(
  '${siteOrigin ?? (kIsWeb ? Uri.base.origin : AppConfig.appBaseUrl)}/sms/$name.html',
);

class SmsProgramLinks extends StatelessWidget {
  const SmsProgramLinks({super.key, this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: compact ? 0 : 8,
    alignment: compact ? WrapAlignment.center : WrapAlignment.start,
    children: [
      TextButton(
        style: compact
            ? TextButton.styleFrom(
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
                textStyle: Theme.of(
                  context,
                ).textTheme.labelMedium?.copyWith(fontSize: 12),
              )
            : null,
        onPressed: () => launchUrl(
          smsProgramPage('terms'),
          mode: LaunchMode.externalApplication,
        ),
        child: Text(AppLocalizations.of(context)!.smsTermsLink),
      ),
      TextButton(
        style: compact
            ? TextButton.styleFrom(
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
                textStyle: Theme.of(
                  context,
                ).textTheme.labelMedium?.copyWith(fontSize: 12),
              )
            : null,
        onPressed: () => launchUrl(
          smsProgramPage('privacy'),
          mode: LaunchMode.externalApplication,
        ),
        child: Text(AppLocalizations.of(context)!.smsPrivacyLink),
      ),
    ],
  );
}

class SmsConsentDialog extends HookWidget {
  const SmsConsentDialog({super.key});
  @override
  Widget build(BuildContext context) {
    final accepted = useState(false);
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return AlertDialog(
      scrollable: true,
      title: Text(l10n.smsConsentTitle),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.smsConsentPurpose),
            const SizedBox(height: 12),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: accepted.value,
              onChanged: (value) => accepted.value = value ?? false,
              title: Text(
                l10n.smsConsentAccept,
                style: theme.textTheme.bodyMedium,
              ),
            ),
            Text(l10n.smsConsentTermsSummary, style: theme.textTheme.bodySmall),
            const SizedBox(height: 4),
            const Align(
              alignment: Alignment.centerLeft,
              child: SmsProgramLinks(compact: true),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n.notNow),
        ),
        FilledButton(
          onPressed: accepted.value ? () => Navigator.pop(context, true) : null,
          child: Text(l10n.sendCode),
        ),
      ],
    );
  }
}
