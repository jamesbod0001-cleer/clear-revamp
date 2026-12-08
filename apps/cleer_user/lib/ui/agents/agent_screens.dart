import 'dart:async';

import 'package:cleer/domain/policies/agent_programme.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_xtra.dart';
import 'package:cleer/domain/providers/referral/referral_provider.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

// ---------------- Data ----------------

/// What the agent screens show. [preview] is the sample agent; real users see the people who joined with their
/// invite code until the agent programme has its own records (needs backend).
class AgentView {
  const AgentView({required this.preview, required this.sellers});
  final bool preview;
  final List<AgentSeller> sellers;
}

final agentViewProvider = FutureProvider.autoDispose<AgentView>((ref) async {
  if (ref.watch(guestModeProvider)) return AgentView(preview: true, sellers: XtraSample.agentSellers());
  final summary = await ref.watch(referralSummaryProvider.future);
  return AgentView(preview: false, sellers: agentSellersFromReferrals(summary.referrals, DateTime.now()));
});

Widget _loading() => const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: AppColors.brandDeep)));

Widget _failed(WidgetRef ref) =>
    KitBanner(tone: KitTone.bad, text: tr.xtraAgentLoadFailed, action: tr.businessRetry, onAction: () => ref.invalidate(agentViewProvider));

// ---------------- Agent-1 Home ----------------

/// Referrals → Agent tools. The agent's week, today's visits and the three things they do.
class AgentHomeScreen extends ConsumerWidget {
  const AgentHomeScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(agentViewProvider);
    return FlowPage(
      title: tr.xtraAgentTitle,
      showLanguage: false,
      children: [
        view.when(
          loading: _loading,
          error: (_, _) => _failed(ref),
          data: (v) {
            final now = DateTime.now();
            final week = agentWeek(v.sellers, now);
            final follow = agentFollowUps(v.sellers, now);
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(
                v.preview ? tr.xtraAgentHello(XtraSample.agentFirstName) : tr.xtraAgentTitle,
                style: context.typo.headlineSmall.copyWith(color: AppColors.grey1000),
              ),
              const Gap(12),
              KitStats(key: const Key('agent-week'), items: [('${week.setUp}', tr.xtraAgentWeekSetUp), ('${week.firstDeal}', tr.xtraAgentWeekFirstDeal)]),
              const Gap(8),
              KitNote(text: tr.xtraAgentPaidRule, icon: PhosphorIconsFill.handCoins),
              if (v.preview) ...[
                const Gap(6),
                Text(tr.xtraAgentExampleNote, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                const Gap(16),
                FlowLabel(tr.xtraAgentToday(XtraSample.agentAreaShort)),
                KitCard(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  child: Column(children: [
                    for (final (i, (time, seller, kind)) in XtraSample.agentVisits.indexed) ...[
                      if (i > 0) const Divider(height: 1, color: AppColors.surfaceSoft),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(children: [
                          SizedBox(width: 52, child: Text(time, style: context.typo.labelMedium.copyWith(color: AppColors.grey600))),
                          Expanded(child: Text(seller, style: context.typo.labelMedium.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w600))),
                          KitPill(
                            switch (kind) { 0 => tr.xtraAgentVisitNew, 1 => tr.xtraAgentVisitPhotos, _ => tr.xtraAgentVisitFollow },
                            tone: kind == 0 ? KitTone.good : KitTone.info,
                          ),
                        ]),
                      ),
                    ],
                  ]),
                ),
              ] else ...[
                const Gap(12),
                KitBanner(key: const Key('agent-not-open'), text: tr.xtraAgentNotOpen, title: tr.xtraAgentNeedsInvite),
              ],
              const Gap(16),
              _ActionTile(
                key: const Key('agent-setup'),
                icon: PhosphorIconsFill.storefront,
                title: tr.xtraAgentSetUpNew,
                sub: tr.xtraAgentSetUpNewSub,
                onTap: v.preview ? () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AgentSetupScreen())) : null,
              ),
              const Gap(8),
              _ActionTile(
                key: const Key('agent-badge'),
                icon: PhosphorIconsFill.identificationBadge,
                title: tr.xtraAgentShowId,
                sub: tr.xtraAgentShowIdSub,
                onTap: v.preview ? () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AgentBadgeScreen())) : null,
              ),
              const Gap(8),
              _ActionTile(
                key: const Key('agent-followups'),
                icon: PhosphorIconsFill.phoneCall,
                title: tr.xtraAgentFollowUps,
                sub: tr.xtraAgentFollowUpsSub(CleerRules.agentFollowUpDays),
                count: follow.length,
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AgentFollowUpsScreen())),
              ),
            ]);
          },
        ),
      ],
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({super.key, required this.icon, required this.title, required this.sub, required this.onTap, this.count});
  final IconData icon;
  final String title, sub;
  final VoidCallback? onTap;
  final int? count;
  @override
  Widget build(BuildContext context) {
    final off = onTap == null;
    return KitCard(
      onTap: onTap,
      color: off ? AppColors.surfaceSoft : null,
      child: Row(children: [
        KitIconBox(icon, bg: off ? AppColors.surfaceMuted : AppColors.brandTint, fg: off ? AppColors.grey600 : AppColors.brandDeep),
        const Gap(12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: context.typo.labelMedium.copyWith(color: off ? AppColors.grey600 : AppColors.grey1000, fontWeight: FontWeight.w600)),
            Text(sub, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
          ]),
        ),
        if (count != null && count! > 0) KitPill('$count', tone: KitTone.warn),
        if (!off) const PhosphorIcon(PhosphorIconsBold.caretRight, size: 16, color: AppColors.grey600),
      ]),
    );
  }
}

// ---------------- Agent-2 Set-up ----------------

/// Set-up checklist for one seller. The agent can only tick their own steps; the seller's steps (yes, phone, ID,
/// bank, test deal) happen on the seller's own phone. Preview only: needs backend for real visits.
class AgentSetupScreen extends HookWidget {
  const AgentSetupScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final done = useState<Set<AgentStepKey>>({...XtraSample.agentSetupDone});
    final steps = agentSetupSteps(done.value);
    final next = nextAgentStep(steps);
    final count = steps.where((s) => s.done).length;
    final canMark = next != null && next.agentMayMark;
    return FlowPage(
      title: tr.xtraAgentSetupTitle(XtraSample.agentSetupSeller),
      showLanguage: false,
      primaryKey: const Key('agent-step-primary'),
      primaryLabel: next == null ? null : (canMark ? tr.xtraAgentMarkDone : tr.xtraAgentHandBack),
      onPrimary: canMark ? () => done.value = {...done.value, next.key} : null,
      secondaryLabel: tr.xtraAgentSeeConsent,
      onSecondary: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AgentConsentScreen())),
      children: [
        Text(tr.xtraAgentProgress(count, steps.length), style: context.typo.labelMedium.copyWith(color: AppColors.grey600)),
        const Gap(8),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: count / steps.length,
            minHeight: 6,
            backgroundColor: AppColors.surfaceSoft,
            color: AppColors.brandDeep,
          ),
        ),
        const Gap(16),
        KitCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Column(children: [
            for (final (i, s) in steps.indexed) ...[
              if (i > 0) const Divider(height: 1, color: AppColors.surfaceSoft),
              _StepRow(step: s, current: identical(s, next) || s.key == next?.key),
            ],
          ]),
        ),
        const Gap(12),
        KitNote(text: tr.xtraAgentSellerOnly, icon: PhosphorIconsFill.lockKey),
        const Gap(6),
        Text(tr.xtraAgentExampleNote, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
      ],
    );
  }
}

String agentStepTitle(AgentStepKey k) => switch (k) {
      AgentStepKey.consent => tr.xtraAgentStepConsent,
      AgentStepKey.phone => tr.xtraAgentStepPhone,
      AgentStepKey.identity => tr.xtraAgentStepIdentity,
      AgentStepKey.prices => tr.xtraAgentStepPrices,
      AgentStepKey.bank => tr.xtraAgentStepBank,
      AgentStepKey.poster => tr.xtraAgentStepPoster,
      AgentStepKey.testDeal => tr.xtraAgentStepTest,
    };

String agentStepSub(AgentStepKey k) => switch (k) {
      AgentStepKey.consent => tr.xtraAgentStepConsentSub,
      AgentStepKey.phone => tr.xtraAgentStepPhoneSub,
      AgentStepKey.identity => tr.xtraAgentStepIdentitySub,
      AgentStepKey.prices => tr.xtraAgentStepPricesSub,
      AgentStepKey.bank => tr.xtraAgentStepBankSub,
      AgentStepKey.poster => tr.xtraAgentStepPosterSub,
      AgentStepKey.testDeal => tr.xtraAgentStepTestSub(naira(CleerRules.agentTestDealAmount)),
    };

class _StepRow extends StatelessWidget {
  const _StepRow({required this.step, required this.current});
  final AgentSetupStep step;
  final bool current;
  @override
  Widget build(BuildContext context) {
    final seller = step.by == AgentStepBy.seller;
    return Padding(
      key: Key('agent-step-${step.key.name}'),
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(children: [
        PhosphorIcon(
          step.done ? PhosphorIconsFill.checkCircle : (current ? PhosphorIconsBold.circleDashed : PhosphorIconsRegular.circle),
          size: 22,
          color: step.done ? AppColors.brandDeep : (current ? AppColors.amberText : AppColors.grey600),
        ),
        const Gap(10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(agentStepTitle(step.key),
                style: context.typo.labelMedium.copyWith(color: AppColors.grey1000, fontWeight: current ? FontWeight.w700 : FontWeight.w600)),
            Text(agentStepSub(step.key), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
          ]),
        ),
        const Gap(8),
        KitPill(seller ? tr.xtraAgentBySeller : tr.xtraAgentByYou, tone: seller ? KitTone.warn : KitTone.info, icon: seller ? PhosphorIconsFill.lockKey : null),
      ]),
    );
  }
}

// ---------------- Agent-3 Consent (the seller's screen) ----------------

enum _ConsentState { asking, given, declined, stopped }

/// What a seller sees when an agent asks to help. Every choice here is the seller's own tap on their own phone:
/// nothing is pre-chosen and nothing is sent for them. Preview only: needs backend to grant and end access.
class AgentConsentScreen extends HookWidget {
  const AgentConsentScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final state = useState(_ConsentState.asking);
    final access = useState<AgentAccess?>(null);
    const agent = XtraSample.agentFirstName;
    final asking = state.value == _ConsentState.asking;
    final given = state.value == _ConsentState.given;
    return FlowPage(
      title: tr.xtraConsentTitle,
      listenText: asking ? tr.xtraConsentHeading(agent) : null,
      primaryKey: Key(asking ? 'consent-yes' : 'consent-stop'),
      primaryLabel: asking ? tr.xtraConsentYes(agent) : (given ? tr.xtraConsentStop : null),
      onPrimary: asking
          ? () {
              access.value = AgentAccess(grantedAt: DateTime.now());
              state.value = _ConsentState.given;
            }
          : given
              ? () {
                  final a = access.value!;
                  access.value = AgentAccess(grantedAt: a.grantedAt, stoppedAt: DateTime.now());
                  state.value = _ConsentState.stopped;
                }
              : null,
      secondaryLabel: asking ? tr.xtraConsentNo : null,
      onSecondary: asking ? () => state.value = _ConsentState.declined : null,
      children: [
        FlowHeading(tr.xtraConsentHeading(agent), sub: tr.xtraConsentCheck),
        KitCard(
          child: Row(children: [
            const CircleAvatar(
              radius: 26,
              backgroundColor: AppColors.brandTint,
              child: PhosphorIcon(PhosphorIconsFill.user, size: 26, color: AppColors.brandDeep),
            ),
            const Gap(12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(XtraSample.agentName, style: context.typo.titleMedium.copyWith(color: AppColors.grey1000)),
                Text(tr.xtraConsentCard(XtraSample.agentId, XtraSample.agentArea), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
              ]),
            ),
          ]),
        ),
        const Gap(16),
        FlowLabel(tr.xtraConsentCan(agent)),
        _Bullet(PhosphorIconsFill.checkCircle, AppColors.brandDeep, tr.xtraConsentCan1),
        _Bullet(PhosphorIconsFill.checkCircle, AppColors.brandDeep, tr.xtraConsentCan2),
        const Gap(12),
        FlowLabel(tr.xtraConsentCant(agent)),
        _Bullet(PhosphorIconsFill.xCircle, AppColors.error, tr.xtraConsentCant1),
        _Bullet(PhosphorIconsFill.xCircle, AppColors.error, tr.xtraConsentCant2),
        _Bullet(PhosphorIconsFill.xCircle, AppColors.error, tr.xtraConsentCant3),
        const Gap(12),
        KitNote(text: tr.xtraConsentEnds(CleerRules.agentAccess.inHours), icon: PhosphorIconsFill.timer),
        if (!asking) ...[
          const Gap(12),
          KitBanner(
            key: Key('consent-${state.value.name}'),
            tone: given ? KitTone.good : KitTone.info,
            text: switch (state.value) {
              _ConsentState.given => tr.xtraConsentGiven(agent, DateFormat.jm().format(access.value!.endsAt)),
              _ConsentState.stopped => tr.xtraConsentStopped(agent),
              _ => tr.xtraConsentDeclined,
            },
          ),
        ],
      ],
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet(this.icon, this.color, this.text);
  final IconData icon;
  final Color color;
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          PhosphorIcon(icon, size: 18, color: color),
          const Gap(8),
          Expanded(child: Text(text, style: context.typo.bodyMedium.copyWith(color: AppColors.grey1000))),
        ]),
      );
}

// ---------------- Agent-4 Badge ----------------

/// The agent's ID with check numbers that change every [CleerRules.agentCodeStep]. Display only: the seller's check
/// must be answered by Cleer's server from the seller's own phone (needs backend).
class AgentBadgeScreen extends HookWidget {
  const AgentBadgeScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final now = useState(DateTime.now());
    useEffect(() {
      final t = Timer.periodic(const Duration(seconds: 1), (_) => now.value = DateTime.now());
      return t.cancel;
    }, const []);
    final code = agentCheckCode(XtraSample.agentSeed, now.value);
    return FlowPage(
      title: tr.xtraBadgeTitle,
      showLanguage: false,
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: HeroCard.decoration(radius: 20),
          child: OnMint(
            child: Column(children: [
              const CircleAvatar(
                radius: 34,
                backgroundColor: AppColors.onHeroTile,
                child: PhosphorIcon(PhosphorIconsFill.user, size: 34, color: AppColors.onHero),
              ),
              const Gap(10),
              Text(XtraSample.agentName, style: context.typo.titleLarge.copyWith(color: AppColors.onHero)),
              Text(tr.xtraConsentCard(XtraSample.agentId, XtraSample.agentArea),
                  textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: AppColors.onHeroSoft)),
              const Gap(14),
              Text(code,
                  key: const Key('agent-code'),
                  style: context.typo.headlineLarge.copyWith(color: AppColors.onHero, fontWeight: FontWeight.w700, letterSpacing: 8)),
              Text(tr.xtraBadgeChanges, style: context.typo.labelSmall.copyWith(color: AppColors.onHero, fontWeight: FontWeight.w700)),
              Text(tr.xtraBadgeSeconds(agentCodeSecondsLeft(now.value)), style: context.typo.bodySmall.copyWith(color: AppColors.onHeroSoft)),
            ]),
          ),
        ),
        const Gap(16),
        FlowLabel(tr.xtraBadgeHow),
        KitCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Column(children: [
            _HowRow(1, tr.xtraBadgeStep1, tr.xtraBadgeStep1Sub),
            const Divider(height: 1, color: AppColors.surfaceSoft),
            _HowRow(2, tr.xtraBadgeStep2, tr.xtraBadgeStep2Sub),
            const Divider(height: 1, color: AppColors.surfaceSoft),
            _HowRow(3, tr.xtraBadgeStep3, tr.xtraBadgeStep3Sub),
          ]),
        ),
        const Gap(12),
        KitBanner(tone: KitTone.warn, text: tr.xtraBadgeWarn),
      ],
    );
  }
}

class _HowRow extends StatelessWidget {
  const _HowRow(this.n, this.title, this.sub);
  final int n;
  final String title, sub;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: AppColors.brandTint, shape: BoxShape.circle),
            child: Text('$n', style: context.typo.labelMedium.copyWith(color: AppColors.brandDeep, fontWeight: FontWeight.w700)),
          ),
          const Gap(10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: context.typo.labelMedium.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w600)),
              Text(sub, style: context.typo.bodySmall.copyWith(color: AppColors.grey600, height: 1.4)),
            ]),
          ),
        ]),
      );
}

// ---------------- Agent-5 Follow-ups ----------------

/// Sellers who may need a hand, most urgent first. Real users: people who joined with their invite code.
class AgentFollowUpsScreen extends ConsumerWidget {
  const AgentFollowUpsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(agentViewProvider);
    return FlowPage(
      title: tr.xtraFollowTitle,
      showLanguage: false,
      children: [
        Text(tr.xtraFollowSub, style: context.typo.bodyMedium.copyWith(color: AppColors.grey600)),
        const Gap(12),
        view.when(
          loading: _loading,
          error: (_, _) => _failed(ref),
          data: (v) {
            final list = agentFollowUps(v.sellers, DateTime.now());
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (list.isEmpty) KitNote(text: tr.xtraFollowNone),
              for (final f in list) ...[
                _FollowCard(f),
                const Gap(8),
              ],
              const Gap(8),
              FlowLabel(tr.xtraFollowTipsTitle),
              _Bullet(PhosphorIconsFill.lightbulb, AppColors.amberText, tr.xtraFollowTip1),
              _Bullet(PhosphorIconsFill.lightbulb, AppColors.amberText, tr.xtraFollowTip2),
              _Bullet(PhosphorIconsFill.lightbulb, AppColors.amberText, tr.xtraFollowTip3),
            ]);
          },
        ),
      ],
    );
  }
}

class _FollowCard extends StatelessWidget {
  const _FollowCard(this.f);
  final AgentFollowUp f;
  @override
  Widget build(BuildContext context) {
    final s = f.seller;
    final phone = s.phone;
    return KitCard(
      key: Key('follow-${s.name}'),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.name, style: context.typo.labelMedium.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w600)),
            Text(tr.xtraFollowMeta(f.daysSinceSetUp, s.deals), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
            const Gap(6),
            KitPill(
              switch (f.reason) {
                AgentFollowUpReason.noDeal => tr.xtraFollowNoDeal(f.daysSinceSetUp),
                AgentFollowUpReason.noPhotos => tr.xtraFollowNoPhotos,
                AgentFollowUpReason.firstDispute => tr.xtraFollowDispute,
              },
              tone: f.reason == AgentFollowUpReason.firstDispute ? KitTone.bad : KitTone.warn,
            ),
          ]),
        ),
        if (phone != null)
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
            onPressed: () => launchUrl(Uri(scheme: 'tel', path: phone)),
            icon: const PhosphorIcon(PhosphorIconsBold.phone, size: 16),
            label: Text(tr.xtraFollowCall),
          ),
      ]),
    );
  }
}
