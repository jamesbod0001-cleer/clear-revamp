import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/growth/growth_api.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';

/// Growth · tagged links (prototype wg5). One shop link per place (…/s/HANDLE?src=TAG). Opens of the shop page
/// and orders placed after it are recorded on the server per tag; an order counts once it is paid and stops counting
/// if it is cancelled or refunded. Results are for the last 7 days.
class TaggedLinksScreen extends HookWidget {
  const TaggedLinksScreen({super.key, required this.handle, required this.tags});
  final String handle;
  final List<Map<String, dynamic>> tags;

  @override
  Widget build(BuildContext context) {
    final custom = useTextEditingController();
    final customTag = useState('');
    useListenable(custom);
    final stats = {for (final t in tags) '${t['tag']}': t};
    final presets = [
      ('ig-bio', tr.wgxTagIg, PhosphorIconsBold.instagramLogo),
      ('wa-status', tr.wgxTagWa, PhosphorIconsBold.whatsappLogo),
      ('flyer', tr.wgxTagFlyer, PhosphorIconsBold.qrCode),
    ];
    int n(Object? v) => v is num ? v.toInt() : 0;
    String statLine(String tag) => tr.wgxTagStats(n(stats[tag]?['views']), n(stats[tag]?['orders']));
    Future<void> copy(String tag) async {
      await Clipboard.setData(ClipboardData(text: taggedLink(handle, tag)));
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.wgxLinkCopied)));
    }

    Widget row(String tag, String title, IconData icon) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: KitOptionTile(
            key: ValueKey('wgx-tag-$tag'),
            icon: icon,
            title: title,
            subtitle: '${statLine(tag)}\n…?src=$tag',
            selected: false,
            onTap: () => copy(tag),
            trailing: KitPill(tr.wgxCopyLink, icon: PhosphorIconsBold.copy),
          ),
        );

    final typed = custom.text.trim().toLowerCase();
    final typedOk = shareTagPattern.hasMatch(typed);
    final others = tags.where((t) => !presets.any((p) => p.$1 == t['tag'])).toList();
    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(backgroundColor: AppColors.surfaceMuted, title: Text(tr.wgxLinksTitle)),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        Text(tr.wgxLinksIntro, style: const TextStyle(color: AppColors.grey600)),
        const Gap(12),
        for (final p in presets) row(p.$1, p.$2, p.$3),
        const Gap(8),
        KitLabel(tr.wgxTagCustom),
        Row(children: [
          Expanded(child: TextField(
            key: const Key('wgx-custom-tag'),
            controller: custom,
            maxLength: 24,
            autocorrect: false,
            decoration: InputDecoration(hintText: tr.wgxCustomHint, counterText: '',
                errorText: typed.isNotEmpty && !typedOk ? tr.wgxTagInvalid : null),
          )),
          const Gap(8),
          FilledButton(
            key: const Key('wgx-custom-copy'),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
            onPressed: typedOk ? () { customTag.value = typed; copy(typed); } : null,
            child: Text(tr.wgxCopyLink),
          ),
        ]),
        if (customTag.value.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: SelectableText(taggedLink(handle, customTag.value), style: const TextStyle(fontSize: 12))),
        if (others.isNotEmpty) ...[
          const Gap(16),
          KitLabel(tr.wgxOtherTags),
          for (final t in others) row('${t['tag']}', '${t['tag']}', PhosphorIconsBold.link),
        ],
        const Gap(12),
        KitBanner(text: tr.wgxRefundNote, tone: KitTone.info),
      ]),
    );
  }
}
