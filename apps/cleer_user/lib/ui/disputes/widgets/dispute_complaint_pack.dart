import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/statements/cleer_pdf.dart';
import 'package:cleer_core/cleer_core.dart' show Agreement;
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:intl/intl.dart';

/// "Download complaint pack": what a party can take to a lawyer, the police or their bank. Built on the phone from
/// what the two parties can already read (the deal, the dispute, its evidence list and messages), so nothing new
/// leaves the server and only the deal's buyer and seller can make one ([complaintPackAllowed]).
bool complaintPackAllowed(Agreement a, String? myId) =>
    myId != null && (myId == (a.senderId ?? a.sender?.id) || myId == (a.recipientId ?? a.recipient?.id));

/// The pack's sections: deal summary, timeline, both sides' statements, and the evidence files with their times.
List<(String, List<(String, String)>)> complaintPackSections({
  required Agreement agreement,
  required DisputeCase dispute,
  required List<DisputeEvidenceItem> evidence,
  required List<DisputeMessageItem> messages,
  required String reasonLabel,
  required String buyerName,
  required String sellerName,
}) {
  final f = DateFormat('d MMM yyyy, h:mm a');
  final buyerId = agreement.senderId ?? agreement.sender?.id;
  String who(String id, String role) => switch (role) {
        'ADMIN' || 'SYSTEM' => tr.cleer,
        _ => id == buyerId || role == 'BUYER' ? '${tr.packBuyer} · $buyerName' : '${tr.packSeller} · $sellerName',
      };
  String sideName(String side) => switch (side) { 'BUYER' => tr.packBuyer, 'SELLER' => tr.packSeller, _ => tr.cleer };
  final raiser = dispute.raisedById == null ? '' : who(dispute.raisedById!, '');
  final respondent = dispute.respondentId == null ? '' : who(dispute.respondentId!, '');
  final timeline = <(DateTime, String)>[
    if (dispute.openedAt != null) (dispute.openedAt!, '${tr.packOpened}: $raiser · $reasonLabel'),
    for (final e in evidence) (e.createdAt, tr.packEvidenceAdded(e.kind.toLowerCase(), sideName(e.side))),
    for (final m in messages) (m.createdAt, '${who(m.senderId, m.senderRole)}: ${m.body.length > 80 ? '${m.body.substring(0, 80)}…' : m.body}'),
    if (dispute.respondBy != null) (dispute.respondBy!, tr.packReplyDue(respondent)),
    if (dispute.decidedAt != null) (dispute.decidedAt!, '${tr.packDecided}${dispute.decisionNote == null ? '' : ': ${dispute.decisionNote}'}'),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  return [
    (tr.packDealSummary, [
      (tr.packDeal, agreement.shortCode),
      (tr.packItem, agreement.description),
      (tr.packAmount, naira(agreement.amount)),
      (tr.packBuyer, buyerName),
      (tr.packSeller, sellerName),
      (tr.packReason, reasonLabel),
      if (dispute.openedAt != null) (tr.packOpened, f.format(dispute.openedAt!)),
      if (dispute.decisionBy != null) (tr.packDecisionDue, f.format(dispute.decisionBy!)),
    ]),
    (tr.packTimeline, [for (final (at, text) in timeline) (f.format(at), text)]),
    (tr.packStatements, [
      if ((dispute.description ?? '').trim().isNotEmpty) (raiser, dispute.description!.trim()),
      for (final m in messages) ('${who(m.senderId, m.senderRole)}\n${f.format(m.createdAt)}', m.body),
    ]),
    (tr.packEvidenceFiles, [
      if (evidence.isEmpty) ('', tr.packNone),
      for (final e in evidence)
        (f.format(e.createdAt), [e.kind.toLowerCase(), sideName(e.side), if ((e.note ?? '').trim().isNotEmpty) e.note!.trim(), if (e.key != null) e.key!.split('/').last].join(' · ')),
    ]),
  ];
}

/// Makes the PDF and opens the share sheet (Save to Files, Drive, WhatsApp; a download on the web).
Future<void> shareComplaintPack({
  required Agreement agreement,
  required DisputeCase dispute,
  required List<DisputeEvidenceItem> evidence,
  required List<DisputeMessageItem> messages,
  required String reasonLabel,
  required String buyerName,
  required String sellerName,
}) async {
  final bytes = await CleerPdf.sections(
    title: tr.packTitle,
    sub: '${agreement.shortCode} · $reasonLabel',
    sections: complaintPackSections(agreement: agreement, dispute: dispute, evidence: evidence, messages: messages, reasonLabel: reasonLabel, buyerName: buyerName, sellerName: sellerName),
    note: tr.packMadeAt(DateFormat('d MMM yyyy, h:mm a').format(DateTime.now())),
  );
  await CleerPdf.download(bytes, 'cleer-complaint-${agreement.shortCode}.pdf');
}
