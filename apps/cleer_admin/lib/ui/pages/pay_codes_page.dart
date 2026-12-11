import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_admin/ui/widgets/kit.dart';
import 'package:cleer_admin/ui/widgets/labels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Guard-9-Staff: pay codes waiting for a person. New sellers, prices over the photo line, high-risk items,
/// copied pictures and codes paused by buyer reports all land here (amplify/functions/shared/pay-code-review.ts).
/// Staff look at the live photo with Cleer's code, then approve, ask for a new photo, or reject and flag.
String _reason(Object? code) => switch ('$code') {
      'NEW_SELLER' => tr.pcReasonNewSeller,
      'OVER_PHOTO_PRICE' => tr.pcReasonOverPhotoPrice,
      'HIGH_RISK_ITEM' => tr.pcReasonHighRisk,
      'BUILDING_SCORE' => tr.pcReasonBuildingScore,
      'LIVE_PHOTO' => tr.pcReasonLivePhoto,
      'COPIED_PHOTOS' => tr.pcReasonCopied,
      'BUYER_REPORTS' => tr.pcReasonBuyerReports,
      _ => codeWords(code),
    };

String _band(Object? code) => switch ('$code') {
      'AT_RISK' => tr.pcBandAtRisk,
      'NEW' => tr.pcBandNew,
      'BUILDING' => tr.pcBandBuilding,
      'GOOD' => tr.pcBandGood,
      'EXCELLENT' => tr.pcBandExcellent,
      _ => codeWords(code),
    };

String _price(Object? code) => switch ('$code') {
      'WITHIN' => tr.pcPriceWithin,
      'LOW' => tr.pcPriceLow,
      'HIGH' => tr.pcPriceHigh,
      'UNKNOWN' => tr.pcPriceUnknown,
      _ => codeWords(code),
    };

/// Minutes since the seller sent the code for checking.
int? waitingMinutes(Object? submittedAt, DateTime now) {
  final t = DateTime.tryParse('${submittedAt ?? ''}');
  return t == null ? null : now.difference(t).inMinutes;
}

String _waited(int? m) => m == null ? '—' : m < 60 ? tr.pcMinutes(m) : tr.pcHoursMinutes(m ~/ 60, m % 60);

class PayCodesPage extends HookConsumerWidget {
  const PayCodesPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = useState<String?>(null);
    return PageScaffold(
      title: tr.pcTitle,
      subtitle: tr.pcSubtitle,
      child: AdminView(view: 'payCodes', builder: (context, d, refresh) {
        final rows = List<Map>.from(d['rows'] ?? const []);
        final now = DateTime.now();
        final oldest = rows.map((r) => waitingMinutes(r['submittedAt'], now)).whereType<int>().fold<int?>(null, (a, b) => a == null || b > a ? b : a);
        final selected = rows.where((r) => r['id'] == open.value).firstOrNull ?? rows.firstOrNull;
        return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
          KitRow(perRow: 3, children: [
            KitStat(icon: Icons.qr_code_2, label: tr.pcToCheck, value: '${rows.length}',
                hint: rows.isEmpty ? tr.pcNothingWaiting : tr.pcOldest(_waited(oldest)), tone: rows.isEmpty ? PillTone.good : PillTone.warn),
            KitStat(icon: Icons.pause_circle_outline, label: tr.pcPaused, value: '${rows.where((r) => r['state'] == 'PAUSED').length}',
                hint: tr.pcPausedHint),
            KitStat(icon: Icons.content_copy, label: tr.pcCopied, value: '${rows.where((r) => r['copiedFromLinkId'] != null).length}',
                hint: tr.pcCopiedHint),
          ]),
          const SizedBox(height: 12),
          KitTile(
            icon: Icons.qr_code_2,
            title: tr.pcWaitingTitle,
            help: tr.pcWaitingHelp,
            child: KitTable(
              columns: [tr.pcColItem, tr.pcColSeller, tr.pcColPrice, tr.pcColWhy, tr.pcColWaiting],
              flex: const [4, 4, 2, 3, 2],
              empty: tr.pcEmpty,
              rows: [
                for (final r in rows)
                  KitTableRow([
                    KitTable.cell('${r['title']}', strong: true),
                    KitTable.cell(_sellerLine(Map.from(r['seller'] ?? const {}))),
                    KitTable.cell(r['amount'] == null ? tr.pcBuyerSetsIt : naira(r['amount'] as num?), lines: 1),
                    KitTable.cell([for (final x in (r['reasons'] as List? ?? const [])) _reason(x)].join(', '), muted: true),
                    KitTable.cell(_waited(waitingMinutes(r['submittedAt'], now)), muted: true, lines: 1),
                  ], onTap: () => open.value = '${r['id']}'),
              ],
            ),
          ),
          if (selected != null) ...[
            const SizedBox(height: 12),
            PayCodeReview(key: ValueKey('pay-code-${selected['id']}'), r: selected, refresh: refresh),
          ],
        ]);
      }),
    );
  }
}

String _sellerLine(Map s) {
  final completed = (s['completed'] as num?) ?? 0;
  final trust = s['trust'];
  final who = '${s['name'] ?? '—'}';
  if (s['band'] == 'NEW') return tr.pcSellerNew(who, completed.toInt());
  return trust == null ? who : tr.pcSellerTrust(who, '$trust');
}

/// One pay code: the live photo, the listing photos, what was checked, and the three decisions.
class PayCodeReview extends HookConsumerWidget {
  const PayCodeReview({super.key, required this.r, required this.refresh});
  final Map r;
  final VoidCallback refresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final note = useTextEditingController();
    final seller = Map.from(r['seller'] ?? const {});
    final reports = List<Map>.from(r['reports'] ?? const []);
    final photos = List<String>.from(r['photos'] ?? const []);
    final proof = r['proofPhoto'] as String?;
    final openReports = (r['sellerOpenReports'] as num?) ?? 0;
    final band = _band(seller['band']);
    Future<void> decide(String decision, String confirm) async {
      if (await runAdminAction(context, ref, 'payCode.decide', {'linkId': r['id'], 'decision': decision, 'note': note.text.trim()}, sensitive: true, confirmText: confirm)) refresh();
    }

    return KitTile(
      icon: Icons.fact_check_outlined,
      tone: r['state'] == 'PAUSED' || r['copiedFromLinkId'] != null ? PillTone.bad : PillTone.warn,
      title: '${r['title']} · ${r['amount'] == null ? tr.pcBuyerSetsIt : naira(r['amount'] as num?)}',
      help: r['payCode'] == null ? null : tr.pcPayCode('${r['payCode']}'),
      trailing: Pill(seller['trust'] == null ? band : '$band · ${seller['trust']}', tone: seller['band'] == 'AT_RISK' || seller['band'] == 'NEW' ? PillTone.warn : PillTone.good),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (proof != null) FileChip(key: const ValueKey('pay-code-proof'), k: proof, label: tr.pcLivePhoto('${r['proofCode'] ?? ''}').trim()),
          for (final (i, p) in photos.indexed) FileChip(k: p, label: tr.pcListingPhoto(i + 1)),
        ]),
        if (proof == null) KitBanner(tr.pcNoLivePhoto, tone: PillTone.warn),
        KitSub(tr.pcChecked),
        KitFacts(labelWidth: 220, [
          (tr.pcCheckCode, KitFacts.text(proof == null ? tr.pcNoPhoto : tr.pcLookAtPhoto('${r['proofCode'] ?? '—'}'))),
          (tr.pcCheckCopies, KitFacts.text(r['copiedFromLinkId'] == null ? tr.pcNoneFound : tr.pcCopiedPaused)),
          (tr.pcCheckPrice, KitFacts.text(_price(r['price']))),
          (tr.pcCheckScamReports, KitFacts.text('$openReports')),
          (tr.pcCheckCodeReports, KitFacts.text('${r['reportCount'] ?? 0}')),
        ]),
        for (final x in reports.take(3))
          Padding(padding: const EdgeInsets.only(top: 6), child: KitBanner(tr.pcBuyerSaw('${x['sawName'] ?? ''}', when(x['at'] as String?)), tone: PillTone.warn)),
        KitSub(tr.pcNoteTitle),
        TextField(
          key: const ValueKey('pay-code-note'),
          controller: note,
          maxLength: 500,
          maxLines: 2,
          decoration: InputDecoration(hintText: tr.pcNoteHint, border: const OutlineInputBorder()),
        ),
        KitSub(tr.pcWhatYouCanDo),
        KitAction(
          primary: true,
          title: tr.pcApprove,
          text: tr.pcApproveText,
          button: tr.pcApproveButton,
          onPressed: () => decide('APPROVE', tr.pcApproveConfirm),
        ),
        KitAction(
          title: tr.pcNewPhoto,
          text: tr.pcNewPhotoText,
          button: tr.pcNewPhotoButton,
          onPressed: () => decide('NEW_PHOTO', tr.pcNewPhotoConfirm),
        ),
        KitAction(
          danger: true,
          title: tr.pcReject,
          text: tr.pcRejectText,
          button: tr.pcRejectButton,
          onPressed: () => decide('REJECT', tr.pcRejectConfirm),
        ),
        KitAction(
          title: tr.pcSellerFirst,
          text: tr.pcSellerFirstText,
          button: tr.pcOpenSeller,
          onPressed: () => context.go('/risk/user/${seller['id']}'),
        ),
      ]),
    );
  }
}
