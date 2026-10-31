import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/domain/providers/v6/v6_providers.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show accountLimitProvider;
import 'package:cleer_core/models/v5/v5_models.dart' show KycTier;
import 'package:cleer_core/data/policies.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// v6 · F8 Terms & policies list, plain-English reader, Data & privacy.
const _muted = Color(0xFF6D716D), _div = Color(0xFFF0F1F3), _link = Color(0xFF365287);

Widget _group(String head, List<Widget> rows) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(padding: const EdgeInsets.fromLTRB(2, 0, 2, 8), child: Text(head.toUpperCase(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: .7, color: Color(0xFF848784)))),
      Container(
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE6E8EB))),
        clipBehavior: Clip.antiAlias,
        child: Column(children: [for (var i = 0; i < rows.length; i++) DecoratedBox(decoration: BoxDecoration(border: i == 0 ? null : const Border(top: BorderSide(color: _div))), child: rows[i])]),
      ),
      const SizedBox(height: 16),
    ]);

Widget _row(PhosphorIconData icon, String t, String d, {Widget? trailing, VoidCallback? onTap, Color bg = const Color(0xFFEBF1FC), Color fg = const Color(0xFF030551)}) => ListTile(
      onTap: onTap,
      leading: Container(width: 36, height: 36, decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)), child: PhosphorIcon(icon, size: 18, color: fg)),
      title: Text(t, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
      subtitle: Text(d, style: const TextStyle(fontSize: 12, height: 1.35, color: _muted)),
      trailing: trailing,
    );

/// Route: TermsAndPoliciesRoute (/profile/terms_and_policies)
class PoliciesListScreen extends StatelessWidget {
  const PoliciesListScreen({super.key, required this.onOpen, this.onEmailCopy});
  final ValueChanged<String> onOpen;
  final VoidCallback? onEmailCopy;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFFF6F7F9),
        appBar: AppBar(backgroundColor: const Color(0xFFF6F7F9), title: const Text('Terms & policies')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          for (final (head, keys) in policyGroups)
            _group(head, [
              for (final k in keys)
                if (policies[k] case final PolicyDoc d)
                  _row(PhosphorIcons.scroll(PhosphorIconsStyle.bold), d.title, d.summary, onTap: () => onOpen(k), trailing: const Text('Read', style: TextStyle(color: _link, fontWeight: FontWeight.w600))),
            ]),
          if (onEmailCopy != null) OutlinedButton.icon(onPressed: onEmailCopy, icon: PhosphorIcon(PhosphorIcons.envelopeSimple(PhosphorIconsStyle.bold)), label: const Text('Email me a copy')),
        ]),
      );
}

/// Route: PolicyRoute (/policy/:key) — public (also linked from sign-up "Terms" / "Privacy Policy").
class PolicyReaderScreen extends StatelessWidget {
  const PolicyReaderScreen({super.key, required this.docKey, this.onAskAda});
  final String docKey;
  final VoidCallback? onAskAda;

  @override
  Widget build(BuildContext context) {
    final d = policies[docKey] ?? policies['tos']!;
    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),
      appBar: AppBar(backgroundColor: const Color(0xFFF6F7F9), title: Text(d.title)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text('Updated ${d.updated} · ${d.minutes} min read', style: const TextStyle(fontSize: 12, color: _muted)),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE6E8EB))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final s in d.sections) ...[
              Text(s.heading, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Color(0xFF1C211C))),
              const SizedBox(height: 6),
              if (s.body != null) Text(s.body!, style: const TextStyle(fontSize: 14, height: 1.55, color: Color(0xFF424742))),
              for (final b in s.bullets)
                Padding(padding: const EdgeInsets.only(top: 6), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(width: 5, height: 5, margin: const EdgeInsets.only(top: 9, right: 10), decoration: const BoxDecoration(color: Color(0xFF3B935C), shape: BoxShape.circle)),
                  Expanded(child: Text(b, style: const TextStyle(fontSize: 14, height: 1.5, color: Color(0xFF424742)))),
                ])),
              const SizedBox(height: 18),
            ],
          ]),
        ),
        if (onAskAda != null) ...[const SizedBox(height: 12), OutlinedButton.icon(onPressed: onAskAda, icon: PhosphorIcon(PhosphorIcons.chatsCircle(PhosphorIconsStyle.bold)), label: const Text('Ask Ada about this'))],
      ]),
    );
  }
}

/// Route: DataPrivacyRoute (/profile/data_privacy)
class PrivacyScreen extends HookConsumerWidget {
  const PrivacyScreen({super.key, required this.publicName, required this.trustLine, required this.onReadPolicy, required this.onCloseAccount});
  final String publicName, trustLine;
  final VoidCallback onReadPolicy, onCloseAccount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(privacyPrefsProvider);
    final exportState = useState<String?>(null);
    final busy = useState(false);
    bool pref(String k, bool d) => (prefs.value?[k] as bool?) ?? d;
    Widget toggle(String k, bool d) => Switch.adaptive(
        value: pref(k, d), activeTrackColor: const Color(0xFF3B935C),
        onChanged: prefs.hasValue ? (v) async { try { await setPrivacyPref(ref, k, v); } catch (e) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e)))); } } : null);
    const grey = Color(0xFFF2F3F2), greyFg = Color(0xFF424742), ok = Color(0xFFEEFDF3), okFg = Color(0xFF005833);
    Text tag(String t, [Color c = _muted]) => Text(t, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c));

    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),
      appBar: AppBar(backgroundColor: const Color(0xFFF6F7F9), title: const Text('Data & privacy')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Container(
          padding: const EdgeInsets.all(12), margin: const EdgeInsets.only(bottom: 16),
          decoration: BoxDecoration(color: const Color(0xFFEBF1FC), borderRadius: BorderRadius.circular(14)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            PhosphorIcon(PhosphorIcons.eyeSlash(PhosphorIconsStyle.fill), size: 18, color: const Color(0xFF1D3B75)), const SizedBox(width: 10),
            const Expanded(child: Text('Others only see your first name, last initial, trust score and verification badge, never your NIN, BVN, phone or bank details.', style: TextStyle(fontSize: 12, height: 1.45, color: Color(0xFF1D3B75)))),
          ]),
        ),
        _group('What others see', [
          _row(PhosphorIcons.user(PhosphorIconsStyle.bold), 'Your name', '$publicName · first name and last initial', trailing: tag('Shown')),
          _row(PhosphorIcons.sealCheck(PhosphorIconsStyle.bold), 'Trust score & badge', trustLine, trailing: tag('Shown')),
          _row(PhosphorIcons.eyeSlash(PhosphorIconsStyle.bold), 'Phone, ID & bank', 'Never shown · calls and chats go through Cleer', trailing: tag('Hidden', okFg), bg: ok, fg: okFg),
        ]),
        _group('Your data', [
          _row(PhosphorIcons.downloadSimple(PhosphorIconsStyle.bold), 'Download my data', exportState.value == null ? 'Transactions, chats and ID records (NDPA)' : 'Requested · we’ll email you within 72h',
              trailing: busy.value ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : tag(exportState.value == null ? 'Request' : 'Requested', exportState.value == null ? _link : okFg),
              onTap: exportState.value != null || busy.value ? null : () async {
                busy.value = true;
                try { final r = await requestDataExport(ref); exportState.value = r['status'] as String? ?? 'REQUESTED'; }
                catch (e) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e)))); }
                finally { busy.value = false; }
              }),
          _row(PhosphorIcons.identificationCard(PhosphorIconsStyle.bold), 'NIN/BVN & selfie', 'Encrypted · used only to verify you and stop duplicate accounts', trailing: tag('Kept')),
          _row(PhosphorIcons.receipt(PhosphorIconsStyle.bold), 'Transactions & chats', 'Kept as evidence for disputes and as Nigerian law requires', trailing: tag('Kept')),
          _row(PhosphorIcons.mapPin(PhosphorIconsStyle.bold), 'Location during deliveries', 'Only while a delivery or meetup you started is live', trailing: toggle('deliveryLocation', true)),
        ]),
        _group('Who we share with', [
          _row(PhosphorIcons.creditCard(PhosphorIconsStyle.bold), 'Flutterwave', 'Processes payments, refunds and payouts', trailing: tag('Needed'), bg: grey, fg: greyFg),
          _row(PhosphorIcons.identificationBadge(PhosphorIconsStyle.bold), 'Identity checks', 'NIN and BVN checks against NIMC and NIBSS records', trailing: tag('Needed'), bg: grey, fg: greyFg),
          _row(PhosphorIcons.truck(PhosphorIconsStyle.bold), 'Delivery partners', 'Name, phone and address, only for your deliveries', trailing: tag('Needed'), bg: grey, fg: greyFg),
          _row(PhosphorIcons.prohibit(PhosphorIconsStyle.bold), 'Advertisers & data brokers', 'We never sell or share your data with them', trailing: tag('Never', okFg), bg: ok, fg: okFg),
        ]),
        _group('Your choices', [
          _row(PhosphorIcons.chartLine(PhosphorIconsStyle.bold), 'Help improve Cleer', 'Anonymous usage analytics', trailing: toggle('analytics', true)),
          _row(PhosphorIcons.storefront(PhosphorIconsStyle.bold), 'Show my storefront in search', 'Buyers can find your cleer.ng page', trailing: toggle('storefrontSearch', true)),
          _row(PhosphorIcons.gift(PhosphorIconsStyle.bold), 'Offers & referral news', 'Fee-free promos by push, SMS or email', trailing: toggle('offers', false)),
        ]),
        _group('Policy & deletion', [
          _row(PhosphorIcons.scroll(PhosphorIconsStyle.bold), 'Read the privacy policy', 'NDPA-compliant · updated ${policies['privacy']!.updated}', onTap: onReadPolicy, trailing: tag('Read', _link)),
          _row(PhosphorIcons.userMinus(PhosphorIconsStyle.bold), 'Close account & delete data', 'Personal data is deleted; legally required records are kept', onTap: onCloseAccount, trailing: tag('Start', const Color(0xFF9F1B1D)), bg: const Color(0xFFFBEEF2), fg: const Color(0xFF9F1B1D)),
        ]),
      ]),
    );
  }
}

/// Route body: fills PrivacyScreen from the signed-in user.
class PrivacyRouteBody extends ConsumerWidget {
  const PrivacyRouteBody({super.key, required this.onReadPolicy, required this.onCloseAccount});
  final VoidCallback onReadPolicy, onCloseAccount;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final u = ref.watch(userProfileProvider).value;
    final tier = ref.watch(accountLimitProvider).value?.tier;
    final first = u?.firstName ?? '';
    final last = u?.lastName ?? '';
    final publicName = last.isEmpty ? first : '$first ${last[0]}.';
    final trustLine = switch (tier) {
      KycTier.business => 'Registered business · Verified',
      KycTier.phone || null => 'Phone only · ID not verified',
      _ => 'ID verified',
    };
    return PrivacyScreen(publicName: publicName, trustLine: trustLine, onReadPolicy: onReadPolicy, onCloseAccount: onCloseAccount);
  }
}
