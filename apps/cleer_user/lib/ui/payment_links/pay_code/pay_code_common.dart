import 'dart:ui' as ui;

import 'package:cleer/domain/use_cases/storage/storage_use_case.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Shared bits of the pay code screens (design page 4, "Keeping pay codes honest" and "Take payment anywhere").

/// The band's name as sellers see it: "Good · 60–79".
String payCodeBandName(PayCodeBand band) {
  final r = payCodeBandRule(band);
  return switch (band) {
    PayCodeBand.atRisk => tr.sellBandAtRisk('${r.minTrust}', '${r.maxTrust}'),
    PayCodeBand.newAccount => tr.sellBandNew,
    PayCodeBand.building => tr.sellBandBuilding('${r.minTrust}', '${r.maxTrust}'),
    PayCodeBand.good => tr.sellBandGood('${r.minTrust}', '${r.maxTrust}'),
    PayCodeBand.excellent => tr.sellBandExcellent('${r.minTrust}', '${r.maxTrust}'),
  };
}

/// The word for a trust score: Excellent, Good, Building, At risk.
String trustWord(int? trust) {
  final t = trust ?? 0;
  if (t >= payCodeBandRule(PayCodeBand.excellent).minTrust) return tr.sellTrustExcellent;
  if (t >= payCodeBandRule(PayCodeBand.good).minTrust) return tr.sellTrustGood;
  if (t >= payCodeBandRule(PayCodeBand.building).minTrust) return tr.sellTrustBuilding;
  return tr.sellTrustAtRisk;
}

/// The most one buyer can pay at a band, in words.
String payCodeLimitText(PayCodeBandRule r) => switch (r.maxPerBuyer) {
      null => tr.sellLimitAccount,
      0 => tr.sellLimitOff,
      final n => naira(n),
    };

/// One check before a code opens: a tick, a waiting dot or a cross, with what it means.
class GuardCheckRow extends StatelessWidget {
  const GuardCheckRow({super.key, required this.title, required this.subtitle, required this.tone, this.onTap, this.icon});
  final String title, subtitle;
  final KitTone tone;
  final VoidCallback? onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final t = kitTone(tone);
    final glyph = icon ??
        switch (tone) {
          KitTone.good => PhosphorIconsFill.checkCircle,
          KitTone.bad => PhosphorIconsFill.xCircle,
          KitTone.warn => PhosphorIconsFill.clock,
          _ => PhosphorIconsFill.circle,
        };
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          PhosphorIcon(glyph, size: 22, color: t.icon),
          const Gap(12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: context.typo.labelMedium.copyWith(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
              if (subtitle.isNotEmpty) ...[
                const Gap(2),
                Text(subtitle, style: context.typo.bodySmall.copyWith(color: AppColors.grey700, height: 1.35)),
              ],
            ]),
          ),
          if (onTap != null) ...[const Gap(8), PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: AppColors.grey600)],
        ]),
      ),
    );
  }
}

/// The item a code is for: title, price and an optional line under it.
class PayCodeItemCard extends StatelessWidget {
  const PayCodeItemCard({super.key, required this.title, required this.amount, this.line});
  final String title;
  final num? amount;
  final String? line;

  @override
  Widget build(BuildContext context) => KitCard(
        child: Row(children: [
          const KitIconBox(PhosphorIconsDuotone.package),
          const Gap(12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: context.typo.titleSmall.copyWith(color: AppColors.grey1000)),
              if (line != null) Text(line!, style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
            ]),
          ),
          Text(amount == null ? tr.buyerSetsAmount : naira(amount!), style: context.typo.titleSmall.copyWith(color: AppColors.secondary)),
        ]),
      );
}

/// A big monospace code (HEAD45, K7P2).
class BigCode extends StatelessWidget {
  const BigCode(this.code, {super.key, this.size = 30});
  final String code;
  final double size;
  @override
  Widget build(BuildContext context) => Text(code,
      style: TextStyle(fontFamily: 'monospace', fontSize: size, fontWeight: FontWeight.w700, letterSpacing: size / 5, color: AppColors.secondary));
}

/// A photo kept in storage, by its key.
class StoredPhoto extends HookConsumerWidget {
  const StoredPhoto(this.storageKey, {super.key, this.height = 200, this.fit = BoxFit.cover});
  final String storageKey;
  final double height;
  final BoxFit fit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Asked for once per photo, not on every redraw (guest checkout redraws on every key typed in its code boxes).
    final url = useMemoized(() => ref.read(storageUseCaseProvider.notifier).getUrl(storageKey).then((r) => r.getOrNull()), [storageKey]);
    return ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: FutureBuilder<Uri?>(
            future: url,
            builder: (_, s) => s.data == null
                ? const ColoredBox(color: AppColors.grayComponent)
                : Image.network(s.data.toString(), fit: fit, errorBuilder: (_, _, _) => const ColoredBox(color: AppColors.grayComponent)),
          ),
        ),
      );
  }
}

/// Saves a drawn picture (a RepaintBoundary under [key]) through the share sheet, so it can go to photos or an app.
/// Returns false when it could not be drawn.
Future<bool> sharePicture(BuildContext context, GlobalKey key, String fileName, {String? text, double pixelRatio = 3}) async {
  final boundary = key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
  if (boundary == null) return false;
  try {
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) return false;
      await SharePlus.instance.share(ShareParams(
        files: [XFile.fromData(data.buffer.asUint8List(), mimeType: 'image/png')],
        fileNameOverrides: [fileName],
        text: text,
      ));
      return true;
    } finally {
      image.dispose();
    }
  } catch (_) {
    return false;
  }
}
