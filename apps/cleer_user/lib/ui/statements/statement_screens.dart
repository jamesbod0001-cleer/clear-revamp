import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/domain/providers/v6/v6_providers.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/ui/statements/cleer_pdf.dart' deferred as pdf;
import 'package:cleer/ui/statements/pdf_actions.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:cleer/ui/common/cleer_kit.dart' show KitSegments;
import 'package:intl/intl.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/ui/agreements/extensions/agreement_ui_extensions.dart';
import 'package:cleer_core/cleer_core.dart' show Agreement, AgreementStatus;

/// v6 · F7 receipts + monthly statements, each with View PDF (in-app viewer) and Download (share sheet / browser download).
final _ngn = NumberFormat.currency(locale: 'en_NG', symbol: '₦', decimalDigits: 2);
String naira(num? n) => _ngn.format(n ?? 0);
final _muted = AppColors.grey600, _div = AppColors.surfaceSoft;

// Getters, not finals: built when read, so a language switch shows at once.
Map<String, (String, Color, Color)> get _statusText => {
  'FUNDED': (tr.heldInEscrow, AppColors.infoLight, AppColors.info), 'IN_PROGRESS': (tr.heldInEscrow, AppColors.infoLight, AppColors.info),
  'READY_FOR_RELEASE': (tr.deliveredAwaitingRelease, AppColors.infoLight, AppColors.info), 'PROCESSING_RELEASE': (tr.releasing, AppColors.successLight, AppColors.success),
  'RELEASED': (tr.released, AppColors.successLight, AppColors.success), 'DISPUTED': (tr.inDispute9b98a, AppColors.errorLight, AppColors.error), 'CANCELLED': (tr.cancelled, AppColors.grayComponent, AppColors.grey800),
  'REJECTED': (tr.declined, AppColors.grayComponent, AppColors.grey800),
};
Map<String, String> get _feeBearer => {'SENDER': tr.paidByBuyer, 'RECIPIENT': tr.paidBySeller, 'SPLIT': tr.split5050044ec, 'WAIVED': tr.coveredByCleer};
Map<String, String> get _delivery => {'COURIER': tr.courier, 'RIDER': tr.ownRider, 'BUS': tr.busPark, 'MEETUP': tr.inPerson, 'DIGITAL': tr.digital};

/// Route: ReceiptRoute (/agreements/:id/receipt)
Map<String, String> get _cancelLabel => {
  'UNPAID': tr.beforePayment, 'PAY_EXPIRED': tr.notPaidInTime, 'NOT_ACCEPTED': tr.sellerDidnTAccept, 'BUYER_BEFORE_ACCEPT': tr.byYouBeforeTheSellerAccepted,
  'RETAINER_EXPIRED': tr.businessRetainerMonthEnded,
  'BOOKING_EXPIRED': tr.businessBookingClosed,
  'STOCK_UNAVAILABLE': tr.businessItemSoldOut,
  'SELLER_DECLINED': tr.sellerDeclined, 'MUTUAL': tr.byAgreement, 'SELLER_CANCEL': tr.sellerCancelled, 'SELLER_NO_DELIVERY': tr.sellerDidnTDeliver, 'DISPUTE_BUYER': tr.disputeDecidedForTheBuyer,
  'PROHIBITED': tr.prohibitedItem, 'PARCEL_LOST': tr.parcelLostByCourier, 'CUSTOMER_NO_SHOW': tr.notCollectedByCustomer, 'BUYER_REFUSED': tr.dlvRefusedAtDoor, 'ADMIN': tr.byCleer,
};
Map<String, String> get _refundState => {'PENDING': tr.onItsWay, 'SUCCESSFUL': 'sent', 'FAILED': tr.delayedCleerIsOnItf7508};

/// The seller's payout row. None on a cancelled, rejected or disputed deal: no payout is due, or it is not yet decided.
String? receiptPayoutLabel(Object? status) => switch (status) {
  'RELEASED' => tr.paidOutTo,
  'FUNDED' || 'IN_PROGRESS' || 'READY_FOR_RELEASE' || 'PROCESSING_RELEASE' => tr.receiptWillBePaidTo,
  _ => null,
};

class ReceiptScreen extends ConsumerWidget {
  const ReceiptScreen({super.key, required this.agreementId, required this.counterpartyName});
  final String agreementId, counterpartyName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ref.watch(receiptProvider(agreementId));
    final u = ref.watch(userProfileProvider).value;
    final holder = '${u?.firstName ?? ''} ${u?.lastName ?? ''}'.trim().isEmpty ? tr.you905cb : '${u?.firstName ?? ''} ${u?.lastName ?? ''}'.trim();
    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(backgroundColor: AppColors.surfaceMuted, title: Text(tr.receipt)),
      body: r.when(
        loading: () => const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
        error: (e, _) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(failureText(e), textAlign: TextAlign.center))),
        data: (m) {
          final st = _statusText[m['status']] ?? ('${m['status']}', AppColors.grayComponent, AppColors.grey800);
          final out = m['direction'] == 'OUT';
          final date = DateTime.tryParse(m['fundedAt'] as String? ?? '')?.toLocal();
          final rows = <(String, String)>[
            (tr.item, m['item'] as String? ?? ''),
            (out ? tr.seller : tr.buyer, counterpartyName),
            (tr.amount, naira(m['amount'] as num?)),
            if (m['milestones'] == true) (tr.payment, tr.inMilestones),
            (tr.gatewayFee2, '${naira(m['gatewayFee'] as num?)} · ${_feeBearer[m['feeBearer']] ?? ''}'),
            // Cleer charges no service fee today: the row shows only if one was ever charged.
            if ((m['cleerFee'] as num? ?? 0) > 0) (tr.cleerServiceFee, naira(m['cleerFee'] as num?)),
            if (m['paidWith'] != null && out) (tr.paidWith, '${m['paidWith']}'),
            if (m['deliveryFee'] != null) (tr.receiptDeliveryFee, naira(m['deliveryFee'] as num?)),
            if (!out && receiptPayoutLabel(m['status']) != null) (receiptPayoutLabel(m['status'])!, tr.yourPayoutBank),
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
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
              clipBehavior: Clip.antiAlias,
              child: Column(children: [
                Padding(padding: const EdgeInsets.fromLTRB(16, 20, 16, 16), child: Column(children: [
                  Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), decoration: BoxDecoration(color: st.$2, borderRadius: BorderRadius.circular(12)), child: Text(st.$1, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: st.$3))),
                  const SizedBox(height: 6),
                  Text(naira(m['amount'] as num?), style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w600, letterSpacing: -.5)),
                  Text('${out ? tr.youPaid('${counterpartyName}') : const ['CANCELLED', 'REJECTED'].contains(m['status']) ? tr.receiptPaidThenEnded(counterpartyName) : tr.paidYou('${counterpartyName}')}${date == null ? '' : ' · ${DateFormat('d MMM yyyy').format(date)}'}', style: TextStyle(fontSize: 13, color: _muted)),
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
                Container(color: AppColors.surfaceMuted, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10), child: Row(children: [
                  PhosphorIcon(PhosphorIconsBold.shieldCheck, size: 16, color: AppColors.green700), const SizedBox(width: 8),
                  Expanded(child: Text(tr.cleerReference, style: TextStyle(fontSize: 12, color: _muted))),
                  Text('#${m['code']}', style: TextStyle(fontFamily: tr.jetbrainsMono, fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.brandDeep)),
                ])),
              ]),
            ),
            const SizedBox(height: 16),
            PdfActions(
              title: tr.receipt89add('${m['code']}'),
              filename: 'cleer-receipt-${m['code']}.pdf',
              buildPdf: () => pdf.loadLibrary().then((_) => pdf.CleerPdf.receipt(m, counterpartyName: counterpartyName, holderName: holder, rows: rows, statusLabel: st.$1)),
            ),
          ]);
        },
      ),
    );
  }
}

/// Route: StatementsRoute (/profile/statements) — last 12 months + monthly email toggle.
class StatementsScreen extends ConsumerWidget {
  const StatementsScreen({super.key, required this.onOpenMonth, this.onOpenReceipt});
  final ValueChanged<String> onOpenMonth;
  /// Opens one deal's receipt (agreement id, the other person's name).
  final void Function(String id, String counterparty)? onOpenReceipt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Statement months are Lagos calendar months, whatever the phone's clock is set to.
    final now = DateTime.now().toUtc().add(const Duration(hours: 1));
    final em = ref.watch(statementEmailProvider);
    final email = em.value?['email'] as String?;
    final verified = em.value?['verified'] == true;
    final months = List.generate(12, (i) => DateTime(now.year, now.month - i));
    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(backgroundColor: AppColors.surfaceMuted, title: Text(tr.statementsReceipts)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Container(
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
          child: SwitchListTile.adaptive(
            value: verified && ((em.value?['enabled'] as bool?) ?? true),
            activeTrackColor: AppColors.brandDeep,
            onChanged: em.hasValue && email != null && verified ? (v) async {
              try { await setStatementEmail(ref, v); } catch (e) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e)))); }
            } : null,
            secondary: PhosphorIcon(PhosphorIconsBold.envelopeSimple, color: AppColors.secondary),
            title: Text(tr.emailMeAMonthlyStatement, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            subtitle: Text(em.isLoading && !em.hasValue ? '' : email == null ? tr.addAnEmailInProfileTo : !verified ? tr.statementConfirmEmail : tr.pdfToOnThe1stSkipped('${email}'), style: TextStyle(fontSize: 12, color: _muted)),
          ),
        ),
        const SizedBox(height: 16),
        // Prototype v2: the receipts, one per paid deal, newest first. Each is the same receipt as on the deal.
        if (onOpenReceipt != null) ReceiptsList(onOpen: onOpenReceipt!),
        Padding(padding: const EdgeInsets.fromLTRB(2, 4, 2, 8), child: Text(tr.pfxMonthlyStatements.toUpperCase(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: .7, color: AppColors.grey500))),
        Container(
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
          child: Column(children: [
            for (var i = 0; i < months.length; i++)
              ListTile(
                shape: i == 0 ? null : Border(top: BorderSide(color: _div)),
                leading: PhosphorIcon(PhosphorIconsBold.fileText, color: AppColors.secondary),
                title: Text(DateFormat('MMMM yyyy').format(months[i]), style: const TextStyle(fontWeight: FontWeight.w600)),
                trailing: Text(tr.view, style: TextStyle(color: AppColors.brandDeep, fontWeight: FontWeight.w600)),
                onTap: () => onOpenMonth(DateFormat('yyyy-MM').format(months[i])),
              ),
          ]),
        ),
      ]),
    );
  }
}

/// Deals that have a receipt: paid ones, whether the money is still held, released or in a dispute.
const receiptStatuses = {AgreementStatus.funded, AgreementStatus.inProgress, AgreementStatus.readyForRelease, AgreementStatus.processingRelease, AgreementStatus.released, AgreementStatus.disputed};

List<Agreement> receiptDeals(Iterable<Agreement> deals, {int max = 20}) {
  final seen = <String>{};
  final paid = [for (final a in deals) if (a.id != null && receiptStatuses.contains(a.status) && seen.add(a.id!)) a]
    ..sort((a, b) => (b.createdAt ?? DateTime(1970)).compareTo(a.createdAt ?? DateTime(1970)));
  return paid.take(max).toList();
}

class ReceiptsList extends ConsumerWidget {
  const ReceiptsList({super.key, required this.onOpen});
  final void Function(String id, String counterparty) onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(userProfileProvider).value;
    final ongoing = ref.watch(userOngoingAgreementsProvider);
    final done = ref.watch(userCompletedAgreementsProvider);
    final loading = (ongoing.isLoading && !ongoing.hasValue) || (done.isLoading && !done.hasValue);
    final deals = receiptDeals([...?ongoing.value, ...?done.value?.items]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(padding: const EdgeInsets.fromLTRB(2, 0, 2, 8), child: Text(tr.pfxReceipts.toUpperCase(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: .7, color: AppColors.grey500))),
      Container(
        key: const ValueKey('statements-receipts'),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
        child: loading
            ? const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator(color: AppColors.brandDeep)))
            : deals.isEmpty
                ? Padding(padding: const EdgeInsets.all(16), child: Text(tr.pfxNoReceipts, style: TextStyle(fontSize: 13, color: _muted)))
                : Column(children: [
                    for (var i = 0; i < deals.length; i++)
                      Builder(builder: (context) {
                        final a = deals[i];
                        final st = _statusText[switch (a.status) {
                          AgreementStatus.funded => 'FUNDED', AgreementStatus.inProgress => 'IN_PROGRESS', AgreementStatus.readyForRelease => 'READY_FOR_RELEASE',
                          AgreementStatus.processingRelease => 'PROCESSING_RELEASE', AgreementStatus.released => 'RELEASED', AgreementStatus.disputed => 'DISPUTED', _ => ''
                        }];
                        final who = a.counterpartyName(me);
                        return ListTile(
                          key: ValueKey('receipt-${a.id}'),
                          shape: i == 0 ? null : Border(top: BorderSide(color: _div)),
                          leading: PhosphorIcon(PhosphorIconsBold.receipt, color: AppColors.secondary),
                          title: Text('${a.description} · #${a.shortCode}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text([naira(a.amount), if (a.createdAt != null) DateFormat('d MMM yyyy').format(a.createdAt!.toLocal()), if (st != null) st.$1].join(' · '), style: TextStyle(fontSize: 12, color: _muted)),
                          trailing: Text(tr.view, style: TextStyle(color: AppColors.brandDeep, fontWeight: FontWeight.w600)),
                          onTap: () => onOpen(a.id!, who),
                        );
                      }),
                  ]),
      ),
      const SizedBox(height: 16),
    ]);
  }
}

/// Route: StatementRoute (/profile/statements/:month)
/// Statements-List: which rows to show. Money that came in is a sale; money that went out is a purchase.
enum StatementFilter { bought, sold, all }

/// The rows a filter keeps, by the sign of each row's amount.
List<Map<String, dynamic>> filterStatementRows(List<Map<String, dynamic>> rows, StatementFilter f) => switch (f) {
      StatementFilter.all => rows,
      StatementFilter.sold => [for (final r in rows) if ((r['amount'] as num? ?? 0) > 0) r],
      StatementFilter.bought => [for (final r in rows) if ((r['amount'] as num? ?? 0) < 0) r],
    };

class StatementScreen extends HookConsumerWidget {
  const StatementScreen({super.key, required this.month});
  final String month; // YYYY-MM

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = useState(StatementFilter.all);
    final s = ref.watch(statementProvider(month));
    final u = ref.watch(userProfileProvider).value;
    final holder = '${u?.firstName ?? ''} ${u?.lastName ?? ''}'.trim();
    final title = DateFormat('MMMM yyyy').format(DateTime.parse('$month-01'));
    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(backgroundColor: AppColors.surfaceMuted, title: Text('$title statement')),
      body: s.when(
        loading: () => const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
        error: (e, _) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(failureText(e), textAlign: TextAlign.center),
          TextButton(onPressed: () => ref.invalidate(statementProvider(month)), child: Text(tr.tryAgain)),
        ]))),
        data: (m) {
          final all = ((m['rows'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
          final rows = filterStatementRows(all, filter.value);
          // The month's rows are built as they scroll into view: a busy seller's month can have hundreds, and a Column
          // built every one of them before the page showed. The white box around them is drawn by the sliver.
          return RefreshIndicator(onRefresh: () => ref.refresh(statementProvider(month).future), child: CustomScrollView(physics: const AlwaysScrollableScrollPhysics(), slivers: [
            SliverPadding(padding: EdgeInsets.fromLTRB(16, 16, 16, rows.isEmpty ? 16 : 0), sliver: SliverList.list(children: [
            PdfActions(title: '$title statement', filename: 'cleer-statement-$month.pdf', buildPdf: () => pdf.loadLibrary().then((_) => pdf.CleerPdf.statement(m, holderName: holder.isEmpty ? tr.cleerAccount : holder, monthLabel: title))),
            Align(alignment: Alignment.center, child: TextButton.icon(
              onPressed: () async {
                try {
                  final to = await emailStatementNow(ref, month);
                  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.sentToArrivesInAMinute('${to}'))));
                } catch (e) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e)))); }
              },
              icon: PhosphorIcon(PhosphorIconsBold.paperPlaneTilt, size: 16),
              label: Text(tr.emailMeThisStatement),
            )),
            const SizedBox(height: 4),
            Row(children: [
              for (final (l, v, c) in [(tr.moneyIn, m['moneyIn'], AppColors.success), (tr.moneyOut, m['moneyOut'], AppColors.grey1000), (tr.feesPaid, m['fees'], _muted)])
                Expanded(child: Container(
                  margin: const EdgeInsets.only(right: 8), padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(l, style: TextStyle(fontSize: 11, color: _muted)), Text(naira(v as num?), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c))]),
                )),
            ]),
            const SizedBox(height: 12),
            if (all.isNotEmpty) ...[
              KitSegments<StatementFilter>(
                key: const Key('statement-filter'),
                items: [(StatementFilter.bought, tr.stmtBought, null), (StatementFilter.sold, tr.stmtSold, null), (StatementFilter.all, tr.all, null)],
                value: filter.value,
                onChanged: (v) => filter.value = v,
              ),
              const SizedBox(height: 12),
            ],
            if (rows.isEmpty)
              Padding(padding: EdgeInsets.all(24), child: Center(child: Text(tr.noMoneyMovedThisMonth, style: TextStyle(color: _muted)))),
            ])),
            if (rows.isNotEmpty)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                sliver: DecoratedSliver(
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
                  sliver: SliverList.builder(
                    itemCount: rows.length,
                    itemBuilder: (context, i) => _StatementRow(key: ValueKey('statement-row-$i'), row: rows[i], first: i == 0),
                  ),
                ),
              ),
          ]));
        },
      ),
    );
  }
}

/// One line of a month's statement: the day, what it was, and the money in or out.
class _StatementRow extends StatelessWidget {
  const _StatementRow({super.key, required this.row, required this.first});
  final Map<String, dynamic> row;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final amount = row['amount'] as num;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(border: first ? null : Border(top: BorderSide(color: _div))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 48, child: Text(DateFormat('d MMM').format(DateTime.parse(row['at'] as String).toUtc().add(const Duration(hours: 1))), style: TextStyle(fontSize: 12, color: _muted))),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(row['title'] as String, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
          Text('${row['note'] ?? ''}${(row['fee'] as num? ?? 0) > 0 ? tr.fee4c5ae(naira(row['fee'] as num)) : ''}', style: TextStyle(fontSize: 12, color: _muted)),
        ])),
        Text('${amount > 0 ? '+' : '−'}${naira(amount.abs())}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: amount > 0 ? AppColors.success : AppColors.grey1000)),
      ]),
    );
  }
}
