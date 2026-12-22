import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/domain/providers/v6/v6_providers.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show accountLimitProvider;
import 'package:cleer_core/models/v5/v5_models.dart' show KycTier;
import 'package:cleer_core/data/policies.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

/// v6 · F8 Terms & policies list, plain-English reader, Data & privacy.
const _muted = AppColors.grey600, _div = AppColors.surfaceSoft, _link = AppColors.brandDeep;

Widget _group(String head, List<Widget> rows) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(padding: const EdgeInsets.fromLTRB(2, 0, 2, 8), child: Text(head.toUpperCase(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: .7, color: AppColors.grey500))),
      Container(
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
        clipBehavior: Clip.antiAlias,
        child: Column(children: [for (var i = 0; i < rows.length; i++) DecoratedBox(decoration: BoxDecoration(border: i == 0 ? null : const Border(top: BorderSide(color: _div))), child: rows[i])]),
      ),
      const SizedBox(height: 16),
    ]);

Widget _row(PhosphorIconData icon, String t, String d, {Widget? trailing, VoidCallback? onTap, Color bg = AppColors.infoLight, Color fg = AppColors.secondary}) => ListTile(
      onTap: onTap,
      leading: Container(width: 36, height: 36, decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)), child: PhosphorIcon(icon, size: 18, color: fg)),
      title: Text(t, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
      subtitle: Text(d, style: const TextStyle(fontSize: 12, height: 1.35, color: _muted)),
      trailing: trailing,
    );

/// What "Ask Ava about this" asks, naming the document.
String policyAskAvaQuestion(String docKey) => tr.pfxAskAvaAbout((policies[docKey] ?? policies['tos']!).title);

/// Route: TermsAndPoliciesRoute (/profile/terms_and_policies)
class PoliciesListScreen extends StatelessWidget {
  const PoliciesListScreen({super.key, required this.onOpen, this.onEmailCopy});
  final ValueChanged<String> onOpen;
  final VoidCallback? onEmailCopy;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.surfaceMuted,
        appBar: AppBar(backgroundColor: AppColors.surfaceMuted, title: Text(tr.termsPolicies)),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          for (final (head, keys) in policyGroups)
            _group(head, [
              for (final k in keys)
                if (policies[k] case final PolicyDoc d)
                  _row(PhosphorIconsBold.scroll, d.title, d.summary, onTap: () => onOpen(k), trailing: Text(tr.read, style: TextStyle(color: _link, fontWeight: FontWeight.w600))),
            ]),
          if (onEmailCopy != null) OutlinedButton.icon(onPressed: onEmailCopy, icon: PhosphorIcon(PhosphorIconsBold.envelopeSimple), label: Text(tr.emailMeACopy)),
        ]),
      );
}

/// Route: PolicyRoute (/policy/:key) — public (also linked from sign-up "Terms" / "Privacy Policy").
/// Terms of Service and Privacy Policy open as the legal pages (LegalDocScreen); [plain] shows the
/// plain-English guide for them instead.
class PolicyReaderScreen extends StatelessWidget {
  const PolicyReaderScreen({super.key, required this.docKey, this.onAskAva, this.plain = false});
  final String docKey;
  final VoidCallback? onAskAva;
  final bool plain;

  @override
  Widget build(BuildContext context) {
    if (!plain && legalTexts.containsKey(docKey)) {
      return LegalDocScreen(docKey: docKey, onPlainGuide: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PolicyReaderScreen(docKey: docKey, onAskAva: onAskAva, plain: true))));
    }
    final d = policies[docKey] ?? policies['tos']!;
    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(backgroundColor: AppColors.surfaceMuted, title: Text(d.title)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(tr.updatedMinRead('${d.updated}', '${d.minutes}'), style: const TextStyle(fontSize: 12, color: _muted)),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final s in d.sections) ...[
              Text(s.heading, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
              const SizedBox(height: 6),
              if (s.body != null) Text(s.body!, style: const TextStyle(fontSize: 14, height: 1.55, color: AppColors.grey800)),
              for (final b in s.bullets)
                Padding(padding: const EdgeInsets.only(top: 6), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(width: 5, height: 5, margin: const EdgeInsets.only(top: 9, right: 10), decoration: const BoxDecoration(color: AppColors.green700, shape: BoxShape.circle)),
                  Expanded(child: Text(b, style: const TextStyle(fontSize: 14, height: 1.5, color: AppColors.grey800))),
                ])),
              const SizedBox(height: 18),
            ],
          ]),
        ),
        if (onAskAva != null) ...[const SizedBox(height: 12), OutlinedButton.icon(onPressed: onAskAva, icon: PhosphorIcon(PhosphorIconsBold.chatsCircle), label: Text(tr.askAvaAboutThis))],
      ]),
    );
  }
}

/// Legal-Terms / Legal-Privacy: the Terms of Service and Privacy Policy pages. Until counsel's wording is in
/// [legalTexts], they show a notice, the "In short" summary of what the app already does, and the numbered
/// headings with "Final wording to follow".
class LegalDocScreen extends StatelessWidget {
  const LegalDocScreen({super.key, required this.docKey, this.onPlainGuide, this.text});
  final String docKey;
  final VoidCallback? onPlainGuide;

  /// Counsel's wording; defaults to [legalTexts] for [docKey].
  final LegalText? text;

  @override
  Widget build(BuildContext context) {
    final privacy = docKey == 'privacy';
    final legal = text ?? legalTexts[docKey] ?? const LegalText();
    final title = privacy ? tr.legalPrivacyTitle : tr.legalTermsTitle;
    final short = privacy
        ? [tr.legalPrivacyShort1, tr.legalPrivacyShort2, tr.legalPrivacyShort3, tr.legalPrivacyShort4]
        : [tr.legalTermsShort1, tr.legalTermsShort2, tr.legalTermsShort3, tr.legalTermsShort4];
    final heads = privacy
        ? [tr.legalPrivacy1, tr.legalPrivacy2, tr.legalPrivacy3, tr.legalPrivacy4, tr.legalPrivacy5, tr.legalPrivacy6]
        : [tr.legalTerms1, tr.legalTerms2, tr.legalTerms3, tr.legalTerms4, tr.legalTerms5, tr.legalTerms6];
    BoxDecoration card() => BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.outline));
    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(backgroundColor: AppColors.surfaceMuted, title: Text(title)),
      body: ListView(padding: const EdgeInsets.fromLTRB(18, 12, 18, 28), children: [
        if (!legal.isFinal) ...[
          Container(
            key: const Key('legal-placeholder'),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: AppColors.amberTint, borderRadius: BorderRadius.circular(12)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              PhosphorIcon(PhosphorIconsFill.warning, size: 18, color: AppColors.amberText), const SizedBox(width: 10),
              Expanded(child: Text(tr.legalPlaceholderNote, style: const TextStyle(fontSize: 13, height: 1.45, color: AppColors.amberText))),
            ]),
          ),
          const SizedBox(height: 12),
        ],
        Container(
          key: const Key('legal-in-short'),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
          decoration: card(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr.legalInShort, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
            for (final t in short)
              Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                PhosphorIcon(PhosphorIconsFill.checkCircle, size: 16, color: AppColors.brand), const SizedBox(width: 8),
                Expanded(child: Text(t, style: const TextStyle(fontSize: 14, height: 1.45, color: AppColors.grey800))),
              ])),
          ]),
        ),
        const SizedBox(height: 12),
        Container(
          decoration: card(),
          clipBehavior: Clip.antiAlias,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < heads.length; i++)
              DecoratedBox(
                key: Key('legal-section-${i + 1}'),
                decoration: BoxDecoration(border: i == 0 ? null : const Border(top: BorderSide(color: _div))),
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(heads[i], style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                  const SizedBox(height: 1),
                  legal.isFinal && i < legal.sections.length
                      ? Text(legal.sections[i], style: const TextStyle(fontSize: 14, height: 1.5, color: AppColors.grey800))
                      : Text(tr.legalTextToFollow, style: const TextStyle(fontSize: 12, height: 1.35, color: _muted)),
                ])),
              ),
          ]),
        ),
        if (legal.isFinal) ...[
          const SizedBox(height: 12),
          Text(tr.legalLastUpdated(legal.updated!), style: const TextStyle(fontSize: 12, height: 1.5, color: _muted)),
        ],
        if (onPlainGuide != null) ...[
          const SizedBox(height: 16),
          OutlinedButton(key: const Key('legal-plain-guide'), onPressed: onPlainGuide, child: Text(tr.legalReadPlainGuide)),
        ],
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
        value: pref(k, d), activeTrackColor: AppColors.brandDeep,
        onChanged: prefs.hasValue ? (v) async { try { await setPrivacyPref(ref, k, v); } catch (e) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e)))); } } : null);
    const grey = AppColors.grayComponent, greyFg = AppColors.grey800, ok = AppColors.successLight, okFg = AppColors.success;
    Text tag(String t, [Color c = _muted]) => Text(t, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c));

    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(backgroundColor: AppColors.surfaceMuted, title: Text(tr.dataPrivacy)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Container(
          padding: const EdgeInsets.all(12), margin: const EdgeInsets.only(bottom: 16),
          decoration: BoxDecoration(color: AppColors.infoLight, borderRadius: BorderRadius.circular(14)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            PhosphorIcon(PhosphorIconsFill.eyeSlash, size: 18, color: AppColors.blue800), const SizedBox(width: 10),
            Expanded(child: Text(tr.othersOnlySeeYourFirstName, style: TextStyle(fontSize: 12, height: 1.45, color: AppColors.blue800))),
          ]),
        ),
        _group(tr.whatOthersSee, [
          _row(PhosphorIconsBold.user, tr.yourName, tr.firstNameAndLastInitial('${publicName}'), trailing: tag(tr.shown)),
          _row(PhosphorIconsBold.sealCheck, tr.trustScoreBadge, trustLine, trailing: tag(tr.shown)),
          _row(PhosphorIconsBold.eyeSlash, tr.phoneIdBank, tr.neverShownCallsAndChatsGo, trailing: tag(tr.hidden, okFg), bg: ok, fg: okFg),
        ]),
        _group(tr.yourData, [
          _row(PhosphorIconsBold.downloadSimple, tr.downloadMyData, exportState.value == null ? tr.transactionsChatsAndIdRecordsNdpa : tr.requestedWeLlEmailYouWithin,
              trailing: busy.value ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: AppColors.brandDeep, strokeWidth: 2)) : tag(exportState.value == null ? tr.request : tr.requested, exportState.value == null ? _link : okFg),
              onTap: exportState.value != null || busy.value ? null : () async {
                busy.value = true;
                try { final r = await requestDataExport(ref); exportState.value = r['status'] as String? ?? 'REQUESTED'; }
                catch (e) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e)))); }
                finally { busy.value = false; }
              }),
          _row(PhosphorIconsBold.identificationCard, tr.ninBvnSelfie, tr.encryptedUsedOnlyToVerifyYou, trailing: tag(tr.kept)),
          _row(PhosphorIconsBold.receipt, tr.transactionsChats, tr.keptAsEvidenceForDisputesAnd, trailing: tag(tr.kept)),
          _row(PhosphorIconsBold.mapPin, tr.locationDuringDeliveries, tr.onlyWhileADeliveryOrMeetup, trailing: toggle('deliveryLocation', true)),
        ]),
        _group(tr.whoWeShareWith, [
          _row(PhosphorIconsBold.creditCard, tr.flutterwave, tr.processesPaymentsRefundsAndPayouts, trailing: tag(tr.needed), bg: grey, fg: greyFg),
          _row(PhosphorIconsBold.identificationBadge, tr.identityChecks, tr.ninAndBvnChecksAgainstNimc, trailing: tag(tr.needed), bg: grey, fg: greyFg),
          _row(PhosphorIconsBold.truck, tr.deliveryPartners, tr.namePhoneAndAddressOnlyFor, trailing: tag(tr.needed), bg: grey, fg: greyFg),
          _row(PhosphorIconsBold.prohibit, tr.advertisersDataBrokers, tr.weNeverSellOrShareYour, trailing: tag(tr.never, okFg), bg: ok, fg: okFg),
        ]),
        _group(tr.yourChoices, [
          _row(PhosphorIconsBold.chartLine, tr.helpImproveCleer, tr.anonymousUsageAnalytics, trailing: toggle('analytics', true)),
          _row(PhosphorIconsBold.storefront, tr.showMyStorefrontInSearch, tr.buyersCanFindYourCleerNg, trailing: toggle('storefrontSearch', true)),
          _row(PhosphorIconsBold.gift, tr.offersReferralNews, tr.offersReferralNewsSub, trailing: toggle('offers', false)),
        ]),
        _group(tr.policyDeletion, [
          _row(PhosphorIconsBold.scroll, tr.readThePrivacyPolicy, tr.ndpaCompliantUpdated('${policies['privacy']!.updated}'), onTap: onReadPolicy, trailing: tag(tr.read, _link)),
          _row(PhosphorIconsBold.userMinus, tr.closeAccountDeleteData, tr.personalDataIsDeletedLegallyRequired, onTap: onCloseAccount, trailing: tag(tr.start, AppColors.error), bg: AppColors.errorLight, fg: AppColors.error),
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
      KycTier.business => tr.registeredBusinessVerified,
      KycTier.phone || null => tr.phoneOnlyIdNotVerified,
      _ => tr.idVerified,
    };
    return PrivacyScreen(publicName: publicName, trustLine: trustLine, onReadPolicy: onReadPolicy, onCloseAccount: onCloseAccount);
  }
}
