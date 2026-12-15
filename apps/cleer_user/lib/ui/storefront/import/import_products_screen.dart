import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/support/widgets/ava_button.dart' show pushOverAppActions;
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart' show ProofThumbs, heldInMemory, webSafeMaxWidth, webSafeQuality;
import 'package:cleer/ui/delivery/widgets/pick_photos_stub.dart' if (dart.library.js_interop) 'package:cleer/ui/delivery/widgets/pick_photos_web.dart';
import 'package:cleer/ui/statements/statement_screens.dart' show naira;
import 'package:cleer_api/cleer_api.dart' show storefrontRepositoryProvider;
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:image_picker/image_picker.dart';

/// One product Ava drafted from a picture or a page, for the seller to check before it is added.
class ImportDraft {
  ImportDraft({required this.title, this.price, this.description = '', this.category = 'physical_goods', this.photoKey});
  String title, description, category;
  int? price;
  final String? photoKey;

  /// Why the last try to add it failed, in the server's words.
  String? error;

  bool get ready => title.trim().length >= 2 && (price ?? 0) >= CleerRules.listingMinPrice;

  static ImportDraft? fromJson(Object? j) {
    if (j is! Map || j['title'] is! String || (j['title'] as String).trim().isEmpty) return null;
    return ImportDraft(
      title: (j['title'] as String).trim(),
      price: (j['price'] as num?)?.round(),
      description: (j['description'] as String?)?.trim() ?? '',
      category: j['category'] == 'service_work' ? 'service_work' : 'physical_goods',
      photoKey: j['photoKey'] as String?,
    );
  }

  /// As the listing save takes it: one in stock is not assumed, and the usual delivery choices apply.
  Map<String, dynamic> toListing() => {
        'title': title.trim(), 'price': price, 'description': description.trim(), 'category': category,
        if (photoKey != null) 'photos': [{'key': photoKey}],
        'deliveryMethods': category == 'service_work' ? const <String>[] : const ['COURIER', 'MEETUP'],
      };
}

/// What reading pictures gave: the drafts, and how many pictures gave none and why.
typedef ImportRead = ({List<ImportDraft> drafts, int notProducts, int unreadable, int unavailable});

/// The outside work of Import products, so the page can be shown without a phone or a server.
class ImportService {
  const ImportService({required this.pick, required this.readPicture, required this.readLink, required this.publish, this.thumb, this.dealsDone});

  /// How many deals the seller has completed, when it is handed in. Left out, the seller's own record is read.
  final int? dealsDone;

  /// Lets the seller choose up to [max] pictures and uploads them; gives their storage keys, or null if they back out.
  final Future<List<String>?> Function(int max) pick;
  final Future<ImportRead> Function(String key) readPicture;
  final Future<List<ImportDraft>> Function(String url) readLink;

  /// Adds one product to the shop. Null when added, otherwise why not.
  final Future<String?> Function(ImportDraft draft) publish;

  /// Draws the small picture of a draft from its storage key. Left out, it is loaded from the seller's storage.
  final Widget Function(String key)? thumb;
}

ImportRead importReadOf(Object? json) {
  final j = json is Map ? json : const {};
  int count(String reason) => [for (final s in j['skipped'] as List? ?? const []) if (s is Map && s['reason'] == reason) s].length;
  return (
    drafts: [for (final d in j['drafts'] as List? ?? const []) if (ImportDraft.fromJson(d) case final draft?) draft],
    notProducts: count('NOT_A_PRODUCT'), unreadable: count('UNREADABLE'), unavailable: count('UNAVAILABLE'),
  );
}

/// The real thing: the phone's or browser's gallery, the seller's storage folder and the shop's server actions.
ImportService liveImportService(WidgetRef ref) => ImportService(
      pick: (max) async {
        final files = kIsWeb
            ? (await pickPhotosInBrowser(camera: false, max: max) ?? const <XFile>[])
            : await ImagePicker().pickMultiImage(maxWidth: webSafeMaxWidth, imageQuality: webSafeQuality, limit: max);
        if (files.isEmpty) return null;
        return [for (final f in files.take(max)) await ref.uploadProof(await heldInMemory(f), folder: 'storefronts', scope: 'import')];
      },
      readPicture: (key) async => importReadOf((await ref.read(storefrontRepositoryProvider).action('importFromPictures', {'keys': [key]})).getOrThrow()),
      readLink: (url) async => importReadOf((await ref.read(storefrontRepositoryProvider).action('importFromLink', {'url': url})).getOrThrow()).drafts,
      publish: (draft) async => (await ref.read(storefrontRepositoryProvider).action('upsertListing', draft.toListing())).fold((_) => null, failureText),
    );

const _apps = <(IconData, String)>[
  (PhosphorIconsFill.whatsappLogo, 'WhatsApp'),
  (PhosphorIconsFill.instagramLogo, 'Instagram'),
  (PhosphorIconsFill.facebookLogo, 'Facebook'),
  (PhosphorIconsFill.xLogo, 'X'),
  (PhosphorIconsFill.tiktokLogo, 'TikTok'),
];

/// Import products: bring what you already post on other apps. Choose screenshots or photos (or paste a page link),
/// check the drafts Ava makes, and add them to the shop. Nothing is added until the seller taps the button.
class ImportProductsScreen extends HookConsumerWidget {
  const ImportProductsScreen({super.key, this.service});

  /// Left out, the phone's gallery and the server are used.
  final ImportService? service;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ImportService svc = service ?? liveImportService(ref);
    final drafts = useState<List<ImportDraft>>(const []);
    final progress = useState<(int, int)?>(null); // reading picture n of m
    final busy = useState(false);
    final notice = useState<String?>(null);
    final added = useState(0);
    final link = useTextEditingController();
    useListenable(link);

    void say(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

    Future<void> fromPictures() async {
      busy.value = true;
      notice.value = null;
      try {
        final keys = await svc.pick(CleerRules.importMaxPictures);
        if (keys == null || keys.isEmpty || !context.mounted) return;
        var skipped = 0, unavailable = 0;
        for (final (i, key) in keys.indexed) {
          progress.value = (i + 1, keys.length);
          try {
            final r = await svc.readPicture(key);
            if (!context.mounted) return;
            drafts.value = [...drafts.value, ...r.drafts];
            skipped += r.notProducts + r.unreadable;
            unavailable += r.unavailable;
          } catch (e) {
            // The daily number is used, or the connection dropped: stop here and keep what was read.
            if (context.mounted) notice.value = failureText(e);
            break;
          }
        }
        if (!context.mounted) return;
        notice.value ??= unavailable > 0 ? tr.importAvaBusy(unavailable) : skipped > 0 ? tr.importSkipped(skipped) : null;
      } catch (e) {
        if (context.mounted) notice.value = failureText(e);
      } finally {
        if (context.mounted) {
          progress.value = null;
          busy.value = false;
        }
      }
    }

    Future<void> fromLink() async {
      busy.value = true;
      notice.value = null;
      try {
        final found = await svc.readLink(link.text.trim());
        if (!context.mounted) return;
        if (found.isEmpty) {
          notice.value = tr.importLinkEmpty;
        } else {
          drafts.value = [...drafts.value, ...found];
          link.clear();
        }
      } catch (e) {
        if (context.mounted) notice.value = failureText(e);
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    // A new shop's price limit, known up front so the seller is told on the draft and not by a refusal after tapping Add.
    // Unknown (still loading, or a helper in someone else's shop): no limit is shown and the server still decides.
    final deals = service == null ? ref.watch(storefrontEligibilityProvider).value?.completedCount : service!.dealsDone;
    final int? cap = deals != null && deals < CleerRules.newSellerDeals ? CleerRules.newSellerOrderCap : null;
    bool over(ImportDraft d) => cap != null && (d.price ?? 0) > cap;

    Future<void> publish() async {
      busy.value = true;
      final left = <ImportDraft>[];
      var done = 0;
      for (final d in drafts.value) {
        if (!d.ready || over(d)) {
          left.add(d);
          continue;
        }
        d.error = await svc.publish(d);
        if (d.error == null) {
          done++;
        } else {
          left.add(d);
        }
      }
      if (!context.mounted) return;
      ref.invalidate(myStorefrontProvider);
      added.value += done;
      drafts.value = left;
      busy.value = false;
      if (done > 0) say(tr.importAdded(done));
      if (left.isEmpty && done > 0) Navigator.of(context).maybePop();
    }

    final tooDear = drafts.value.where((d) => d.ready && over(d)).length;
    final ready = drafts.value.where((d) => d.ready && !over(d)).length;

    return Scaffold(
      appBar: AppBar(title: Text(tr.importTitle)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
            Text(tr.importHeading, style: context.typo.titleLarge),
            const Gap(4),
            Text(tr.importSub, style: context.typo.bodyMedium.copyWith(color: AppColors.grey600)),
            const Gap(12),
            Wrap(spacing: 8, runSpacing: 8, children: [for (final (icon, name) in _apps) KitPill(name, icon: icon, tone: KitTone.info)]),
            const Gap(16),
            KitCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  const KitIconBox(PhosphorIconsFill.images, size: 36),
                  const Gap(10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr.importPicturesTitle, style: context.typo.titleSmall),
                      Text(tr.importPicturesSub(CleerRules.importMaxPictures), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                    ]),
                  ),
                ]),
                const Gap(12),
                KitPrimaryButton(key: const Key('import-pick'), label: tr.importPick, icon: PhosphorIconsBold.images, busy: progress.value != null, onPressed: busy.value ? null : fromPictures),
                if (progress.value case (final n, final m)) ...[
                  const Gap(10),
                  LinearProgressIndicator(value: n / m, color: AppColors.brandDeep, backgroundColor: AppColors.brandTint),
                  const Gap(6),
                  Text(tr.importReading(n, m), key: const Key('import-progress'), textAlign: TextAlign.center, style: context.typo.bodySmall),
                ],
              ]),
            ),
            const Gap(10),
            KitCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(tr.importLinkTitle, style: context.typo.titleSmall),
                Text(tr.importLinkSub, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                const Gap(10),
                Row(children: [
                  Expanded(child: TextField(key: const Key('import-link'), controller: link, keyboardType: TextInputType.url, autocorrect: false, decoration: InputDecoration(hintText: tr.importLinkHint))),
                  const Gap(8),
                  OutlinedButton(
                    key: const Key('import-read-link'),
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48), padding: const EdgeInsets.symmetric(horizontal: 16)),
                    onPressed: busy.value || link.text.trim().length < 4 ? null : fromLink,
                    child: Text(tr.importReadLink),
                  ),
                ]),
              ]),
            ),
            if (notice.value != null) ...[const Gap(10), KitBanner(key: const Key('import-notice'), tone: KitTone.warn, text: notice.value!)],
            if (drafts.value.isNotEmpty) ...[
              const Gap(20),
              Text(tr.importCheckTitle(drafts.value.length), style: context.typo.titleMedium),
              const Gap(2),
              Text(tr.importCheckSub, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
              const Gap(10),
              for (final d in drafts.value)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _DraftCard(
                    thumb: svc.thumb,
                    cap: cap,
                    key: ObjectKey(d),
                    draft: d,
                    enabled: !busy.value,
                    onChanged: () => drafts.value = [...drafts.value],
                    onRemove: () => drafts.value = [for (final x in drafts.value) if (!identical(x, d)) x],
                  ),
                ),
              const Gap(6),
              KitPrimaryButton(key: const Key('import-publish'), label: ready > 0 ? tr.importPublish(ready) : tooDear == drafts.value.length ? tr.importPublishOverLimit : tr.importPublishNone, busy: busy.value && progress.value == null, onPressed: busy.value || ready == 0 ? null : publish),
              if (tooDear > 0) ...[
                const Gap(6),
                Text(tr.importOverNewShopCount(tooDear), key: const Key('import-over-count'), textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
              ],
              if (ready + tooDear < drafts.value.length) ...[
                const Gap(6),
                Text(tr.importNeedPrice(drafts.value.length - ready - tooDear), textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
              ],
            ] else if (added.value > 0) ...[
              const Gap(16),
              KitBanner(key: const Key('import-done'), tone: KitTone.good, icon: PhosphorIconsFill.checkCircle, text: tr.importAdded(added.value)),
            ],
          ]),
        ),
      ),
    );
  }
}

class _DraftCard extends HookWidget {
  const _DraftCard({super.key, required this.draft, required this.enabled, required this.onChanged, required this.onRemove, this.thumb, this.cap});
  final Widget Function(String key)? thumb;

  /// The most one item can cost while the shop is new. Null when there is no limit.
  final int? cap;
  final ImportDraft draft;
  final bool enabled;
  final VoidCallback onChanged, onRemove;

  @override
  Widget build(BuildContext context) {
    final title = useTextEditingController(text: draft.title);
    final price = useTextEditingController(text: draft.price?.toString() ?? '');
    final desc = useTextEditingController(text: draft.description);
    return KitCard(
      borderColor: draft.ready && !(cap != null && (draft.price ?? 0) > cap!) ? null : AppColors.amberText.withValues(alpha: 0.4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (draft.photoKey != null) ...[SizedBox(width: 64, child: thumb?.call(draft.photoKey!) ?? ProofThumbs(keys: [draft.photoKey!], opens: false)), const Gap(10)],
          Expanded(
            child: TextField(
              key: const Key('draft-title'),
              controller: title,
              enabled: enabled,
              maxLength: 80,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: tr.importDraftName, counterText: ''),
              onChanged: (v) { draft.title = v; onChanged(); },
            ),
          ),
          IconButton(key: const Key('draft-remove'), tooltip: tr.remove, onPressed: enabled ? onRemove : null, icon: PhosphorIcon(PhosphorIconsBold.trash, size: 18, color: AppColors.grey600)),
        ]),
        const Gap(8),
        TextField(
          key: const Key('draft-price'),
          controller: price,
          enabled: enabled,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(9)],
          decoration: InputDecoration(
            labelText: tr.importDraftPrice,
            prefixText: '₦ ',
            helperText: draft.price == null ? tr.importAddPrice : naira(draft.price!),
            helperStyle: draft.price == null ? TextStyle(color: AppColors.amberText, fontWeight: FontWeight.w600) : null,
          ),
          onChanged: (v) { draft.price = int.tryParse(v); onChanged(); },
        ),
        const Gap(8),
        TextField(
          key: const Key('draft-description'),
          controller: desc,
          enabled: enabled,
          maxLines: 2,
          maxLength: 300,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: tr.description, counterText: ''),
          onChanged: (v) => draft.description = v,
        ),
        if (cap != null && (draft.price ?? 0) > cap!) ...[const Gap(8), KitBanner(key: const Key('draft-over-cap'), tone: KitTone.warn, text: tr.importOverNewShop(naira(cap!), CleerRules.newSellerDeals))]
        else if (draft.error != null) ...[const Gap(8), KitBanner(tone: KitTone.warn, text: draft.error!)],
      ]),
    );
  }
}

/// Opens Import products as its own page.
/// The floating Ava button is hidden while it is open: it sat on the page's own Add button.
Future<void> openImportProducts(BuildContext context) =>
    pushOverAppActions(Navigator.of(context), MaterialPageRoute<void>(builder: (_) => const ImportProductsScreen()));
