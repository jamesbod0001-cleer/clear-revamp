import 'package:cleer/domain/providers/bring/bring_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText, myStorefrontProvider;
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/app_language.dart' show appLanguages;
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/trust/trust_band_ui.dart' show trustBandLook;
import 'package:cleer_core/config/trust_bands.dart';
import 'package:cleer/ui/core/widgets/request_failure_view.dart';
import 'package:cleer/ui/storefront/widgets/storefront_shared.dart' show sellerProfileProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// Bring buyers (design Bring-1..4). Sellers tell the people who already buy from them, from their own
/// WhatsApp. Reached from Business tools → "Bring your customers".

Future<void> _push(BuildContext context, Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

Widget _loading() => const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator(color: AppColors.brandDeep)));

/// The shop link that goes in one customer's message. The token lets Cleer count that the shop was opened.
String bringLink(String handle, String token) => '${AppConfig.publicBaseUrl}/s/$handle?b=$token';

/// Opens WhatsApp with the message ready; the seller picks the customer there. Nothing is sent by Cleer.
/// [to]: international digits of someone picked from the phone's contacts, to open their own chat.
Future<void> openWhatsApp(BuildContext context, WidgetRef ref, String text, {String? to}) async {
  if (ref.read(guestModeProvider)) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.sellBringGuestNoSend)));
    return;
  }
  try {
    await launchUrl(Uri.https('wa.me', '/${to ?? ''}', {'text': text}), mode: LaunchMode.externalApplication);
  } catch (_) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.sellBringNoWhatsApp)));
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.s});
  final BringStatus s;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(value: s.milestone == 0 ? 0 : s.toward / s.milestone, minHeight: 8, color: AppColors.brandDeep, backgroundColor: AppColors.surfaceSoft),
        ),
        const Gap(6),
        Text(tr.sellBringToward(s.toward, s.milestone), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
      ]);
}

/// Bring-1: the seller's programme. Counts are real; the fee-free reward itself is not switched on yet.
class BringRewardsScreen extends ConsumerWidget {
  const BringRewardsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(bringStatusProvider);
    final earn = [
      (tr.sellBringEarnFirst, tr.sellBringEarnFirstValue(CleerRules.bringFirstSaleFreeSales)),
      (tr.sellBringEarnMilestone(CleerRules.bringMilestoneBuyers), tr.sellBringEarnMilestoneValue(CleerRules.bringMilestoneFreeSales)),
      (tr.sellBringEarnAgain, tr.sellBringEarnAgainValue),
    ];
    return FlowPage(
      title: tr.sellBringTitle,
      listenText: tr.sellBringSub,
      primaryKey: const Key('bring-tell'),
      primaryLabel: tr.sellBringTellTitle,
      onPrimary: () => _push(context, const BringTellScreen()),
      children: [
        FlowHeading(tr.sellBringTitle, sub: tr.sellBringSub),
        ...async.when(
          loading: () => [_loading()],
          error: (e, _) => [RequestFailureView(error: e, onRetry: () => ref.invalidate(bringStatusProvider))],
          data: (s) => [
            KitCard(
              key: const Key('bring-progress'),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr.sellBringNewBuyers, style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
                const Gap(4),
                Text('${s.newBuyers}', style: context.typo.headlineMedium.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000)),
                const Gap(4),
                Text(tr.sellBringNext(s.toNext, CleerRules.bringMilestoneFreeSales), style: context.typo.bodySmall.copyWith(color: AppColors.grey800)),
                const Gap(10),
                _Progress(s: s),
              ]),
            ),
            if (!s.rewardsOpen) ...[const Gap(8), KitNote(key: const Key('bring-not-yet'), text: tr.sellBringNotYet, caution: true)],
          ],
        ),
        const Gap(16),
        FlowLabel(tr.sellBringEarnTitle),
        KitCard(
          child: Column(children: [for (final (what, value) in earn) FlowRow(what, value)]),
        ),
        const Gap(16),
        for (final (key, icon, title, sub, go) in <(String, IconData, String, String, VoidCallback)>[
          ('bring-tell-card', PhosphorIconsDuotone.whatsappLogo, tr.sellBringTellTitle, tr.sellBringTellSub, () => _push(context, const BringTellScreen())),
          ('bring-poster', PhosphorIconsDuotone.qrCode, tr.sellBringPoster, tr.sellBringPosterSub, () => SellerBadgeRoute().push(context)),
          ('bring-adverts', PhosphorIconsDuotone.megaphone, tr.sellBringAdverts, tr.sellBringAdvertsSub, () => PaymentLinksRoute().push(context)),
        ]) ...[
          KitCard(key: Key(key), onTap: go, child: _LinkRow(icon: icon, title: title, sub: sub)),
          const Gap(8),
        ],
        KitNote(text: tr.sellBringFair),
        const Gap(8),
        KitCard(
          key: const Key('bring-results'),
          onTap: () => _push(context, const BringResultsScreen()),
          child: _LinkRow(icon: PhosphorIconsDuotone.chartBar, title: tr.sellBringResultsTitle, sub: tr.sellBringResultsSub),
        ),
      ],
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({required this.icon, required this.title, required this.sub});
  final IconData icon;
  final String title, sub;
  @override
  Widget build(BuildContext context) => Row(children: [
        KitIconBox(icon),
        const Gap(12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: context.typo.labelLarge.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
            Text(sub, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
          ]),
        ),
        const PhosphorIcon(PhosphorIconsBold.caretRight, size: 16, color: AppColors.grey600),
      ]);
}

String _customerLine(BringCustomer c) {
  if (!c.canTell && c.toldAt != null) return tr.sellBringToldDaysAgo(DateTime.now().difference(c.toldAt!).inDays);
  if (c.kind == BringCustomerKind.started) return tr.sellBringStartedOrder;
  return c.orders > 1 ? tr.sellBringOrderedTimes(c.orders) : tr.sellBringOrderedOnce;
}

/// The opening message in [l]'s language: "Hello! It's Bimbo from Bimbo's Bakes…", with the owner's first name when their
/// ID name is known and differs from the shop's name.
String bringMessageIn(AppLocalizations l, String owner, String storeName) =>
    owner.isEmpty || owner == storeName ? l.sellBringMessage(storeName) : l.sellBringMessageNamed(owner, storeName);

/// Fetches a language's text for the message (other languages load from their own file). A seam for tests.
final messageLanguageLoaderProvider = Provider<Future<AppLocalizations> Function(Locale)>((ref) => loadTr);

String _initials(String name) {
  final w = name.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
  if (w.isEmpty) return '?';
  return (w.length == 1 ? w.first.characters.take(2).toString() : '${w.first.characters.first}${w.last.characters.first}').toUpperCase();
}

/// Bring-2: pick who to tell. The message goes from the seller's own WhatsApp, one customer at a time. The message can
/// be edited or put in another of the app's languages (Yorùbá first), and people can be added from the phone's contacts.
class BringTellScreen extends HookConsumerWidget {
  const BringTellScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(bringCustomersProvider);
    final store = ref.watch(myStorefrontProvider).value;
    final storeName = store?.name ?? '';
    final owner = (store?.verifiedSellerName ?? '').trim().split(' ').first;
    final message = useTextEditingController(text: bringMessageIn(tr, owner, storeName));
    useListenable(message);
    // The shop can load after this page opens. The message written before it arrived has no shop name in it
    // ("Hello! It's ."), so it is written again, unless the seller has already changed the words.
    final written = useRef(message.text);
    useEffect(() {
      if (message.text != written.value) return null;
      final fresh = bringMessageIn(tr, owner, storeName);
      if (fresh != message.text) Future.microtask(() => message.text = written.value = fresh);
      return null;
    }, [owner, storeName]);
    // The message's language: the app's own language to start with.
    final lang = useState(appLanguages.any((l) => l.$1 == tr.localeName) ? tr.localeName : 'en');
    final editing = useState(false);
    final picked = useState<Set<String>>({});
    final contacts = useState<List<PhoneContact>>([]);
    final pickedContacts = useState<Set<String>>({});
    final busy = useState(false);
    final open = (async.value ?? const <BringCustomer>[]).where((c) => c.canTell).toList();
    final allPicked = (open.isNotEmpty || contacts.value.isNotEmpty) &&
        open.every((c) => picked.value.contains(c.id)) && contacts.value.every((c) => pickedContacts.value.contains(c.ref));
    void toast(String m) => ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));

    Future<void> chooseLanguage() async {
      final code = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (sheet) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final (c, name) in appLanguages)
              ListTile(
                key: Key('bring-lang-$c'),
                title: Text(name),
                trailing: c == lang.value ? const PhosphorIcon(PhosphorIconsBold.check, size: 18, color: AppColors.brandDeep) : null,
                onTap: () => Navigator.of(sheet).pop(c),
              ),
          ]),
        ),
      );
      if (code == null || code == lang.value) return;
      final l = await ref.read(messageLanguageLoaderProvider)(Locale(code));
      lang.value = code;
      message.text = written.value = bringMessageIn(l, owner, storeName);
    }

    Future<void> addContact() async {
      try {
        final c = await ref.read(pickPhoneContactProvider)();
        if (c == null) return;
        if (contacts.value.any((x) => x.whatsApp != null && x.whatsApp == c.whatsApp)) return;
        contacts.value = [...contacts.value, c];
        pickedContacts.value = {...pickedContacts.value, c.ref};
      } catch (_) {
        if (context.mounted) toast(tr.sellBringNoContacts);
      }
    }

    Future<void> send() async {
      busy.value = true;
      try {
        final r = await bringTell(ref, picked.value.toList(), [for (final c in contacts.value) if (pickedContacts.value.contains(c.ref)) c]);
        if (!context.mounted) return;
        picked.value = {};
        contacts.value = [];
        pickedContacts.value = {};
        await _push(context, BringSendScreen(handle: r.handle, message: message.text.trim(), sends: r.sends));
      } catch (e) {
        if (context.mounted) toast(failureText(e));
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    Widget row({required Key key, required String name, required String sub, required bool on, ValueChanged<bool>? onChanged}) => InkWell(
          key: key,
          onTap: onChanged == null ? null : () => onChanged(!on),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(children: [
              CircleAvatar(
                radius: 19,
                backgroundColor: AppColors.brandTint,
                child: Text(_initials(name), style: context.typo.labelMedium.copyWith(color: AppColors.brandDeep, fontWeight: FontWeight.w700)),
              ),
              const Gap(12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, style: context.typo.labelLarge.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                  Text(sub, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                ]),
              ),
              Checkbox(
                value: on,
                onChanged: onChanged == null ? null : (v) => onChanged(v == true),
                activeColor: AppColors.brandDeep,
                side: const BorderSide(color: AppColors.outline, width: 2),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
              ),
            ]),
          ),
        );

    final list = async.value ?? const <BringCustomer>[];
    final rows = <Widget>[
      for (final c in list)
        row(
          key: Key('bring-c-${c.id}'),
          name: c.firstName,
          sub: _customerLine(c),
          on: picked.value.contains(c.id),
          onChanged: c.canTell ? (v) => picked.value = v ? {...picked.value, c.id} : ({...picked.value}..remove(c.id)) : null,
        ),
      for (final c in contacts.value)
        row(
          key: Key('bring-k-${c.ref}'),
          name: c.name,
          sub: tr.sellBringInContacts,
          on: pickedContacts.value.contains(c.ref),
          onChanged: (v) => pickedContacts.value = v ? {...pickedContacts.value, c.ref} : ({...pickedContacts.value}..remove(c.ref)),
        ),
    ];
    final n = picked.value.length + pickedContacts.value.length;
    final langName = appLanguages.firstWhere((l) => l.$1 == (lang.value == 'en' ? 'yo' : lang.value)).$2;
    return FlowPage(
      title: tr.sellBringTellTitle,
      listenText: tr.sellBringTellHeadingSub,
      primaryKey: const Key('bring-send'),
      primaryLabel: n == 0 ? tr.sellBringPickSomeone : tr.sellBringSendTo(n),
      onPrimary: n == 0 || busy.value || message.text.trim().isEmpty ? null : send,
      children: [
        Text(tr.sellBringTellHeadingSub, style: context.typo.bodyMedium.copyWith(color: AppColors.grey800, fontWeight: FontWeight.w500, height: 1.5)),
        const Gap(12),
        KitCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr.sellBringYourMessage.toUpperCase(), style: context.typo.labelSmall.copyWith(color: AppColors.grey600, fontWeight: FontWeight.w600, letterSpacing: .4)),
            const Gap(8),
            if (editing.value)
              TextField(
                key: const Key('bring-message'),
                controller: message,
                autofocus: true,
                minLines: 3,
                maxLines: 7,
                maxLength: 500,
                decoration: InputDecoration(helperText: tr.sellBringLinkAdded, helperMaxLines: 2),
              )
            else
              Container(
                key: const Key('bring-message-bubble'),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: const BoxDecoration(
                  color: AppColors.successLight,
                  borderRadius: BorderRadius.only(topLeft: Radius.circular(12), topRight: Radius.circular(12), bottomLeft: Radius.circular(12), bottomRight: Radius.circular(2)),
                ),
                child: Text('${message.text.trim()} ${tr.sellBringMyLink}', style: context.typo.bodyMedium.copyWith(color: AppColors.grey1000, height: 1.45)),
              ),
            const Gap(8),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('bring-edit'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38)),
                  onPressed: () => editing.value = !editing.value,
                  icon: PhosphorIcon(editing.value ? PhosphorIconsBold.check : PhosphorIconsBold.pencilSimple, size: 16),
                  label: Text(editing.value ? tr.sellBringDone : tr.edit),
                ),
              ),
              const Gap(8),
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('bring-language'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38)),
                  onPressed: chooseLanguage,
                  icon: const PhosphorIcon(PhosphorIconsBold.translate, size: 16),
                  label: Text(tr.sellBringInLanguage(langName), maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
            ]),
          ]),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('bring-preview'),
            onPressed: () => _push(context, BringMessagePreviewScreen(storeName: storeName, handle: store?.handle, message: message.text.trim())),
            icon: const PhosphorIcon(PhosphorIconsBold.eye, size: 16),
            label: Text(tr.sellBringSeeWhatTheyGet),
          ),
        ),
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Expanded(child: Text(tr.sellBringCustomers, style: context.typo.titleSmall.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w600))),
          TextButton(
            key: const Key('bring-all'),
            onPressed: open.isEmpty && contacts.value.isEmpty
                ? null
                : () {
                    if (allPicked) {
                      picked.value = {};
                      pickedContacts.value = {};
                    } else {
                      picked.value = {for (final c in open) c.id};
                      pickedContacts.value = {for (final c in contacts.value) c.ref};
                    }
                  },
            child: Text(allPicked ? tr.sellBringAllSelected : tr.sellBringSelectAll, key: allPicked ? const Key('bring-all-selected') : null),
          ),
        ]),
        const Gap(4),
        if (async.isLoading && list.isEmpty)
          _loading()
        else if (async.hasError && list.isEmpty)
          RequestFailureView(error: async.error!, onRetry: () => ref.invalidate(bringCustomersProvider))
        else if (rows.isEmpty)
          KitNote(key: const Key('bring-no-customers'), text: tr.sellBringNoCustomers)
        else
          Container(
            decoration: BoxDecoration(color: Colors.white, border: Border.all(color: AppColors.outline), borderRadius: BorderRadius.circular(16)),
            clipBehavior: Clip.antiAlias,
            child: Material(
              color: Colors.white,
              child: Column(children: [
                for (final (i, r) in rows.indexed) ...[
                  if (i > 0) const Divider(height: 1, thickness: 1, color: AppColors.surfaceSoft),
                  r,
                ],
              ]),
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('bring-contacts'),
            onPressed: addContact,
            icon: const PhosphorIcon(PhosphorIconsBold.addressBook, size: 16),
            label: Text(tr.sellBringFromContacts),
          ),
        ),
        const Gap(4),
        KitNote(text: tr.sellBringNeverMessages, caution: true),
      ],
    );
  }
}

/// After Bring-2: one WhatsApp message per customer, each with its own link, ticked off as the seller goes.
class BringSendScreen extends HookConsumerWidget {
  const BringSendScreen({super.key, required this.handle, required this.message, required this.sends});
  final String handle, message;
  final List<BringSend> sends;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final opened = useState<Set<String>>({});
    return FlowPage(
      title: tr.sellBringSendTitle,
      primaryKey: const Key('bring-done'),
      primaryLabel: tr.sellBringDone,
      onPrimary: () => Navigator.of(context).pop(),
      children: [
        FlowHeading(tr.sellBringSendHeading(sends.length), sub: tr.sellBringSendSub),
        if (sends.isEmpty) KitNote(text: tr.sellBringNothingToSend, caution: true),
        for (final s in sends) ...[
          KitCard(
            child: Row(children: [
              Expanded(child: Text(s.firstName, style: context.typo.labelLarge.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000))),
              FilledButton.tonalIcon(
                key: Key('bring-open-${s.token}'),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                onPressed: () async {
                  opened.value = {...opened.value, s.token};
                  await openWhatsApp(context, ref, '$message ${bringLink(handle, s.token)}', to: s.whatsApp);
                },
                icon: PhosphorIcon(opened.value.contains(s.token) ? PhosphorIconsBold.check : PhosphorIconsBold.whatsappLogo, size: 16),
                label: Text(opened.value.contains(s.token) ? tr.sellBringOpenedWhatsApp : tr.sellBringOpenWhatsApp),
              ),
            ]),
          ),
          const Gap(8),
        ],
      ],
    );
  }
}

/// Bring-3: what the customer sees in WhatsApp: a message from someone they know, with the shop's card.
class BringMessagePreviewScreen extends ConsumerWidget {
  const BringMessagePreviewScreen({super.key, required this.storeName, required this.message, this.handle});
  final String storeName, message;
  final String? handle;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = handle == null ? null : ref.watch(sellerProfileProvider(handle!)).value;
    final trust = profile?.trust;
    return FlowPage(
      title: tr.sellBringPreviewTitle,
      children: [
        FlowHeading(tr.sellBringPreviewTitle, sub: tr.sellBringPreviewSub),
        KitCard(
          color: AppColors.surfaceMuted,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr.sellBringPreviewFrom(storeName), style: context.typo.labelMedium.copyWith(color: AppColors.grey700)),
            const Gap(10),
            Container(
              key: const Key('bring-bubble'),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: AppColors.successLight, borderRadius: BorderRadius.circular(12)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                KitCard(
                  padding: const EdgeInsets.all(10),
                  child: Row(children: [
                    const KitIconBox(PhosphorIconsDuotone.shieldCheck, size: 34),
                    const Gap(10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(storeName, style: context.typo.labelLarge.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                        Text(trust == null ? tr.sellBringPaySafely : tr.sellBringTrustBandLine('$trust', trustBandLook(TrustBands.of(trust)).label), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                      ]),
                    ),
                  ]),
                ),
                const Gap(8),
                Text(message, style: context.typo.bodyMedium.copyWith(color: AppColors.grey1000)),
              ]),
            ),
          ]),
        ),
        const Gap(12),
        KitNote(text: tr.sellBringPreviewWhy),
      ],
    );
  }
}

/// Bring-4: who was told, who opened the shop, who paid, and progress toward the next reward.
class BringResultsScreen extends HookConsumerWidget {
  const BringResultsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(bringStatusProvider);
    final busy = useState<String?>(null);
    Future<void> nudge(BringResult r) async {
      busy.value = r.id;
      try {
        final n = await bringNudge(ref, r.id);
        if (!context.mounted) return;
        final store = ref.read(myStorefrontProvider).value;
        await openWhatsApp(context, ref, '${tr.sellBringNudgeMessage(store?.name ?? '')} ${bringLink(n.handle, n.send.token)}');
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        if (context.mounted) busy.value = null;
      }
    }

    return FlowPage(
      title: tr.sellBringResultsTitle,
      children: async.when(
        loading: () => [_loading()],
        error: (e, _) => [RequestFailureView(error: e, onRetry: () => ref.invalidate(bringStatusProvider))],
        data: (s) => [
          FlowHeading(tr.sellBringResultsTitle),
          KitStats(key: const Key('bring-counts'), items: [('${s.told}', tr.sellBringTold), ('${s.opened}', tr.sellBringOpened), ('${s.paid}', tr.sellBringPaid)]),
          const Gap(12),
          if (s.results.isEmpty) KitNote(key: const Key('bring-no-results'), text: tr.sellBringNoResults),
          for (final r in s.results) ...[
            KitCard(
              key: Key('bring-r-${r.id}'),
              onTap: r.agreementId == null ? null : () => AgreementDetailsRoute(id: r.agreementId!).push(context),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(switch (r.state) {
                      BringState.paid => tr.sellBringRowPaid(r.firstName, naira(r.amount ?? 0)),
                      BringState.opened => tr.sellBringRowOpened(r.firstName),
                      BringState.sent => tr.sellBringRowSent(r.firstName),
                    }, style: context.typo.labelLarge.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                    Text(switch (r.state) {
                      BringState.paid => r.newBuyer ? tr.sellBringRowNewSub : tr.sellBringRowReturningSub,
                      BringState.opened => tr.sellBringRowOpenedSub,
                      BringState.sent => tr.sellBringToldDaysAgo(r.sentAt == null ? 0 : DateTime.now().difference(r.sentAt!).inDays),
                    }, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                  ]),
                ),
                const Gap(8),
                if (r.state == BringState.paid)
                  KitPill(r.newBuyer ? tr.sellBringNewBuyer : tr.sellBringReturning, tone: r.newBuyer ? KitTone.good : KitTone.neutral)
                else if (r.state == BringState.opened && r.canNudge)
                  TextButton(key: Key('bring-nudge-${r.id}'), onPressed: busy.value == null ? () => nudge(r) : null, child: Text(tr.sellBringNudge)),
              ]),
            ),
            const Gap(8),
          ],
          const Gap(8),
          KitCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr.sellBringTowardFree(CleerRules.bringMilestoneFreeSales), style: context.typo.labelLarge.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
              const Gap(8),
              _Progress(s: s),
            ]),
          ),
          const Gap(12),
          KitNote(text: tr.sellBringNudgeOnce),
        ],
      ),
    );
  }
}
