// Business tools screens, part 1. Each one follows the matching screen in the "Cleer Seller Tools" prototype
// and runs on its sample data (tools_data.dart).
import 'dart:async';

import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/ui/business/tools/autopilot_rules.dart';
import 'package:cleer/ui/business/tools/biz_mode.dart';
import 'package:cleer/ui/business/tools/proto_kit.dart';
import 'package:cleer/ui/business/tools/tools_data.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/widgets/on_mint.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

/// Runs [then] after [ms] unless the widget has gone. Timers are cancelled on dispose.
void Function(int ms, VoidCallback then) useLater() {
  final timers = useRef(<Timer>[]);
  useEffect(
    () => () {
      for (final t in timers.value) {
        t.cancel();
      }
    },
    const [],
  );
  return (ms, then) =>
      timers.value.add(Timer(Duration(milliseconds: ms), then));
}

// ------------------------------------------------------------------ S21 Autopilot

class AutopilotToolScreen extends HookConsumerWidget {
  const AutopilotToolScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flow = autoFlows[ref.watch(bizModeProvider)]!;
    final step = useState(-1);
    final off = useState(<int>{});
    final timer = useRef<Timer?>(null);
    useEffect(
      () =>
          () => timer.value?.cancel(),
      const [],
    );
    final n = flow.steps.length,
        cur = step.value,
        done = cur >= n - 1,
        running = cur >= 0 && !done;
    final upto = cur < 0 ? flow.steps : flow.steps.sublist(0, cur + 1);
    final cleer = upto.where((s) => !s.$4).length,
        you = upto.where((s) => s.$4).length;

    void run() {
      timer.value?.cancel();
      step.value = 0;
      timer.value = Timer.periodic(const Duration(milliseconds: 900), (t) {
        if (step.value >= n - 1) {
          t.cancel();
        } else {
          step.value++;
        }
      });
    }

    return PScreen(
      title: 'Autopilot',
      tag: 'On',
      tagGreen: true,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          decoration: HeroCard.decoration(
            radius: 20,
          ),
          child: OnMint(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Cleer did', style: pt(12, c: PC.navySub)),
                        const SizedBox(height: 2),
                        Text(
                          '$cleer steps',
                          style: pt(26, w: w6, c: AppColors.onHero),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('You did', style: pt(12, c: PC.navySub)),
                        const SizedBox(height: 2),
                        Text(
                          '$you step',
                          style: pt(26, w: w6, c: AppColors.onHero),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(flow.deal, style: pt(13, c: PC.navyText, h: 1.45)),
            ],
          )),
        ),
        Column(
          children: [
            for (final (i, s) in flow.steps.indexed)
              Builder(
                builder: (_) {
                  final show = cur < 0 || i <= cur;
                  final dot = !show ? PC.chip : (s.$4 ? PC.peach : PC.greenBg);
                  final ic = !show ? PC.dash : (s.$4 ? PC.amber : PC.green);
                  return PStep(
                    last: i == n - 1,
                    minLine: 12,
                    opacity: show ? 1 : .35,
                    marker: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: dot,
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: PhosphorIcon(s.$1, size: 15, color: ic),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(s.$2, style: pt(14, w: w6, h: 1.3)),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              s.$4 ? 'YOU' : 'CLEER',
                              style: pt(
                                11,
                                w: w7,
                                ls: .04,
                                c: s.$4 ? PC.amber : PC.green,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(s.$3, style: pt(12, c: PC.slate, h: 1.4)),
                        const SizedBox(height: 6),
                      ],
                    ),
                  );
                },
              ),
          ],
        ),
        Text(
          'Autopilot rules',
          style: pt(15, w: w6, c: PC.navy),
        ),
        PList(
          rows: [
            for (final (i, r) in autoRules.indexed)
              InkWell(
                onTap: () async {
                  // Rules the backend already runs are saved for real; the rest only switch on screen for now.
                  final real = ref.read(autopilotRuleProvider(i)).value;
                  if (real != null) {
                    try {
                      await setAutopilotRule(ref, i, !real);
                    } catch (e) {
                      if (context.mounted) say(context, failureText(e));
                    }
                    return;
                  }
                  off.value = off.value.contains(i) ? ({...off.value}..remove(i)) : {...off.value, i};
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(r.$1, style: pt(14)),
                            const SizedBox(height: 2),
                            Text(r.$2, style: pt(12, c: PC.mute)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      PToggle(ref.watch(autopilotRuleProvider(i)).value ?? !off.value.contains(i)),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
      footer: [
        PBtn(
          cur < 0
              ? 'Watch a deal run itself'
              : (done ? 'Watch again' : 'Running…'),
          icon: running
              ? PhosphorIconsBold.circleNotch
              : PhosphorIconsBold.play,
          spin: running,
          kind: running ? PBtnKind.mintBusy : PBtnKind.mint,
          onTap: running ? null : run,
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ S16 Today

class TodayToolScreen extends HookConsumerWidget {
  const TodayToolScreen({super.key, required this.open});

  /// Opens another tool by key (job, quote, deliver).
  final void Function(BuildContext context, String key) open;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = todayData[ref.watch(bizModeProvider)]!;
    final ok = useState(<int>{});
    final left = d.needs.length - ok.value.length;
    return PScreen(
      title: 'Today',
      trailing: 'Sat 21 Nov',
      children: [
        PHero(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          gap: 6,
          children: [
            Text('While you were away', style: pt(13, c: PC.navySub)),
            Text(
              d.head,
              style: pt(22, w: w6, c: AppColors.onHero, h: 1.25),
            ),
          ],
        ),
        Text(
          'Needs you · ${left == 0 ? 'all clear' : '$left left'}',
          style: pt(15, w: w6, c: PC.navy),
        ),
        for (final (i, n) in d.needs.indexed)
          Builder(
            builder: (_) {
              final done = ok.value.contains(i);
              return PBox(
                border: done ? AppColors.green200 : PC.amberLine,
                color: done ? AppColors.background : Colors.white,
                child: Row(
                  children: [
                    PhosphorIcon(
                      done ? PhosphorIconsFill.checkCircle : n.$1,
                      size: 22,
                      color: done ? PC.green : PC.amber,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(n.$2, style: pt(14, w: w6, h: 1.3)),
                          const SizedBox(height: 2),
                          Text(
                            done ? 'Done · Cleer took it from here' : n.$3,
                            style: pt(12, c: PC.slate),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Material(
                      color: done ? PC.greenBg : PC.mint,
                      borderRadius: BorderRadius.circular(10),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: done
                            ? null
                            : () {
                                ok.value = {...ok.value, i};
                                if (n.$6 != null) say(context, n.$6!);
                                if (n.$5 != null) open(context, n.$5!);
                              },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Text(
                            done ? 'Done' : n.$4,
                            style: pt(13, w: w6, c: done ? PC.green : PC.navy),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        Text(
          'Cleer handled',
          style: pt(15, w: w6, c: PC.navy),
        ),
        PList(
          rows: [
            for (final r in d.done)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 11,
                ),
                child: Row(
                  children: [
                    const PhosphorIcon(
                      PhosphorIconsFill.checkCircle,
                      size: 18,
                      color: PC.green,
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(r.$1, style: pt(13, h: 1.35))),
                    const SizedBox(width: 10),
                    Text(r.$2, style: pt(12, c: PC.mute)),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ S17 Customers

class CustomersToolScreen extends HookConsumerWidget {
  const CustomersToolScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = customerData[ref.watch(bizModeProvider)]!;
    final seg = useState(0);
    final sending = useState(0); // 0 idle, 1 sending, 2 sent
    final later = useLater();
    final cm = d.campaigns[seg.value];
    return PScreen(
      title: 'Customers',
      children: [
        PPills(
          labels: [for (final s in d.segments) '${s.$1} ${s.$2}'],
          index: seg.value,
          onPick: (i) {
            seg.value = i;
            sending.value = 0;
          },
        ),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: PC.blueBg,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const PhosphorIcon(
                    PhosphorIconsFill.lightbulb,
                    size: 22,
                    color: PC.blue,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          cm.$1,
                          style: pt(14, w: w6, c: PC.navy),
                        ),
                        const SizedBox(height: 3),
                        Text(cm.$2, style: pt(13, c: PC.blueInk, h: 1.45)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (sending.value == 0)
                PBtn(
                  cm.$3,
                  icon: PhosphorIconsBold.paperPlaneTilt,
                  kind: PBtnKind.mint,
                  size: 14,
                  height: 44,
                  radius: 10,
                  expand: false,
                  onTap: () {
                    sending.value = 1;
                    later(1600, () => sending.value = 2);
                  },
                )
              else if (sending.value == 1)
                Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const PSpin(size: 16),
                      const SizedBox(width: 8),
                      Text('Sending on WhatsApp…', style: pt(14, c: PC.slate)),
                    ],
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: PC.greenBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    cm.$4,
                    style: pt(13, w: w6, c: PC.greenInk, h: 1.4),
                  ),
                ),
            ],
          ),
        ),
        PList(
          rows: [
            for (final c in d.rows)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    PAvatar(c.$2),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(c.$1, style: pt(14, w: w6)),
                          const SizedBox(height: 2),
                          Text(c.$3, style: pt(12, c: PC.mute)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(c.$4, style: pt(14, w: w6)),
                  ],
                ),
              ),
          ],
        ),
        Text(
          'Built from your Cleer deals automatically. Customers only get messages they agreed to.',
          style: pt(12, c: PC.mute, h: 1.45),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ S20 Promote

class PromoteToolScreen extends HookConsumerWidget {
  const PromoteToolScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = promoData[ref.watch(bizModeProvider)]!;
    final tab = useState(0);
    final posted = useState(false);
    final p = d.posts[tab.value];
    return PScreen(
      title: 'Promote',
      children: [
        Text(
          'Posts made from your real Cleer sales. Ready every morning; post with one tap or let Autopilot do it.',
          style: pt(14, c: PC.slate, h: 1.5),
        ),
        PPills(
          labels: [for (final x in d.posts) x.$1],
          index: tab.value,
          onPick: (i) {
            tab.value = i;
            posted.value = false;
          },
        ),
        Container(
          constraints: const BoxConstraints(minHeight: 300),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
          decoration: HeroCard.decoration(
            radius: 22,
          ),
          child: OnMint(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  PAvatar(d.ini, bg: PC.heroTile, fg: AppColors.onHero, size: 34),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      d.name,
                      style: pt(14, w: w6, c: AppColors.onHero),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.white,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const PhosphorIcon(
                          PhosphorIconsFill.sealCheck,
                          size: 12,
                          color: PC.greenInk,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Cleer verified',
                          style: pt(11, w: w7, c: PC.greenInk),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                p.$1.toUpperCase(),
                style: pt(13, w: w6, c: AppColors.onHero, ls: .06),
              ),
              const SizedBox(height: 14),
              Text(
                p.$2,
                style: pt(28, w: w6, c: AppColors.onHero, ls: -.02, h: 1.15),
              ),
              const SizedBox(height: 14),
              Text(p.$3, style: pt(14, c: PC.navyText, h: 1.5)),
              const SizedBox(height: 48),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: PC.heroTile,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(d.link, style: pt(13, c: AppColors.onHero)),
              ),
            ],
          )),
        ),
        if (posted.value)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: PC.greenBg,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                const PhosphorIcon(
                  PhosphorIconsBold.check,
                  size: 16,
                  color: PC.greenInk,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Posted to WhatsApp status and Instagram story',
                    style: pt(14, w: w6, c: PC.greenInk),
                  ),
                ),
              ],
            ),
          ),
      ],
      footer: [
        PBtn(
          'Post now',
          icon: PhosphorIconsBold.shareNetwork,
          onTap: () => posted.value = true,
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ S01 Protected stock buying

class SupplierToolScreen extends HookWidget {
  const SupplierToolScreen({super.key});
  static const _stages = [
    ('Deposit · 30%', 135000, 'Sent when you agreed'),
    ('Goods packed · 30%', 135000, 'After Chidi sends packing photos'),
    ('Goods received · 40%', 180000, 'After you check the stock'),
  ];
  @override
  Widget build(BuildContext context) {
    final stage = useState(1);
    final locked = _stages.skip(stage.value).fold<int>(0, (a, s) => a + s.$2);
    return PScreen(
      title: 'Buying stock',
      children: [
        PHero(
          children: [
            Text(
              'You\'re paying · Chidi Fabrics, Balogun',
              style: pt(13, c: PC.navySub),
            ),
            Text(
              '60 yards Ankara, 6 designs',
              style: pt(22, w: w6, c: AppColors.onHero),
            ),
            Row(
              children: [
                Expanded(
                  child: Text('Total ₦450,000', style: pt(14, c: PC.navyText)),
                ),
                Text(
                  '${naira(locked)} still locked',
                  style: pt(14, w: w6, c: AppColors.onHero),
                ),
              ],
            ),
          ],
        ),
        Text(
          'Paid in stages',
          style: pt(15, w: w6, c: PC.navy),
        ),
        Column(
          children: [
            for (final (i, s) in _stages.indexed)
              PStep(
                last: i == _stages.length - 1,
                minLine: 18,
                marker: stageMarker(i, stage.value),
                child: PStageText(
                  label: s.$1,
                  note: i < stage.value ? 'Released to Chidi' : s.$3,
                  amount: naira(s.$2),
                ),
              ),
          ],
        ),
        const PNote(
          tone: PTone.amber,
          border: true,
          padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          body:
              'If Chidi doesn\'t send packing photos within 5 days, the locked money comes back to you.',
        ),
      ],
      footer: [
        if (stage.value < 3)
          PBtn(
            stage.value == 1
                ? 'Photos received · release ₦135,000'
                : 'Stock checked · release ₦180,000',
            size: 16,
            onTap: () => stage.value++,
          )
        else
          PBtn(
            'Stock received · Chidi paid in full',
            icon: PhosphorIconsBold.check,
            size: 16,
            kind: PBtnKind.greenSoft,
            onTap: () => stage.value = 1,
          ),
      ],
    );
  }
}

// ------------------------------------------------------------------ S02 Pre-orders

class PreOrderToolScreen extends HookWidget {
  const PreOrderToolScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final outcome = useState<String?>(null);
    return PScreen(
      title: 'Pre-order',
      children: [
        const PStripe(height: 130, label: 'shipment photo'),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Bone-straight wigs · December batch',
              style: pt(22, w: w6, c: PC.navy),
            ),
            const SizedBox(height: 4),
            Text(
              '₦24,000 each · lands in Lagos Dec 12',
              style: pt(14, c: PC.slate),
            ),
          ],
        ),
        PBox(
          border: PC.line2,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('38 of 50 pre-ordered', style: pt(14, w: w6)),
                  ),
                  Text('₦912,000 locked', style: pt(14, c: PC.slate)),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: const LinearProgressIndicator(
                  value: .76,
                  minHeight: 8,
                  backgroundColor: PC.chip,
                  valueColor: AlwaysStoppedAnimation(PC.mint),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Buyers see "Your money stays locked until the batch arrives." Released to you when each wig is delivered.',
                style: pt(13, c: PC.slate, h: 1.45),
              ),
            ],
          ),
        ),
        if (outcome.value == null) ...[
          Text(
            'When the shipment lands, tap one',
            style: pt(15, w: w6, c: PC.navy),
          ),
          PChoices(
            columns: 2,
            items: [
              (
                PhosphorIconsFill.airplaneLanding,
                PC.green,
                'Batch arrived',
                () => outcome.value = 'a',
              ),
              (
                PhosphorIconsFill.warningCircle,
                PC.red,
                'Shipment failed',
                () => outcome.value = 'f',
              ),
            ],
          ),
        ],
        if (outcome.value == 'a')
          const PNote(
            title: '38 buyers told: "Your wig is on the way"',
            body:
                'Riders booked. Each payment releases when that buyer confirms delivery.',
          ),
        if (outcome.value == 'f')
          const PNote(
            tone: PTone.red,
            title: '₦912,000 refunded to 38 buyers',
            body:
                'Automatic and in full. No awkward calls; your rating isn\'t affected.',
          ),
      ],
      footer: [
        PBtn(
          'Share pre-order link',
          icon: PhosphorIconsBold.whatsappLogo,
          onTap: () => say(
            context,
            'Pre-order link copied: pay.cleer.ng/p/WIG-DEC. Paste it in WhatsApp or your Instagram bio.',
          ),
        ),
        if (outcome.value != null)
          PSquareBtn(
            PhosphorIconsBold.arrowCounterClockwise,
            onTap: () => outcome.value = null,
          ),
      ],
    );
  }
}

// ------------------------------------------------------------------ S03 Voice note to listing

class VoiceListingToolScreen extends HookWidget {
  const VoiceListingToolScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final v = useState(0); // 0 intro, 1 listening, 2 writing, 3 done
    final later = useLater();
    Widget tag(String t) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: PC.chip,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(t, style: pt(12)),
    );
    return PScreen(
      title: 'New listing',
      children: [
        if (v.value == 0) ...[
          const PStripe(
            height: 200,
            label: 'photo taken',
            icon: PhosphorIconsBold.camera,
          ),
          Text(
            'Now say what it is',
            style: pt(22, w: w6, c: PC.navy),
          ),
          Text(
            'Pidgin, Yoruba, Igbo, Hausa or English. Say the name, sizes, colours and price.',
            style: pt(14, c: PC.slate, h: 1.5),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: PC.soft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              '"Na Ankara gown, size 10 reach 16, blue and green, ₦24k. Delivery for Lagos na ₦3,500."',
              style: pt(14, c: PC.slate, h: 1.5),
            ),
          ),
        ],
        if (v.value == 1 || v.value == 2)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 60),
            child: Column(
              children: [
                Container(
                  width: 110,
                  height: 110,
                  decoration: BoxDecoration(
                    color: v.value == 1 ? PC.red : PC.brandTint,
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: PhosphorIcon(
                      v.value == 1
                          ? PhosphorIconsFill.microphone
                          : PhosphorIconsBold.sparkle,
                      size: 44,
                      color: v.value == 1 ? PC.page : PC.brand,
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  v.value == 1 ? 'Listening…' : 'Writing your listing…',
                  style: pt(18, w: w6, c: PC.navy),
                ),
              ],
            ),
          ),
        if (v.value == 3) ...[
          Row(
            children: [
              const PhosphorIcon(
                PhosphorIconsBold.sparkle,
                size: 14,
                color: PC.green,
              ),
              const SizedBox(width: 6),
              Text(
                'Listing ready · check before posting',
                style: pt(13, w: w6, c: PC.green),
              ),
            ],
          ),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: PC.line2),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const PStripe(height: 120, radius: 0),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Ankara gown', style: pt(18, w: w6)),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          tag('Size 10–16'),
                          tag('Blue'),
                          tag('Green'),
                        ],
                      ),
                      const SizedBox(height: 10),
                      const PKV('Price', '₦24,000'),
                      const SizedBox(height: 10),
                      const PKV('Delivery in Lagos', '₦3,500'),
                    ],
                  ),
                ),
              ],
            ),
          ),
          DottedBox(
            child: Row(
              children: [
                const PhosphorIcon(
                  PhosphorIconsBold.link,
                  size: 16,
                  color: PC.brand,
                ),
                const SizedBox(width: 10),
                Expanded(child: Text('pay.cleer.ng/d/A7Q1', style: pt(13))),
                InkWell(
                  onTap: () =>
                      say(context, 'Payment link copied: pay.cleer.ng/d/A7Q1'),
                  child: Text(
                    'Copy',
                    style: pt(13, w: w6, c: PC.brand),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
      footer: [
        if (v.value == 0)
          PBtn(
            'Hold to record',
            icon: PhosphorIconsFill.microphone,
            kind: PBtnKind.mint,
            size: 16,
            onTap: () {
              v.value = 1;
              later(1600, () => v.value = 2);
              later(3200, () => v.value = 3);
            },
          ),
        if (v.value == 3) ...[
          PSquareBtn(
            PhosphorIconsBold.arrowCounterClockwise,
            onTap: () => v.value = 0,
          ),
          PBtn(
            'Post to Instagram & WhatsApp',
            icon: PhosphorIconsBold.instagramLogo,
            size: 16,
            onTap: () => say(
              context,
              'Posted to Instagram and WhatsApp status with your payment link.',
            ),
          ),
        ],
        if (v.value == 1 || v.value == 2)
          const Expanded(child: SizedBox(height: 54)),
      ],
    );
  }
}

/// Dashed outline box (payment link, change request).
class DottedBox extends StatelessWidget {
  const DottedBox({
    super.key,
    required this.child,
    this.color = PC.line2,
    this.radius = 12,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    this.onTap,
  });
  final Widget child;
  final Color color;
  final double radius;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _DashPainter(color, radius),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(radius),
      child: Padding(padding: padding, child: child),
    ),
  );
}

class _DashPainter extends CustomPainter {
  const _DashPainter(this.color, this.radius);
  final Color color;
  final double radius;
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final m in path.computeMetrics()) {
      for (double d = 0; d < m.length; d += 7) {
        canvas.drawPath(m.extractPath(d, d + 4), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) =>
      old.color != color || old.radius != radius;
}

// ------------------------------------------------------------------ S04 Buyer warnings

class BuyerWarningsToolScreen extends HookWidget {
  const BuyerWarningsToolScreen({super.key});
  static const _buyers = [
    ('Tola Martins', 'TM', '0803 *** 4417'),
    ('Kene Obi', 'KO', '0812 *** 9930'),
  ];
  static const _reasons = [
    'Refused delivery',
    'Unreachable on delivery day',
    'False "wrong item" claim',
  ];
  @override
  Widget build(BuildContext context) {
    final buyer = useState<int?>(null);
    final flagged = useState<String?>(null);
    return PScreen(
      title: 'Check a buyer',
      children: [
        Text(
          'Before you ship, see what other Cleer sellers reported about this phone number.',
          style: pt(14, c: PC.slate, h: 1.5),
        ),
        Text(
          'Orders waiting to ship',
          style: pt(13, w: w6, c: PC.navy),
        ),
        for (final (i, b) in _buyers.indexed)
          PBox(
            onTap: () {
              buyer.value = i;
              flagged.value = null;
            },
            border: buyer.value == i ? PC.brand : PC.line,
            borderWidth: buyer.value == i ? 2 : 1,
            child: Row(
              children: [
                PAvatar(b.$2),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(b.$1, style: pt(14, w: w6)),
                      Text(b.$3, style: pt(13, c: PC.slate)),
                    ],
                  ),
                ),
                const PhosphorIcon(
                  PhosphorIconsRegular.caretRight,
                  size: 16,
                  color: PC.mute,
                ),
              ],
            ),
          ),
        if (buyer.value == 0)
          const PNote(
            icon: PhosphorIconsFill.checkCircle,
            title: 'No reports',
            body: '11 completed Cleer deals with 6 sellers. Safe to ship.',
          ),
        if (buyer.value == 1)
          const PNote(
            tone: PTone.red,
            border: true,
            icon: PhosphorIconsFill.warning,
            title: '3 sellers reported this number',
            body:
                'Refused 2 deliveries · 1 false "wrong item" claim rejected by Cleer. Last 60 days.',
            extra:
                'Tip: ask for full payment upfront. The delivery fee is already protected.',
          ),
        if (flagged.value != null)
          PNote(
            tone: PTone.grey,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            body:
                'Report sent: "${flagged.value}". Cleer checks it against the deal record before other sellers see it.',
          ),
        if (buyer.value != null && flagged.value == null) ...[
          Text(
            'Report a problem with this buyer',
            style: pt(13, w: w6, c: PC.navy),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final r in _reasons)
                Material(
                  color: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: const BorderSide(color: PC.line2),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => flagged.value = r,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Text(r, style: pt(13, w: w5)),
                    ),
                  ),
                ),
            ],
          ),
          Text(
            'Reports are tied to real Cleer deals only. Buyers can see and challenge reports about them.',
            style: pt(12, c: PC.mute, h: 1.45),
          ),
        ],
      ],
    );
  }
}

// ------------------------------------------------------------------ S05 Stock

class StockToolScreen extends HookWidget {
  const StockToolScreen({super.key});
  static const _names = [
    'Ankara gown, blue',
    'Bone-straight wig',
    'Beaded bag',
  ];
  @override
  Widget build(BuildContext context) {
    final stock = useState([3, 1, 12]);
    final toast = useState('');
    void change(int i, int d) {
      final next = [...stock.value];
      next[i] = (next[i] + d).clamp(0, 9999);
      stock.value = next;
      toast.value = '';
    }

    Widget stepper(IconData icon, VoidCallback onTap) => Material(
      color: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: PC.line2),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: 32,
          height: 32,
          child: Center(child: PhosphorIcon(icon, size: 14, color: PC.ink)),
        ),
      ),
    );
    return PScreen(
      title: 'Stock',
      gap: 12,
      children: [
        if (toast.value.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: HeroCard.decoration(
              radius: 14,
            ),
            child: OnMint(child: Row(
              children: [
                const PhosphorIcon(
                  PhosphorIconsFill.lockKey,
                  size: 20,
                  color: AppColors.onHero,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(toast.value, style: pt(14, c: AppColors.onHero)),
                ),
              ],
            )),
          ),
        for (final (i, name) in _names.indexed)
          Builder(
            builder: (_) {
              final q = stock.value[i];
              return PBox(
                child: Row(
                  children: [
                    const PStripe(height: 46, width: 46, radius: 10, band: 6),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(name, style: pt(14, w: w6)),
                          const SizedBox(height: 3),
                          Text(
                            q == 0
                                ? 'Sold out · link paused'
                                : (q <= 2 ? 'Running low' : 'In stock'),
                            style: pt(
                              12,
                              w: w6,
                              c: q == 0
                                  ? PC.red
                                  : (q <= 2 ? PC.amber : PC.green),
                            ),
                          ),
                        ],
                      ),
                    ),
                    stepper(PhosphorIconsBold.minus, () => change(i, -1)),
                    SizedBox(
                      width: 40,
                      child: Text(
                        '$q',
                        textAlign: TextAlign.center,
                        style: pt(16, w: w7),
                      ),
                    ),
                    stepper(PhosphorIconsBold.plus, () => change(i, 1)),
                  ],
                ),
              );
            },
          ),
        Text(
          'When a buyer pays, one piece is reserved for them. The last piece can\'t be sold twice.',
          style: pt(13, c: PC.slate, h: 1.5),
        ),
      ],
      footer: [
        PBtn(
          'Try it: a buyer pays for a gown',
          icon: PhosphorIconsBold.play,
          onTap: () {
            final q = stock.value[0];
            if (q == 0) {
              toast.value =
                  'Gown is sold out. The payment link stopped taking orders.';
              return;
            }
            stock.value = [q - 1, ...stock.value.skip(1)];
            toast.value = q - 1 == 0
                ? 'Tola paid ₦27,500. Last gown reserved for her. Link paused.'
                : 'Tola paid ₦27,500. 1 gown reserved for her.';
          },
        ),
      ],
    );
  }
}
