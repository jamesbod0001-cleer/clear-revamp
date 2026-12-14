import 'dart:ui' show PlatformDispatcher;

import 'package:cleer/domain/providers/bring/phone_contacts.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/widgets/share_text.dart';
import 'package:cleer/ui/storefront/share/phone_numbers.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// Someone the seller is about to tell about the shop. Kept on this phone only; nothing here is sent to Cleer.
class SharePerson {
  SharePerson({required this.number, this.name});
  final String number; // +2348031234567
  final String? name;
  bool sent = false;
}

Future<bool> _openLink(Uri link) async {
  try {
    return await launchUrl(link, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

/// Share with contacts: pick people from the phone's contacts (where the phone or browser can), or type or paste
/// their numbers, then send each one the shop link on WhatsApp with the message already typed.
class ShareContactsScreen extends HookConsumerWidget {
  const ShareContactsScreen({super.key, required this.shopName, required this.shopUrl, this.canPick, this.pick, this.open, this.onShared});
  final String shopName, shopUrl;

  /// Left out, the phone's own contact picker is used where there is one.
  final bool? canPick;
  final PickPhoneContact? pick;

  /// Opens a link outside the app; false when nothing could open it.
  final Future<bool> Function(Uri link)? open;

  /// Called the first time a message is opened for someone.
  final VoidCallback? onShared;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool picker = canPick ?? ref.watch(contactPickerAvailableProvider);
    final PickPhoneContact pickOne = pick ?? ref.watch(pickPhoneContactProvider);
    final people = useState<List<SharePerson>>(const []);
    final message = useTextEditingController(text: tr.shopWithMeSafelyOnCleer(shopUrl));
    final paste = useTextEditingController();
    useListenable(paste);

    void say(String text) => ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));

    /// Adds people not already on the list; gives how many were new.
    int add(Iterable<SharePerson> more) {
      final have = {for (final p in people.value) p.number};
      final fresh = [for (final p in more) if (have.add(p.number)) p];
      people.value = [...people.value, ...fresh];
      return fresh.length;
    }

    Future<void> fromContacts() async {
      final PhoneContact? c;
      try {
        c = await pickOne();
      } catch (_) {
        if (context.mounted) say(tr.shareContactsPickFailed);
        return;
      }
      if (c == null || !context.mounted) return;
      final region = PlatformDispatcher.instance.locale.countryCode;
      final number = (c.number == null ? null : internationalNumber(c.number!, regionIso: region)) ?? (c.whatsApp == null ? null : '+${c.whatsApp}');
      if (number == null) return say(tr.shareContactsNoNumber(c.firstName));
      if (add([SharePerson(number: number, name: c.name)]) == 0) say(tr.shareContactsAlready);
    }

    void fromPaste() {
      final numbers = parsePhoneNumbers(paste.text, regionIso: PlatformDispatcher.instance.locale.countryCode);
      if (numbers.isEmpty) return say(tr.shareContactsNoNumbers);
      final n = add([for (final number in numbers) SharePerson(number: number)]);
      paste.clear();
      FocusScope.of(context).unfocus();
      if (n == 0) say(tr.shareContactsAlready);
    }

    Future<void> send(SharePerson p) async {
      final text = message.text.trim().isEmpty ? tr.shopWithMeSafelyOnCleer(shopUrl) : message.text.trim();
      if (await (open ?? _openLink)(waLink(p.number, text))) {
        p.sent = true;
        people.value = [...people.value];
        onShared?.call();
      } else {
        await Clipboard.setData(ClipboardData(text: text));
        if (context.mounted) say(tr.waMessageCopied);
      }
    }

    final sent = people.value.where((p) => p.sent).length;

    return Scaffold(
      appBar: AppBar(title: Text(tr.shareContactsTitle)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
            Text(tr.shareContactsHeading, style: context.typo.titleLarge),
            const Gap(4),
            Text(tr.shareContactsSub(shopName), style: context.typo.bodyMedium.copyWith(color: AppColors.grey600)),
            const Gap(16),
            KitCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                KitLabel(tr.shareContactsMessage),
                const Gap(6),
                TextField(key: const Key('share-message'), controller: message, minLines: 2, maxLines: 5, maxLength: 400, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(counterText: '')),
              ]),
            ),
            const Gap(10),
            KitCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  const KitIconBox(PhosphorIconsFill.addressBook, size: 36),
                  const Gap(10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr.shareContactsWho, style: context.typo.titleSmall),
                      Text(tr.shareContactsPrivate, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                    ]),
                  ),
                ]),
                if (picker) ...[
                  const Gap(12),
                  KitPrimaryButton(key: const Key('share-pick'), label: tr.shareContactsPick, icon: PhosphorIconsBold.addressBook, onPressed: fromContacts),
                ],
                const Gap(12),
                TextField(
                  key: const Key('share-paste'),
                  controller: paste,
                  minLines: 1,
                  maxLines: 4,
                  keyboardType: TextInputType.multiline,
                  decoration: InputDecoration(labelText: picker ? tr.shareContactsPasteOr : tr.shareContactsPaste, hintText: '0803 123 4567, 0805 123 4567'),
                ),
                const Gap(8),
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton.icon(
                    key: const Key('share-add-numbers'),
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40), padding: const EdgeInsets.symmetric(horizontal: 14)),
                    onPressed: paste.text.trim().isEmpty ? null : fromPaste,
                    icon: PhosphorIcon(PhosphorIconsBold.plus, size: 16),
                    label: Text(tr.shareContactsAdd),
                  ),
                ),
              ]),
            ),
            if (people.value.isNotEmpty) ...[
              const Gap(18),
              Row(children: [
                Expanded(child: Text(tr.shareContactsPeople(people.value.length), style: context.typo.titleMedium)),
                Text(tr.shareContactsSent(sent, people.value.length), key: const Key('share-count'), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
              ]),
              const Gap(8),
              KitCard(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                child: Column(children: [
                  for (final (i, p) in people.value.indexed) ...[
                    if (i > 0) Divider(height: 1, color: AppColors.border),
                    Padding(
                      key: ValueKey('share-person-${p.number}'),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(p.name ?? p.number, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.titleSmall),
                            if (p.name != null) Text(p.number, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                          ]),
                        ),
                        const Gap(8),
                        if (p.sent)
                          TextButton.icon(
                            key: ValueKey('share-sent-${p.number}'),
                            style: TextButton.styleFrom(minimumSize: const Size(0, 36)),
                            onPressed: () => send(p),
                            icon: PhosphorIcon(PhosphorIconsFill.checkCircle, size: 16, color: AppColors.brandDeep),
                            label: Text(tr.shareContactsOpened),
                          )
                        else
                          FilledButton.icon(
                            key: ValueKey('share-send-${p.number}'),
                            style: FilledButton.styleFrom(minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 12)),
                            onPressed: () => send(p),
                            icon: PhosphorIcon(PhosphorIconsFill.whatsappLogo, size: 16),
                            label: Text(tr.shareContactsSend),
                          ),
                        IconButton(
                          key: ValueKey('share-remove-${p.number}'),
                          tooltip: tr.remove,
                          visualDensity: VisualDensity.compact,
                          icon: PhosphorIcon(PhosphorIconsRegular.x, size: 16),
                          onPressed: () => people.value = [for (final q in people.value) if (q != p) q],
                        ),
                      ]),
                    ),
                  ],
                ]),
              ),
            ],
            const Gap(18),
            OutlinedButton.icon(
              key: const Key('share-other'),
              onPressed: () async {
                final text = message.text.trim().isEmpty ? tr.shopWithMeSafelyOnCleer(shopUrl) : message.text.trim();
                if (await shareText(context, text)) onShared?.call();
              },
              icon: PhosphorIcon(PhosphorIconsBold.shareNetwork, size: 16),
              label: Text(tr.shareContactsOther),
            ),
          ]),
        ),
      ),
    );
  }
}

Future<void> openShareContacts(BuildContext context, {required String shopName, required String shopUrl, VoidCallback? onShared}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ShareContactsScreen(shopName: shopName, shopUrl: shopUrl, onShared: onShared)));
