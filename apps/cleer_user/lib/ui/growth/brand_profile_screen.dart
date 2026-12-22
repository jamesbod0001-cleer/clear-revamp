import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText, myStorefrontProvider;
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/storefront/widgets/edit_shop_screen.dart' show openEditShop;
import 'package:cleer_api/cleer_api.dart' show storefrontRepositoryProvider;
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The languages a shop can sound in (same list as the server, shared/growth-hub.ts).
const brandLanguages = ['English', 'Pidgin', 'Yorùbá', 'Igbo', 'Hausa'];

/// Growth · brand profile (prototype wg2). Tone and languages are saved per seller (storefront-action growthBrandSave);
/// the shop's name, picture and description stay on the shop and are changed on Edit shop.
class BrandProfileScreen extends HookConsumerWidget {
  const BrandProfileScreen({super.key, required this.hub});
  final Map<String, dynamic> hub;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = hub['brand'] as Map?;
    final store = Map<String, dynamic>.from(hub['store'] as Map? ?? const {});
    final tone = useTextEditingController(text: '${brand?['tone'] ?? ''}');
    final langs = useState<Set<String>>({...(brand?['languages'] as List? ?? const ['English', 'Pidgin']).map((e) => '$e')});
    final busy = useState(false);
    Future<void> save() async {
      busy.value = true;
      final r = await ref.read(storefrontRepositoryProvider).action('growthBrandSave', {
        'tone': tone.text.trim(),
        'languages': [for (final l in brandLanguages) if (langs.value.contains(l)) l],
      });
      if (!context.mounted) return;
      busy.value = false;
      r.fold(
        (_) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.wgxBrandSaved)));
          Navigator.of(context).maybePop();
        },
        (e) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e)))),
      );
    }

    Future<bool> act(String action, Map<String, dynamic> payload, [String? ok]) async {
      final r = await ref.read(storefrontRepositoryProvider).action(action, payload);
      if (!context.mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.fold((_) => ok ?? tr.wgxBrandSaved, failureText))));
      ref.invalidate(myStorefrontProvider);
      return r.isSuccess();
    }

    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(backgroundColor: AppColors.surfaceMuted, title: Text(tr.wgxBrandTitle)),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        Text(tr.wgxBrandIntro, style: const TextStyle(color: AppColors.grey600)),
        const Gap(16),
        KitOptionTile(
          key: const Key('wgx-shop-details'),
          icon: PhosphorIconsBold.storefront,
          title: '${store['name'] ?? tr.wgxShopDetails}',
          subtitle: [if ((store['bio'] ?? '').toString().isNotEmpty) '${store['bio']}', tr.wgxShopDetailsSub].join('\n'),
          selected: false,
          onTap: () async {
            final s = await ref.read(myStorefrontProvider.future);
            if (s != null && context.mounted) await openEditShop(context, s, act);
          },
        ),
        const Gap(16),
        TextField(
          key: const Key('wgx-tone'),
          controller: tone,
          maxLength: 80,
          decoration: InputDecoration(labelText: tr.wgxToneLabel, hintText: tr.wgxToneHint, helperText: tr.wgxToneHelp, helperMaxLines: 3),
        ),
        const Gap(8),
        KitLabel(tr.wgxLanguages),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final l in brandLanguages)
            KitChip(
              key: ValueKey('wgx-lang-$l'),
              label: l,
              selected: langs.value.contains(l),
              onTap: () => langs.value = langs.value.contains(l) ? ({...langs.value}..remove(l)) : {...langs.value, l},
            ),
        ]),
        const Gap(16),
        KitBanner(title: tr.wgxNoInvented, text: tr.wgxNoInventedBody, tone: KitTone.info),
        const Gap(20),
        KitPrimaryButton(key: const Key('wgx-brand-save'), label: tr.wgxSave, busy: busy.value, onPressed: langs.value.isEmpty ? null : save),
      ]),
    );
  }
}
