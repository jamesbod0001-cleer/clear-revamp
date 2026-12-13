/// A payment that went wrong on a deal, as the backend's `paymentIssue` action reports it for this person
/// (amplify/functions/shared/payment-issue.ts): too little, too much, from an account in another name, or pulled back
/// by the buyer's bank.
enum PaymentIssueKind { underpaid, overpaid, nameCheck, reversed }

enum PaymentIssueState { open, resolved, refunding }

enum PayerAnswer { family, business, unknown }

class PaymentIssue {
  const PaymentIssue({
    required this.kind,
    required this.state,
    required this.isBuyer,
    required this.received,
    required this.needed,
    required this.difference,
    required this.at,
    this.deadline,
    this.deadlinePassed = false,
    this.payerName,
    this.answer,
    this.topUpOpen = false,
    this.refundWorkingDays = 1,
  });

  final PaymentIssueKind kind;
  final PaymentIssueState state;
  final bool isBuyer;
  final double received, needed, difference;
  final DateTime at;
  final DateTime? deadline;
  final bool deadlinePassed;
  /// The name on the account the money came from. Only ever sent to the buyer.
  final String? payerName;
  final PayerAnswer? answer;
  /// Whether the buyer can pay just the shortfall. Off until the backend can add a second transfer to the first.
  final bool topUpOpen;
  final int refundWorkingDays;

  /// Something either person still has to know or do. A name check the buyer answered is done.
  bool get needsAttention => state != PaymentIssueState.resolved;

  static const _kinds = {
    'UNDERPAID': PaymentIssueKind.underpaid,
    'OVERPAID': PaymentIssueKind.overpaid,
    'NAME_CHECK': PaymentIssueKind.nameCheck,
    'REVERSED': PaymentIssueKind.reversed,
  };
  static const _states = {'OPEN': PaymentIssueState.open, 'RESOLVED': PaymentIssueState.resolved, 'REFUNDING': PaymentIssueState.refunding};
  static const _answers = {'FAMILY': PayerAnswer.family, 'BUSINESS': PayerAnswer.business, 'UNKNOWN': PayerAnswer.unknown};

  static String answerCode(PayerAnswer a) => _answers.entries.firstWhere((e) => e.value == a).key;

  /// Null when there is no problem or the reply can't be read.
  static PaymentIssue? fromJson(Object? raw) {
    if (raw is! Map || raw['found'] != true) return null;
    final kind = _kinds[raw['kind']];
    final at = DateTime.tryParse('${raw['at']}');
    double num0(Object? v) => (v as num?)?.toDouble() ?? 0;
    if (kind == null || at == null) return null;
    return PaymentIssue(
      kind: kind,
      state: _states[raw['state']] ?? PaymentIssueState.open,
      isBuyer: raw['viewer'] != 'SELLER',
      received: num0(raw['received']),
      needed: num0(raw['needed']),
      difference: num0(raw['difference']),
      at: at.toLocal(),
      deadline: raw['deadline'] == null ? null : DateTime.tryParse('${raw['deadline']}')?.toLocal(),
      deadlinePassed: raw['deadlinePassed'] == true,
      payerName: raw['payerName'] as String?,
      answer: _answers[raw['answer']],
      topUpOpen: raw['topUpOpen'] == true,
      refundWorkingDays: (raw['refundWorkingDays'] as num?)?.toInt() ?? 1,
    );
  }
}
