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
const _reasonWords = {
  'NEW_SELLER': 'New seller',
  'OVER_PHOTO_PRICE': 'Over the live-photo price',
  'HIGH_RISK_ITEM': 'High-risk item',
  'BUILDING_SCORE': 'Seller’s score is still building',
  'LIVE_PHOTO': 'Live photo sent',
  'COPIED_PHOTOS': 'Copy of another listing',
  'BUYER_REPORTS': 'Buyers reported it',
};
const _bandWords = {'AT_RISK': 'At risk', 'NEW': 'New account', 'BUILDING': 'Building', 'GOOD': 'Good', 'EXCELLENT': 'Excellent'};
const _priceWords = {'WITHIN': 'Within range', 'LOW': 'Much lower than similar listings', 'HIGH': 'Much higher than similar listings', 'UNKNOWN': 'Not enough similar listings to compare'};

String _reason(Object? code) => _reasonWords['$code'] ?? codeWords(code);

/// Minutes since the seller sent the code for checking.
int? waitingMinutes(Object? submittedAt, DateTime now) {
  final t = DateTime.tryParse('${submittedAt ?? ''}');
  return t == null ? null : now.difference(t).inMinutes;
}

String _waited(int? m) => m == null ? '—' : m < 60 ? '$m min' : '${m ~/ 60} h ${m % 60} min';

class PayCodesPage extends HookConsumerWidget {
  const PayCodesPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = useState<String?>(null);
    return PageScaffold(
      title: 'Pay codes',
      subtitle: 'Pay codes that need a person before buyers can pay. Check the live photo shows the item and Cleer’s code, then decide.',
      child: AdminView(view: 'payCodes', builder: (context, d, refresh) {
        final rows = List<Map>.from(d['rows'] ?? const []);
        final now = DateTime.now();
        final oldest = rows.map((r) => waitingMinutes(r['submittedAt'], now)).whereType<int>().fold<int?>(null, (a, b) => a == null || b > a ? b : a);
        final selected = rows.where((r) => r['id'] == open.value).firstOrNull ?? rows.firstOrNull;
        return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
          KitRow(perRow: 3, children: [
            KitStat(icon: Icons.qr_code_2, label: 'Pay codes to check', value: '${rows.length}',
                hint: rows.isEmpty ? 'Nothing waiting' : 'Oldest ${_waited(oldest)}', tone: rows.isEmpty ? PillTone.good : PillTone.warn),
            KitStat(icon: Icons.pause_circle_outline, label: 'Paused by buyer reports', value: '${rows.where((r) => r['state'] == 'PAUSED').length}',
                hint: 'Buyers can’t pay until you decide'),
            KitStat(icon: Icons.content_copy, label: 'Copied pictures', value: '${rows.where((r) => r['copiedFromLinkId'] != null).length}',
                hint: 'Same photos as another seller'),
          ]),
          const SizedBox(height: 12),
          KitTile(
            icon: Icons.qr_code_2,
            title: 'Waiting for a check',
            help: 'Oldest first, with copies and reported codes at the top. Tap one to see its photos.',
            child: KitTable(
              columns: const ['Item', 'Seller', 'Price', 'Why it’s here', 'Waiting'],
              flex: const [4, 4, 2, 3, 2],
              empty: 'No pay codes are waiting.',
              rows: [
                for (final r in rows)
                  KitTableRow([
                    KitTable.cell('${r['title']}', strong: true),
                    KitTable.cell(_sellerLine(Map.from(r['seller'] ?? const {}))),
                    KitTable.cell(r['amount'] == null ? 'Buyer sets it' : naira(r['amount'] as num?), lines: 1),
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
  if (s['band'] == 'NEW') return '$who · New account · $completed sales';
  return trust == null ? who : '$who · Trust $trust';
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
    final band = _bandWords['${seller['band']}'] ?? codeWords(seller['band']);
    Future<void> decide(String decision, String confirm) async {
      if (await runAdminAction(context, ref, 'payCode.decide', {'linkId': r['id'], 'decision': decision, 'note': note.text.trim()}, sensitive: true, confirmText: confirm)) refresh();
    }

    return KitTile(
      icon: Icons.fact_check_outlined,
      tone: r['state'] == 'PAUSED' || r['copiedFromLinkId'] != null ? PillTone.bad : PillTone.warn,
      title: '${r['title']} · ${r['amount'] == null ? 'Buyer sets it' : naira(r['amount'] as num?)}',
      help: r['payCode'] == null ? null : 'Pay code ${r['payCode']}',
      trailing: Pill(seller['trust'] == null ? band : '$band · ${seller['trust']}', tone: seller['band'] == 'AT_RISK' || seller['band'] == 'NEW' ? PillTone.warn : PillTone.good),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (proof != null) FileChip(key: const ValueKey('pay-code-proof'), k: proof, label: 'Live photo · ${r['proofCode'] ?? ''}'.trim()),
          for (final (i, p) in photos.indexed) FileChip(k: p, label: 'Listing photo ${i + 1}'),
        ]),
        if (proof == null) const KitBanner('No live photo yet. Ask for one before approving.', tone: PillTone.warn),
        const KitSub('What was checked'),
        KitFacts(labelWidth: 220, [
          ('Code in live photo matches', KitFacts.text(proof == null ? 'No photo' : 'Look at the photo: the code should read ${r['proofCode'] ?? '—'}')),
          ('Same pictures on another seller', KitFacts.text(r['copiedFromLinkId'] == null ? 'None found' : 'Yes · the code was paused')),
          ('Price vs. similar listings', KitFacts.text(_priceWords['${r['price']}'] ?? codeWords(r['price']))),
          ('Open scam reports on seller', KitFacts.text('$openReports')),
          ('Buyer reports on this code', KitFacts.text('${r['reportCount'] ?? 0}')),
        ]),
        for (final x in reports.take(3))
          Padding(padding: const EdgeInsets.only(top: 6), child: KitBanner('A buyer saw “${x['sawName'] ?? ''}” on the advert · ${when(x['at'] as String?)}', tone: PillTone.warn)),
        const KitSub('Note for the seller'),
        TextField(
          key: const ValueKey('pay-code-note'),
          controller: note,
          maxLength: 500,
          maxLines: 2,
          decoration: const InputDecoration(hintText: 'Optional. The seller sees this with your decision.', border: OutlineInputBorder()),
        ),
        const KitSub('What you can do'),
        KitAction(
          primary: true,
          title: 'Approve',
          text: 'The pay code goes live and buyers can pay. You will be asked for a reason.',
          button: 'Approve · goes live',
          onPressed: () => decide('APPROVE', 'Approve this pay code'),
        ),
        KitAction(
          title: 'Ask for a new photo',
          text: 'The seller takes a new live photo with a fresh code. The pay code stays closed until then.',
          button: 'Ask for new photo',
          onPressed: () => decide('NEW_PHOTO', 'Ask the seller for a new photo'),
        ),
        KitAction(
          danger: true,
          title: 'Reject',
          text: 'The link is switched off and a problem to fix is opened for the risk team.',
          button: 'Reject and flag',
          onPressed: () => decide('REJECT', 'Reject this pay code and flag the seller'),
        ),
        KitAction(
          title: 'Look at the seller first',
          text: 'Their other links, reports and history.',
          button: 'Open seller',
          onPressed: () => context.go('/risk/user/${seller['id']}'),
        ),
      ]),
    );
  }
}
