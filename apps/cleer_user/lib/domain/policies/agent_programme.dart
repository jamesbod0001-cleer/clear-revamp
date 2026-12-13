import 'package:cleer/domain/providers/referral/referral_provider.dart';
import 'package:cleer_core/cleer_core.dart';

/// Cleer agents help a seller set up in person (Agent-1..5). The rules here keep the seller in charge:
/// every step that touches the seller's identity, bank or money is done by the seller on their own phone, and an
/// agent's help needs the seller's own yes and ends by itself.

/// Who does a set-up step. Seller steps only work on the seller's own phone; the agent can't mark them.
enum AgentStepBy { seller, agent }

enum AgentStepKey { consent, phone, identity, prices, bank, poster, testDeal }

class AgentSetupStep {
  const AgentSetupStep(this.key, this.by, {this.done = false});
  final AgentStepKey key;
  final AgentStepBy by;
  final bool done;

  /// An agent may only tick their own steps. Consent, phone, ID, bank and the test deal are the seller's.
  bool get agentMayMark => by == AgentStepBy.agent;
}

/// The seven set-up steps in order, with who does each.
const agentSetupPlan = <(AgentStepKey, AgentStepBy)>[
  (AgentStepKey.consent, AgentStepBy.seller),
  (AgentStepKey.phone, AgentStepBy.seller),
  (AgentStepKey.identity, AgentStepBy.seller),
  (AgentStepKey.prices, AgentStepBy.agent),
  (AgentStepKey.bank, AgentStepBy.seller),
  (AgentStepKey.poster, AgentStepBy.agent),
  (AgentStepKey.testDeal, AgentStepBy.seller),
];

List<AgentSetupStep> agentSetupSteps(Set<AgentStepKey> done) => [for (final (k, by) in agentSetupPlan) AgentSetupStep(k, by, done: done.contains(k))];

/// The next step, or null when set-up is complete. Nothing after the seller's yes can start without it.
AgentSetupStep? nextAgentStep(List<AgentSetupStep> steps) => steps.where((s) => !s.done).firstOrNull;

/// The seller's yes to an agent's help: when it was given and whether they stopped it.
class AgentAccess {
  const AgentAccess({required this.grantedAt, this.stoppedAt});
  final DateTime grantedAt;
  final DateTime? stoppedAt;
  DateTime get endsAt => grantedAt.add(CleerRules.agentAccess);
  bool activeAt(DateTime now) => stoppedAt == null && now.isBefore(endsAt);
}

/// The four check numbers on an agent's ID. They change every [CleerRules.agentCodeStep], so a photo of the card
/// is useless. Display only: the check a seller makes must be answered by Cleer's server (needs backend).
String agentCheckCode(String seed, DateTime now) {
  final step = now.toUtc().millisecondsSinceEpoch ~/ CleerRules.agentCodeStep.inMilliseconds;
  var h = 0x811c9dc5;
  for (final c in '$seed:$step'.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return (h % 10000).toString().padLeft(4, '0');
}

/// Seconds until the check numbers change.
int agentCodeSecondsLeft(DateTime now) {
  final ms = CleerRules.agentCodeStep.inMilliseconds;
  return ((ms - now.toUtc().millisecondsSinceEpoch % ms) / 1000).ceil();
}

/// A seller an agent set up, as the follow-up list needs it.
class AgentSeller {
  const AgentSeller({required this.name, required this.setUpAt, this.deals = 0, this.hasPhotos = true, this.disputes = 0, this.phone});
  final String name;
  final DateTime setUpAt;
  final int deals;
  final bool hasPhotos;
  final int disputes;
  final String? phone;
}

enum AgentFollowUpReason { noDeal, noPhotos, firstDispute }

class AgentFollowUp {
  const AgentFollowUp(this.seller, this.reason, this.daysSinceSetUp);
  final AgentSeller seller;
  final AgentFollowUpReason reason;
  final int daysSinceSetUp;
}

/// Sellers who may need a hand, most urgent first: no deal after [CleerRules.agentFollowUpDays], then no photos,
/// then a first dispute.
List<AgentFollowUp> agentFollowUps(List<AgentSeller> sellers, DateTime now) {
  final out = <AgentFollowUp>[];
  for (final s in sellers) {
    final days = now.difference(s.setUpAt).inDays;
    final reason = s.deals == 0 && days >= CleerRules.agentFollowUpDays
        ? AgentFollowUpReason.noDeal
        : !s.hasPhotos
            ? AgentFollowUpReason.noPhotos
            : s.disputes == 1
                ? AgentFollowUpReason.firstDispute
                : null;
    if (reason != null) out.add(AgentFollowUp(s, reason, days));
  }
  out.sort((a, b) => a.reason.index != b.reason.index ? a.reason.index.compareTo(b.reason.index) : b.daysSinceSetUp.compareTo(a.daysSinceSetUp));
  return out;
}

/// This week's numbers: sellers set up, and how many did a first real deal (what an agent is paid for).
({int setUp, int firstDeal}) agentWeek(List<AgentSeller> sellers, DateTime now) {
  final weekAgo = now.subtract(const Duration(days: 7));
  final week = sellers.where((s) => s.setUpAt.isAfter(weekAgo)).toList();
  return (setUp: week.length, firstDeal: week.where((s) => s.deals > 0).length);
}

/// Until agents have their own records, the people who joined with this user's invite code stand in for the
/// sellers they helped: joined = set up, qualified or paid = did a first real deal.
List<AgentSeller> agentSellersFromReferrals(List<Referral> referrals, DateTime now) => [
      for (final r in referrals)
        if (r.status != ReferralStatus.invited && r.status != ReferralStatus.rejected)
          AgentSeller(
            name: r.name,
            setUpAt: r.joinedAt ?? now,
            deals: r.status == ReferralStatus.qualified || r.status == ReferralStatus.paid ? 1 : 0,
          ),
    ];
