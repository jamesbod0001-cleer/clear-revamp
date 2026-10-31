import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/domain/providers/v6/v6_providers.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/ui/statements/cleer_pdf.dart';
import 'package:cleer/ui/statements/pdf_view_screen.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// v6 · F7 receipts + monthly statements, each with View PDF (in-app viewer) and Download (share sheet / browser download).
final _ngn = NumberFormat.currency(locale: 'en_NG', symbol: '₦', decimalDigits: 0);
String naira(num? n) => _ngn.format(n ?? 0);
final _muted = Color(0xFF6D716D), _div = Color(0xFFF0F1F3);

final _statusText = {
  'FUNDED': (tr.heldInEscrow, Color(0xFFEBF1FC), Color(0xFF0144CD)), 'IN_PROGRESS': (tr.heldInEscrow, Color(0xFFEBF1FC), Color(0xFF0144CD)),
  'READY_FOR_RELEASE': (tr.deliveredAwaitingRelease, Color(0xFFEBF1FC), Color(0xFF0144CD)), 'PROCESSING_RELEASE': (tr.releasing, Color(0xFFEEFDF3), Color(0xFF005833)),
  'RELEASED': (tr.released, Color(0xFFEEFDF3), Color(0xFF005833)), 'DISPUTED': (tr.inDispute9b98a, Color(0xFFFBEEF2), Color(0xFF9F1B1D)), 'CANCELLED': (tr.refunded, Color(0xFFF2F3F2), Color(0xFF424742)),
};
final _feeBearer = {'SENDER': tr.paidByBuyer, 'RECIPIENT': tr.paidBySeller, 'SPLIT': tr.split5050044ec, 'WAIVED': tr.coveredByCleer};
final _delivery = {'COURIER': tr.courier, 'RIDER': tr.ownRider, 'BUS': tr.busPark, 'MEETUP': tr.inPerson, 'DIGITAL': tr.digital};

/// Route: ReceiptRoute (/agreements/:id/receipt)
final _cancelLabel = {
  'UNPAID': tr.beforePayment, 'PAY_EXPIRED': tr.notPaidInTime, 'NOT_ACCEPTED': tr.sellerDidnTAccept, 'BUYER_BEFORE_ACCEPT': tr.byYouBeforeTheSellerAccepted,
  'SELLER_DECLINED': tr.sellerDeclined, 'MUTUAL': tr.byAgreement, 'SELLER_CANCEL': tr.sellerCancelled, 'SELLER_NO_DELIVERY': tr.sellerDidnTDeliver, 'DISPUTE_BUYER': tr.disputeDecidedForTheBuyer,
  'PROHIBITED': tr.prohibitedItem, 'ADMIN': tr.byCleer,
};
final _refundState = {'PENDING': tr.onItsWay, 'SUCCESSFUL': 'sent', 'FAILED': tr.delayedCleerIsOnItf7508};

class ReceiptScreen extends ConsumerWidget {
  const ReceiptScreen({super.key, required this.agreementId, required this.counterpartyName});
  final String agreementId, counterpartyName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ref.watch(receiptProvider(agreementId));
    final u = ref.watch(userProfileProvider).value;
    final holder = '${u?.firstName ?? ''} ${u?.lastName ?? ''}'.trim().isEmpty ? tr.you905cb : '${u?.firstName ?? ''} ${u?.lastName ?? ''}'.trim();
    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),
      appBar: AppBar(backgroundColor: const Color(0xFFF6F7F9), title: Text(tr.receipt)),
      body: r.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(failureText(e), textAlign: TextAlign.center))),
        data: (m) {
          final st = _statusText[m['status']] ?? ('${m['status']}', const Color(0xFFF2F3F2), const Color(0xFF424742));
          final out = m['direction'] == 'OUT';
          final date = DateTime.tryParse(m['fundedAt'] as String? ?? '')?.toLocal();
          final rows = <(String, String)>[
            (tr.item, m['item'] as String? ?? ''),
            (out ? tr.seller : tr.buyer, counterpartyName),
            (tr.amount, naira(m['amount'] as num?)),
            if (m['milestones'] == true) (tr.payment, tr.inMilestones),
            (tr.gatewayFee2, '${naira(m['gatewayFee'] as num?)} · ${_feeBearer[m['feeBearer']] ?? ''}'),
            (tr.cleerServiceFee, tr.t0FreeForNow),
            if (m['paidWith'] != null && out) (tr.paidWith, '${m['paidWith']}'),
            if (!out) (tr.paidOutTo, tr.yourPayoutBank),
            if (m['deliveryMethod'] != null) (tr.delivery, _delivery[m['deliveryMethod']] ?? '${m['deliveryMethod']}'),
            (tr.status, st.$1),
            // v7 · refund lines (PDF picks these up too)
            if (m['cancelReason'] != null) (tr.cancelled, _cancelLabel[m['cancelReason']] ?? '${m['cancelReason']}'),
            for (final r in List<Map>.from(m['refunds'] ?? const [])) ...[
              (tr.refunde17c8, '${_ngn.format(r['amount'] ?? 0)} · ${_refundState[r['status']] ?? r['status']}'),
              if ((r['feeKept'] as num? ?? 0) > 0) (tr.paymentFee, tr.notRefundable('${_ngn.format(r['feeKept'])}')),
              if (r['feeRefunded'] == true) (tr.paymentFee, tr.refundedToYou),
            ],
          ];
          return ListView(padding: const EdgeInsets.all(16), children: [
            Container(
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFE6E8EB))),
              clipBehavior: Clip.antiAlias,
              child: Column(children: [
                Padding(padding: const EdgeInsets.fromLTRB(16, 20, 16, 16), child: Column(children: [
                  Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), decoration: BoxDecoration(color: st.$2, borderRadius: BorderRadius.circular(12)), child: Text(st.$1, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: st.$3))),
                  const SizedBox(height: 6),
                  Text(naira(m['amount'] as num?), style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w600, letterSpacing: -.5)),
                  Text('${out ? tr.youPaid('${counterpartyName}') : tr.paidYou('${counterpartyName}')}${date == null ? '' : ' · ${DateFormat('d MMM yyyy').format(date)}'}', style: TextStyle(fontSize: 13, color: _muted)),
                ])),
                const Divider(height: 1),
                for (var i = 0; i < rows.length; i++)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                    decoration: BoxDecoration(border: i == 0 ? null : Border(top: BorderSide(color: _div))),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      SizedBox(width: 120, child: Text(rows[i].$1, style: TextStyle(fontSize: 13, color: _muted))),
                      Expanded(child: Text(rows[i].$2, textAlign: TextAlign.right, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500))),
                    ]),
                  ),
                const Divider(height: 1),
                Padding(padding: const EdgeInsets.all(16), child: Row(children: [
                  Expanded(child: Text(tr.total, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                  Text(naira(m['total'] as num?), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                ])),
                Container(color: const Color(0xFFF6F7F9), padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10), child: Row(children: [
                  PhosphorIcon(PhosphorIcons.shieldCheck(PhosphorIconsStyle.bold), size: 16, color: const Color(0xFF3B935C)), const SizedBox(width: 8),
                  Expanded(child: Text(tr.cleerEscrowReference, style: TextStyle(fontSize: 12, color: _muted))),
                  Text('#${m['code']}', style: TextStyle(fontFamily: tr.jetbrainsMono, fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF365287))),
                ])),
              ]),
            ),
            const SizedBox(height: 16),
            PdfActions(
              title: tr.receipt89add('${m['code']}'),
              filename: 'cleer-receipt-${m['code']}.pdf',
              buildPdf: () => CleerPdf.receipt(m, counterpartyName: counterpartyName, holderName: holder, rows: rows, statusLabel: st.$1),
            ),
          ]);
        },
      ),
    );
  }
}

/// Route: StatementsRoute (/profile/statements) — last 12 months + monthly email toggle.
class StatementsScreen extends ConsumerWidget {
  const StatementsScreen({super.key, required this.onOpenMonth});
  final ValueChanged<String> onOpenMonth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final em = ref.watch(statementEmailProvider);
    final email = em.value?['email'] as String?;
    final months = List.generate(12, (i) => DateTime(now.year, now.month - i));
    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),
      appBar: AppBar(backgroundColor: const Color(0xFFF6F7F9), title: Text(tr.statementsReceipts)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Container(
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE6E8EB))),
          child: SwitchListTile.adaptive(
            value: (em.value?['enabled'] as bool?) ?? true,
            activeTrackColor: const Color(0xFF3B935C),
            onChanged: em.hasValue && email != null ? (v) async {
              try { await setStatementEmail(ref, v); } catch (e) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e)))); }
            } : null,
            secondary: PhosphorIcon(PhosphorIcons.envelopeSimple(PhosphorIconsStyle.bold), color: const Color(0xFF030551)),
            title: Text(tr.emailMeAMonthlyStatement, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            subtitle: Text(email == null ? tr.addAnEmailInProfileTo : tr.pdfToOnThe1stSkipped('${email}'), style: TextStyle(fontSize: 12, color: _muted)),
          ),
        ),
        const SizedBox(height: 12),
        Text(tr.receiptsAreOnEachAgreementDetails, style: TextStyle(fontSize: 13, color: _muted)),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE6E8EB))),
          child: Column(children: [
            for (var i = 0; i < months.length; i++)
              ListTile(
                shape: i == 0 ? null : Border(top: BorderSide(color: _div)),
                leading: PhosphorIcon(PhosphorIcons.fileText(PhosphorIconsStyle.bold), color: const Color(0xFF030551)),
                title: Text(DateFormat('MMMM yyyy').format(months[i]), style: const TextStyle(fontWeight: FontWeight.w600)),
                trailing: Text(tr.view, style: TextStyle(color: Color(0xFF365287), fontWeight: FontWeight.w600)),
                onTap: () => onOpenMonth(DateFormat('yyyy-MM').format(months[i])),
              ),
          ]),
        ),
      ]),
    );
  }
}

/// Route: StatementRoute (/profile/statements/:month)
class StatementScreen extends ConsumerWidget {
  const StatementScreen({super.key, required this.month});
  final String month; // YYYY-MM

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(statementProvider(month));
    final u = ref.watch(userProfileProvider).value;
    final holder = '${u?.firstName ?? ''} ${u?.lastName ?? ''}'.trim();
    final title = DateFormat('MMMM yyyy').format(DateTime.parse('$month-01'));
    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),
      appBar: AppBar(backgroundColor: const Color(0xFFF6F7F9), title: Text('$title statement')),
      body: s.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(failureText(e))),
        data: (m) {
          final rows = ((m['rows'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
          return ListView(padding: const EdgeInsets.all(16), children: [
            PdfActions(title: '$title statement', filename: 'cleer-statement-$month.pdf', buildPdf: () => CleerPdf.statement(m, holderName: holder.isEmpty ? tr.cleerAccount : holder, monthLabel: title)),
            Align(alignment: Alignment.center, child: TextButton.icon(
              onPressed: () async {
                try {
                  final to = await emailStatementNow(ref, month);
                  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.sentToArrivesInAMinute('${to}'))));
                } catch (e) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e)))); }
              },
              icon: PhosphorIcon(PhosphorIcons.paperPlaneTilt(PhosphorIconsStyle.bold), size: 16),
              label: Text(tr.emailMeThisStatement),
            )),
            const SizedBox(height: 4),
            Row(children: [
              for (final (l, v, c) in [(tr.moneyIn, m['moneyIn'], const Color(0xFF005833)), (tr.moneyOut, m['moneyOut'], const Color(0xFF1C211C)), (tr.feesPaid, m['fees'], _muted)])
                Expanded(child: Container(
                  margin: const EdgeInsets.only(right: 8), padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE6E8EB))),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(l, style: TextStyle(fontSize: 11, color: _muted)), Text(naira(v as num?), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c))]),
                )),
            ]),
            const SizedBox(height: 12),
            if (rows.isEmpty)
              Padding(padding: EdgeInsets.all(24), child: Center(child: Text(tr.noMoneyMovedThisMonth, style: TextStyle(color: _muted))))
            else
              Container(
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE6E8EB))),
                child: Column(children: [
                  for (var i = 0; i < rows.length; i++)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(border: i == 0 ? null : Border(top: BorderSide(color: _div))),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        SizedBox(width: 48, child: Text(DateFormat('d MMM').format(DateTime.parse(rows[i]['at'] as String).toLocal()), style: TextStyle(fontSize: 12, color: _muted))),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(rows[i]['title'] as String, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                          Text('${rows[i]['note'] ?? ''}${(rows[i]['fee'] as num? ?? 0) > 0 ? tr.fee4c5ae('${naira(rows[i]['fee'] as num)}') : ''}', style: TextStyle(fontSize: 12, color: _muted)),
                        ])),
                        Text('${(rows[i]['amount'] as num) > 0 ? '+' : '−'}${naira((rows[i]['amount'] as num).abs())}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: (rows[i]['amount'] as num) > 0 ? const Color(0xFF005833) : const Color(0xFF1C211C))),
                      ]),
                    ),
                ]),
              ),
          ]);
        },
      ),
    );
  }
}
