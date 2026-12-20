import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';

/// Guides for new people (prototype v2): pick buying, selling or delivering, then four short steps, each with a
/// small moving picture of who hands what to whom. Times come from [CleerRules], not from the wording.
enum GuideKind { buying, selling, delivering }

/// How long after the code the seller is paid, in words.
String _span(Duration d) => d.inMinutes % 60 == 0 ? tr.gdHours(d.inHours) : tr.gdMinutes(d.inMinutes);

class _Step {
  const _Step(this.title, this.body, this.hot, this.token, this.from, this.to, {this.cash = false});
  final String title, body;
  /// Which of the three people is lit, what moves, and between whom. [cash]: the thing moving is money.
  final int hot, from, to;
  final IconData token;
  final bool cash;
}

class _Guide {
  const _Guide(this.name, this.people, this.steps);
  final String name;
  final List<(IconData, String)> people;
  final List<_Step> steps;
}

_Guide _guide(GuideKind k) {
  final paid = _span(CleerRules.inspectionCode), food = _span(CleerRules.inspectionCodePerishable);
  return switch (k) {
    GuideKind.buying => _Guide(tr.gdBuying, [
        (PhosphorIconsFill.user, tr.gdYou),
        (PhosphorIconsFill.shieldCheck, tr.cleer),
        (PhosphorIconsFill.storefront, tr.gdSeller),
      ], [
        _Step(tr.gdB1t, tr.gdB1s, 1, PhosphorIconsFill.money, 0, 1, cash: true),
        _Step(tr.gdB2t, tr.gdB2s, 0, PhosphorIconsFill.package, 2, 0),
        _Step(tr.gdB3t, tr.gdB3s, 0, PhosphorIconsFill.key, 0, 1),
        _Step(tr.gdB4t(paid), '${tr.gdB4s} ${tr.gdB4food(food)}', 2, PhosphorIconsFill.money, 1, 2, cash: true),
      ]),
    GuideKind.selling => _Guide(tr.gdSelling, [
        (PhosphorIconsFill.storefront, tr.gdYou),
        (PhosphorIconsFill.shieldCheck, tr.cleer),
        (PhosphorIconsFill.user, tr.gdBuyer),
      ], [
        _Step(tr.gdS1t, tr.gdS1s, 2, PhosphorIconsBold.link, 0, 2),
        _Step(tr.gdS2t, tr.gdS2s, 1, PhosphorIconsFill.money, 2, 1, cash: true),
        _Step(tr.gdS3t, tr.gdS3s, 2, PhosphorIconsFill.package, 0, 2),
        _Step(tr.gdS4t, tr.gdS4s(paid), 0, PhosphorIconsFill.money, 1, 0, cash: true),
      ]),
    GuideKind.delivering => _Guide(tr.gdDelivering, [
        (PhosphorIconsFill.storefront, tr.gdSeller),
        (PhosphorIconsFill.moped, tr.gdYou),
        (PhosphorIconsFill.user, tr.gdBuyer),
      ], [
        _Step(tr.gdR1t, tr.gdR1s, 1, PhosphorIconsFill.chatCircleText, 1, 1),
        _Step(tr.gdR2t, tr.gdR2s, 1, PhosphorIconsFill.package, 0, 1),
        _Step(tr.gdR3t, tr.gdR3s, 2, PhosphorIconsFill.package, 1, 2),
        _Step(tr.gdR4t, tr.gdR4s, 1, PhosphorIconsFill.money, 1, 1, cash: true),
      ]),
  };
}

/// Opens the guides on top of the current screen.
Future<void> openGuides(BuildContext context) =>
    Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => const GuideScreen()));

class GuideScreen extends StatefulWidget {
  const GuideScreen({super.key, this.kind});

  /// Start inside one guide; null starts at the chooser.
  final GuideKind? kind;

  @override
  State<GuideScreen> createState() => _GuideScreenState();
}

class _GuideScreenState extends State<GuideScreen> {
  late GuideKind? kind = widget.kind;
  int step = 0;

  void _close() => Navigator.of(context).maybePop();

  @override
  Widget build(BuildContext context) {
    final k = kind;
    final g = k == null ? null : _guide(k);
    final s = g?.steps[step];
    final last = g != null && step == g.steps.length - 1;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    _BackSquare(onTap: _close),
                    const Gap(16),
                    if (g == null || s == null) ...[
                      Text(tr.gdTitle, style: context.typo.headlineSmall.copyWith(color: AppColors.grey1000)),
                      const Gap(8),
                      Text(tr.gdSub, style: context.typo.bodyMedium.copyWith(color: AppColors.grey700)),
                      const Gap(16),
                      for (final (key, icon, title, sub) in [
                        (GuideKind.buying, PhosphorIconsBold.shoppingBag, tr.gdBuy, tr.gdBuySub),
                        (GuideKind.selling, PhosphorIconsBold.storefront, tr.gdSell, tr.gdSellSub),
                        (GuideKind.delivering, PhosphorIconsBold.moped, tr.gdRide, tr.gdRideSub),
                      ]) ...[
                        _Choice(key: Key('guide-${key.name}'), icon: icon, title: title, sub: sub, onTap: () => setState(() { kind = key; step = 0; })),
                        const Gap(10),
                      ],
                    ] else ...[
                      Text(tr.gdStepOf(g.name, '${step + 1}', '${g.steps.length}'),
                          style: context.typo.bodySmall.copyWith(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.brandDeep)),
                      const Gap(10),
                      _Picture(key: ValueKey('$k-$step'), people: g.people, step: s),
                      const Gap(18),
                      Text(s.title, style: context.typo.headlineSmall.copyWith(color: AppColors.grey1000)),
                      const Gap(8),
                      Text(s.body, style: context.typo.bodyMedium.copyWith(height: 1.45, color: AppColors.grey700)),
                      const Gap(14),
                      Row(children: [
                        for (var i = 0; i < g.steps.length; i++) ...[
                          if (i > 0) const Gap(8),
                          _Dot(number: i + 1, on: i == step, onTap: () => setState(() => step = i)),
                        ],
                      ]),
                    ],
                  ]),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (g != null)
                    SizedBox(
                      height: 52,
                      child: FilledButton(
                        key: const Key('guide-next'),
                        onPressed: last ? _close : () => setState(() => step++),
                        child: Text(last ? tr.gdGotIt : tr.gdNext),
                      ),
                    ),
                  TextButton(
                    key: const Key('guide-secondary'),
                    style: TextButton.styleFrom(foregroundColor: AppColors.brandDeep, minimumSize: const Size(44, 48)),
                    onPressed: g == null
                        ? _close
                        : step > 0
                            ? () => setState(() => step--)
                            : () => setState(() => kind = null),
                    child: Text(g == null ? tr.gdSkip : step > 0 ? tr.gdBack : tr.gdOther),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _BackSquare extends StatelessWidget {
  const _BackSquare({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: AppColors.border)),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(child: PhosphorIcon(PhosphorIconsBold.arrowLeft, size: 18, color: AppColors.secondary, semanticLabel: tr.gdBack)),
          ),
        ),
      );
}

class _Choice extends StatelessWidget {
  const _Choice({super.key, required this.icon, required this.title, required this.sub, required this.onTap});
  final IconData icon;
  final String title, sub;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: AppColors.border)),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(children: [
              PhosphorIcon(icon, size: 22, color: AppColors.secondary),
              const Gap(12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: context.typo.titleSmall.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                  const Gap(2),
                  Text(sub, style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
                ]),
              ),
              const Gap(8),
              const PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: AppColors.grey600),
            ]),
          ),
        ),
      );
}

class _Dot extends StatelessWidget {
  const _Dot({required this.number, required this.on, required this.onTap});
  final int number;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: on ? AppColors.secondary : AppColors.white,
        shape: CircleBorder(side: BorderSide(color: on ? AppColors.secondary : AppColors.border)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: Text('$number', style: context.typo.titleSmall.copyWith(fontWeight: FontWeight.w600, color: on ? AppColors.onHero : AppColors.grey1000)),
            ),
          ),
        ),
      );
}

/// Three people on a navy card with one thing moving between two of them, once.
class _Picture extends StatelessWidget {
  const _Picture({super.key, required this.people, required this.step});
  final List<(IconData, String)> people;
  final _Step step;

  static const _x = [0.16, 0.5, 0.84];

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          height: 150,
          decoration: BoxDecoration(gradient: AppColors.heroGradient, borderRadius: BorderRadius.circular(18)),
          child: LayoutBuilder(builder: (context, box) {
            final w = box.maxWidth;
            const mid = 62.0;
            return Stack(children: [
              Positioned(left: w * _x.first, right: w * (1 - _x.last), top: mid, child: Container(height: 1, color: AppColors.onHeroFaint)),
              for (var i = 0; i < people.length; i++)
                Positioned(
                  left: w * _x[i] - 40,
                  top: mid - (i == step.hot ? 28 : 22),
                  width: 80,
                  child: Column(children: [
                    Container(
                      width: i == step.hot ? 56 : 44,
                      height: i == step.hot ? 56 : 44,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: i == step.hot ? AppColors.primary : AppColors.onHeroTile),
                      child: Center(child: PhosphorIcon(people[i].$1, size: i == step.hot ? 24 : 20, color: i == step.hot ? AppColors.secondary : AppColors.onHero)),
                    ),
                    Gap(i == step.hot ? 6 : 12),
                    Text(people[i].$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.bodySmall.copyWith(fontSize: 12, color: AppColors.onHeroSoft)),
                  ]),
                ),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 900),
                curve: Curves.easeInOut,
                builder: (context, t, child) {
                  final from = _x[step.from], to = _x[step.to];
                  // Stops just short of the person it is going to, so both stay visible.
                  final x = step.from == step.to ? from - 0.1 * (1 - t) : from + (to - from) * (0.15 + 0.6 * t);
                  return Positioned(left: w * x - 15, top: mid - 15, child: child!);
                },
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: step.cash ? AppColors.primary : AppColors.primaryBlueLight, border: Border.all(color: AppColors.onHero, width: 1.5)),
                  child: Center(child: PhosphorIcon(step.token, size: 15, color: AppColors.secondary)),
                ),
              ),
            ]);
          }),
        ),
      );
}
